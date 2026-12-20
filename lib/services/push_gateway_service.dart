import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../firebase_options.dart';
import '../utils/discovery_logic.dart';
import 'in_app_notification_service.dart';
import 'local_push_notification_service.dart';

/// Top-level FCM background isolate handler — wakes device even when app is CLOSED/KILLED
/// and renders Ennvo's rich notification (circular PFP + Ennvo icon, Reply, Accept/Decline)
/// strictly from Firebase Cloud Messaging without any persistent background service.
@pragma('vm:entry-point')
Future<void> ennvoFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (_) {}
  await PushGatewayService.instance.displayRemoteMessage(
    message,
    forceSystemPush: true,
  );
}

/// Pure Firebase Cloud Messaging (FCM) service for Ennvo Android.
/// Manages token registration/cleanup, foreground suppression, closed-app push display,
/// and instant deep-link payload routing across Messages, Calls, Activity, and Song Lab.
class PushGatewayService {
  PushGatewayService._();
  static final PushGatewayService instance = PushGatewayService._();

  String? _activeUid;
  String? _currentToken;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundMsgSub;
  bool _listenersAttached = false;

  Future<void> registerForUser(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return;
    _activeUid = uid;

    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );

      // Ask notification permission strictly AFTER login (never on initial launch)
      await LocalPushNotificationService.instance.requestPermissionAfterLogin();
      try {
        await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (_) {}

      final token = await messaging.getToken().timeout(const Duration(seconds: 6));
      if (token != null && token.isNotEmpty) {
        _currentToken = token;
        await _persistFcmToken(uid, token);
      }

      if (!_listenersAttached) {
        _listenersAttached = true;
        _tokenRefreshSub = messaging.onTokenRefresh.listen((nextToken) {
          _currentToken = nextToken;
          final target = _activeUid;
          if (target != null && target.isNotEmpty && !target.startsWith('demo-')) {
            unawaited(_persistFcmToken(target, nextToken));
          }
        }, onError: (_) {});

        _foregroundMsgSub = FirebaseMessaging.onMessage.listen((message) {
          // While app is OPEN, InAppNotificationService renders the sleek in-app banner;
          // suppress duplicate Android status-bar push notifications.
          if (InAppNotificationService.instance.isAppInForeground) return;
          unawaited(displayRemoteMessage(message, forceSystemPush: true));
        }, onError: (_) {});

        FirebaseMessaging.onMessageOpenedApp.listen((message) {
          final payload = _buildPayloadFromRemoteData(message.data);
          if (payload != null && payload.isNotEmpty) {
            LocalPushNotificationService.instance.tappedPayload.value = payload;
          }
        }, onError: (_) {});

        final initialMessage = await messaging.getInitialMessage();
        if (initialMessage != null) {
          final payload = _buildPayloadFromRemoteData(initialMessage.data);
          if (payload != null && payload.isNotEmpty) {
            LocalPushNotificationService.instance.tappedPayload.value = payload;
          }
        }
      }
    } catch (e) {
      debugPrint('[Ennvo] FCM register notice: $e');
    }
  }

  Future<void> unregisterOnSignOut(String? uid) async {
    final token = _currentToken;
    _activeUid = null;
    if (uid != null && uid.isNotEmpty && !uid.startsWith('demo-') && token != null && token.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'fcmTokens': FieldValue.arrayRemove([token]),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  Future<void> _persistFcmToken(String uid, String token) async {
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'fcmToken': token,
        'fcmTokens': FieldValue.arrayUnion([token]),
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  String? _buildPayloadFromRemoteData(Map<String, dynamic> data) {
    final type = (data['type'] ?? '').toString().trim().toLowerCase();
    if (type == 'call') {
      final callId = (data['callId'] ?? '').toString();
      final convId = (data['convId'] ?? data['conversationId'] ?? '').toString();
      final callerId = (data['callerId'] ?? data['actorId'] ?? '').toString();
      final callerName = (data['name'] ?? data['title'] ?? 'Caller').toString();
      final callerAvatar = (data['avatar'] ?? '').toString();
      final isVideo = (data['callType'] ?? '').toString().toLowerCase() == 'video';
      return 'call:${[
        Uri.encodeComponent(callId),
        Uri.encodeComponent(convId),
        Uri.encodeComponent(callerId),
        Uri.encodeComponent(callerName),
        Uri.encodeComponent(callerAvatar),
        isVideo ? '1' : '0',
      ].join('|')}';
    }
    if (type == 'message') {
      final convId = (data['convId'] ?? data['conversationId'] ?? '').toString();
      final senderId = (data['senderId'] ?? data['actorId'] ?? '').toString();
      if (convId.isNotEmpty) return 'msg:$convId|$senderId';
    }
    if (type == 'song') {
      final songId = (data['songId'] ?? '').toString();
      final commentId = (data['commentId'] ?? '').toString();
      if (songId.isNotEmpty) {
        return encodeSongNotificationPayload(songId: songId, commentId: commentId);
      }
    }
    if (type == 'activity') {
      final postId = (data['postId'] ?? '').toString();
      final actorId = (data['actorId'] ?? '').toString();
      final actType = (data['activityType'] ?? data['subtype'] ?? '').toString();
      final targetType = (data['targetType'] ?? '').toString();
      final commentId = (data['commentId'] ?? '').toString();
      final parentId = (data['parentId'] ?? '').toString();
      final postMedia = (data['postMedia'] ?? '').toString();
      final title = (data['title'] ?? '').toString();
      final avatar = (data['avatar'] ?? '').toString();
      final songId = (data['songId'] ?? '').toString();
      if (songId.isNotEmpty && (actType == 'song_like' || actType == 'song_comment' || targetType == 'song')) {
        return encodeSongNotificationPayload(songId: songId, commentId: commentId);
      }
      return encodeActivityNotificationPayload(
        type: actType,
        targetType: targetType,
        postId: postId,
        actorId: actorId,
        actorName: title,
        actorAvatar: avatar,
        commentId: commentId,
        parentId: parentId,
        postMedia: postMedia,
      );
    }
    return null;
  }

  Future<void> displayRemoteMessage(
    RemoteMessage message, {
    bool forceSystemPush = false,
  }) async {
    if (!forceSystemPush && InAppNotificationService.instance.isAppInForeground) {
      return;
    }
    final data = message.data;
    final rawType = (data['type'] ?? '').toString().trim().toLowerCase();
    final kind = rawType == 'call'
        ? 'call'
        : (rawType == 'message' ? 'message' : 'activity');

    final title = (data['title'] ?? data['name'] ?? message.notification?.title ?? 'Ennvo')
        .toString()
        .trim();
    final body = (data['body'] ?? message.notification?.body ?? '').toString().trim();
    final avatar = (data['avatar'] ?? '').toString().trim();
    final payload = _buildPayloadFromRemoteData(data);

    if (body.isEmpty && kind != 'call') return;

    final idSeed = (data['callId'] ?? data['convId'] ?? data['songId'] ?? data['postId'] ?? message.messageId ?? title);
    await LocalPushNotificationService.instance.showNotification(
      id: idSeed.hashCode,
      title: title.isNotEmpty ? title : 'Ennvo',
      body: kind == 'call' && body.isEmpty
          ? ((data['callType'] ?? '').toString().toLowerCase() == 'video'
              ? 'Incoming video call...'
              : 'Incoming voice call...')
          : body,
      kind: kind,
      avatarUrl: avatar.isNotEmpty ? avatar : null,
      payload: payload,
    );
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    _foregroundMsgSub?.cancel();
    _foregroundMsgSub = null;
    _listenersAttached = false;
  }
}
