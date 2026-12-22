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
  final String? groupAvatar;
  final bool isGroup;
  final String? themeId;
  final String? themeType; // 'image' | 'solid'
  final String? themeValue;
  final double themeBlur;
  final double themeBrightness;
  final List<String> mutedBy;
  final List<String> blockedBy;
  final Map<String, int> typingBy;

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
    this.groupAvatar,
    this.isGroup = false,
    this.themeId,
    this.themeType,
    this.themeValue,
    this.themeBlur = 0.0,
    this.themeBrightness = 1.0,
    this.mutedBy = const [],
    this.blockedBy = const [],
    this.typingBy = const {},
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

    final mutedRaw = map['mutedBy'];
    final muted = mutedRaw is List ? mutedRaw.map((e) => e.toString()).toList() : const <String>[];
    final blockedRaw = map['blockedBy'];
    final blocked = blockedRaw is List ? blockedRaw.map((e) => e.toString()).toList() : const <String>[];

    final typingMap = <String, int>{};
    if (map['typingBy'] is Map) {
      (map['typingBy'] as Map).forEach((k, v) {
        if (v is num) {
          typingMap[k.toString()] = v.toInt();
        } else if (v is Timestamp) {
          typingMap[k.toString()] = v.millisecondsSinceEpoch;
        } else if (v == true) {
          typingMap[k.toString()] = DateTime.now().millisecondsSinceEpoch;
        }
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
      groupAvatar: map['groupAvatar']?.toString(),
      isGroup: map['isGroup'] == true || ids.length > 2,
      themeId: map['themeId']?.toString(),
      themeType: map['themeType']?.toString(),
      themeValue: map['themeValue']?.toString(),
      themeBlur: (map['themeBlur'] as num?)?.toDouble() ?? 0.0,
      themeBrightness: (map['themeBrightness'] as num?)?.toDouble() ?? 1.0,
      mutedBy: muted,
      blockedBy: blocked,
      typingBy: typingMap,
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
    if (isGroup && groupAvatar != null && groupAvatar!.trim().isNotEmpty) {
      return groupAvatar!.trim();
    }
    final otherId = otherParticipantId(myUid);
    final raw = participantAvatars[otherId] ?? '';
    if (raw.isNotEmpty) return raw;
    return 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(displayTitle(myUid))}';
  }

  int unreadFor(String myUid) => unreadCount[myUid] ?? 0;

  bool isMutedFor(String myUid) => mutedBy.contains(myUid);

  bool isBlockedFor(String myUid) => blockedBy.contains(myUid);

  bool isPeerTyping(String myUid, {int? nowMs, int maxAgeMs = 6000}) {
    if (typingBy.isEmpty) return false;
    final ref = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    for (final entry in typingBy.entries) {
      if (entry.key == myUid || entry.value <= 0) continue;
      if ((ref - entry.value).abs() <= maxAgeMs) return true;
    }
    return false;
  }

  Map<String, dynamic> toCacheMap() => {
        'id': id,
        'participantIds': participantIds,
        'participantNames': participantNames,
        'participantAvatars': participantAvatars,
        'lastMessage': lastMessage,
        'lastMessageType': lastMessageType,
        'lastSenderId': lastSenderId,
        'updatedAt': updatedAt?.millisecondsSinceEpoch,
        'unreadCount': unreadCount,
        if (groupName != null) 'groupName': groupName,
        if (groupAvatar != null) 'groupAvatar': groupAvatar,
        'isGroup': isGroup,
        if (themeId != null) 'themeId': themeId,
        if (themeType != null) 'themeType': themeType,
        if (themeValue != null) 'themeValue': themeValue,
        'themeBlur': themeBlur,
        'themeBrightness': themeBrightness,
        if (mutedBy.isNotEmpty) 'mutedBy': mutedBy,
        if (blockedBy.isNotEmpty) 'blockedBy': blockedBy,
        if (typingBy.isNotEmpty) 'typingBy': typingBy,
      };

  ChatConversation copyWith({
    String? themeId,
    String? themeType,
    String? themeValue,
    double? themeBlur,
    double? themeBrightness,
    List<String>? mutedBy,
    List<String>? blockedBy,
    Map<String, int>? typingBy,
  }) {
    return ChatConversation(
      id: id,
      participantIds: participantIds,
      participantNames: participantNames,
      participantAvatars: participantAvatars,
      lastMessage: lastMessage,
      lastMessageType: lastMessageType,
      lastSenderId: lastSenderId,
      updatedAt: updatedAt,
      unreadCount: unreadCount,
      groupName: groupName,
      groupAvatar: groupAvatar,
      isGroup: isGroup,
      themeId: themeId ?? this.themeId,
      themeType: themeType ?? this.themeType,
      themeValue: themeValue ?? this.themeValue,
      themeBlur: themeBlur ?? this.themeBlur,
      themeBrightness: themeBrightness ?? this.themeBrightness,
      mutedBy: mutedBy ?? this.mutedBy,
      blockedBy: blockedBy ?? this.blockedBy,
      typingBy: typingBy ?? this.typingBy,
    );
  }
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
  final String type; // text | image | video | voice | audio | file | sticker | gif | album | reel | post | story | call
  final String content;
  final String? mediaUrl;
  final List<String> albumUrls;
  final String? fileName;
  final int? fileSizeBytes;
  final int? audioDurationSec;
  final List<double> waveform;
  final String? stickerType;
  final String? postId;
  final String? postPreviewText;
  final String? postAuthorName;
  final String? songId;
  final String? songTitle;
  final String? songArtist;
  final String? songUrl;
  final String? photoLabId;
  final String? photoLabQuery;
  final String? photoLabVideoUrl;
  final bool photoLabIsVideo;
  final StoryReplyPayload? storyReply;
  final String? replyToId;
  final String? replyToText;
  final String? replyToSender;
  final String? replyToType;
  final Map<String, String> reactions;
  final DateTime? createdAt;
  final DateTime? editedAt;
  final List<String> deletedFor;
  final String? clientMessageId;
  final String status;
  final List<String> deliveredTo;
  final List<String> seenBy;

  const ChatMessage({
    required this.id,
    required this.senderId,
    this.type = 'text',
    required this.content,
    this.mediaUrl,
    this.albumUrls = const [],
    this.fileName,
    this.fileSizeBytes,
    this.audioDurationSec,
    this.waveform = const [],
    this.stickerType,
    this.postId,
    this.postPreviewText,
    this.postAuthorName,
    this.songId,
    this.songTitle,
    this.songArtist,
    this.songUrl,
    this.photoLabId,
    this.photoLabQuery,
    this.photoLabVideoUrl,
    this.photoLabIsVideo = false,
    this.storyReply,
    this.replyToId,
    this.replyToText,
    this.replyToSender,
    this.replyToType,
    this.reactions = const {},
    this.createdAt,
    this.editedAt,
    this.deletedFor = const [],
    this.clientMessageId,
    this.status = 'sent',
    this.deliveredTo = const [],
    this.seenBy = const [],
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

    final albumRaw = map['albumUrls'] ?? map['mediaUrls'];
    final album = albumRaw is List
        ? albumRaw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    final delRaw = map['deletedFor'];
    final deletedFor = delRaw is List ? delRaw.map((e) => e.toString()).toList() : const <String>[];
    final deliveredRaw = map['deliveredTo'];
    final deliveredTo = deliveredRaw is List ? deliveredRaw.map((e) => e.toString()).toList() : const <String>[];
    final seenRaw = map['seenBy'];
    final seenBy = seenRaw is List ? seenRaw.map((e) => e.toString()).toList() : const <String>[];

    return ChatMessage(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      senderId: (map['senderId'] ?? '').toString(),
      type: (map['type'] ?? 'text').toString(),
      content: (map['content'] ?? map['text'] ?? '').toString(),
      mediaUrl: map['mediaUrl']?.toString(),
      albumUrls: album,
      fileName: map['fileName']?.toString(),
      fileSizeBytes: (map['fileSizeBytes'] as num?)?.toInt(),
      audioDurationSec: (map['audioDurationSec'] as num?)?.toInt(),
      waveform: map['waveform'] is List
          ? (map['waveform'] as List)
              .map((e) => (e is num ? e.toDouble() : double.tryParse(e.toString()) ?? 0.25).clamp(0.1, 1.0))
              .take(36)
              .toList()
          : const <double>[],
      stickerType: map['stickerType']?.toString(),
      postId: map['postId']?.toString(),
      postPreviewText: map['postPreviewText']?.toString(),
      postAuthorName: map['postAuthorName']?.toString(),
      songId: map['songId']?.toString(),
      songTitle: map['songTitle']?.toString(),
      songArtist: map['songArtist']?.toString(),
      songUrl: map['songUrl']?.toString(),
      photoLabId: map['photoLabId']?.toString(),
      photoLabQuery: map['photoLabQuery']?.toString(),
      photoLabVideoUrl: map['photoLabVideoUrl']?.toString(),
      photoLabIsVideo: map['photoLabIsVideo'] == true,
      storyReply: storyPayload,
      replyToId: map['replyToId']?.toString(),
      replyToText: map['replyToText']?.toString(),
      replyToSender: map['replyToSender']?.toString(),
      replyToType: map['replyToType']?.toString(),
      reactions: reactionsMap,
      createdAt: ChatConversation._parseTs(map['createdAt'] ?? map['clientCreatedAtMs']),
      editedAt: ChatConversation._parseTs(map['editedAt']),
      deletedFor: deletedFor,
      clientMessageId: map['clientMessageId']?.toString(),
      status: (map['status'] ?? 'sent').toString(),
      deliveredTo: deliveredTo,
      seenBy: seenBy,
    );
  }

  factory ChatMessage.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return ChatMessage.fromMap(doc.data() ?? const {}, fallbackId: doc.id);
  }

  Map<String, dynamic> toCacheMap() => {
        'id': id,
        'senderId': senderId,
        'type': type,
        'content': content,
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
        if (storyReply != null) 'storyReply': storyReply!.toMap(),
        if (replyToId != null) 'replyToId': replyToId,
        if (replyToText != null) 'replyToText': replyToText,
        if (replyToSender != null) 'replyToSender': replyToSender,
        if (replyToType != null) 'replyToType': replyToType,
        if (reactions.isNotEmpty) 'reactions': reactions,
        'createdAt': createdAt?.millisecondsSinceEpoch,
        if (editedAt != null) 'editedAt': editedAt!.millisecondsSinceEpoch,
        if (deletedFor.isNotEmpty) 'deletedFor': deletedFor,
        if (clientMessageId != null && clientMessageId!.isNotEmpty) 'clientMessageId': clientMessageId,
        'status': status,
        if (deliveredTo.isNotEmpty) 'deliveredTo': deliveredTo,
        if (seenBy.isNotEmpty) 'seenBy': seenBy,
      };
}

