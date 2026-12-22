import 'dart:async';
import 'dart:ui' as ui;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import '../firebase_options.dart';
import '../models/ennvo_user.dart';
import 'app_prefs_service.dart';
import 'auth_service.dart';
import 'chat_service.dart';

/// Top-level background handler for Android notification action buttons (Quick Reply & Call Decline).
@pragma('vm:entry-point')
Future<void> ennvoNotificationBackgroundTapHandler(NotificationResponse resp) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    ui.DartPluginRegistrant.ensureInitialized();
  } catch (_) {}
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (_) {}
  await LocalPushNotificationService.instance.handleNotificationResponse(resp, isBackground: true);
}

/// Dispatches rich Android status-bar notifications (circular PFP + Ennvo icon badge,
/// inline Quick Reply for messages, Accept/Decline for incoming calls, default sound).
/// Permission is intentionally requested ONLY after login — never on initial app launch.
class LocalPushNotificationService {
  LocalPushNotificationService._();
  static final LocalPushNotificationService instance = LocalPushNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final ValueNotifier<String?> tappedPayload = ValueNotifier<String?>(null);
  final Map<String, Uint8List> _avatarBitmapCache = {};
  bool _initialized = false;
  bool _permissionRequested = false;

  static const String messagesChannelId = 'ennvo_messages_v3';
  static const String activityChannelId = 'ennvo_activity_v3';
  static const String callsChannelId = 'ennvo_calls_v3';

  static const String actionReplyMessage = 'reply_message';
  static const String actionAcceptCall = 'accept_call';
  static const String actionDeclineCall = 'decline_call';

  void clearTappedPayload() {
    tappedPayload.value = null;
  }

  Future<void> init({bool isBackgroundIsolate = false}) async {
    if (_initialized) return;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (resp) {
          unawaited(handleNotificationResponse(resp, isBackground: false));
        },
        onDidReceiveBackgroundNotificationResponse: ennvoNotificationBackgroundTapHandler,
      );

      if (!isBackgroundIsolate) {
        try {
          final launchDetails = await _plugin.getNotificationAppLaunchDetails();
          if ((launchDetails?.didNotificationLaunchApp ?? false) &&
              launchDetails?.notificationResponse != null) {
            final lr = launchDetails!.notificationResponse!;
            if (lr.actionId == actionAcceptCall && (lr.payload?.isNotEmpty ?? false)) {
              tappedPayload.value = 'call_accept:${lr.payload!.replaceFirst('call:', '')}';
            } else if (lr.payload?.isNotEmpty ?? false) {
              tappedPayload.value = lr.payload;
            }
          }
        } catch (_) {}
      }

