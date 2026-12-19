import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/chat_models.dart';
import '../models/ennvo_user.dart';
import '../utils/discovery_logic.dart';
import 'app_prefs_service.dart';
import 'chat_service.dart';
import 'local_push_notification_service.dart';
import 'push_gateway_service.dart';
import 'user_service.dart';

class EnnvoInAppBanner {
  final String id;
  final String kind; // 'message' | 'activity'
  final String title;
  final String body;
  final String avatarUrl;
  final String? previewUrl;
  final String? conversationId;
  final ChatConversation? conversation;
  final String? peerUid;
  final EnnvoActivityNotification? activity;
  final DateTime createdAt;

  const EnnvoInAppBanner({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.avatarUrl,
    this.previewUrl,
    this.conversationId,
    this.conversation,
    this.peerUid,
    this.activity,
    required this.createdAt,
  });
}

class InAppNotificationService {
  InAppNotificationService._();
  static final InAppNotificationService instance = InAppNotificationService._();

  final ValueNotifier<EnnvoInAppBanner?> activeBanner = ValueNotifier<EnnvoInAppBanner?>(null);
  final ValueNotifier<CallSession?> activeIncomingCall = ValueNotifier<CallSession?>(null);

  bool _isAppInForeground = true;
  bool get isAppInForeground => _isAppInForeground;

  String? _activeUid;
  EnnvoUser? _activeUser;
  String? _activeConversationId;
  StreamSubscription<List<ChatConversation>>? _convSub;
  StreamSubscription<List<EnnvoActivityNotification>>? _notifSub;
  StreamSubscription<CallSession?>? _callSub;
  Timer? _dismissTimer;

  bool _convBaselineReady = false;
  bool _notifBaselineReady = false;
  final Map<String, String> _lastSeenConvSig = {};
  final Map<String, ChatConversation> _cachedConvsById = {};
  final Set<String> _seenNotifIds = {};
  final Set<String> _announcedCallIds = {};

  String? get activeConversationId => _activeConversationId;

  ChatConversation? conversationById(String conversationId) => _cachedConvsById[conversationId];

  void setAppInForeground(bool inForeground) {
    _isAppInForeground = inForeground;
  }

  void dismissIncomingCall(String callId) {
    if (activeIncomingCall.value?.id == callId) {
      activeIncomingCall.value = null;
    }
    unawaited(LocalPushNotificationService.instance.cancelNotification(callId.hashCode));
  }

  void setActiveConversation(String? conversationId) {
    _activeConversationId = conversationId;
    final current = activeBanner.value;
    if (current != null &&
        conversationId != null &&
        current.conversationId == conversationId) {
      dismiss();
    }
  }

