import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Dispatches real Android status-bar notifications for incoming chats & social activity.
class LocalPushNotificationService {
  LocalPushNotificationService._();
  static final LocalPushNotificationService instance = LocalPushNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  static const String _messagesChannelId = 'ennvo_messages';
  static const String _activityChannelId = 'ennvo_activity';

  Future<void> init() async {
    if (_initialized) return;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _plugin.initialize(initSettings);

      final androidPlugin =
          _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _messagesChannelId,
            'Messages',
            description: 'Direct and group message notifications from Ennvo friends',
            importance: Importance.high,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _activityChannelId,
            'Activity & Followers',
            description: 'Likes, comments, reposts, mentions, and new followers',
            importance: Importance.defaultImportance,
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
    required String kind, // 'message' | 'activity'
    String? payload,
  }) async {
    if (!_initialized) {
      await init();
    }
    try {
      final isMessage = kind == 'message';
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          isMessage ? _messagesChannelId : _activityChannelId,
          isMessage ? 'Messages' : 'Activity & Followers',
          channelDescription: isMessage
              ? 'Direct and group message notifications from Ennvo friends'
              : 'Likes, comments, reposts, mentions, and new followers',
          importance: isMessage ? Importance.high : Importance.defaultImportance,
          priority: isMessage ? Priority.high : Priority.defaultPriority,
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
