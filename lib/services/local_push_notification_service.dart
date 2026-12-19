import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'app_prefs_service.dart';

/// Dispatches real Android status-bar notifications for incoming chats, calls & social activity.
class LocalPushNotificationService {
  LocalPushNotificationService._();
  static final LocalPushNotificationService instance = LocalPushNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final ValueNotifier<String?> tappedPayload = ValueNotifier<String?>(null);
  bool _initialized = false;

  static const String _messagesChannelId = 'ennvo_messages_v2';
  static const String _activityChannelId = 'ennvo_activity_v2';

  void clearTappedPayload() {
    tappedPayload.value = null;
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (resp) {
          final p = resp.payload;
          if (p != null && p.isNotEmpty) {
            tappedPayload.value = p;
          }
        },
      );

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if ((launchDetails?.didNotificationLaunchApp ?? false) &&
          (launchDetails?.notificationResponse?.payload?.isNotEmpty ?? false)) {
        tappedPayload.value = launchDetails!.notificationResponse!.payload;
      }

      final androidPlugin =
          _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _messagesChannelId,
            'Messages & Calls',
            description: 'Direct messages, group chats, and incoming Ennvo calls',
            importance: Importance.max,
            enableVibration: true,
            playSound: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _activityChannelId,
            'Activity & Followers',
            description: 'Likes, comments, reposts, mentions, and new followers',
            importance: Importance.high,
            enableVibration: true,
            playSound: true,
          ),
        );
        await androidPlugin.requestNotificationsPermission();
      }
      _initialized = true;
    } catch (e) {
      debugPrint('[Ennvo] Local notification init notice: $e');
    }
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required String kind, // 'message' | 'call' | 'activity'
    String? payload,
  }) async {
    final prefs = AppPrefsService.instance;
    if (kind == 'message' && !prefs.notifMessages) return;
    if (kind == 'call' && !prefs.notifCalls) return;
    if (kind == 'activity' && !prefs.notifSocial) return;

    if (!_initialized) {
      await init();
    }
    try {
      final isMessageOrCall = kind == 'message' || kind == 'call';
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          isMessageOrCall ? _messagesChannelId : _activityChannelId,
          isMessageOrCall ? 'Messages & Calls' : 'Activity & Followers',
          channelDescription: isMessageOrCall
              ? 'Direct messages, group chats, and incoming Ennvo calls'
              : 'Likes, comments, reposts, mentions, and new followers',
          importance: isMessageOrCall ? Importance.max : Importance.high,
          priority: isMessageOrCall ? Priority.max : Priority.high,
          playSound: prefs.notifSound,
          enableVibration: prefs.notifSound,
          icon: '@mipmap/ic_launcher',
        ),
      );
      await _plugin.show(
        id & 0x7FFFFFFF,
        title,
        body,
        details,
        payload: payload,
      );
    } catch (_) {}
  }
}