  void startForUser(EnnvoUser user) {
    if (user.uid.isEmpty || user.isDemo) {
      stop();
      return;
    }
    if (_activeUid == user.uid) {
      _activeUser = user;
      return;
    }
    stop();
    _activeUid = user.uid;
    _activeUser = user;
    _convBaselineReady = false;
    _notifBaselineReady = false;
    _lastSeenConvSig.clear();
    _cachedConvsById.clear();
    _seenNotifIds.clear();
    _announcedCallIds.clear();

    // Ask notification permission strictly AFTER user logs in & sync FCM token
    unawaited(PushGatewayService.instance.registerForUser(user.uid));

    _convSub = ChatService.instance.subscribeConversations(user.uid).listen(
      (convs) => _handleConversations(convs, user.uid),
      onError: (_) {},
    );

    _notifSub = ChatService.instance.subscribeNotifications(user.uid).listen(
      (items) => _handleActivities(items),
      onError: (_) {},
    );

    _callSub = ChatService.instance.subscribeIncomingCalls(user.uid).listen(
      (call) {
        if (call == null || !call.isRinging) {
          final prev = activeIncomingCall.value;
          if (prev != null) {
            unawaited(LocalPushNotificationService.instance.cancelNotification(prev.id.hashCode));
            activeIncomingCall.value = null;
          }
          return;
        }
        final me = UserService.instance.liveUsers.value[user.uid] ?? _activeUser ?? user;
        final caller = UserService.instance.liveUsers.value[call.callerId];
        if (me.blockedUserIds.contains(call.callerId) ||
            (caller != null && isUserBlockedBetween(me, caller))) {
          return;
        }
        if (!AppPrefsService.instance.notifCalls) return;

        final display = resolveNotificationDisplayMode(
          isAppInForeground: _isAppInForeground,
          notifInAppEnabled: true,
          isActiveConversation: false,
          kindEnabled: AppPrefsService.instance.notifCalls,
        );

        activeIncomingCall.value = call;
        if (display.showSystemPush && _announcedCallIds.add(call.id)) {
          final callPayload = 'call:${[
            Uri.encodeComponent(call.id),
            Uri.encodeComponent(call.conversationId),
            Uri.encodeComponent(call.callerId),
            Uri.encodeComponent(call.callerName),
            Uri.encodeComponent(call.callerAvatar),
            call.isVideo ? '1' : '0',
          ].join('|')}';
          unawaited(
            LocalPushNotificationService.instance.showNotification(
              id: call.id.hashCode,
              title: call.callerName,
              body: call.isVideo ? 'Incoming video call...' : 'Incoming voice call...',
              kind: 'call',
              avatarUrl: call.callerAvatar,
              payload: callPayload,
            ),
          );
        }
      },
      onError: (_) {},
    );
  }

  void _handleConversations(List<ChatConversation> convs, String myUid) {
    for (final c in convs) {
      _cachedConvsById[c.id] = c;
    }

    if (!_convBaselineReady) {
      for (final c in convs) {
        _lastSeenConvSig[c.id] = _convSig(c);
      }
      _convBaselineReady = true;
      return;
    }

    final prefs = AppPrefsService.instance;
    if (!prefs.notifMessages) return;

    final meLive = UserService.instance.liveUsers.value[myUid] ?? _activeUser;

    for (final c in convs) {
      final sig = _convSig(c);
      final prev = _lastSeenConvSig[c.id];
      _lastSeenConvSig[c.id] = sig;

      if (prev == sig) continue;
      if (c.lastSenderId.isEmpty || c.lastSenderId == myUid) continue;
      if (c.isMutedFor(myUid)) continue;
      if (c.unreadFor(myUid) <= 0 && prev != null) continue;

      if (meLive != null) {
        final senderUser = UserService.instance.liveUsers.value[c.lastSenderId];
        if (meLive.blockedUserIds.contains(c.lastSenderId) ||
            (senderUser != null && isUserBlockedBetween(meLive, senderUser))) {
          continue;
        }
      }

      final display = resolveNotificationDisplayMode(
        isAppInForeground: _isAppInForeground,
        notifInAppEnabled: prefs.notifInApp,
        isActiveConversation: _activeConversationId == c.id,
        kindEnabled: prefs.notifMessages,
      );
      if (!display.showInAppBanner && !display.showSystemPush) continue;

      final senderName = c.isGroup
          ? (c.groupName?.isNotEmpty == true ? c.groupName! : 'Group Chat')
          : c.displayTitle(myUid);

      final msgBody = c.lastMessage.isNotEmpty ? c.lastMessage : 'Sent a new message';
      final avatarUrl = c.displayAvatar(myUid);
      final peerUid = c.isGroup ? '' : c.otherParticipantId(myUid);

      if (display.showInAppBanner) {
        showBanner(
          EnnvoInAppBanner(
            id: 'msg-${c.id}-${DateTime.now().millisecondsSinceEpoch}',
            kind: 'message',
            title: senderName,
            body: msgBody,
            avatarUrl: avatarUrl,
            conversationId: c.id,
            conversation: c,
            peerUid: peerUid.isNotEmpty ? peerUid : null,
            createdAt: DateTime.now(),
          ),
        );
      } else if (display.showSystemPush) {
        unawaited(
          LocalPushNotificationService.instance.showNotification(
            id: c.id.hashCode,
            title: senderName,
            body: msgBody,
            kind: 'message',
            avatarUrl: avatarUrl,
            payload: 'msg:${c.id}|$peerUid',
          ),
        );
      }
      break;
    }
  }

  String _convSig(ChatConversation c) =>
      '${c.lastSenderId}|${c.lastMessage}|${c.updatedAt?.millisecondsSinceEpoch ?? 0}';

  void _handleActivities(List<EnnvoActivityNotification> items) {
    if (!_notifBaselineReady) {
      for (final n in items) {
        _seenNotifIds.add(n.id);
      }
      _notifBaselineReady = true;
      return;
    }

    final prefs = AppPrefsService.instance;
    if (!prefs.notifSocial) return;

    final meLive = _activeUid != null
        ? (UserService.instance.liveUsers.value[_activeUid] ?? _activeUser)
        : _activeUser;

    for (final n in items.take(5)) {
      if (_seenNotifIds.contains(n.id)) continue;
      _seenNotifIds.add(n.id);
      if (n.isRead) continue;
      if (!isPureActivityNotificationType(n.type)) continue;
      if (meLive != null && meLive.blockedUserIds.contains(n.actorId)) continue;

      final display = resolveNotificationDisplayMode(
        isAppInForeground: _isAppInForeground,
        notifInAppEnabled: prefs.notifInApp,
        isActiveConversation: false,
        kindEnabled: prefs.notifSocial,
      );
      if (!display.showInAppBanner && !display.showSystemPush) continue;

      final desc = formatActivityBody(
        type: n.type,
        targetType: n.targetType,
        content: n.content,
      );

      if (display.showInAppBanner) {
        showBanner(
          EnnvoInAppBanner(
            id: 'act-${n.id}',
            kind: 'activity',
            title: n.actorName,
            body: desc,
            avatarUrl: n.actorAvatar,
            previewUrl: n.postMedia,
            activity: n,
            createdAt: DateTime.now(),
          ),
        );
      } else if (display.showSystemPush) {
        unawaited(
          LocalPushNotificationService.instance.showNotification(
            id: n.id.hashCode,
            title: n.actorName,
            body: desc,
            kind: 'activity',
            avatarUrl: n.actorAvatar,
            payload: encodeActivityNotificationPayload(
              type: n.type,
              targetType: n.targetType,
              postId: n.postId ?? '',
              actorId: n.actorId,
              actorName: n.actorName,
              actorAvatar: n.actorAvatar,
              commentId: n.commentId ?? '',
              parentId: n.parentId ?? '',
              postMedia: n.postMedia ?? '',
            ),
          ),
        );
      }
      break;
    }
  }

  void showBanner(EnnvoInAppBanner banner) {
    if (!AppPrefsService.instance.notifInApp || !_isAppInForeground) return;
    _dismissTimer?.cancel();
    activeBanner.value = banner;
    _dismissTimer = Timer(const Duration(seconds: 4), () {
      if (activeBanner.value?.id == banner.id) {
        activeBanner.value = null;
      }
    });
  }

  void dismiss() {
    _dismissTimer?.cancel();
    activeBanner.value = null;
  }

  void stop() {
    final prevUid = _activeUid;
    _activeUid = null;
    _activeUser = null;
    if (prevUid != null && prevUid.isNotEmpty) {
      unawaited(PushGatewayService.instance.unregisterOnSignOut(prevUid));
    }
    _convSub?.cancel();
    _convSub = null;
    _notifSub?.cancel();
    _notifSub = null;
    _callSub?.cancel();
    _callSub = null;
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _announcedCallIds.clear();
    _cachedConvsById.clear();
    activeBanner.value = null;
    activeIncomingCall.value = null;
  }
}
