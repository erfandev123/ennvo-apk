import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import '../firebase_options.dart';
import '../models/ennvo_user.dart';
import '../utils/discovery_logic.dart';
import 'app_prefs_service.dart';
import 'auth_service.dart';
import 'in_app_notification_service.dart';
import 'local_push_notification_service.dart';

/// Top-level FCM background isolate handler — wakes device even when app is CLOSED/KILLED
/// and renders Ennvo's rich notification (circular PFP + Ennvo icon, Reply, Accept/Decline)
/// strictly from Firebase Cloud Messaging without any persistent background service.
@pragma('vm:entry-point')
Future<void> ennvoFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    ui.DartPluginRegistrant.ensureInitialized();
  } catch (_) {}
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (_) {}
  await AppPrefsService.instance.ensureLoadedFromPrefs(forceReload: true);
  await LocalPushNotificationService.instance.init(isBackgroundIsolate: true);
  await PushGatewayService.instance.displayRemoteMessage(
    message,
    forceSystemPush: true,
    isBackgroundIsolate: true,
  );
}

/// Pure Firebase Cloud Messaging (FCM) service for Ennvo Android.
/// Manages token registration/cleanup, foreground suppression, closed-app push display,
/// and instant deep-link payload routing across Messages, Calls, Activity, and Song Lab.
class PushGatewayService {
  PushGatewayService._();
  static final PushGatewayService instance = PushGatewayService._();

  final ValueNotifier<String> statusNotifier = ValueNotifier<String>('Checking...');
  String? _activeUid;
  String? _currentToken;
  String? get currentToken => _currentToken;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundMsgSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  bool _listenersAttached = false;
  bool _registerInFlight = false;

  Future<void> registerForUser(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) {
      statusNotifier.value = 'Demo mode (push disabled)';
      return;
    }
    _activeUid = uid;

    final messaging = FirebaseMessaging.instance;

    // 1. Always attach listeners BEFORE requesting token so deep links & refreshes never drop.
    if (!_listenersAttached) {
      _listenersAttached = true;
      _tokenRefreshSub = messaging.onTokenRefresh.listen((nextToken) {
        if (nextToken.isEmpty) return;
        _currentToken = nextToken;
        statusNotifier.value = 'FCM token synced';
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

      _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        final payload = _buildPayloadFromRemoteData(message.data);
        if (payload != null && payload.isNotEmpty) {
          LocalPushNotificationService.instance.tappedPayload.value = payload;
        }
      }, onError: (_) {});

      try {
        final initialMessage = await messaging.getInitialMessage();
        if (initialMessage != null) {
          final payload = _buildPayloadFromRemoteData(initialMessage.data);
          if (payload != null && payload.isNotEmpty) {
            LocalPushNotificationService.instance.tappedPayload.value = payload;
          }
        }
      } catch (_) {}
    }

    if (_registerInFlight) return;
    _registerInFlight = true;

    try {
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );

