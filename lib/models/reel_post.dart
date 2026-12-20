import 'package:cloud_firestore/cloud_firestore.dart';

class ReelPost {
  final String id;
  final String authorId;
  final String authorName;
  final String authorUsername;
  final String authorAvatar;
  final bool authorVerified;
  final bool authorCeo;
  final bool authorCreator;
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
  final double? mediaAspectRatio;
  final String? bgColor;
  final bool isPromoted;
  final String? location;
  final List<String> mentions;
  final String? feeling;
  final String? repostNote;
  final bool allowComments;
  final bool allowReposts;
  final bool allowRemix;
  final bool hideLikeCount;
  final bool bigTextBold;
  final bool bigTextItalic;
  final String bigTextAlign;
  final double bigTextScale;
  final String? filterId;
  final double mediaZoom;
  final double mediaOffsetX;
  final double mediaOffsetY;
  final String? overlayText;
  final String? overlayTextColor;
  final String? overlaySticker;
  final double overlayX;
  final double overlayY;
  final double overlayScale;
  final DateTime? createdAt;

  const ReelPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    this.authorUsername = '',
    required this.authorAvatar,
    this.authorVerified = false,
    this.authorCeo = false,
    this.authorCreator = false,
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
    this.aspectRatioFit = 'original',
    this.mediaAspectRatio,
    this.bgColor,
    this.isPromoted = false,
    this.location,
    this.mentions = const [],
    this.feeling,
    this.repostNote,
    this.allowComments = true,
    this.allowReposts = true,
    this.allowRemix = true,
    this.hideLikeCount = false,
    this.bigTextBold = false,
    this.bigTextItalic = false,
    this.bigTextAlign = 'center',
    this.bigTextScale = 1.0,
    this.filterId,
    this.mediaZoom = 1.0,
    this.mediaOffsetX = 0.0,
    this.mediaOffsetY = 0.0,
    this.overlayText,
    this.overlayTextColor,
    this.overlaySticker,
    this.overlayX = 0.5,
    this.overlayY = 0.5,
    this.overlayScale = 1.0,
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
    final authorUser = rawUser.isNotEmpty ? rawUser.toLowerCase() : fallbackUser;
    final authorCeo = map['authorCeo'] == true ||
        map['isCeo'] == true ||
        authorUser == 'erfan' ||
        authorUser == 'ennvo';
    final authorCreator = map['authorCreator'] == true || map['isCreator'] == true;

