import 'package:cloud_firestore/cloud_firestore.dart';

class StoryItem {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final bool authorVerified;
  final bool authorCeo;
  final bool authorCreator;
  final String mediaUrl;
  final String mediaType;
  final String? thumbnailUrl;
  final String text;
  final String bgColor;
  final String? songTitle;
  final String? songArtist;
  final String? songUrl;
  final bool allowRemix;
  final int viewsCount;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  const StoryItem({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    this.authorVerified = false,
    this.authorCeo = false,
    this.authorCreator = false,
    this.mediaUrl = '',
    this.mediaType = 'text',
    this.thumbnailUrl,
    this.text = '',
    this.bgColor = '#2563EB',
    this.songTitle,
    this.songArtist,
    this.songUrl,
    this.allowRemix = true,
    this.viewsCount = 0,
    this.createdAt,
    this.expiresAt,
  });

  bool get isVideo =>
      mediaType.toLowerCase() == 'video' ||
      mediaUrl.toLowerCase().contains('.mp4') ||
      mediaUrl.toLowerCase().contains('.mov') ||
      mediaUrl.toLowerCase().contains('.webm');

  static DateTime? _parseTs(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  static int _parseInt(dynamic raw) {
    if (raw is int) return raw < 0 ? 0 : raw;
    if (raw is num) return raw.toInt() < 0 ? 0 : raw.toInt();
    return int.tryParse('${raw ?? 0}') ?? 0;
  }

  factory StoryItem.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final name = (map['authorName'] ?? 'Creator').toString();
    final avatar = (map['authorAvatar'] ?? '').toString();
    final url = (map['mediaUrl'] ?? '').toString();
    final inferredType = url.isEmpty
        ? 'text'
        : (url.toLowerCase().contains('.mp4') ||
                url.toLowerCase().contains('.mov') ||
                url.toLowerCase().contains('.webm'))
            ? 'video'
            : 'image';
    return StoryItem(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      authorId: (map['authorId'] ?? '').toString(),
      authorName: name,
      authorAvatar: avatar.isNotEmpty
          ? avatar
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      authorVerified: map['authorVerified'] == true || map['isVerified'] == true,
      authorCeo: map['authorCeo'] == true,
      authorCreator: map['authorCreator'] == true,
      mediaUrl: url,
      mediaType: (map['mediaType'] ?? inferredType).toString(),
      thumbnailUrl: map['thumbnailUrl']?.toString(),
      text: (map['text'] ?? '').toString(),
      bgColor: (map['bgColor'] ?? '#2563EB').toString(),
      songTitle: map['songTitle']?.toString(),
      songArtist: map['songArtist']?.toString(),
      songUrl: map['songUrl']?.toString(),
      allowRemix: map['allowRemix'] != false,
      viewsCount: _parseInt(map['viewsCount']),
      createdAt: _parseTs(map['createdAt']),
      expiresAt: _parseTs(map['expiresAt']),
    );
  }

  factory StoryItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return StoryItem.fromMap(doc.data() ?? const {}, fallbackId: doc.id);
  }

  bool get isExpired {
    final exp = expiresAt;
    if (exp != null) return DateTime.now().isAfter(exp);
    final created = createdAt;
    if (created != null) {
      return DateTime.now().difference(created) > const Duration(hours: 24);
    }
    return false;
  }

  Map<String, dynamic> toCacheMap() => {
        'id': id,
        'authorId': authorId,
        'authorName': authorName,
        'authorAvatar': authorAvatar,
        'authorVerified': authorVerified,
        'authorCeo': authorCeo,
        'authorCreator': authorCreator,
        'mediaUrl': mediaUrl,
        'mediaType': mediaType,
        if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
        'text': text,
        'bgColor': bgColor,
        if (songTitle != null) 'songTitle': songTitle,
        if (songArtist != null) 'songArtist': songArtist,
        if (songUrl != null) 'songUrl': songUrl,
        'allowRemix': allowRemix,
        'viewsCount': viewsCount,
        'createdAt': createdAt?.millisecondsSinceEpoch,
        'expiresAt': expiresAt?.millisecondsSinceEpoch,
      };
}

class StoryViewEntry {
  final String viewerId;
  final String name;
  final String username;
  final String avatar;
  final bool isVerified;
  final DateTime? viewedAt;

  const StoryViewEntry({
    required this.viewerId,
    required this.name,
    this.username = '',
    this.avatar = '',
    this.isVerified = false,
    this.viewedAt,
  });

  factory StoryViewEntry.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    final name = (map['name'] ?? 'Viewer').toString();
    final avatar = (map['avatar'] ?? '').toString();
    return StoryViewEntry(
      viewerId: (map['viewerId'] ?? doc.id).toString(),
      name: name,
      username: (map['username'] ?? '').toString(),
      avatar: avatar.isNotEmpty
          ? avatar
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      isVerified: map['isVerified'] == true,
      viewedAt: StoryItem._parseTs(map['viewedAt']),
    );
  }
}

class StoryCommentEntry {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final bool authorVerified;
  final String text;
  final DateTime? createdAt;

  const StoryCommentEntry({
    required this.id,
    required this.authorId,
    required this.authorName,
    this.authorAvatar = '',
    this.authorVerified = false,
    required this.text,
    this.createdAt,
  });

  factory StoryCommentEntry.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    final name = (map['authorName'] ?? 'User').toString();
    final avatar = (map['authorAvatar'] ?? '').toString();
    return StoryCommentEntry(
      id: doc.id,
      authorId: (map['authorId'] ?? '').toString(),
      authorName: name,
      authorAvatar: avatar.isNotEmpty
          ? avatar
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      authorVerified: map['authorVerified'] == true,
      text: (map['text'] ?? '').toString(),
      createdAt: StoryItem._parseTs(map['createdAt']),
    );
  }
}
