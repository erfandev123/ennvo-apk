import 'package:cloud_firestore/cloud_firestore.dart';

class ChatConversation {
  final String id;
  final List<String> participantIds;
  final Map<String, String> participantNames;
  final Map<String, String> participantAvatars;
  final String lastMessage;
  final String lastMessageType;
  final String lastSenderId;
  final DateTime? updatedAt;
  final Map<String, int> unreadCount;
  final String? groupName;
  final bool isGroup;

  const ChatConversation({
    required this.id,
    required this.participantIds,
    this.participantNames = const {},
    this.participantAvatars = const {},
    this.lastMessage = '',
    this.lastMessageType = 'text',
    this.lastSenderId = '',
    this.updatedAt,
    this.unreadCount = const {},
    this.groupName,
    this.isGroup = false,
  });

  static DateTime? _parseTs(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory ChatConversation.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final idsRaw = map['participantIds'];
    final ids = idsRaw is List ? idsRaw.map((e) => e.toString()).toList() : const <String>[];

    final namesMap = <String, String>{};
    if (map['participantNames'] is Map) {
      (map['participantNames'] as Map).forEach((k, v) {
        namesMap[k.toString()] = v?.toString() ?? 'User';
      });
    }

    final avatarsMap = <String, String>{};
    if (map['participantAvatars'] is Map) {
      (map['participantAvatars'] as Map).forEach((k, v) {
        avatarsMap[k.toString()] = v?.toString() ?? '';
      });
    }

    final unreadMap = <String, int>{};
    if (map['unreadCount'] is Map) {
      (map['unreadCount'] as Map).forEach((k, v) {
        unreadMap[k.toString()] = (v as num?)?.toInt() ?? 0;
      });
    }

    return ChatConversation(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      participantIds: ids,
      participantNames: namesMap,
      participantAvatars: avatarsMap,
      lastMessage: (map['lastMessage'] ?? '').toString(),
      lastMessageType: (map['lastMessageType'] ?? 'text').toString(),
      lastSenderId: (map['lastSenderId'] ?? '').toString(),
      updatedAt: _parseTs(map['updatedAt'] ?? map['lastMessageTime']),
      unreadCount: unreadMap,
      groupName: map['groupName']?.toString(),
      isGroup: map['isGroup'] == true || ids.length > 2,
    );
  }

  factory ChatConversation.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return ChatConversation.fromMap(doc.data() ?? const {}, fallbackId: doc.id);
  }

  String otherParticipantId(String myUid) {
    return participantIds.firstWhere(
      (id) => id != myUid,
      orElse: () => participantIds.isNotEmpty ? participantIds.first : '',
    );
  }

  String displayTitle(String myUid) {
    if (isGroup && groupName != null && groupName!.trim().isNotEmpty) {
      return groupName!.trim();
    }
    final otherId = otherParticipantId(myUid);
    return participantNames[otherId] ?? 'Ennvo User';
  }

  String displayAvatar(String myUid) {
    final otherId = otherParticipantId(myUid);
    final raw = participantAvatars[otherId] ?? '';
    if (raw.isNotEmpty) return raw;
    return 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(displayTitle(myUid))}';
  }

  int unreadFor(String myUid) => unreadCount[myUid] ?? 0;
}

class StoryReplyPayload {
  final String storyId;
  final String authorName;
  final String previewText;
  final String mediaUrl;

  const StoryReplyPayload({
    required this.storyId,
    required this.authorName,
    required this.previewText,
    required this.mediaUrl,
  });

  factory StoryReplyPayload.fromMap(Map<String, dynamic> map) {
    return StoryReplyPayload(
      storyId: (map['storyId'] ?? '').toString(),
      authorName: (map['authorName'] ?? 'Creator').toString(),
      previewText: (map['text'] ?? map['previewText'] ?? '').toString(),
      mediaUrl: (map['mediaUrl'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'storyId': storyId,
        'authorName': authorName,
        'previewText': previewText,
        'mediaUrl': mediaUrl,
      };
}

class ChatMessage {
  final String id;
  final String senderId;
  final String type;
  final String content;
  final String? mediaUrl;
  final String? postId;
  final String? postPreviewText;
  final String? postAuthorName;
  final StoryReplyPayload? storyReply;
  final Map<String, String> reactions;
  final DateTime? createdAt;
  final String status;

  const ChatMessage({
    required this.id,
    required this.senderId,
    this.type = 'text',
    required this.content,
    this.mediaUrl,
    this.postId,
    this.postPreviewText,
    this.postAuthorName,
    this.storyReply,
    this.reactions = const {},
    this.createdAt,
    this.status = 'sent',
  });

  factory ChatMessage.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final reactionsMap = <String, String>{};
    if (map['reactions'] is Map) {
      (map['reactions'] as Map).forEach((k, v) {
        if (v != null) reactionsMap[k.toString()] = v.toString();
      });
    }
    StoryReplyPayload? storyPayload;
    if (map['storyReply'] is Map<String, dynamic>) {
      storyPayload = StoryReplyPayload.fromMap(map['storyReply'] as Map<String, dynamic>);
    } else if (map['storyReply'] is Map) {
      storyPayload = StoryReplyPayload.fromMap(
        Map<String, dynamic>.from(map['storyReply'] as Map),
      );
    }

    return ChatMessage(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      senderId: (map['senderId'] ?? '').toString(),
      type: (map['type'] ?? 'text').toString(),
      content: (map['content'] ?? map['text'] ?? '').toString(),
      mediaUrl: map['mediaUrl']?.toString(),
      postId: map['postId']?.toString(),
      postPreviewText: map['postPreviewText']?.toString(),
      postAuthorName: map['postAuthorName']?.toString(),
      storyReply: storyPayload,
      reactions: reactionsMap,
      createdAt: ChatConversation._parseTs(map['createdAt']),
      status: (map['status'] ?? 'sent').toString(),
    );
  }

  factory ChatMessage.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return ChatMessage.fromMap(doc.data() ?? const {}, fallbackId: doc.id);
  }
}
