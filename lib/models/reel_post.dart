import 'package:cloud_firestore/cloud_firestore.dart';

class ReelPost {
  final String id;
  final String authorId;
  final String authorName;
  final String authorUsername;
  final String authorAvatar;
  final bool authorVerified;
  final String text;
  final List<String> media;
  final String? thumbnailUrl;
  final String type;
  final int likesCount;
  final int commentsCount;
  final int repostsCount;
  final int favoritesCount;
  final int viewsCount;
  final String? songId;
  final String songTitle;
  final String songArtist;
  final String? songUrl;
  final String? category;
  final String privacy;
  final String aspectRatioFit;
  final String? bgColor;
  final bool isPromoted;
  final String? location;
  final List<String> mentions;
  final String? feeling;
  final bool allowComments;
  final bool allowReposts;
  final bool hideLikeCount;
  final bool bigTextBold;
  final bool bigTextItalic;
  final String bigTextAlign;
  final double bigTextScale;
  final DateTime? createdAt;

  const ReelPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    this.authorUsername = '',
    required this.authorAvatar,
    this.authorVerified = false,
    required this.text,
    required this.media,
    this.thumbnailUrl,
    this.type = 'reel',
    this.likesCount = 0,
    this.commentsCount = 0,
    this.repostsCount = 0,
    this.favoritesCount = 0,
    this.viewsCount = 0,
    this.songId,
    this.songTitle = 'Original Audio',
    this.songArtist = 'Ennvo Creator',
    this.songUrl,
    this.category,
    this.privacy = 'public',
    this.aspectRatioFit = 'cover',
    this.bgColor,
    this.isPromoted = false,
    this.location,
    this.mentions = const [],
    this.feeling,
    this.allowComments = true,
    this.allowReposts = true,
    this.hideLikeCount = false,
    this.bigTextBold = false,
    this.bigTextItalic = false,
    this.bigTextAlign = 'center',
    this.bigTextScale = 1.0,
    this.createdAt,
  });

  String get videoUrl => media.isNotEmpty ? media.first : '';

  static DateTime? _parseTimestamp(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    if (raw is Map && raw['seconds'] is num) {
      return DateTime.fromMillisecondsSinceEpoch(((raw['seconds'] as num) * 1000).toInt());
    }
    return null;
  }

  factory ReelPost.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final rawMedia = map['media'];
    final List<String> mediaList = rawMedia is List
        ? rawMedia.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const [];
    final rawMentions = map['mentions'];
    final List<String> mentionsList = rawMentions is List
        ? rawMentions.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
        : const [];
    final aName = (map['authorName'] ?? 'Creator').toString();
    final safeAvatar = (map['authorAvatar'] ?? '').toString().isNotEmpty
        ? map['authorAvatar'].toString()
        : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(aName)}';
    final rawUser = (map['authorUsername'] ?? '').toString();
    final fallbackUser = aName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return ReelPost(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      authorId: (map['authorId'] ?? '').toString(),
      authorName: aName,
      authorUsername: rawUser.isNotEmpty ? rawUser : fallbackUser,
      authorAvatar: safeAvatar,
      authorVerified: map['authorVerified'] == true || map['isVerified'] == true,
      text: (map['text'] ?? '').toString(),
      media: mediaList,
      thumbnailUrl: (map['thumbnailUrl'] ?? map['thumbnail'])?.toString(),
      type: (map['type'] ?? 'reel').toString(),
      likesCount: (map['likesCount'] as num?)?.toInt() ?? 0,
      commentsCount: (map['commentsCount'] as num?)?.toInt() ?? 0,
      repostsCount: (map['repostsCount'] as num?)?.toInt() ?? 0,
      favoritesCount: (map['favoritesCount'] as num?)?.toInt() ?? 0,
      viewsCount: (map['viewsCount'] as num?)?.toInt() ?? 0,
      songId: map['songId']?.toString(),
      songTitle: (map['songTitle'] ?? 'Original audio - $aName').toString(),
      songArtist: (map['songArtist'] ?? aName).toString(),
      songUrl: map['songUrl']?.toString(),
      category: map['category']?.toString(),
      privacy: (map['privacy'] ?? 'public').toString(),
      aspectRatioFit: (map['aspectRatioFit'] ?? 'cover').toString(),
      bgColor: map['bgColor']?.toString(),
      isPromoted: map['isPromoted'] == true || map['promoted'] == true,
      location: map['location']?.toString(),
      mentions: mentionsList,
      feeling: map['feeling']?.toString(),
      allowComments: map['allowComments'] != false,
      allowReposts: map['allowReposts'] != false,
      hideLikeCount: map['hideLikeCount'] == true,
      bigTextBold: map['bigTextBold'] == true,
      bigTextItalic: map['bigTextItalic'] == true,
      bigTextAlign: (map['bigTextAlign'] ?? 'center').toString(),
      bigTextScale: (map['bigTextScale'] as num?)?.toDouble() ?? 1.0,
      createdAt: _parseTimestamp(map['createdAt']),
    );
  }

  factory ReelPost.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return ReelPost.fromMap(doc.data() ?? const {}, fallbackId: doc.id);
  }

  Map<String, dynamic> toCacheMap() {
    return {
      'id': id,
      'authorId': authorId,
      'authorName': authorName,
      'authorUsername': authorUsername,
      'authorAvatar': authorAvatar,
      'authorVerified': authorVerified,
      'text': text,
      'media': media,
      'thumbnailUrl': thumbnailUrl,
      'type': type,
      'likesCount': likesCount,
      'commentsCount': commentsCount,
      'repostsCount': repostsCount,
      'favoritesCount': favoritesCount,
      'viewsCount': viewsCount,
      'songId': songId,
      'songTitle': songTitle,
      'songArtist': songArtist,
      'songUrl': songUrl,
      'category': category,
      'privacy': privacy,
      'aspectRatioFit': aspectRatioFit,
      if (bgColor != null) 'bgColor': bgColor,
      'isPromoted': isPromoted,
      if (location != null) 'location': location,
      if (mentions.isNotEmpty) 'mentions': mentions,
      if (feeling != null) 'feeling': feeling,
      'allowComments': allowComments,
      'allowReposts': allowReposts,
      'hideLikeCount': hideLikeCount,
      'bigTextBold': bigTextBold,
      'bigTextItalic': bigTextItalic,
      'bigTextAlign': bigTextAlign,
      'bigTextScale': bigTextScale,
      'createdAt': createdAt?.millisecondsSinceEpoch,
    };
  }

  ReelPost copyWith({
    int? likesCount,
    int? commentsCount,
    int? repostsCount,
    int? favoritesCount,
    int? viewsCount,
    String? bgColor,
  }) {
    return ReelPost(
      id: id,
      authorId: authorId,
      authorName: authorName,
      authorUsername: authorUsername,
      authorAvatar: authorAvatar,
      authorVerified: authorVerified,
      text: text,
      media: media,
      thumbnailUrl: thumbnailUrl,
      type: type,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      repostsCount: repostsCount ?? this.repostsCount,
      favoritesCount: favoritesCount ?? this.favoritesCount,
      viewsCount: viewsCount ?? this.viewsCount,
      songId: songId,
      songTitle: songTitle,
      songArtist: songArtist,
      songUrl: songUrl,
      category: category,
      privacy: privacy,
      aspectRatioFit: aspectRatioFit,
      bgColor: bgColor ?? this.bgColor,
      isPromoted: isPromoted,
      location: location,
      mentions: mentions,
      feeling: feeling,
      allowComments: allowComments,
      allowReposts: allowReposts,
      hideLikeCount: hideLikeCount,
      bigTextBold: bigTextBold,
      bigTextItalic: bigTextItalic,
      bigTextAlign: bigTextAlign,
      bigTextScale: bigTextScale,
      createdAt: createdAt,
    );
  }
}

