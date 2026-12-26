import 'package:cloud_firestore/cloud_firestore.dart';

String formatSongDuration(int totalSeconds) {
  if (totalSeconds <= 0) return '0:00';
  final m = totalSeconds ~/ 60;
  final s = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class EnnvoSongTrack {
  final String id;
  final String title;
  final String artist;
  final String coverUrl;
  final String previewUrl;
  final String durationLabel;
  final int durationSeconds;
  final String authorId;
  final String authorName;
  final String authorUsername;
  final String authorAvatar;
  final bool authorVerified;
  final String category;
  final int likesCount;
  final int commentsCount;
  final int usesCount;
  final bool allowRemix;
  final String privacy;
  final String? sourcePostId;
  final String? sourcePostType;
  final DateTime? createdAt;

  const EnnvoSongTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.coverUrl = '',
    this.previewUrl = '',
    this.durationLabel = '0:00',
    this.durationSeconds = 0,
    this.authorId = '',
    this.authorName = 'Ennvo Creator',
    this.authorUsername = '',
    this.authorAvatar = '',
    this.authorVerified = false,
    this.category = 'Trending',
    this.likesCount = 0,
    this.commentsCount = 0,
    this.usesCount = 0,
    this.allowRemix = true,
    this.privacy = 'public',
    this.sourcePostId,
    this.sourcePostType,
    this.createdAt,
  });

  static DateTime? _parseTs(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory EnnvoSongTrack.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final authorName = (map['authorName'] ?? map['artist'] ?? 'Ennvo Creator').toString();
    final rawAvatar = (map['authorAvatar'] ?? '').toString();
    final avatar = rawAvatar.isNotEmpty
        ? rawAvatar
        : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(authorName)}';
    final cover = (map['coverUrl'] ?? '').toString().trim();
    return EnnvoSongTrack(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      title: (map['title'] ?? 'Original Audio').toString(),
      artist: (map['artist'] ?? authorName).toString(),
      coverUrl: cover.isNotEmpty ? cover : avatar,
      previewUrl: (map['previewUrl'] ?? map['audioUrl'] ?? map['songUrl'] ?? '').toString(),
      durationLabel: ((map['durationSeconds'] as num?)?.toInt() ?? 0) > 0
          ? formatSongDuration((map['durationSeconds'] as num).toInt())
          : (map['durationLabel'] ?? '0:00').toString(),
      durationSeconds: (map['durationSeconds'] as num?)?.toInt() ?? 0,
      authorId: (map['authorId'] ?? '').toString(),
      authorName: authorName,
      authorUsername: (map['authorUsername'] ?? '').toString(),
      authorAvatar: avatar,
      authorVerified: map['authorVerified'] == true || map['isVerified'] == true,
      category: (map['category'] ?? 'Trending').toString(),
      likesCount: (map['likesCount'] as num?)?.toInt() ?? 0,
      commentsCount: (map['commentsCount'] as num?)?.toInt() ?? 0,
      usesCount: (map['usesCount'] as num?)?.toInt() ?? 0,
      allowRemix: map['allowRemix'] != false,
      privacy: (map['privacy'] ?? 'public').toString(),
      sourcePostId: map['sourcePostId']?.toString(),
      sourcePostType: map['sourcePostType']?.toString(),
      createdAt: _parseTs(map['createdAt']),
    );
  }

  factory EnnvoSongTrack.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return EnnvoSongTrack.fromMap(doc.data() ?? const {}, fallbackId: doc.id);
  }

  EnnvoSongTrack copyWith({
    int? likesCount,
    int? commentsCount,
    int? usesCount,
    bool? allowRemix,
    String? durationLabel,
    int? durationSeconds,
  }) {
    return EnnvoSongTrack(
      id: id,
      title: title,
      artist: artist,
      coverUrl: coverUrl,
      previewUrl: previewUrl,
      durationLabel: durationLabel ?? this.durationLabel,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      authorId: authorId,
      authorName: authorName,
      authorUsername: authorUsername,
      authorAvatar: authorAvatar,
      authorVerified: authorVerified,
      category: category,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      usesCount: usesCount ?? this.usesCount,
      allowRemix: allowRemix ?? this.allowRemix,
      privacy: privacy,
      sourcePostId: sourcePostId,
      sourcePostType: sourcePostType,
      createdAt: createdAt,
    );
  }
}

class EnnvoSongComment {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final bool authorVerified;
  final String text;
  final DateTime? createdAt;

  const EnnvoSongComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    this.authorVerified = false,
    required this.text,
    this.createdAt,
  });

  factory EnnvoSongComment.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    final name = (map['authorName'] ?? 'Creator').toString();
    final rawAvatar = (map['authorAvatar'] ?? '').toString();
    return EnnvoSongComment(
      id: doc.id,
      authorId: (map['authorId'] ?? '').toString(),
      authorName: name,
      authorAvatar: rawAvatar.isNotEmpty
          ? rawAvatar
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      authorVerified: map['authorVerified'] == true,
      text: (map['text'] ?? '').toString(),
      createdAt: EnnvoSongTrack._parseTs(map['createdAt']),
    );
  }
}
