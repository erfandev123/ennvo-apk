import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/chat_models.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../utils/discovery_logic.dart';
import 'auth_service.dart';
import 'push_gateway_service.dart';
import 'user_service.dart';

class ChatService {
  ChatService._();
  static final ChatService instance = ChatService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  List<String> _cachedRecentPeerIds = const [];
  final ValueNotifier<Set<String>> clearedActivityIds = ValueNotifier<Set<String>>(const {});
  final ValueNotifier<Set<String>> clearedUnreadConvIds = ValueNotifier<Set<String>>(const {});
  final Map<String, int> _clearedConvAtMs = {};
  final Map<String, List<ChatMessage>> _memoryMsgCache = {};
  final Map<String, Timer> _saveCacheTimers = {};
  final Map<String, int> _lastPreloadAtMs = {};
  final Set<String> _preloadInFlight = {};

  List<ChatMessage> getCachedMessagesSync(String conversationId) {
    if (conversationId.isEmpty) return const [];
    return _memoryMsgCache[conversationId] ?? const [];
  }

  List<String> get cachedRecentPeerIds => _cachedRecentPeerIds;

  void clearSessionMemory() {
    _cachedRecentPeerIds = const [];
    clearedActivityIds.value = const {};
    clearedUnreadConvIds.value = const {};
    _clearedConvAtMs.clear();
    for (final t in _saveCacheTimers.values) {
      t.cancel();
    }
    _saveCacheTimers.clear();
    _lastPreloadAtMs.clear();
    _preloadInFlight.clear();
    _memoryMsgCache.clear();
  }

  void markActivityIdsCleared(Iterable<String> ids) {
    final next = Set<String>.from(clearedActivityIds.value)..addAll(ids);
    if (next.length != clearedActivityIds.value.length) {
      clearedActivityIds.value = next;
    }
  }

  void markConversationUnreadCleared(String conversationId) {
    if (conversationId.isEmpty) return;
    _clearedConvAtMs[conversationId] = DateTime.now().millisecondsSinceEpoch;
    if (!clearedUnreadConvIds.value.contains(conversationId)) {
      clearedUnreadConvIds.value = {...clearedUnreadConvIds.value, conversationId};
    }
  }

  void _reconcileClearedUnread(List<ChatConversation> convs, String myUid) {
    if (clearedUnreadConvIds.value.isEmpty) return;
    Set<String>? next;
    for (final c in convs) {
      if (!clearedUnreadConvIds.value.contains(c.id)) continue;
      final clearedAt = _clearedConvAtMs[c.id] ?? 0;
      final updatedMs = c.updatedAt?.millisecondsSinceEpoch ?? 0;
      final hasNewIncoming = c.unreadFor(myUid) > 0 &&
          c.lastSenderId.isNotEmpty &&
          c.lastSenderId != myUid &&
          updatedMs > clearedAt + 200;
      if (hasNewIncoming || c.unreadFor(myUid) == 0) {
        next ??= Set<String>.from(clearedUnreadConvIds.value);
        next.remove(c.id);
        if (hasNewIncoming) {
          _clearedConvAtMs.remove(c.id);
        }
      }
    }
    if (next != null) {
      clearedUnreadConvIds.value = next;
    }
  }

  static final List<ChatConversation> demoConversations = [
    ChatConversation(
      id: 'demo-conv-maya',
      participantIds: ['demo-user-alex', 'demo-creator-maya'],
      participantNames: {
        'demo-user-alex': 'Alex Morgan',
        'demo-creator-maya': 'Maya Lin',
      },
      participantAvatars: {
        'demo-user-alex': 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop',
        'demo-creator-maya': 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      },
      lastMessage: 'Did you see the new sunset reel in Dhaka?',
      lastSenderId: 'demo-creator-maya',
      unreadCount: {'demo-user-alex': 2},
      updatedAt: DateTime.now().subtract(const Duration(minutes: 6)),
    ),
    ChatConversation(
      id: 'demo-conv-rafiul',
      participantIds: ['demo-user-alex', 'demo-creator-rafiul'],
      participantNames: {
        'demo-user-alex': 'Alex Morgan',
        'demo-creator-rafiul': 'Rafiul Islam',
      },
      participantAvatars: {
        'demo-user-alex': 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200&auto=format&fit=crop',
        'demo-creator-rafiul': 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=200&auto=format&fit=crop',
      },
      lastMessage: 'The new Android build runs super smooth!',
      lastSenderId: 'demo-creator-rafiul',
      unreadCount: {'demo-user-alex': 0},
      updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
  ];

  void _recordRecentPeers(List<ChatConversation> convs, String myUid) {
    final ids = <String>[];
    for (final c in convs) {
      for (final pid in c.participantIds) {
        if (pid.isNotEmpty && pid != myUid && !ids.contains(pid)) {
          ids.add(pid);
        }
      }
    }
    _cachedRecentPeerIds = ids;
  }

  Future<List<ChatConversation>> loadCachedConversations(String userId) async {
    if (userId.isEmpty || userId.startsWith('demo-')) {
      return demoConversations;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('ennvo_cached_convs_$userId');
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final list = decoded
            .whereType<Map>()
            .map((e) => ChatConversation.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        _recordRecentPeers(list, userId);
        return list;
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _saveCachedConversations(String userId, List<ChatConversation> convs) async {
    if (userId.isEmpty || userId.startsWith('demo-')) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'ennvo_cached_convs_$userId',
        jsonEncode(convs.take(30).map((e) => e.toCacheMap()).toList()),
      );
    } catch (_) {}
  }

  /// Forces an immediate server fetch of conversations & preloads top threads
  /// so new messages sent while the app was closed show up right away on open.
  Future<void> refreshConversationsNow(String userId) async {
    if (userId.isEmpty || userId.startsWith('demo-')) return;
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        await AuthService.instance.ensureFirebaseAuthSession();
      }
      final snap = await _db
          .collection('conversations')
          .where('participantIds', arrayContains: userId)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      final list = snap.docs.map(ChatConversation.fromDoc).toList();
      final nowFallback = DateTime.now();
      list.sort((a, b) => (b.updatedAt ?? nowFallback).compareTo(a.updatedAt ?? nowFallback));
      _recordRecentPeers(list, userId);
      _reconcileClearedUnread(list, userId);
      await _saveCachedConversations(userId, list);
      preloadTopConversations(list);
    } catch (_) {
      // Offline / transient network — Firestore stream will emit when ready
    }
  }

