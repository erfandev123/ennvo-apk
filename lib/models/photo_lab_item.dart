import 'package:cloud_firestore/cloud_firestore.dart';

/// Clean Ennvo-branded item for Ennvo Photo Lab (supports both curated feed items
/// and real user uploads stored in Firestore `photoLabPosts`).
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
      authorId: '',
      authorName: resolvedAuthor,
      authorAvatar: 'https://api.dicebear.com/7.x/shapes/png?seed=$avatarSeed',
      category: boardName.isNotEmpty ? cleanEnnvoText(boardName, fallback: fallbackCategory) : fallbackCategory,
      likesCount: 0,
      commentsCount: 0,
      isUserUpload: false,
      createdAt: _parseDate(map['createdAt']),
    );
  }

  factory PhotoLabItem.fromFirestoreDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    return PhotoLabItem.fromMap({...map, 'id': doc.id});
  }

  factory PhotoLabItem.fromMap(Map<String, dynamic> map) {
    final image = (map['imageUrl'] ?? map['image'] ?? map['mediaUrl'] ?? '').toString().trim();
    final authorName = (map['authorName'] ?? 'Ennvo Creator').toString().trim();
    final rawAvatar = (map['authorAvatar'] ?? '').toString().trim();
    final videoUrl = (map['videoUrl'] ?? '').toString().trim();
    return PhotoLabItem(
      id: (map['id'] ?? 'pl_${image.hashCode.abs()}').toString(),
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