      final androidPlugin =
          _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            messagesChannelId,
            'Messages',
            description: 'Direct messages and group chats on Ennvo',
            importance: Importance.max,
            enableVibration: true,
            playSound: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            activityChannelId,
            'Activity & Followers',
            description: 'Likes, comments, reposts, mentions, and new followers',
            importance: Importance.high,
            enableVibration: true,
            playSound: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            callsChannelId,
            'Incoming Calls',
            description: 'Incoming Ennvo voice and video calls',
            importance: Importance.max,
            enableVibration: true,
            playSound: true,
          ),
        );
      }
      _initialized = true;
    } catch (e) {
      debugPrint('[Ennvo] Local notification init notice: $e');
    }
  }

  /// Called strictly AFTER user logs in (never on app launch/auth screen).
  Future<bool> requestPermissionAfterLogin() async {
    if (!_initialized) {
      await init();
    }
    if (_permissionRequested) return true;
    _permissionRequested = true;
    try {
      final androidPlugin =
          _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        final granted = await androidPlugin.requestNotificationsPermission();
        return granted ?? false;
      }
    } catch (_) {}
    return true;
  }

  Future<void> handleNotificationResponse(
    NotificationResponse resp, {
    required bool isBackground,
  }) async {
    final payload = (resp.payload ?? '').trim();
    final actionId = (resp.actionId ?? '').trim();

    if (actionId == actionReplyMessage) {
      final replyText = (resp.input ?? '').trim();
      if (replyText.isNotEmpty && payload.startsWith('msg:')) {
        final parts = payload.substring(4).split('|');
        final convId = parts.isNotEmpty ? parts[0].trim() : '';
        final recipientId = parts.length > 1 ? parts[1].trim() : '';
        if (convId.isNotEmpty) {
          await _sendInlineQuickReply(
            conversationId: convId,
            recipientId: recipientId,
            text: replyText,
          );
        }
      }
      if (resp.id != null) {
        await cancelNotification(resp.id!);
      }
      return;
    }

    if (actionId == actionDeclineCall) {
      if (payload.startsWith('call:')) {
        final parts = payload.substring(5).split('|');
        final callId = parts.isNotEmpty ? parts[0].trim() : '';
        final cachedUser = await AuthService.instance.getCachedUser();
        if (callId.isNotEmpty) {
          await ChatService.instance.updateCallStatus(
            callId: callId,
            calleeId: cachedUser?.uid ?? '',
            status: 'rejected',
          );
        }
      }
      if (resp.id != null) {
        await cancelNotification(resp.id!);
      }
      return;
    }

    if (actionId == actionAcceptCall) {
      if (payload.startsWith('call:')) {
        tappedPayload.value = 'call_accept:${payload.substring(5)}';
      } else if (payload.isNotEmpty) {
        tappedPayload.value = payload;
      }
      if (resp.id != null) {
        await cancelNotification(resp.id!);
      }
      return;
    }

    if (!isBackground && payload.isNotEmpty) {
      tappedPayload.value = payload;
    }
  }

  Future<void> _sendInlineQuickReply({
    required String conversationId,
    required String recipientId,
    required String text,
  }) async {
    try {
      EnnvoUser? sender = await AuthService.instance.getCachedUser();
      if (sender == null || sender.isDemo || sender.uid.isEmpty) return;

      await ChatService.instance.sendMessage(
        conversationId: conversationId,
        sender: sender,
        recipientId: recipientId,
        content: text,
        type: 'text',
      );
    } catch (_) {
      try {
        final user = await AuthService.instance.getCachedUser();
        if (user == null || user.uid.isEmpty) return;
        await FirebaseFirestore.instance
            .collection('conversations')
            .doc(conversationId)
            .collection('messages')
            .add({
          'senderId': user.uid,
          'type': 'text',
          'content': text,
          'text': text,
          'status': 'sent',
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
  }

  Future<Uint8List?> _loadCircularAvatarBitmap(String? rawUrl) async {
    final url = (rawUrl ?? '').trim();
    if (!url.startsWith('http')) return null;
    final cached = _avatarBitmapCache[url];
    if (cached != null) return cached;

    try {
      final res = await http.get(Uri.parse(url)).timeout(const Duration(milliseconds: 1100));
      if (res.statusCode < 200 || res.statusCode >= 300 || res.bodyBytes.isEmpty) {
        return null;
      }
      final rawBytes = res.bodyBytes;
      Uint8List resultBytes = rawBytes;

      try {
        final codec = await ui.instantiateImageCodec(rawBytes, targetWidth: 128, targetHeight: 128);
        final frame = await codec.getNextFrame();
        final img = frame.image;
        const size = 128.0;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        final rect = const Rect.fromLTWH(0, 0, size, size);
        canvas.clipPath(Path()..addOval(rect));
        final srcRect = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
        canvas.drawImageRect(
          img,
          srcRect,
          rect,
          Paint()
            ..isAntiAlias = true
            ..filterQuality = FilterQuality.medium,
        );
        final picture = recorder.endRecording();
        final circleImg = await picture.toImage(128, 128);
        final byteData = await circleImg.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          resultBytes = byteData.buffer.asUint8List();
        }
        img.dispose();
        circleImg.dispose();
        codec.dispose();
      } catch (_) {
        // Safe fallback to raw image bytes if offscreen canvas unavailable in isolate
      }

      if (_avatarBitmapCache.length >= 40) {
        _avatarBitmapCache.remove(_avatarBitmapCache.keys.first);
      }
      _avatarBitmapCache[url] = resultBytes;
      return resultBytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelNotification(int id) async {
    try {
      await _plugin.cancel(id & 0x7FFFFFFF);
    } catch (_) {}
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required String kind, // 'message' | 'call' | 'activity'
    String? avatarUrl,
    String? payload,
    bool ignoreKindPref = false,
    bool isBackgroundIsolate = false,
  }) async {
    await AppPrefsService.instance.ensureLoadedFromPrefs();
    final prefs = AppPrefsService.instance;
    if (!ignoreKindPref) {
      if (kind == 'message' && !prefs.notifMessages) return;
      if (kind == 'call' && !prefs.notifCalls) return;
      if (kind == 'activity' && !prefs.notifSocial) return;
    }

    if (!_initialized) {
      await init(isBackgroundIsolate: isBackgroundIsolate);
    }
    try {
      final avatarBytes = await _loadCircularAvatarBitmap(avatarUrl);
      final largeIcon = avatarBytes != null ? ByteArrayAndroidBitmap(avatarBytes) : null;

      final isMessage = kind == 'message';
      final isCall = kind == 'call';
      final channelId = isCall
          ? callsChannelId
          : (isMessage ? messagesChannelId : activityChannelId);
      final channelName = isCall
          ? 'Incoming Calls'
          : (isMessage ? 'Messages' : 'Activity & Followers');
      final channelDesc = isCall
          ? 'Incoming Ennvo voice and video calls'
          : (isMessage
              ? 'Direct messages and group chats on Ennvo'
              : 'Likes, comments, reposts, mentions, and new followers');

      final actions = <AndroidNotificationAction>[
        if (isMessage)
          const AndroidNotificationAction(
            actionReplyMessage,
            'Reply',
            inputs: [
              AndroidNotificationActionInput(
                label: 'Write a reply...',
              ),
            ],
            showsUserInterface: false,
            cancelNotification: true,
          ),
        if (isCall) ...[
          const AndroidNotificationAction(
            actionDeclineCall,
            'Decline',
            showsUserInterface: false,
            cancelNotification: true,
          ),
          const AndroidNotificationAction(
            actionAcceptCall,
            'Accept',
            showsUserInterface: true,
            cancelNotification: true,
          ),
        ],
      ];

      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription: channelDesc,
          importance: (isMessage || isCall) ? Importance.max : Importance.high,
          priority: (isMessage || isCall) ? Priority.max : Priority.high,
          playSound: prefs.notifSound,
          enableVibration: prefs.notifSound,
          icon: '@mipmap/ic_launcher',
          largeIcon: largeIcon,
          color: const Color(0xFF0A84FF),
          category: isCall
              ? AndroidNotificationCategory.call
              : (isMessage
                  ? AndroidNotificationCategory.message
                  : AndroidNotificationCategory.social),
          fullScreenIntent: isCall,
          ongoing: isCall,
          autoCancel: !isCall,
          timeoutAfter: isCall ? 45000 : null,
          actions: actions,
          styleInformation: BigTextStyleInformation(
            body,
            contentTitle: title,
          ),
        ),
      );
      await _plugin.show(
        id & 0x7FFFFFFF,
        title,
        body,
        details,
        payload: payload,
      );
    } catch (e) {
      debugPrint('[Ennvo] showNotification retry without avatar: $e');
      try {
        final isMessage = kind == 'message';
        final isCall = kind == 'call';
        final channelId = isCall
            ? callsChannelId
            : (isMessage ? messagesChannelId : activityChannelId);
        final channelName = isCall
            ? 'Incoming Calls'
            : (isMessage ? 'Messages' : 'Activity & Followers');
        await _plugin.show(
          id & 0x7FFFFFFF,
          title,
          body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              channelId,
              channelName,
              importance: (isMessage || isCall) ? Importance.max : Importance.high,
              priority: (isMessage || isCall) ? Priority.max : Priority.high,
              playSound: true,
              enableVibration: true,
              icon: '@mipmap/ic_launcher',
              color: const Color(0xFF0A84FF),
              styleInformation: BigTextStyleInformation(body, contentTitle: title),
            ),
          ),
          payload: payload,
        );
      } catch (e2) {
        debugPrint('[Ennvo] showNotification fallback failed: $e2');
      }
    }
  }
}