  Stream<List<ChatConversation>> subscribeConversations(String userId) {
    if (userId.isEmpty || userId.startsWith('demo-')) {
      _recordRecentPeers(demoConversations, userId);
      return Stream.value(demoConversations);
    }
    return _db
        .collection('conversations')
        .where('participantIds', arrayContains: userId)
        .snapshots(includeMetadataChanges: true)
        .map((snap) {
      final list = snap.docs.map(ChatConversation.fromDoc).toList();
      final nowFallback = DateTime.now();
      list.sort((a, b) {
        final ta = a.updatedAt ?? nowFallback;
        final tb = b.updatedAt ?? nowFallback;
        return tb.compareTo(ta);
      });
      _recordRecentPeers(list, userId);
      _reconcileClearedUnread(list, userId);
      _saveCachedConversations(userId, list);
      return list;
    });
  }

  Stream<ChatConversation?> subscribeConversation(String conversationId) {
    if (conversationId.startsWith('demo-')) {
      final found = demoConversations.where((c) => c.id == conversationId).toList();
      return Stream.value(found.isNotEmpty ? found.first : demoConversations.first);
    }
    return _db.collection('conversations').doc(conversationId).snapshots().map((snap) {
      if (!snap.exists) return null;
      return ChatConversation.fromDoc(snap);
    });
  }

  Future<List<ChatMessage>> loadCachedMessages(String conversationId) async {
    if (conversationId.isEmpty) return const [];
    if (conversationId.startsWith('demo-')) {
      return [
        ChatMessage(
          id: 'dm-1',
          senderId: 'demo-creator-maya',
          content: 'Hey! Welcome to Ennvo Android Inbox.',
          createdAt: DateTime.now().subtract(const Duration(minutes: 15)),
        ),
        ChatMessage(
          id: 'dm-2',
          senderId: 'demo-user-alex',
          content: 'Feels just like Web Ennvo!',
          createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
        ),
        ChatMessage(
          id: 'dm-3',
          senderId: 'demo-creator-maya',
          content: 'Did you see the new sunset reel in Dhaka?',
          createdAt: DateTime.now().subtract(const Duration(minutes: 6)),
        ),
      ];
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('ennvo_cached_msgs_$conversationId');
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final list = decoded
            .whereType<Map>()
            .map((e) => ChatMessage.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        if (list.isNotEmpty) _memoryMsgCache[conversationId] = list;
        return list;
      }
    } catch (_) {}
    return _memoryMsgCache[conversationId] ?? const [];
  }

  void _saveCachedMessages(String conversationId, List<ChatMessage> msgs) {
    if (conversationId.isEmpty || conversationId.startsWith('demo-')) return;
    _saveCacheTimers[conversationId]?.cancel();
    _saveCacheTimers[conversationId] = Timer(const Duration(milliseconds: 650), () async {
      _saveCacheTimers.remove(conversationId);
      try {
        final prefs = await SharedPreferences.getInstance();
        final trimmed = msgs.length > 60 ? msgs.sublist(msgs.length - 60) : msgs;
        await prefs.setString(
          'ennvo_cached_msgs_$conversationId',
          jsonEncode(trimmed.map((m) => m.toCacheMap()).toList()),
        );
      } catch (_) {}
    });
  }