    return ReelPost(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      authorId: (map['authorId'] ?? '').toString(),
      authorName: aName,
      authorUsername: authorUser,
      authorAvatar: safeAvatar,
      authorVerified: map['authorVerified'] == true || map['isVerified'] == true || authorCeo,
      authorCeo: authorCeo,
      authorCreator: authorCreator,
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
      aspectRatioFit: (map['aspectRatioFit'] ?? 'original').toString(),
      mediaAspectRatio: (map['mediaAspectRatio'] as num?)?.toDouble(),
      bgColor: map['bgColor']?.toString(),
      isPromoted: map['isPromoted'] == true || map['promoted'] == true,
      location: map['location']?.toString(),
      mentions: mentionsList,
      feeling: map['feeling']?.toString(),
      repostNote: map['repostNote']?.toString(),
      allowComments: map['allowComments'] != false,
      allowReposts: map['allowReposts'] != false,
      allowRemix: map['allowRemix'] != false,
      hideLikeCount: map['hideLikeCount'] == true,
      bigTextBold: map['bigTextBold'] == true,
      bigTextItalic: map['bigTextItalic'] == true,
      bigTextAlign: (map['bigTextAlign'] ?? 'center').toString(),
      bigTextScale: (map['bigTextScale'] as num?)?.toDouble() ?? 1.0,
      filterId: map['filterId']?.toString(),
      mediaZoom: ((map['mediaZoom'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 4.0),
      mediaOffsetX: (map['mediaOffsetX'] as num?)?.toDouble() ?? 0.0,
      mediaOffsetY: (map['mediaOffsetY'] as num?)?.toDouble() ?? 0.0,
      overlayText: map['overlayText']?.toString(),
      overlayTextColor: map['overlayTextColor']?.toString(),
      overlaySticker: map['overlaySticker']?.toString(),
      overlayX: ((map['overlayX'] as num?)?.toDouble() ?? 0.5).clamp(0.05, 0.95),
      overlayY: ((map['overlayY'] as num?)?.toDouble() ?? 0.5).clamp(0.08, 0.92),
      overlayScale: ((map['overlayScale'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 3.0),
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
      'authorCeo': authorCeo,
      'authorCreator': authorCreator,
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
      if (mediaAspectRatio != null) 'mediaAspectRatio': mediaAspectRatio,
      if (bgColor != null) 'bgColor': bgColor,
      'isPromoted': isPromoted,
      if (location != null) 'location': location,
      if (mentions.isNotEmpty) 'mentions': mentions,
      if (feeling != null) 'feeling': feeling,
      if (repostNote != null) 'repostNote': repostNote,
      'allowComments': allowComments,
      'allowReposts': allowReposts,
      'allowRemix': allowRemix,
      'hideLikeCount': hideLikeCount,
      'bigTextBold': bigTextBold,
      'bigTextItalic': bigTextItalic,
      'bigTextAlign': bigTextAlign,
      'bigTextScale': bigTextScale,
      if (filterId != null) 'filterId': filterId,
      if (mediaZoom != 1.0) 'mediaZoom': mediaZoom,
      if (mediaOffsetX != 0.0) 'mediaOffsetX': mediaOffsetX,
      if (mediaOffsetY != 0.0) 'mediaOffsetY': mediaOffsetY,
      if (overlayText != null) 'overlayText': overlayText,
      if (overlayTextColor != null) 'overlayTextColor': overlayTextColor,
      if (overlaySticker != null) 'overlaySticker': overlaySticker,
      if (overlayX != 0.5) 'overlayX': overlayX,
      if (overlayY != 0.5) 'overlayY': overlayY,
      if (overlayScale != 1.0) 'overlayScale': overlayScale,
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
    String? privacy,
    String? repostNote,
    bool? allowComments,
    bool? allowReposts,
    bool? allowRemix,
  }) {
    return ReelPost(
      id: id,
      authorId: authorId,
      authorName: authorName,
      authorUsername: authorUsername,
      authorAvatar: authorAvatar,
      authorVerified: authorVerified,
      authorCeo: authorCeo,
      authorCreator: authorCreator,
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
      privacy: privacy ?? this.privacy,
      aspectRatioFit: aspectRatioFit,
      mediaAspectRatio: mediaAspectRatio,
      bgColor: bgColor ?? this.bgColor,
      isPromoted: isPromoted,
      location: location,
      mentions: mentions,
      feeling: feeling,
      repostNote: repostNote ?? this.repostNote,
      allowComments: allowComments ?? this.allowComments,
      allowReposts: allowReposts ?? this.allowReposts,
      allowRemix: allowRemix ?? this.allowRemix,
      hideLikeCount: hideLikeCount,
      bigTextBold: bigTextBold,
      bigTextItalic: bigTextItalic,
      bigTextAlign: bigTextAlign,
      bigTextScale: bigTextScale,
      filterId: filterId,
      mediaZoom: mediaZoom,
      mediaOffsetX: mediaOffsetX,
      mediaOffsetY: mediaOffsetY,
      overlayText: overlayText,
      overlayTextColor: overlayTextColor,
      overlaySticker: overlaySticker,
      overlayX: overlayX,
      overlayY: overlayY,
      overlayScale: overlayScale,
      createdAt: createdAt,
    );
  }
}

class ReelComment {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final bool authorVerified;
  final bool authorCeo;
  final bool authorCreator;
  final String text;
  final String mediaType; // 'text' | 'image' | 'gif' | 'sticker' | 'audio' | 'big_emoji'
  final String? mediaUrl;
  final String? stickerType;
  final int? audioDurationSec;
  final String? bigEmoji;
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
    this.authorVerified = false,
    this.authorCeo = false,
    this.authorCreator = false,
    required this.text,
    this.mediaType = 'text',
    this.mediaUrl,
    this.stickerType,
    this.audioDurationSec,
    this.bigEmoji,
    this.likesCount = 0,
    this.parentId,
    this.replyToName,
    this.createdAt,
    this.pending = false,
  });

  factory ReelComment.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final mediaUrl = (map['mediaUrl'] ?? map['imageUrl'] ?? map['stickerUrl'] ?? map['gifUrl'] ?? map['audioUrl'])?.toString();
    var mType = (map['mediaType'] ?? 'text').toString();
    if (mType == 'text') {
      if (map['stickerUrl'] != null) mType = 'sticker';
      else if (map['gifUrl'] != null) mType = 'gif';
      else if (map['audioUrl'] != null) mType = 'audio';
      else if (map['imageUrl'] != null) mType = 'image';
      else if (map['bigEmoji'] != null) mType = 'big_emoji';
    }
    return ReelComment(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      authorId: (map['authorId'] ?? '').toString(),
      authorName: (map['authorName'] ?? 'User').toString(),
      authorAvatar: (map['authorAvatar'] ?? '').toString(),
      authorVerified: map['authorVerified'] == true,
      authorCeo: map['authorCeo'] == true,
      authorCreator: map['authorCreator'] == true,
      text: (map['text'] ?? '').toString(),
      mediaType: mType,
      mediaUrl: mediaUrl,
      stickerType: map['stickerType']?.toString(),
      audioDurationSec: (map['audioDurationSec'] as num?)?.toInt(),
      bigEmoji: map['bigEmoji']?.toString(),
      likesCount: (map['likesCount'] as num?)?.toInt() ?? 0,
      parentId: map['parentId']?.toString(),
      replyToName: map['replyToName']?.toString(),
      createdAt: ReelPost._parseTimestamp(map['createdAt']),
    );
  }
}