class ReelComment {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final String text;
  final int likesCount;
  final String? parentId;
  final String? replyToName;
  final DateTime? createdAt;
  final bool pending;

  const ReelComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    required this.text,
    this.likesCount = 0,
    this.parentId,
    this.replyToName,
    this.createdAt,
    this.pending = false,
  });

  factory ReelComment.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    return ReelComment(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      authorId: (map['authorId'] ?? '').toString(),
      authorName: (map['authorName'] ?? 'User').toString(),
      authorAvatar: (map['authorAvatar'] ?? '').toString(),
      text: (map['text'] ?? '').toString(),
      likesCount: (map['likesCount'] as num?)?.toInt() ?? 0,
      parentId: map['parentId']?.toString(),
      replyToName: map['replyToName']?.toString(),
      createdAt: ReelPost._parseTimestamp(map['createdAt']),
    );
  }
}

List<ReelPost> rankReelsFeed(
  List<ReelPost> raw, {
  required Set<String> seenIds,
  required Set<String> notInterestedIds,
  Set<String>? followingIds,
  bool followingOnly = false,
  String category = 'All',
}) {
  final deduped = <String, ReelPost>{};
  for (final item in raw) {
    if (item.privacy == 'private') continue;
    if (notInterestedIds.contains(item.id)) continue;
    if (item.videoUrl.isEmpty) continue;
    deduped.putIfAbsent(item.id, () => item);
  }

  var list = deduped.values.toList();
  if (followingOnly && followingIds != null) {
    list = list.where((r) => followingIds.contains(r.authorId)).toList();
  }

  if (category != 'All') {
    final target = category.toLowerCase();
    list = list.where((r) {
      final explicit = r.category?.trim();
      final cat = (explicit != null && explicit.isNotEmpty)
          ? explicit
          : _inferCategory(r.text);
      return cat.toLowerCase() == target;
    }).toList();
  }

  list.sort((a, b) {
    if (a.isPromoted != b.isPromoted) return a.isPromoted ? -1 : 1;
    final seenA = seenIds.contains(a.id);
    final seenB = seenIds.contains(b.id);
    final viralA = (a.likesCount * 1.5) + (a.commentsCount * 3.0) + (a.viewsCount * 0.1);
    final viralB = (b.likesCount * 1.5) + (b.commentsCount * 3.0) + (b.viewsCount * 0.1);
    final jitterA = a.id.isNotEmpty ? (a.id.codeUnitAt(0) % 30) : 0;
    final jitterB = b.id.isNotEmpty ? (b.id.codeUnitAt(0) % 30) : 0;
    final scoreA = (seenA ? 0.0 : 500.0) + viralA + jitterA;
    final scoreB = (seenB ? 0.0 : 500.0) + viralB + jitterB;
    return scoreB.compareTo(scoreA);
  });

  return list;
}

String _inferCategory(String text) {
  final lower = text.toLowerCase();
  if (lower.contains('music') || lower.contains('song') || lower.contains('beat')) return 'Music';
  if (lower.contains('funny') || lower.contains('comedy') || lower.contains('meme')) return 'Comedy';
  if (lower.contains('game') || lower.contains('gaming')) return 'Gaming';
  if (lower.contains('tech') || lower.contains('code') || lower.contains('ai')) return 'Tech';
  if (lower.contains('life') || lower.contains('vlog') || lower.contains('travel')) return 'Lifestyle';
  return 'Trending';
}