  /// Warms the in-memory message cache for top conversations so opening a friend's
  /// chat renders the newest incoming messages instantaneously on the first frame.
  void preloadTopConversations(List<ChatConversation> convs) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final targets = convs
        .where((c) => c.id.isNotEmpty && !c.id.startsWith('demo-'))
        .take(8)
        .toList();
    for (final c in targets) {
      final lastAt = _lastPreloadAtMs[c.id] ?? 0;
      if (_preloadInFlight.contains(c.id)) continue;
      // Always refresh if a newer message timestamp appeared or cache is older than 12s
      final convUpdatedMs = c.updatedAt?.millisecondsSinceEpoch ?? 0;
      if (lastAt > 0 && nowMs - lastAt < 12000 && convUpdatedMs <= lastAt) continue;
      _preloadInFlight.add(c.id);
      _lastPreloadAtMs[c.id] = nowMs;
      unawaited(
        _db
            .collection('conversations')
            .doc(c.id)
            .collection('messages')
            .orderBy('createdAt', descending: true)
            .limit(40)
            .get()
            .then((snap) {
          final list = sortChatMessagesAscending(
            snap.docs.map(ChatMessage.fromDoc).toList(),
          );
          if (list.isNotEmpty) {
            _memoryMsgCache[c.id] = list;
            _saveCachedMessages(c.id, list);
          }
        }).catchError((_) {}).whenComplete(() {
          _preloadInFlight.remove(c.id);
        }),
      );
    }
  }

  Stream<List<ChatMessage>> subscribeMessages(String conversationId) {
    if (conversationId.startsWith('demo-')) {
      return Stream.value([
        ChatMessage(
          id: 'dm-1',
          senderId: 'demo-creator-maya',
          content: 'Hey! Welcome to Ennvo Android Inbox.',
          createdAt: DateTime.now().subtract(const Duration(minutes: 15)),
        ),
        ChatMessage(
          id: 'dm-2',
          senderId: 'demo-user-alex',
          content: 'Feels just like Web Ennvo!',
          createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
        ),
        ChatMessage(
          id: 'dm-3',
          senderId: 'demo-creator-maya',
          content: 'Did you see the new sunset reel in Dhaka?',
          createdAt: DateTime.now().subtract(const Duration(minutes: 6)),
        ),
      ]);
    }

    return _db
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots(includeMetadataChanges: true)
        .map((snap) {
      final list = sortChatMessagesAscending(
        snap.docs.map(ChatMessage.fromDoc).toList(),
      );
      _memoryMsgCache[conversationId] = list;
      _saveCachedMessages(conversationId, list);
      return list;
    });
  }

  Future<ChatConversation> getOrCreateDirectConversation({
    required EnnvoUser currentUser,
    required EnnvoUser otherUser,
  }) async {
    if (currentUser.isDemo || otherUser.uid.startsWith('demo-')) {
      return ChatConversation(
        id: 'demo-conv-${otherUser.uid}',
        participantIds: [currentUser.uid, otherUser.uid],
        participantNames: {
          currentUser.uid: currentUser.name,
          otherUser.uid: otherUser.name,
        },
        participantAvatars: {
          currentUser.uid: currentUser.avatar,
          otherUser.uid: otherUser.avatar,
        },
      );
    }

    if (FirebaseAuth.instance.currentUser == null) {
      await AuthService.instance.ensureFirebaseAuthSession();
    }

    final cached = await loadCachedConversations(currentUser.uid);
    for (final conv in cached) {
      if (!conv.isGroup &&
          conv.participantIds.length == 2 &&
          conv.participantIds.contains(otherUser.uid)) {
        return conv;
      }
    }

    try {
      final existing = await _db
          .collection('conversations')
          .where('participantIds', arrayContains: currentUser.uid)
          .get()
          .timeout(const Duration(seconds: 4));

      for (final doc in existing.docs) {
        final conv = ChatConversation.fromDoc(doc);
        if (!conv.isGroup &&
            conv.participantIds.length == 2 &&
            conv.participantIds.contains(otherUser.uid)) {
          return conv;
        }
      }
    } catch (_) {}

    final sortedIds = [currentUser.uid, otherUser.uid]..sort();
    final webDmId = 'dm_${sortedIds[0]}_${sortedIds[1]}';
    final deterministicId = 'direct_${sortedIds[0]}_${sortedIds[1]}';

    for (final candidateId in [webDmId, deterministicId]) {
      try {
        final snap = await _db
            .collection('conversations')
            .doc(candidateId)
            .get()
            .timeout(const Duration(seconds: 3));
        if (snap.exists) {
          return ChatConversation.fromDoc(snap);
        }
      } catch (_) {}
    }

    final detRef = _db.collection('conversations').doc(deterministicId);
    final payload = <String, dynamic>{
      'participantIds': sortedIds,
      'participants': sortedIds,
      'participantNames': {
        currentUser.uid: currentUser.name,
        otherUser.uid: otherUser.name,
      },
      'participantAvatars': {
        currentUser.uid: currentUser.avatar,
        otherUser.uid: otherUser.avatar,
      },
      'lastMessage': '',
      'lastMessageType': 'text',
      'lastSenderId': '',
      'unreadCount': {
        currentUser.uid: 0,
        otherUser.uid: 0,
      },
      'isGroup': false,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    };

    await detRef.set(payload, SetOptions(merge: true)).timeout(const Duration(seconds: 8));

    return ChatConversation(
      id: deterministicId,
      participantIds: sortedIds,
      participantNames: {
        currentUser.uid: currentUser.name,
        otherUser.uid: otherUser.name,
      },
      participantAvatars: {
        currentUser.uid: currentUser.avatar,
        otherUser.uid: otherUser.avatar,
      },
      unreadCount: {
        currentUser.uid: 0,
        otherUser.uid: 0,
      },
      updatedAt: DateTime.now(),
    );
  }

  Future<void> sendMessage({
    required String conversationId,
    required EnnvoUser sender,
    required String content,
    required String recipientId,
    ChatConversation? conversation,
    String? clientMessageId,
    String type = 'text',
    String? mediaUrl,
    List<String> albumUrls = const [],
    String? fileName,
    int? fileSizeBytes,
    int? audioDurationSec,
    List<double> waveform = const [],
    String? stickerType,
    String? postId,
    String? postPreviewText,
    String? postAuthorName,
    String? songId,
    String? songTitle,
    String? songArtist,
    String? songUrl,
    String? photoLabId,
    String? photoLabQuery,
    String? photoLabVideoUrl,
    bool photoLabIsVideo = false,
    StoryReplyPayload? storyReply,
    String? replyToId,
    String? replyToText,
    String? replyToSender,
    String? replyToType,
  }) async {
    if (conversationId.startsWith('demo-') || sender.isDemo) return;
    final clean = content.trim();
    if (clean.isEmpty && mediaUrl == null && albumUrls.isEmpty && postId == null && songId == null && photoLabId == null) return;

    if (FirebaseAuth.instance.currentUser == null) {
      await AuthService.instance.ensureFirebaseAuthSession();
    }

    final effectiveRecipient = recipientId.trim().isNotEmpty
        ? recipientId.trim()
        : (conversation != null && !conversation.isGroup
            ? conversation.otherParticipantId(sender.uid)
            : _inferDirectPeerId(conversationId, sender.uid));

    if (effectiveRecipient.isNotEmpty && !(conversation?.isGroup ?? false)) {
      final livePeer = UserService.instance.liveUsers.value[effectiveRecipient];
      final liveMe = UserService.instance.liveUsers.value[sender.uid] ?? sender;
      if (isUserBlockedBetween(liveMe, livePeer)) {
        throw Exception('Cannot send messages because one account is blocked.');
      }
    }

    final convRef = _db.collection('conversations').doc(conversationId);
    final msgRef = (clientMessageId != null && clientMessageId.trim().isNotEmpty)
        ? convRef.collection('messages').doc(clientMessageId.trim())
        : convRef.collection('messages').doc();

    final preview = postId != null
        ? (type == 'reel' ? 'Sent a reel' : 'Shared a post')
        : storyReply != null
            ? 'Replied to story: $clean'
            : type == 'sticker'
                ? 'Sent a sticker'
                : type == 'gif'
                    ? 'Sent a GIF'
                    : type == 'voice' || type == 'audio'
                        ? 'Sent a voice message'
                        : type == 'video'
                            ? 'Sent a video'
                            : type == 'image' || type == 'album'
                                ? 'Sent a photo'
                                : type == 'song'
                                    ? '🎵 Shared a song: ${songTitle ?? clean}'
                                    : type == 'photolab'
                                        ? '📷 Shared a photo'
                                        : type == 'file'
                                    ? 'Sent file: ${fileName ?? 'Document'}'
                                    : clean;

    final isGroup = conversation?.isGroup ?? false;
    final recipientIdsForUnread = isGroup
        ? (conversation?.participantIds.where((id) => id.isNotEmpty && id != sender.uid).toList() ?? const <String>[])
        : <String>[if (effectiveRecipient.isNotEmpty && effectiveRecipient != sender.uid) effectiveRecipient];

    final updateData = <String, dynamic>{
      'lastMessage': preview,
      'lastMessageType': type,
      'lastSenderId': sender.uid,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      for (final rid in recipientIdsForUnread) 'unreadCount.$rid': FieldValue.increment(1),
    };

    final msgPayload = <String, dynamic>{
      'senderId': sender.uid,
      'type': type,
      'content': clean,
      'text': clean,
      if (clientMessageId != null && clientMessageId.isNotEmpty) 'clientMessageId': clientMessageId,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (albumUrls.isNotEmpty) 'albumUrls': albumUrls,
      if (fileName != null) 'fileName': fileName,
      if (fileSizeBytes != null) 'fileSizeBytes': fileSizeBytes,
      if (audioDurationSec != null) 'audioDurationSec': audioDurationSec,
      if (waveform.isNotEmpty) 'waveform': waveform,
      if (stickerType != null) 'stickerType': stickerType,
      if (postId != null) 'postId': postId,
      if (postPreviewText != null) 'postPreviewText': postPreviewText,
      if (postAuthorName != null) 'postAuthorName': postAuthorName,
      if (songId != null) 'songId': songId,
      if (songTitle != null) 'songTitle': songTitle,
      if (songArtist != null) 'songArtist': songArtist,
      if (songUrl != null) 'songUrl': songUrl,
      if (photoLabId != null) 'photoLabId': photoLabId,
      if (photoLabQuery != null) 'photoLabQuery': photoLabQuery,
      if (photoLabVideoUrl != null) 'photoLabVideoUrl': photoLabVideoUrl,
      if (photoLabIsVideo) 'photoLabIsVideo': true,
      if (storyReply != null) 'storyReply': storyReply.toMap(),
      if (replyToId != null) 'replyToId': replyToId,
      if (replyToText != null) 'replyToText': replyToText,
      if (replyToSender != null) 'replyToSender': replyToSender,
      if (replyToType != null) 'replyToType': replyToType,
      'reactions': <String, String>{},
      'deliveredTo': const <String>[],
      'seenBy': const <String>[],
      'status': 'sent',
      'clientCreatedAtMs': DateTime.now().millisecondsSinceEpoch,
      'createdAt': FieldValue.serverTimestamp(),
    };

    Future<void> upsertConvDoc() async {
      try {
        await convRef.update(updateData).timeout(const Duration(seconds: 7));
      } on FirebaseException catch (e) {
        if (e.code != 'not-found') rethrow;
        final peerUser = effectiveRecipient.isNotEmpty
            ? UserService.instance.liveUsers.value[effectiveRecipient]
            : null;
        final participants = isGroup && (conversation?.participantIds.isNotEmpty ?? false)
            ? conversation!.participantIds
            : (<String>[
                sender.uid,
                if (effectiveRecipient.isNotEmpty && effectiveRecipient != sender.uid) effectiveRecipient,
              ]..sort());
        final names = <String, String>{
          if (conversation != null) ...conversation.participantNames,
          sender.uid: sender.name,
          if (peerUser != null) effectiveRecipient: peerUser.name,
        };
        final avatars = <String, String>{
          if (conversation != null) ...conversation.participantAvatars,
          sender.uid: sender.avatar,
          if (peerUser != null) effectiveRecipient: peerUser.avatar,
        };
        await convRef.set({
          if (participants.length >= 2) 'participantIds': participants,
          if (participants.length >= 2) 'participants': participants,
          'participantNames': names,
          'participantAvatars': avatars,
          'lastMessage': preview,
          'lastMessageType': type,
          'lastSenderId': sender.uid,
          'isGroup': isGroup,
          if (conversation?.groupName != null) 'groupName': conversation!.groupName,
          'lastMessageTime': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
          'unreadCount': {
            sender.uid: 0,
            for (final rid in recipientIdsForUnread) rid: 1,
          },
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 7));
      }
    }

    // Kick off conversation preview/unread update + push relay concurrently so
    // recipients get closed-app pushes instantly without waiting sequentially.
    unawaited(upsertConvDoc().catchError((_) {}));
    for (final rid in recipientIdsForUnread) {
      if (conversation?.mutedBy.contains(rid) ?? false) continue;
      unawaited(
        PushGatewayService.instance.dispatchRemotePush(
          recipientUid: rid,
          type: 'message',
          title: sender.name.isNotEmpty ? sender.name : 'Ennvo',
          body: preview,
          avatar: sender.avatar,
          convId: conversationId,
        ),
      );
    }
    await msgRef.set(msgPayload).timeout(const Duration(seconds: 7));
  }

  String _inferDirectPeerId(String conversationId, String myUid) {
    final prefix = conversationId.startsWith('direct_')
        ? 'direct_'
        : (conversationId.startsWith('dm_') ? 'dm_' : '');
    if (prefix.isEmpty) return '';
    final rest = conversationId.substring(prefix.length);
    if (rest.startsWith('${myUid}_')) {
      return rest.substring(myUid.length + 1);
    }
    if (rest.endsWith('_$myUid')) {
      return rest.substring(0, rest.length - myUid.length - 1);
    }
    final parts = rest.split('_');
    for (final p in parts) {
      if (p.isNotEmpty && p != myUid) return p;
    }
    return '';
  }

  Future<void> sendPostToFriend({
    required EnnvoUser sender,
    required EnnvoUser recipient,
    required ReelPost post,
  }) async {
    final conv = await getOrCreateDirectConversation(currentUser: sender, otherUser: recipient);
    await sendMessage(
      conversationId: conv.id,
      sender: sender,
      recipientId: recipient.uid,
      type: post.type == 'reel' ? 'reel' : 'post',
      content: post.text.isNotEmpty ? post.text : 'Check this out on Ennvo',
      mediaUrl: post.thumbnailUrl ?? (post.media.isNotEmpty ? post.media.first : null),
      postId: post.id,
      postPreviewText: post.text,
      postAuthorName: post.authorName,
    );
  }

  Future<void> markConversationRead(String conversationId, String myUid) async {
    markConversationUnreadCleared(conversationId);
    if (conversationId.startsWith('demo-') || myUid.startsWith('demo-')) return;
    try {
      await _db.collection('conversations').doc(conversationId).update({
        'unreadCount.$myUid': 0,
      });
    } catch (_) {
      try {
        await _db.collection('conversations').doc(conversationId).set({
          'unreadCount': {myUid: 0},
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  Future<void> setTypingStatus({
    required String conversationId,
    required String userId,
    required bool isTyping,
  }) async {
    if (conversationId.isEmpty ||
        userId.isEmpty ||
        conversationId.startsWith('demo-') ||
        userId.startsWith('demo-')) {
      return;
    }
    final val = isTyping ? DateTime.now().millisecondsSinceEpoch : 0;
    try {
      await _db.collection('conversations').doc(conversationId).update({
        'typingBy.$userId': val,
      });
    } catch (_) {
      try {
        await _db.collection('conversations').doc(conversationId).set({
          'typingBy': {userId: val},
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  Future<void> markMessagesDelivered({
    required String conversationId,
    required String myUid,
    required List<ChatMessage> messages,
  }) async {
    if (conversationId.isEmpty ||
        myUid.isEmpty ||
        conversationId.startsWith('demo-') ||
        myUid.startsWith('demo-')) {
      return;
    }
    final pending = messages
        .where(
          (m) =>
              m.senderId != myUid &&
              m.status != 'sending' &&
              m.status != 'failed' &&
              !m.deliveredTo.contains(myUid),
        )
        .toList();
    if (pending.isEmpty) return;
    try {
      final batch = _db.batch();
      final msgCol = _db.collection('conversations').doc(conversationId).collection('messages');
      for (final m in pending.take(30)) {
        batch.update(msgCol.doc(m.id), {
          'deliveredTo': FieldValue.arrayUnion([myUid]),
        });
      }
      await batch.commit();
    } catch (_) {}
  }

  Future<void> markMessagesSeen({
    required String conversationId,
    required String myUid,
    required List<ChatMessage> messages,
  }) async {
    if (conversationId.isEmpty ||
        myUid.isEmpty ||
        conversationId.startsWith('demo-') ||
        myUid.startsWith('demo-')) {
      return;
    }
    final pending = messages
        .where(
          (m) =>
              m.senderId != myUid &&
              m.status != 'sending' &&
              m.status != 'failed' &&
              !m.seenBy.contains(myUid),
        )
        .toList();
    if (pending.isEmpty) return;
    try {
      final batch = _db.batch();
      final msgCol = _db.collection('conversations').doc(conversationId).collection('messages');
      for (final m in pending.take(30)) {
        batch.update(msgCol.doc(m.id), {
          'deliveredTo': FieldValue.arrayUnion([myUid]),
          'seenBy': FieldValue.arrayUnion([myUid]),
          'status': 'seen',
        });
      }
      await batch.commit();
    } catch (_) {}
  }

  Future<void> reactToMessage({
    required String conversationId,
    required String messageId,
    required String userId,
    required String emoji,
  }) async {
    if (conversationId.startsWith('demo-') || userId.startsWith('demo-')) return;
    await _db
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .doc(messageId)
        .update({'reactions.$userId': emoji});
  }

  Future<void> editMessage({
    required String conversationId,
    required String messageId,
    required String newText,
  }) async {
    final clean = newText.trim();
    if (clean.isEmpty || conversationId.startsWith('demo-') || messageId.isEmpty) return;
    await _db
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .doc(messageId)
        .update({'content': clean, 'editedAt': FieldValue.serverTimestamp()});
  }

  Future<void> deleteMessage({
    required String conversationId,
    required String messageId,
  }) async {
    if (conversationId.startsWith('demo-')) return;
    await _db
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .doc(messageId)
        .delete();
  }

  Future<void> deleteMessageForMe({
    required String conversationId,
    required String messageId,
    required String myUid,
  }) async {
    if (conversationId.startsWith('demo-') || myUid.startsWith('demo-')) return;
    await _db
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .doc(messageId)
        .update({'deletedFor': FieldValue.arrayUnion([myUid])});
  }

  Future<void> updateConversationTheme({
    required String conversationId,
    required String themeId,
    required String themeType,
    required String themeValue,
    double blur = 0.0,
    double brightness = 1.0,
  }) async {
    if (conversationId.startsWith('demo-')) return;
    await _db.collection('conversations').doc(conversationId).set({
      'themeId': themeId,
      'themeType': themeType,
      'themeValue': themeValue,
      'themeBlur': blur,
      'themeBrightness': brightness,
    }, SetOptions(merge: true));
  }

  Future<void> toggleMuteConversation({
    required String conversationId,
    required String myUid,
    required bool mute,
  }) async {
    if (conversationId.startsWith('demo-') || myUid.startsWith('demo-')) return;
    await _db.collection('conversations').doc(conversationId).set({
      'mutedBy': mute ? FieldValue.arrayUnion([myUid]) : FieldValue.arrayRemove([myUid]),
    }, SetOptions(merge: true));
  }

  Future<void> deleteConversation(String conversationId) async {
    if (conversationId.startsWith('demo-')) return;
    await _db.collection('conversations').doc(conversationId).delete();
  }

  Future<void> reportUser({
    required String reporterUid,
    required String reportedUid,
    required String reason,
    String? conversationId,
  }) async {
    if (reporterUid.startsWith('demo-')) return;
    await _db.collection('reports').add({
      'reporterId': reporterUid,
      'reportedUserId': reportedUid,
      if (conversationId != null) 'conversationId': conversationId,
      'reason': reason,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> logCallAttempt({
    required EnnvoUser caller,
    required String calleeId,
    required String conversationId,
    required bool isVideo,
  }) async {
    if (caller.isDemo || conversationId.startsWith('demo-')) return;
    try {
      await _db.collection('calls').add({
        'callerId': caller.uid,
        'callerName': caller.name,
        'callerAvatar': caller.avatar,
        'calleeId': calleeId,
        'receiverId': calleeId,
        'recipientId': calleeId,
        'conversationId': conversationId,
        'type': isVideo ? 'video' : 'audio',
        'status': 'ringing',
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<ChatConversation> createGroupConversation({
    required EnnvoUser currentUser,
    required String groupName,
    String? groupAvatar,
    required List<EnnvoUser> members,
  }) async {
    final cleanName = groupName.trim().isEmpty ? 'Ennvo Group' : groupName.trim();
    final uniqueMembers = deduplicateFriendsByUid(members, excludeUid: currentUser.uid)
        .where((m) => currentUser.isDemo || (!m.isDemo && !m.uid.startsWith('demo-')))
        .toList();
    final ids = deduplicateMemberUids(currentUser.uid, uniqueMembers.map((m) => m.uid));
    if (ids.length < 2) {
      throw Exception('Select at least 1 friend to create a group.');
    }

    final names = <String, String>{
      currentUser.uid: currentUser.name,
      for (final m in uniqueMembers) m.uid: m.name,
    };
    final avatars = <String, String>{
      currentUser.uid: currentUser.avatar,
      for (final m in uniqueMembers) m.uid: m.avatar,
    };
    final unread = <String, int>{for (final id in ids) id: 0};

    if (currentUser.isDemo) {
      return ChatConversation(
        id: 'demo-group-${DateTime.now().millisecondsSinceEpoch}',
        participantIds: ids,
        participantNames: names,
        participantAvatars: avatars,
        groupName: cleanName,
        groupAvatar: groupAvatar,
        isGroup: true,
        lastMessage: 'Group created',
        updatedAt: DateTime.now(),
        unreadCount: unread,
      );
    }

    if (FirebaseAuth.instance.currentUser == null) {
      await AuthService.instance.ensureFirebaseAuthSession();
    }

    final ref = _db.collection('conversations').doc();
    final lastMsg = '${currentUser.name} created $cleanName';
    await ref.set({
      'participantIds': ids,
      'participants': ids,
      'participantNames': names,
      'participantAvatars': avatars,
      'groupName': cleanName,
      if (groupAvatar != null && groupAvatar.isNotEmpty) 'groupAvatar': groupAvatar,
      'isGroup': true,
      'createdBy': currentUser.uid,
      'admins': [currentUser.uid],
      'lastMessage': lastMsg,
      'lastMessageType': 'text',
      'lastSenderId': currentUser.uid,
      'unreadCount': unread,
      'lastMessageTime': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    }).timeout(const Duration(seconds: 8));

    return ChatConversation(
      id: ref.id,
      participantIds: ids,
      participantNames: names,
      participantAvatars: avatars,
      groupName: cleanName,
      groupAvatar: groupAvatar,
      isGroup: true,
      lastMessage: lastMsg,
      lastSenderId: currentUser.uid,
      updatedAt: DateTime.now(),
      unreadCount: unread,
    );
  }

  Future<void> updateStatusNote({
    required EnnvoUser currentUser,
    required String note,
  }) async {
    if (currentUser.isDemo) return;
    await _db.collection('users').doc(currentUser.uid).set({
      'statusNote': note.trim(),
      'statusNoteUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> updatePresencePrivacy({
    required EnnvoUser currentUser,
    required bool isOnline,
    required String privacyMode,
  }) async {
    if (currentUser.isDemo) return;
    await _db.collection('users').doc(currentUser.uid).set({
      'isOnline': isOnline,
      'privacyMode': privacyMode,
    }, SetOptions(merge: true));
  }

  static final List<EnnvoActivityNotification> demoNotifications = [
    EnnvoActivityNotification(
      id: 'demo-n-1',
      type: 'like',
      targetType: 'reel',
      actorId: 'demo-creator-maya',
      actorName: 'Maya Lin',
      actorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=180&auto=format&fit=crop',
      content: 'liked your reel in Dhaka',
      isRead: false,
      createdAt: DateTime.now().subtract(const Duration(minutes: 4)),
    ),
    EnnvoActivityNotification(
      id: 'demo-n-2',
      type: 'repost_reply',
      targetType: 'repost',
      actorId: 'demo-creator-rafiul',
      actorName: 'Rafiul Islam',
      actorAvatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=180&auto=format&fit=crop',
      content: 'Super clean transition!',
      isRead: false,
      createdAt: DateTime.now().subtract(const Duration(minutes: 18)),
    ),
    EnnvoActivityNotification(
      id: 'demo-n-3',
      type: 'comment_mention',
      targetType: 'comment',
      actorId: 'demo-creator-zara',
      actorName: 'Zara Noor',
      actorAvatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=180&auto=format&fit=crop',
      content: '@you check out this lighting!',
      isRead: true,
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
    ),
    EnnvoActivityNotification(
      id: 'demo-n-4',
      type: 'follow',
      actorId: 'demo-creator-zara',
      actorName: 'Zara Noor',
      actorAvatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=180&auto=format&fit=crop',
      content: 'started following you',
      isRead: true,
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
  ];

  Stream<List<EnnvoActivityNotification>> subscribeNotifications(String uid) {
    if (uid.isEmpty || uid.startsWith('demo-')) {
      return Stream.value(demoNotifications);
    }
    return _db
        .collection('notifications')
        .doc(uid)
        .collection('items')
        .orderBy('createdAt', descending: true)
        .limit(80)
        .snapshots()
        .map((snap) {
      if (snap.docs.isEmpty) return const <EnnvoActivityNotification>[];
      return snap.docs
          .map(EnnvoActivityNotification.fromDoc)
          .where((n) => isPureActivityNotificationType(n.type))
          .toList();
    });
  }

  Future<void> markAllNotificationsRead(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return;
    try {
      final unread = await _db
          .collection('notifications')
          .doc(uid)
          .collection('items')
          .where('isRead', isEqualTo: false)
          .limit(50)
          .get();
      if (unread.docs.isEmpty) return;
      final pureActivityDocs = unread.docs.where((d) {
        final rawType = d.data()['type']?.toString();
        return isPureActivityNotificationType(rawType);
      }).toList();
      if (pureActivityDocs.isEmpty) return;
      markActivityIdsCleared(pureActivityDocs.map((d) => d.id));
      final batch = _db.batch();
      for (final d in pureActivityDocs) {
        batch.update(d.reference, {'isRead': true});
      }
      await batch.commit();
    } catch (_) {}
  }

  Future<String> startCallSession({
    required EnnvoUser caller,
    required EnnvoUser recipient,
    required bool isVideo,
    String conversationId = '',
  }) async {
    if (caller.isDemo || recipient.uid.startsWith('demo-')) {
      return 'call_${DateTime.now().millisecondsSinceEpoch}';
    }
    if (recipient.uid.isEmpty) {
      throw Exception('Unable to place call: recipient missing.');
    }
    final liveMe = UserService.instance.liveUsers.value[caller.uid] ?? caller;
    final livePeer = UserService.instance.liveUsers.value[recipient.uid] ?? recipient;
    if (isUserBlockedBetween(liveMe, livePeer)) {
      throw Exception('Cannot call a blocked user.');
    }
    if (FirebaseAuth.instance.currentUser == null) {
      await AuthService.instance.ensureFirebaseAuthSession();
    }

    final docRef = _db.collection('calls').doc();
    final call = CallSession(
      id: docRef.id,
      callerId: caller.uid,
      callerName: caller.name,
      callerAvatar: caller.avatar,
      recipientId: recipient.uid,
      status: 'ringing',
      isVideo: isVideo,
      conversationId: conversationId,
      createdAt: DateTime.now(),
    );
    await docRef.set({
      ...call.toMap(),
      'receiverName': recipient.name,
      'receiverAvatar': recipient.avatar,
    }).timeout(const Duration(seconds: 8));
    return docRef.id;
  }

  Future<void> updateCallStatus({
    required String callId,
    required String calleeId,
    required String status,
  }) async {
    if (callId.isEmpty || callId.startsWith('call_')) return;
    final normalized = normalizeCrossPlatformCallStatus(status);
    try {
      await _db.collection('calls').doc(callId).set({
        'status': normalized,
        if (normalized == 'accepted') 'connectedAt': FieldValue.serverTimestamp(),
        if (normalized == 'ended' || normalized == 'rejected') 'endedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Stream<CallSession?> subscribeCallSession(String callId) {
    if (callId.isEmpty || callId.startsWith('call_')) {
      return Stream.value(null);
    }
    return _db.collection('calls').doc(callId).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return CallSession.fromMap(doc.data()!, fallbackId: doc.id);
    });
  }

  Stream<CallSession?> subscribeIncomingCalls(String myUid) {
    if (myUid.isEmpty || myUid.startsWith('demo-')) {
      return Stream.value(null);
    }
    late final StreamController<CallSession?> controller;
    final Map<String, CallSession> byReceiverId = {};
    final Map<String, CallSession> byRecipientId = {};
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subA;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subB;

    void emitLatest() {
      if (controller.isClosed) return;
      final blocked = UserService.instance.liveUsers.value[myUid]?.blockedUserIds.toSet() ?? const <String>{};
      controller.add(
        mergeIncomingCallSnapshots(
          byReceiverId,
          byRecipientId,
          blockedCallerIds: blocked,
        ),
      );
    }

    controller = StreamController<CallSession?>.broadcast(
      onListen: () {
        subA = _db
            .collection('calls')
            .where('receiverId', isEqualTo: myUid)
            .where('status', isEqualTo: 'ringing')
            .limit(5)
            .snapshots()
            .listen((snap) {
          byReceiverId.clear();
          for (final d in snap.docs) {
            byReceiverId[d.id] = CallSession.fromMap(d.data(), fallbackId: d.id);
          }
          emitLatest();
        }, onError: (_) {});

        subB = _db
            .collection('calls')
            .where('recipientId', isEqualTo: myUid)
            .where('status', isEqualTo: 'ringing')
            .limit(5)
            .snapshots()
            .listen((snap) {
          byRecipientId.clear();
          for (final d in snap.docs) {
            byRecipientId[d.id] = CallSession.fromMap(d.data(), fallbackId: d.id);
          }
          emitLatest();
        }, onError: (_) {});
      },
      onCancel: () async {
        await subA?.cancel();
        await subB?.cancel();
      },
    );

    return controller.stream;
  }
}

class EnnvoActivityNotification {
  final String id;
  final String type;
  final String targetType;
  final String actorId;
  final String actorName;
  final String actorAvatar;
  final String content;
  final String? postId;
  final String? postMedia;
  final String? targetId;
  final String? commentId;
  final String? parentId;
  final bool isRead;
  final DateTime? createdAt;

  const EnnvoActivityNotification({
    required this.id,
    required this.type,
    this.targetType = '',
    required this.actorId,
    required this.actorName,
    required this.actorAvatar,
    required this.content,
    this.postId,
    this.postMedia,
    this.targetId,
    this.commentId,
    this.parentId,
    this.isRead = false,
    this.createdAt,
  });

  factory EnnvoActivityNotification.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    DateTime? parsed;
    final rawTs = map['createdAt'];
    if (rawTs is Timestamp) parsed = rawTs.toDate();
    if (rawTs is int) parsed = DateTime.fromMillisecondsSinceEpoch(rawTs);
    return EnnvoActivityNotification(
      id: doc.id,
      type: (map['type'] ?? 'like').toString(),
      targetType: (map['targetType'] ?? map['postType'] ?? '').toString(),
      actorId: (map['actorId'] ?? '').toString(),
      actorName: (map['actorName'] ?? 'Friend').toString(),
      actorAvatar: (map['actorAvatar'] ?? '').toString(),
      content: (map['content'] ?? '').toString(),
      postId: map['postId']?.toString(),
      postMedia: map['postMedia']?.toString(),
      targetId: map['targetId']?.toString(),
      commentId: map['commentId']?.toString(),
      parentId: map['parentId']?.toString(),
      isRead: map['isRead'] == true,
      createdAt: parsed,
    );
  }
}