/// Rank reels feed dynamically using Smart Mood & Interest scoring,
/// view history, creator engagement, and Not Interested suppression.
List<ReelPost> rankReelsFeed(
  List<ReelPost> raw, {
  required Set<String> seenIds,
  required Set<String> notInterestedIds,
  Set<String>? followingIds,
  bool followingOnly = false,
  String category = 'All',
  Map<String, double> moodWeights = const {},
  Set<String> suppressedAuthors = const {},
  Set<String> suppressedCategories = const {},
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
    final scoreA = _scoreReel(
      a,
      seenIds: seenIds,
      moodWeights: moodWeights,
      suppressedAuthors: suppressedAuthors,
      suppressedCategories: suppressedCategories,
    );
    final scoreB = _scoreReel(
      b,
      seenIds: seenIds,
      moodWeights: moodWeights,
      suppressedAuthors: suppressedAuthors,
      suppressedCategories: suppressedCategories,
    );
    return scoreB.compareTo(scoreA);
  });

  // Interleave creators so the user always sees diverse reels like TikTok/IG
  if (list.length > 3) {
    final diverse = <ReelPost>[];
    final deferred = <ReelPost>[];
    for (final r in list) {
      if (diverse.isNotEmpty && diverse.last.authorId == r.authorId) {
        deferred.add(r);
      } else {
        diverse.add(r);
      }
    }
    diverse.addAll(deferred);
    return diverse;
  }

  return list;
}

double _scoreReel(
  ReelPost r, {
  required Set<String> seenIds,
  required Map<String, double> moodWeights,
  required Set<String> suppressedAuthors,
  required Set<String> suppressedCategories,
}) {
  final seen = seenIds.contains(r.id);
  final viral = (r.likesCount * 1.5) + (r.commentsCount * 3.0) + (r.viewsCount * 0.08);
  final cat = ((r.category ?? '').trim().isNotEmpty ? r.category!.trim() : _inferCategory(r.text)).toLowerCase();
  final moodBoost = (moodWeights[cat] ?? 0.0) * 180.0;
  final creatorMood = (moodWeights['author:${r.authorId}'] ?? 0.0) * 140.0;
  final authorPenalty = suppressedAuthors.contains(r.authorId) ? -650.0 : 0.0;
  final catPenalty = suppressedCategories.contains(cat) ? -320.0 : 0.0;
  final jitter = r.id.isNotEmpty ? (r.id.codeUnitAt(r.id.length - 1) % 35).toDouble() : 0.0;
  return (seen ? -250.0 : 520.0) + viral + moodBoost + creatorMood + authorPenalty + catPenalty + jitter;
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