      // Ask notification permission strictly AFTER login (never on initial launch)
      final localGranted = await LocalPushNotificationService.instance.requestPermissionAfterLogin();
      try {
        await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (_) {}

      if (!localGranted) {
        statusNotifier.value = 'Permission denied in Android Settings';
      }

      // Retry token fetch up to 3 times in case Play Services is still warming up.
      String? token;
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          token = await messaging.getToken().timeout(const Duration(seconds: 7));
          if (token != null && token.isNotEmpty) break;
        } catch (e) {
          debugPrint('[Ennvo] FCM token attempt ${attempt + 1} notice: $e');
          if (attempt < 2) {
            await Future<void>.delayed(Duration(milliseconds: 900 * (attempt + 1)));
          }
        }
      }

      if (token != null && token.isNotEmpty) {
        _currentToken = token;
        final saved = await _persistFcmToken(uid, token);
        statusNotifier.value = saved
            ? 'Ready (FCM token synced)'
            : 'Token ready (Firestore write pending)';
      } else {
        statusNotifier.value = 'Could not fetch FCM token';
      }
    } catch (e) {
      statusNotifier.value = 'FCM setup issue';
      debugPrint('[Ennvo] FCM register notice: $e');
    } finally {
      _registerInFlight = false;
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
    _currentToken = null;
  }

  Future<bool> _persistFcmToken(String uid, String token) async {
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        await AuthService.instance.ensureFirebaseAuthSession();
      }
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'fcmToken': token,
        'fcmTokens': FieldValue.arrayUnion([token]),
        'fcmPlatform': 'android',
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return true;
    } catch (e) {
      debugPrint('[Ennvo] FCM token persist error: $e');
      return false;
    }
  }

  /// Sends a rich local test push notification to verify permission, sound, icon & Reply action on device.
  Future<String> sendLocalTestNotification(EnnvoUser user) async {
    final granted = await LocalPushNotificationService.instance.requestPermissionAfterLogin();
    if (!granted) {
      return 'Android notification permission is turned off. Please enable it in App Settings.';
    }
    await registerForUser(user.uid);
    await LocalPushNotificationService.instance.showNotification(
      id: DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF,
      title: user.name.isNotEmpty ? user.name : 'Ennvo',
      body: 'Push notifications are active on this device!',
      kind: 'message',
      avatarUrl: user.avatar,
      payload: 'msg:test|${user.uid}',
      ignoreKindPref: true,
    );
    final tok = _currentToken;
    if (tok == null || tok.isEmpty) {
      return 'Local alert sent. FCM token is still unavailable — check internet/Play Services.';
    }
    return 'Test notification sent! Closed-app pushes are active via Ennvo Push Gateway.';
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
    bool isBackgroundIsolate = false,
  }) async {
    if (!forceSystemPush && InAppNotificationService.instance.isAppInForeground) {
      return;
    }
    await AppPrefsService.instance.ensureLoadedFromPrefs(forceReload: isBackgroundIsolate);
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
      isBackgroundIsolate: isBackgroundIsolate,
    );
  }

  static const String _envPushUrl = String.fromEnvironment('VERCEL_PUSH_URL', defaultValue: '');

  /// Sends a high-priority FCM HTTP v1 push via Web Ennvo's `/api/push` endpoint
  /// using the signed-in user's Firebase ID token so closed-app pushes arrive instantaneously.
  Future<void> dispatchRemotePush({
    required String recipientUid,
    required String type,
    required String title,
    required String body,
    String avatar = '',
    String convId = '',
    String callId = '',
    String callType = '',
    String postId = '',
    String songId = '',
    String commentId = '',
    String parentId = '',
    String activityType = '',
    String targetType = '',
    String postMedia = '',
  }) async {
    final target = recipientUid.trim();
    if (target.isEmpty || target.startsWith('demo-')) return;
    var me = FirebaseAuth.instance.currentUser;
    if (me == null) {
      await AuthService.instance.ensureFirebaseAuthSession();
      me = FirebaseAuth.instance.currentUser;
    }
    if (me == null || me.uid == target) return;

    final endpoint = _envPushUrl.trim().isNotEmpty
        ? _envPushUrl.trim()
        : resolveEnnvoApiEndpoint('', '/api/push');
    final payload = jsonEncode({
      'recipientUid': target,
      'targetUserId': target,
      'type': type,
      'title': title,
      'body': body,
      if (avatar.isNotEmpty) 'avatar': avatar,
      if (convId.isNotEmpty) 'convId': convId,
      if (callId.isNotEmpty) 'callId': callId,
      if (callType.isNotEmpty) 'callType': callType,
      if (postId.isNotEmpty) 'postId': postId,
      if (songId.isNotEmpty) 'songId': songId,
      if (commentId.isNotEmpty) 'commentId': commentId,
      if (parentId.isNotEmpty) 'parentId': parentId,
      if (activityType.isNotEmpty) 'activityType': activityType,
      if (targetType.isNotEmpty) 'targetType': targetType,
      if (postMedia.isNotEmpty) 'postMedia': postMedia,
    });
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final idToken = await me.getIdToken(attempt == 1);
        if (idToken == null || idToken.isEmpty) return;
        final res = await http
            .post(
              Uri.parse(endpoint),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $idToken',
              },
              body: payload,
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          return;
        }
        debugPrint('[Ennvo] dispatchRemotePush HTTP ${res.statusCode}: ${res.body}');
        if (res.statusCode != 401 && res.statusCode < 500) return;
      } catch (e) {
        debugPrint('[Ennvo] dispatchRemotePush attempt ${attempt + 1} notice: $e');
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    _foregroundMsgSub?.cancel();
    _foregroundMsgSub = null;
    _openedAppSub?.cancel();
    _openedAppSub = null;
    _listenersAttached = false;
  }
}