class CallSession {
  final String id;
  final String callerId;
  final String callerName;
  final String callerAvatar;
  final String recipientId;
  final String status; // 'ringing' | 'accepted' | 'ended' | 'rejected'
  final bool isVideo;
  final DateTime? createdAt;
  final String conversationId;

  const CallSession({
    required this.id,
    required this.callerId,
    required this.callerName,
    required this.callerAvatar,
    required this.recipientId,
    this.status = 'ringing',
    this.isVideo = false,
    this.createdAt,
    this.conversationId = '',
  });

  String get calleeId => recipientId;

  bool get isRinging => status == 'ringing';
  bool get isConnected => status == 'accepted' || status == 'connected';
  bool get isEnded => status == 'ended' || status == 'rejected' || status == 'declined';

  factory CallSession.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final resolvedRecipient = (map['receiverId'] ?? map['recipientId'] ?? '').toString();
    final resolvedType = (map['type'] ?? '').toString().toLowerCase();
    final resolvedIsVideo = map['isVideo'] == true || resolvedType == 'video';
    final rawStatus = (map['status'] ?? 'ringing').toString().toLowerCase();
    final normalizedStatus = switch (rawStatus) {
      'connected' => 'accepted',
      'declined' => 'rejected',
      _ => rawStatus,
    };
    return CallSession(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      callerId: (map['callerId'] ?? '').toString(),
      callerName: (map['callerName'] ?? 'Caller').toString(),
      callerAvatar: (map['callerAvatar'] ?? '').toString(),
      recipientId: resolvedRecipient,
      status: normalizedStatus,
      isVideo: resolvedIsVideo,
      createdAt: ChatConversation._parseTs(map['createdAt']),
      conversationId: (map['conversationId'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'callerId': callerId,
        'callerName': callerName,
        'callerAvatar': callerAvatar,
        'recipientId': recipientId,
        'receiverId': recipientId,
        'calleeId': recipientId,
        'status': status,
        'isVideo': isVideo,
        'type': isVideo ? 'video' : 'audio',
        'createdAt': createdAt?.millisecondsSinceEpoch ?? FieldValue.serverTimestamp(),
        if (conversationId.isNotEmpty) 'conversationId': conversationId,
      };
}

