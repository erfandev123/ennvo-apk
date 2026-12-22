import 'package:cloud_firestore/cloud_firestore.dart';

class PhotoLabSuggestion {
  final String text;
  final String label;
  final String? imageUrl;
  final String? color;

  const PhotoLabSuggestion({
    required this.text,
    this.label = '',
    this.imageUrl,
    this.color,
  });

  factory PhotoLabSuggestion.fromJson(dynamic raw) {
    if (raw is Map) {
      final text = (raw['text'] ?? raw['query'] ?? '').toString().trim();
      final label = (raw['label'] ?? '').toString().trim();
      final image = raw['image']?.toString().trim();
      final color = raw['color']?.toString().trim();
      return PhotoLabSuggestion(
        text: text,
        label: label,
        imageUrl: (image != null && image.isNotEmpty) ? image : null,
        color: (color != null && color.isNotEmpty) ? color : null,
      );
    }
    return PhotoLabSuggestion(text: raw.toString().trim());
  }
}

class PhotoLabItem {
  final String id;
  final String title;
  final String description;
  final String imageUrl;
  final String mediumUrl;
  final String smallUrl;
  final String thumbnailUrl;
  final int width;
  final int height;
  final String dominantColor;
  final bool isVideo;
  final String videoUrl;
  final int durationMs;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final String category;
  final int likesCount;
  final int commentsCount;
  final bool isUserUpload;
  final DateTime? createdAt;

  const PhotoLabItem({
    required this.id,
    required this.title,
    this.description = '',
    required this.imageUrl,
    this.mediumUrl = '',
    this.smallUrl = '',
    this.thumbnailUrl = '',
    this.width = 4,
    this.height = 5,
    this.dominantColor = '#1E293B',
    this.isVideo = false,
    this.videoUrl = '',
    this.durationMs = 0,
    this.authorId = '',
    this.authorName = 'Ennvo Studio',
    this.authorAvatar = '',
    this.category = 'Explore',
    this.likesCount = 0,
    this.commentsCount = 0,
    this.isUserUpload = false,
    this.createdAt,
  });

  /// Returns a crisp, clamped aspect ratio suitable for a balanced 2-column masonry grid.
  double get aspectRatio {
    if (width <= 0 || height <= 0) return 0.78;
    return (width / height).clamp(0.56, 1.42);
  }

