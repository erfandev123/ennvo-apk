import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/chat_models.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';

class ChatService {
  ChatService._();
  static final ChatService instance = ChatService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  List<String> _cachedRecentPeerIds = const [];

  List<String> get cachedRecentPeerIds => _cachedRecentPeerIds;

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
      return list;
    });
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
        .limit(120)
        .snapshots()
        .map((snap) => snap.docs.map(ChatMessage.fromDoc).toList());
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

    final existing = await _db
        .collection('conversations')
        .where('participantIds', arrayContains: currentUser.uid)
        .get();

    for (final doc in existing.docs) {
      final conv = ChatConversation.fromDoc(doc);
      if (!conv.isGroup &&
          conv.participantIds.length == 2 &&
          conv.participantIds.contains(otherUser.uid)) {
        return conv;
      }
    }

    final ref = await _db.collection('conversations').add({
      'participantIds': [currentUser.uid, otherUser.uid],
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
    });

    final createdSnap = await ref.get();
    return ChatConversation.fromDoc(createdSnap);
  }

  Future<void> sendMessage({
    required String conversationId,
    required EnnvoUser sender,
    required String content,
    required String recipientId,
    String type = 'text',
    String? mediaUrl,
    String? postId,
    String? postPreviewText,
    String? postAuthorName,
    StoryReplyPayload? storyReply,
  }) async {
    if (conversationId.startsWith('demo-') || sender.isDemo) return;
    final clean = content.trim();
    if (clean.isEmpty && mediaUrl == null && postId == null) return;

    final convRef = _db.collection('conversations').doc(conversationId);
    final msgRef = convRef.collection('messages').doc();

    await msgRef.set({
      'senderId': sender.uid,
      'type': type,
      'content': clean,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (postId != null) 'postId': postId,
      if (postPreviewText != null) 'postPreviewText': postPreviewText,
      if (postAuthorName != null) 'postAuthorName': postAuthorName,
      if (storyReply != null) 'storyReply': storyReply.toMap(),
      'reactions': <String, String>{},
      'status': 'sent',
      'createdAt': FieldValue.serverTimestamp(),
    });

    final preview = postId != null
        ? 'Shared a post'
        : storyReply != null
            ? 'Replied to story: $clean'
            : clean;

    await convRef.set({
      'lastMessage': preview,
      'lastMessageType': type,
      'lastSenderId': sender.uid,
      'updatedAt': FieldValue.serverTimestamp(),
      if (recipientId.isNotEmpty) 'unreadCount.$recipientId': FieldValue.increment(1),
    }, SetOptions(merge: true));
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
    if (conversationId.startsWith('demo-') || myUid.startsWith('demo-')) return;
    try {
      await _db.collection('conversations').doc(conversationId).update({
        'unreadCount.$myUid': 0,
      });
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
}
