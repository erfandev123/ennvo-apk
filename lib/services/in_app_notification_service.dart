import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
  final String kind; // 'message' | 'activity' | 'song'
  final String title;
  final String body;
  final String avatarUrl;
  final String? previewUrl;
  final String? conversationId;
  final ChatConversation? conversation;
  final String? peerUid;
  final EnnvoActivityNotification? activity;
  final String? songId;
  final String? commentId;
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
    this.songId,
    this.commentId,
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

  AudioPlayer? _chimePlayer;
  Uint8List? _chimeWavBytes;
  int _lastChimeMs = 0;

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

  /// Synthesizes a gentle, crisp two-tone UI pop chime as an in-memory WAV buffer
  /// so in-app alerts play instantaneously without network/asset I/O or external files.
  Uint8List _getOrBuildChimeWav() {
    final cached = _chimeWavBytes;
    if (cached != null) return cached;

    const sampleRate = 22050;
    const durationMs = 210;
    final numSamples = (sampleRate * durationMs / 1000).round();
    final dataBytes = numSamples * 2;
    final byteData = ByteData(44 + dataBytes);

    void writeAscii(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        byteData.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    byteData.setUint32(4, 36 + dataBytes, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    byteData.setUint32(16, 16, Endian.little);
    byteData.setUint16(20, 1, Endian.little); // PCM
    byteData.setUint16(22, 1, Endian.little); // Mono
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little);
    byteData.setUint16(32, 2, Endian.little);
    byteData.setUint16(34, 16, Endian.little);
    writeAscii(36, 'data');
    byteData.setUint32(40, dataBytes, Endian.little);

    for (var i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final inFirstNote = t < 0.085;
      final freq = inFirstNote ? 880.0 : 1318.51; // A5 -> E6 clean harmonic chime
      final localT = inFirstNote ? t : (t - 0.085);
      final attack = math.min(1.0, localT / 0.008);
      final decay = math.exp(-localT * (inFirstNote ? 24.0 : 18.0));
      final envelope = attack * decay;
      final wave = (math.sin(2 * math.pi * freq * t) * 0.72) +
          (math.sin(4 * math.pi * freq * t) * 0.18);
      final sample = (wave * envelope * 0.36 * 32767.0).round().clamp(-32767, 32767);
      byteData.setInt16(44 + (i * 2), sample, Endian.little);
    }

    final bytes = byteData.buffer.asUint8List();
    _chimeWavBytes = bytes;
    return bytes;
  }

  bool _chimeConfigured = false;

  Future<void> _playInAppChime() async {
    if (!AppPrefsService.instance.notifSound) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastChimeMs < 450) return;
    _lastChimeMs = nowMs;

    unawaited(HapticFeedback.lightImpact());
    try {
      final player = _chimePlayer ??= AudioPlayer();
      if (!_chimeConfigured) {
        await player.setPlayerMode(PlayerMode.lowLatency);
        await player.setAudioContext(
          AudioContext(
            android: const AudioContextAndroid(
              isSpeakerphoneOn: false,
              stayAwake: false,
              contentType: AndroidContentType.sonification,
              usageType: AndroidUsageType.notification,
              audioFocus: AndroidAudioFocus.none,
            ),
            iOS: AudioContextIOS(
              category: AVAudioSessionCategory.ambient,
              options: const {AVAudioSessionOptions.mixWithOthers},
            ),
          ),
        );
        _chimeConfigured = true;
      }
      await player.stop();
      await player.setVolume(0.85);
      await player.play(BytesSource(_getOrBuildChimeWav(), mimeType: 'audio/wav'));
    } catch (_) {
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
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
      final isSongEvent = n.type == 'song_like' ||
          n.type == 'song_comment' ||
          n.targetType == 'song';
      final songId = isSongEvent ? (n.targetId ?? '') : '';

      if (display.showInAppBanner) {
        showBanner(
          EnnvoInAppBanner(
            id: 'act-${n.id}',
            kind: isSongEvent ? 'song' : 'activity',
            title: n.actorName,
            body: desc,
            avatarUrl: n.actorAvatar,
            previewUrl: n.postMedia,
            activity: n,
            songId: songId.isNotEmpty ? songId : null,
            commentId: n.commentId,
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
            payload: (isSongEvent && songId.isNotEmpty)
                ? encodeSongNotificationPayload(
                    songId: songId,
                    commentId: n.commentId ?? '',
                  )
                : encodeActivityNotificationPayload(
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
    unawaited(_playInAppChime());
    _dismissTimer = Timer(const Duration(milliseconds: 5800), () {
      if (activeBanner.value?.id == banner.id) {
        activeBanner.value = null;
      }
    });
  }

  void dismiss() {
    _dismissTimer?.cancel();
    activeBanner.value = null;
  }

  void stop({bool clearPushToken = false}) {
    final prevUid = _activeUid;
    _activeUid = null;
    _activeUser = null;
    if (clearPushToken && prevUid != null && prevUid.isNotEmpty) {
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