  /// Formatted video duration label (e.g. `0:30`), empty if unknown.
  String get formattedDuration {
    if (durationMs <= 0) return '';
    final totalSec = (durationMs / 1000).round();
    if (totalSec <= 0) return '';
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// Fast grid thumbnail URL tuned for low-end Android phones.
  String get gridImageUrl {
    if (smallUrl.isNotEmpty) return smallUrl;
    if (thumbnailUrl.isNotEmpty) return thumbnailUrl;
    if (mediumUrl.isNotEmpty) return mediumUrl;
    return imageUrl;
  }

  /// Crisp detail-view image URL.
  String get detailImageUrl {
    if (mediumUrl.isNotEmpty) return mediumUrl;
    if (imageUrl.isNotEmpty) return imageUrl;
    if (smallUrl.isNotEmpty) return smallUrl;
    return thumbnailUrl;
  }

  /// Strips noisy third-party branding/hashtags so copy feels 100% native to Ennvo.
  static String cleanEnnvoText(String raw, {String fallback = ''}) {
    var s = raw.trim();
    if (s.isEmpty) return fallback;
    s = s
        .replaceAll(RegExp(r'\b(pinterest|pinimg|pin\s*it)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'https?://\S+', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.isEmpty) return fallback;
    if (s.length > 140) s = '${s.substring(0, 140).trim()}...';
    return s;
  }

  static const Set<String> _relatedStopWords = {
    'the', 'and', 'for', 'with', 'this', 'that', 'from', 'your', 'you',
    'are', 'not', 'but', 'all', 'can', 'has', 'have', 'was', 'were',
    'will', 'more', 'very', 'just', 'like', 'into', 'photo', 'image',
    'pic', 'pics', 'picture', 'ennvo', 'visual', 'studio', 'uploaded',
    'user', 'explore', 'pin', 'pins', 'board', 'idea', 'ideas', 'inspo',
    'download', 'free', 'best', 'cute', 'cool', 'nice', 'good', 'new',
    'video', 'reel', 'reels', 'edit', 'edits', 'fyp', 'viral', 'trending',
    'aesthetic', 'follow', 'save', 'saved', 'share', 'tag', 'credit',
    'credits', 'unknown', 'via', 'made', 'using', 'part', 'day', 'look',
    'vibe', 'vibes', 'style', 'art', 'background', 'backgrounds', 'hd',
  };

  /// Extracts clean English keywords (stripping unicode ornaments, emojis, hashtags, junk)
  /// so `/api/related` and `/api/search` return visually similar Pinterest-style matches.
  static String extractRelatedKeywords(PhotoLabItem item, {int maxWords = 4}) {
    final ordered = <String>[];
    final seen = <String>{};

    void harvest(String raw, {bool skipGeneric = false}) {
      if (raw.trim().isEmpty) return;
      final cleaned = raw
          .replaceAll(RegExp(r'https?://\S+', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'#'), ' ')
          .toLowerCase();
      for (final m in RegExp(r'[a-z]{3,16}').allMatches(cleaned)) {
        final w = m.group(0)!;
        if (_relatedStopWords.contains(w)) continue;
        if (skipGeneric && (w == 'photography' || w == 'wallpaper')) continue;
        if (seen.add(w)) {
          ordered.add(w);
          if (ordered.length >= maxWords) return;
        }
      }
    }

    harvest(item.title);
    if (ordered.length < maxWords) harvest(item.category, skipGeneric: false);
    if (ordered.length < maxWords) harvest(item.description, skipGeneric: true);

    if (ordered.isEmpty) {
      // Fallback: keep category if meaningful
      final catWords = RegExp(r'[a-zA-Z]{3,16}')
          .allMatches(item.category.toLowerCase())
          .map((m) => m.group(0)!)
          .where((w) => w != 'explore' && w != 'all')
          .take(2)
          .toList();
      if (catWords.isNotEmpty) return catWords.join(' ');
      return 'minimalist aesthetic';
    }
    return ordered.take(maxWords).join(' ');
  }

  static String _pickVideoUrl(dynamic rawVideo) {
    if (rawVideo is String) return rawVideo.trim();
    if (rawVideo is Map) {
      final vList = rawVideo['video_list'];
      if (vList is Map) {
        for (final key in ['V_720P', 'V_480P', 'V_360P', 'V_HLSV4', 'V_HLSV3_MOBILE']) {
          final entry = vList[key];
          if (entry is Map && (entry['url']?.toString().isNotEmpty ?? false)) {
            return entry['url'].toString();
          }
        }
      }
      for (final k in ['url', 'hls', 'mp4', 'videoUrl', 'src']) {
        final v = rawVideo[k]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
    }
    return '';
  }

  static int _pickDurationMs(dynamic rawVideo, dynamic fallbackDuration) {
    if (rawVideo is Map) {
      final ms = rawVideo['durationMs'] ?? rawVideo['duration_ms'];
      if (ms is num && ms > 0) return ms.round();
      final d = rawVideo['duration'];
      if (d is num && d > 0) {
        return d > 1000 ? d.round() : (d * 1000).round();
      }
    }
    if (fallbackDuration is num && fallbackDuration > 0) {
      return fallbackDuration > 1000
          ? fallbackDuration.round()
          : (fallbackDuration * 1000).round();
    }
    return 0;
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory PhotoLabItem.fromApiJson(Map<String, dynamic> map, {String fallbackCategory = 'Explore'}) {
    final id = (map['id'] ?? '').toString().trim();
    final image = (map['image'] ?? map['medium'] ?? map['small'] ?? map['thumbnail'] ?? '').toString().trim();
    final medium = (map['medium'] ?? image).toString().trim();
    final small = (map['small'] ?? medium).toString().trim();
    final thumb = (map['thumbnail'] ?? small).toString().trim();
    final rawTitle = (map['title'] ?? '').toString();
    final rawDesc = (map['description'] ?? '').toString();
    final boardName = map['board'] is Map ? (map['board']['name'] ?? '').toString().trim() : '';
    final pinnerName = map['pinner'] is Map ? (map['pinner']['name'] ?? '').toString().trim() : '';
    final cleanTitle = cleanEnnvoText(
      rawTitle,
      fallback: cleanEnnvoText(boardName, fallback: 'Ennvo Visual'),
    );
    final cleanDesc = cleanEnnvoText(rawDesc);
    final resolvedAuthor = cleanEnnvoText(pinnerName, fallback: 'Ennvo Studio');
    final avatarSeed = Uri.encodeComponent(resolvedAuthor);
    final videoUrl = _pickVideoUrl(map['video']);
    final durationMs = _pickDurationMs(map['video'], map['durationMs']);
    final isVideo = map['isVideo'] == true || videoUrl.isNotEmpty;

    return PhotoLabItem(
      id: id.isNotEmpty ? id : 'pl_${image.hashCode.abs()}',
      title: cleanTitle,
      description: cleanDesc,
      imageUrl: image,
      mediumUrl: medium,
      smallUrl: small,
      thumbnailUrl: thumb,
      width: (map['width'] as num?)?.toInt() ?? 4,
      height: (map['height'] as num?)?.toInt() ?? 5,
      dominantColor: (map['dominantColor'] ?? '#1E293B').toString(),
      isVideo: isVideo,
      videoUrl: videoUrl,
      durationMs: durationMs,
      authorId: '',
      authorName: resolvedAuthor,
      authorAvatar: 'https://api.dicebear.com/7.x/shapes/png?seed=$avatarSeed',
      category: fallbackCategory,
      isUserUpload: false,
    );
  }

  factory PhotoLabItem.fromFirestoreDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return PhotoLabItem.fromMap({...data, 'id': doc.id});
  }

  factory PhotoLabItem.fromMap(Map<String, dynamic> map) {
    final image = (map['imageUrl'] ?? map['image'] ?? map['mediumUrl'] ?? '').toString().trim();
    final videoUrl = (map['videoUrl'] ?? '').toString().trim();
    final authorName = cleanEnnvoText((map['authorName'] ?? 'Ennvo Studio').toString(), fallback: 'Ennvo Studio');
    final rawAvatar = (map['authorAvatar'] ?? '').toString().trim();
    return PhotoLabItem(
      id: (map['id'] ?? '').toString(),
      title: cleanEnnvoText((map['title'] ?? '').toString(), fallback: 'Ennvo Visual'),
      description: cleanEnnvoText((map['description'] ?? '').toString()),
      imageUrl: image,
      mediumUrl: (map['mediumUrl'] ?? image).toString().trim(),
      smallUrl: (map['smallUrl'] ?? image).toString().trim(),
      thumbnailUrl: (map['thumbnailUrl'] ?? image).toString().trim(),
      width: (map['width'] as num?)?.toInt() ?? 4,
      height: (map['height'] as num?)?.toInt() ?? 5,
      dominantColor: (map['dominantColor'] ?? '#1E293B').toString(),
      isVideo: map['isVideo'] == true || videoUrl.isNotEmpty,
      videoUrl: videoUrl,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      authorId: (map['authorId'] ?? '').toString(),
      authorName: authorName.isNotEmpty ? authorName : 'Ennvo Studio',
      authorAvatar: rawAvatar.isNotEmpty
          ? rawAvatar
          : 'https://api.dicebear.com/7.x/shapes/png?seed=${Uri.encodeComponent(authorName)}',
      category: (map['category'] ?? 'Explore').toString(),
      likesCount: (map['likesCount'] as num?)?.toInt() ?? 0,
      commentsCount: (map['commentsCount'] as num?)?.toInt() ?? 0,
      isUserUpload: map['isUserUpload'] == true || (map['authorId']?.toString().isNotEmpty ?? false),
      createdAt: _parseDate(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'description': description,
        'imageUrl': imageUrl,
        'mediumUrl': mediumUrl,
        'smallUrl': smallUrl,
        'thumbnailUrl': thumbnailUrl,
        'width': width,
        'height': height,
        'dominantColor': dominantColor,
        'isVideo': isVideo,
        'videoUrl': videoUrl,
        'durationMs': durationMs,
        'authorId': authorId,
        'authorName': authorName,
        'authorAvatar': authorAvatar,
        'category': category,
        'likesCount': likesCount,
        'commentsCount': commentsCount,
        'isUserUpload': isUserUpload,
        'createdAt': createdAt?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch,
      };
}

class PhotoLabComment {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final bool authorVerified;
  final String text;
  final DateTime? createdAt;

  const PhotoLabComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    this.authorVerified = false,
    required this.text,
    this.createdAt,
  });

  factory PhotoLabComment.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final m = doc.data() ?? const <String, dynamic>{};
    final name = (m['authorName'] ?? 'Creator').toString();
    final avatar = (m['authorAvatar'] ?? '').toString();
    return PhotoLabComment(
      id: doc.id,
      authorId: (m['authorId'] ?? '').toString(),
      authorName: name,
      authorAvatar: avatar.isNotEmpty
          ? avatar
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      authorVerified: m['authorVerified'] == true,
      text: (m['text'] ?? '').toString(),
      createdAt: PhotoLabItem._parseDate(m['createdAt']),
    );
  }
}
