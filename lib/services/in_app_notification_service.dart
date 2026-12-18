import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/chat_models.dart';
import '../models/ennvo_user.dart';
import '../utils/discovery_logic.dart';
import 'chat_service.dart';
import 'local_push_notification_service.dart';

class EnnvoInAppBanner {
  final String id;
  final String kind; // 'message' | 'activity'
  final String title;
  final String body;
  final String avatarUrl;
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

  String? _activeUid;
  String? _activeConversationId;
  StreamSubscription<List<ChatConversation>>? _convSub;
  StreamSubscription<List<EnnvoActivityNotification>>? _notifSub;
  StreamSubscription<CallSession?>? _callSub;
  Timer? _dismissTimer;

  bool _convBaselineReady = false;
  bool _notifBaselineReady = false;
  final Map<String, String> _lastSeenConvSig = {};
  final Set<String> _seenNotifIds = {};
  final Set<String> _handledCallIds = {};

  String? get activeConversationId => _activeConversationId;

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
    if (_activeUid == user.uid) return;
    stop();
    _activeUid = user.uid;
    _convBaselineReady = false;
    _notifBaselineReady = false;
    _lastSeenConvSig.clear();
    _seenNotifIds.clear();
    _handledCallIds.clear();

    _convSub = ChatService.instance.subscribeConversations(user.uid).listen(
      (convs) => _handleConversations(convs, user.uid),
      onError: (_) {},
    );

    _notifSub = ChatService.instance.subscribeNotifications(user.uid).listen(
      (items) => _handleActivities(items),
      onError: (_) {},
    );

    _callSub = ChatService.instance.subscribeIncomingCalls(user.uid).listen(
      _handleIncomingCall,
      onError: (_) {},
    );
  }

  void _handleIncomingCall(CallSession? call) {
    if (call == null) {
      activeIncomingCall.value = null;
      return;
    }
    if (_handledCallIds.contains(call.id)) return;
    if (activeIncomingCall.value?.id == call.id) return;
    activeIncomingCall.value = call;
    unawaited(
      LocalPushNotificationService.instance.showNotification(
        id: call.id.hashCode,
        title: '${call.callerName} is calling',
        body: call.isVideo ? 'Incoming Ennvo video call' : 'Incoming Ennvo voice call',
        kind: 'call',
        payload: call.conversationId,
      ),
    );
  }

  void dismissIncomingCall(String callId) {
    if (callId.isNotEmpty) _handledCallIds.add(callId);
    if (activeIncomingCall.value?.id == callId || callId.isEmpty) {
      activeIncomingCall.value = null;
    }
  }

  void _handleConversations(List<ChatConversation> convs, String myUid) {
    if (!_convBaselineReady) {
      for (final c in convs) {
        _lastSeenConvSig[c.id] = _convSig(c);
      }
      _convBaselineReady = true;
      return;
    }

    for (final c in convs) {
      final sig = _convSig(c);
      final prev = _lastSeenConvSig[c.id];
      _lastSeenConvSig[c.id] = sig;

      if (prev == null || prev == sig) continue;
      if (c.lastSenderId.isEmpty || c.lastSenderId == myUid) continue;
      if (c.isMutedFor(myUid)) continue;
      if (_activeConversationId == c.id) continue;
      if (c.unreadFor(myUid) <= 0) continue;

      final senderName = c.isGroup
          ? (c.groupName?.isNotEmpty == true ? c.groupName! : 'Group Chat')
          : c.displayTitle(myUid);

      final msgBody = c.lastMessage.isNotEmpty ? c.lastMessage : 'Sent a new message';
      showBanner(
        EnnvoInAppBanner(
          id: 'msg-${c.id}-${DateTime.now().millisecondsSinceEpoch}',
          kind: 'message',
          title: senderName,
          body: msgBody,
          avatarUrl: c.displayAvatar(myUid),
          conversationId: c.id,
          conversation: c,
          peerUid: c.isGroup ? null : c.otherParticipantId(myUid),
          createdAt: DateTime.now(),
        ),
      );
      unawaited(
        LocalPushNotificationService.instance.showNotification(
          id: c.id.hashCode,
          title: senderName,
          body: msgBody,
          kind: 'message',
          payload: c.id,
        ),
      );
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

    for (final n in items.take(5)) {
      if (_seenNotifIds.contains(n.id)) continue;
      _seenNotifIds.add(n.id);
      if (n.isRead) continue;

      final desc = formatActivityBody(
        type: n.type,
        targetType: n.targetType,
        content: n.content,
      );
      showBanner(
        EnnvoInAppBanner(
          id: 'act-${n.id}',
          kind: 'activity',
          title: n.actorName,
          body: desc,
          avatarUrl: n.actorAvatar,
          activity: n,
          createdAt: DateTime.now(),
        ),
      );
      unawaited(
        LocalPushNotificationService.instance.showNotification(
          id: n.id.hashCode,
          title: n.actorName,
          body: desc,
          kind: 'activity',
          payload: n.postId ?? n.actorId,
        ),
      );
      break;
    }
  }

  void showBanner(EnnvoInAppBanner banner) {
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
    _activeUid = null;
    _convSub?.cancel();
    _convSub = null;
    _notifSub?.cancel();
    _notifSub = null;
    _callSub?.cancel();
    _callSub = null;
    _dismissTimer?.cancel();
    _dismissTimer = null;
    activeBanner.value = null;
    activeIncomingCall.value = null;
  }
}
