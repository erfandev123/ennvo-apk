import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/chat_models.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../utils/discovery_logic.dart';

class ChatService {
  ChatService._();
  static final ChatService instance = ChatService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  List<String> _cachedRecentPeerIds = const [];
  final ValueNotifier<Set<String>> clearedActivityIds = ValueNotifier<Set<String>>(const {});
  final ValueNotifier<Set<String>> clearedUnreadConvIds = ValueNotifier<Set<String>>(const {});

  List<String> get cachedRecentPeerIds => _cachedRecentPeerIds;

  void clearSessionMemory() {
    _cachedRecentPeerIds = const [];
    clearedActivityIds.value = const {};
    clearedUnreadConvIds.value = const {};
  }

  void markActivityIdsCleared(Iterable<String> ids) {
    final next = Set<String>.from(clearedActivityIds.value)..addAll(ids);
    if (next.length != clearedActivityIds.value.length) {
      clearedActivityIds.value = next;
    }
  }

  void markConversationUnreadCleared(String conversationId) {
    if (conversationId.isEmpty) return;
    if (!clearedUnreadConvIds.value.contains(conversationId)) {
      clearedUnreadConvIds.value = {...clearedUnreadConvIds.value, conversationId};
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

  Stream<List<ChatConversation>> subscribeConversations(String userId) {
    if (userId.isEmpty || userId.startsWith('demo-')) {
      _recordRecentPeers(demoConversations, userId);
      return Stream.value(demoConversations);
    }
    return _db
        .collection('conversations')
        .where('participantIds', arrayContains: userId)
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(ChatConversation.fromDoc).toList();
      list.sort((a, b) {
        final ta = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return tb.compareTo(ta);
      });
      _recordRecentPeers(list, userId);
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
        return decoded
            .whereType<Map>()
            .map((e) => ChatMessage.fromMap(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _saveCachedMessages(String conversationId, List<ChatMessage> msgs) async {
    if (conversationId.isEmpty || conversationId.startsWith('demo-')) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = msgs.length > 60 ? msgs.sublist(msgs.length - 60) : msgs;
      await prefs.setString(
        'ennvo_cached_msgs_$conversationId',
        jsonEncode(trimmed.map((m) => m.toCacheMap()).toList()),
      );
    } catch (_) {}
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
        .orderBy('createdAt', descending: false)
        .limit(150)
        .snapshots()
        .map((snap) {
      final list = snap.docs.map(ChatMessage.fromDoc).toList();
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
    final deterministicId = 'direct_${sortedIds[0]}_${sortedIds[1]}';
    final detRef = _db.collection('conversations').doc(deterministicId);

    try {
      final detSnap = await detRef.get().timeout(const Duration(seconds: 4));
      if (detSnap.exists) {
        return ChatConversation.fromDoc(detSnap);
      }
    } catch (_) {}

    final payload = <String, dynamic>{
      'participantIds': sortedIds,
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
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    };

    try {
      await detRef.set(payload, SetOptions(merge: true)).timeout(const Duration(seconds: 4));
      final createdSnap = await detRef.get().timeout(const Duration(seconds: 3));
      if (createdSnap.exists) {
        return ChatConversation.fromDoc(createdSnap);
      }
    } catch (_) {}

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
    String type = 'text',
    String? mediaUrl,
    List<String> albumUrls = const [],
    String? fileName,
    int? fileSizeBytes,
    int? audioDurationSec,
    String? stickerType,
    String? postId,
    String? postPreviewText,
    String? postAuthorName,
    StoryReplyPayload? storyReply,
    String? replyToId,
    String? replyToText,
    String? replyToSender,
    String? replyToType,
  }) async {
    if (conversationId.startsWith('demo-') || sender.isDemo) return;
    final clean = content.trim();
    if (clean.isEmpty && mediaUrl == null && albumUrls.isEmpty && postId == null) return;

    final convRef = _db.collection('conversations').doc(conversationId);
    final msgRef = convRef.collection('messages').doc();

    final effectiveRecipient = recipientId.trim().isNotEmpty
        ? recipientId.trim()
        : _inferDirectPeerId(conversationId, sender.uid);

    final preview = postId != null
        ? (type == 'reel' ? 'Sent a reel' : 'Shared a post')
        : storyReply != null
            ? 'Replied to story: $clean'
            : type == 'sticker'
                ? 'Sent a sticker'
                : type == 'voice' || type == 'audio'
                    ? 'Sent a voice message'
                    : type == 'video'
                        ? 'Sent a video'
                        : type == 'image' || type == 'album'
                            ? 'Sent a photo'
                            : type == 'file'
                                ? 'Sent file: ${fileName ?? 'Document'}'
                                : clean;

    final updateData = <String, dynamic>{
      'lastMessage': preview,
      'lastMessageType': type,
      'lastSenderId': sender.uid,
      'updatedAt': FieldValue.serverTimestamp(),
      if (effectiveRecipient.isNotEmpty && effectiveRecipient != sender.uid)
        'unreadCount.$effectiveRecipient': FieldValue.increment(1),
    };

    // Ensure the parent conversation document exists BEFORE writing into messages/
    // so Firestore security rules validating participantIds pass reliably on new threads.
    try {
      await convRef.update(updateData);
    } catch (_) {
      final participants = <String>[
        sender.uid,
        if (effectiveRecipient.isNotEmpty && effectiveRecipient != sender.uid) effectiveRecipient,
      ]..sort();
      await convRef.set({
        if (participants.length == 2) 'participantIds': participants,
        'participantNames': {
          sender.uid: sender.name,
        },
        'participantAvatars': {
          sender.uid: sender.avatar,
        },
        'lastMessage': preview,
        'lastMessageType': type,
        'lastSenderId': sender.uid,
        'isGroup': false,
        'updatedAt': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'unreadCount': {
          sender.uid: 0,
          if (effectiveRecipient.isNotEmpty && effectiveRecipient != sender.uid) effectiveRecipient: 1,
        },
      }, SetOptions(merge: true));
    }

    await msgRef.set({
      'senderId': sender.uid,
      'type': type,
      'content': clean,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (albumUrls.isNotEmpty) 'albumUrls': albumUrls,
      if (fileName != null) 'fileName': fileName,
      if (fileSizeBytes != null) 'fileSizeBytes': fileSizeBytes,
      if (audioDurationSec != null) 'audioDurationSec': audioDurationSec,
      if (stickerType != null) 'stickerType': stickerType,
      if (postId != null) 'postId': postId,
      if (postPreviewText != null) 'postPreviewText': postPreviewText,
      if (postAuthorName != null) 'postAuthorName': postAuthorName,
      if (storyReply != null) 'storyReply': storyReply.toMap(),
      if (replyToId != null) 'replyToId': replyToId,
      if (replyToText != null) 'replyToText': replyToText,
      if (replyToSender != null) 'replyToSender': replyToSender,
      if (replyToType != null) 'replyToType': replyToType,
      'reactions': <String, String>{},
      'deliveredTo': const <String>[],
      'seenBy': const <String>[],
      'status': 'sent',
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Push real-time notification document for recipient so both in-app & push notifications fire
    if (effectiveRecipient.isNotEmpty && effectiveRecipient != sender.uid) {
      try {
        await _db
            .collection('notifications')
            .doc(effectiveRecipient)
            .collection('items')
            .add({
          'type': 'message',
          'targetType': 'chat',
          'actorId': sender.uid,
          'actorName': sender.name,
          'actorAvatar': sender.avatar,
          'content': preview,
          'conversationId': conversationId,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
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
              !m.id.startsWith('local_') &&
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
              !m.id.startsWith('local_') &&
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
    if (clean.isEmpty || conversationId.startsWith('demo-') || messageId.startsWith('local_')) return;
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
    final ids = <String>[currentUser.uid, ...members.map((m) => m.uid)];
    final names = <String, String>{
      currentUser.uid: currentUser.name,
      for (final m in members) m.uid: m.name,
    };
    final avatars = <String, String>{
      currentUser.uid: currentUser.avatar,
      for (final m in members) m.uid: m.avatar,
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

    final ref = await _db.collection('conversations').add({
      'participantIds': ids,
      'participantNames': names,
      'participantAvatars': avatars,
      'groupName': cleanName,
      if (groupAvatar != null && groupAvatar.isNotEmpty) 'groupAvatar': groupAvatar,
      'isGroup': true,
      'lastMessage': '${currentUser.name} created $cleanName',
      'lastMessageType': 'text',
      'lastSenderId': currentUser.uid,
      'unreadCount': unread,
      'updatedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    final snap = await ref.get();
    return ChatConversation.fromDoc(snap);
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
      return snap.docs.map(EnnvoActivityNotification.fromDoc).toList();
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
      markActivityIdsCleared(unread.docs.map((d) => d.id));
      final batch = _db.batch();
      for (final d in unread.docs) {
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
    });
    if (recipient.uid.isNotEmpty && recipient.uid != caller.uid) {
      try {
        await _db.collection('notifications').doc(recipient.uid).collection('items').add({
          'type': 'call',
          'targetType': 'call',
          'actorId': caller.uid,
          'actorName': caller.name,
          'actorAvatar': caller.avatar,
          'content': isVideo ? 'Incoming video call' : 'Incoming voice call',
          'callId': docRef.id,
          'callType': isVideo ? 'video' : 'audio',
          if (conversationId.isNotEmpty) 'conversationId': conversationId,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }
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
    final Map<String, CallSession> byId = {};
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subA;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subB;

    void emitLatest() {
      if (controller.isClosed) return;
      final now = DateTime.now();
      final active = byId.values.where((c) {
        if (!c.isRinging) return false;
        final ts = c.createdAt;
        if (ts == null) return true;
        return now.difference(ts).inSeconds.abs() < 60;
      }).toList()
        ..sort((a, b) {
          final ta = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final tb = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return tb.compareTo(ta);
        });
      controller.add(active.isEmpty ? null : active.first);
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
          byId.removeWhere((_, v) => true);
          for (final d in snap.docs) {
            byId[d.id] = CallSession.fromMap(d.data(), fallbackId: d.id);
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
          for (final d in snap.docs) {
            byId[d.id] = CallSession.fromMap(d.data(), fallbackId: d.id);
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
