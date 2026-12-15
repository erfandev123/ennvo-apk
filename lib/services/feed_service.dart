import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../models/story_item.dart';

class FeedService {
  FeedService._();
  static final FeedService instance = FeedService._();

  static const String _cachedFeedKey = 'ennvo_cached_feed_posts_v2';
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static final List<ReelPost> fallbackFeedPosts = [
    ReelPost(
      id: 'demo-post-1',
      authorId: 'demo-creator-maya',
      authorName: 'Maya Lin',
      authorUsername: 'mayalin',
      authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      authorVerified: true,
      type: 'post',
      text: 'Morning sunlight & clean minimal architecture in downtown Dhaka. Love how peaceful the blue sky feels today #travel #dhaka #ennvo',
      media: ['https://images.unsplash.com/photo-1507525428034-b723cf961d3e?w=900&auto=format&fit=crop'],
      likesCount: 412,
      commentsCount: 38,
      repostsCount: 16,
      favoritesCount: 59,
      viewsCount: 3420,
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
    ReelPost(
      id: 'demo-post-2',
      authorId: 'demo-creator-rafiul',
      authorName: 'Rafiul Islam',
      authorUsername: 'rafiul_dev',
      authorAvatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=200&auto=format&fit=crop',
      authorVerified: true,
      type: 'post',
      text: 'Building Ennvo natively for Android with ultra-fast frame pacing and zero clutter. Drop your thoughts below! #tech #flutter #ennvo',
      media: ['https://images.unsplash.com/photo-1555066931-4365d14bab8c?w=900&auto=format&fit=crop'],
      likesCount: 289,
      commentsCount: 45,
      repostsCount: 22,
      favoritesCount: 74,
      viewsCount: 2180,
      createdAt: DateTime.now().subtract(const Duration(hours: 5)),
    ),
    ReelPost(
      id: 'demo-post-3',
      authorId: 'demo-creator-zara',
      authorName: 'Zara Noor',
      authorUsername: 'zaranoor',
      authorAvatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=200&auto=format&fit=crop',
      authorVerified: false,
      type: 'post',
      text: 'Late night acoustic session vibes. Sometimes a simple melody is all you need.',
      media: const [],
      bgColor: '#2563EB',
      likesCount: 194,
      commentsCount: 19,
      repostsCount: 8,
      favoritesCount: 31,
      viewsCount: 1490,
      songTitle: 'Night Rain Echoes',
      songArtist: 'Zara Noor',
      createdAt: DateTime.now().subtract(const Duration(hours: 9)),
    ),
  ];

  static final List<StoryItem> fallbackStories = [
    StoryItem(
      id: 'demo-story-1',
      authorId: 'demo-creator-maya',
      authorName: 'Maya Lin',
      authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      authorVerified: true,
      mediaUrl: 'https://images.unsplash.com/photo-1519681393784-d120267933ba?w=800&auto=format&fit=crop',
      mediaType: 'image',
      text: 'Skyline glow tonight ✨',
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
    ),
    StoryItem(
      id: 'demo-story-2',
      authorId: 'demo-creator-rafiul',
      authorName: 'Rafiul Islam',
      authorAvatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=200&auto=format&fit=crop',
      authorVerified: true,
      mediaUrl: 'https://images.unsplash.com/photo-1498050108023-c5249f4df085?w=800&auto=format&fit=crop',
      mediaType: 'image',
      text: 'Shipping Ennvo Mobile 🚀',
      createdAt: DateTime.now().subtract(const Duration(hours: 3)),
    ),
    StoryItem(
      id: 'demo-story-3',
      authorId: 'demo-creator-zara',
      authorName: 'Zara Noor',
      authorAvatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=200&auto=format&fit=crop',
      mediaType: 'text',
      bgColor: '#0A84FF',
      text: 'Drop your favorite midnight track 🎧',
      createdAt: DateTime.now().subtract(const Duration(hours: 5)),
    ),
  ];

  Future<List<ReelPost>> loadCachedFeedPosts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedFeedKey);
      if (raw == null || raw.isEmpty) return fallbackFeedPosts;
      final decoded = jsonDecode(raw);
      if (decoded is List && decoded.isNotEmpty) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map((m) => ReelPost.fromMap(m))
            .toList();
      }
    } catch (_) {}
    return fallbackFeedPosts;
  }

  Future<void> _saveCachedFeedPosts(List<ReelPost> posts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cachedFeedKey,
        jsonEncode(posts.take(30).map((e) => e.toCacheMap()).toList()),
      );
    } catch (_) {}
  }

  Stream<List<ReelPost>> subscribeFeedPosts({int limitCount = 40}) {
    return _db
        .collection('posts')
        .orderBy('createdAt', descending: true)
        .limit(limitCount)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map(ReelPost.fromDoc)
          .where((p) => p.privacy != 'private' && p.type != 'reel')
          .toList();
      if (list.isEmpty) return fallbackFeedPosts;
      _saveCachedFeedPosts(list);
      return list;
    });
  }

  Stream<List<StoryItem>> subscribeStories() {
    return _db
        .collection('stories')
        .orderBy('createdAt', descending: true)
        .limit(40)
        .snapshots()
        .map((snap) {
      final active = snap.docs
          .map(StoryItem.fromDoc)
          .where((s) => !s.isExpired)
          .toList();
      return active.isEmpty ? fallbackStories : active;
    });
  }

  Future<void> createPost({
    required EnnvoUser user,
    required String text,
    required String type,
    List<String> mediaUrls = const [],
    String? thumbnailUrl,
    String category = 'Trending',
    String privacy = 'public',
    String? songTitle,
    String? songArtist,
    String? songUrl,
    String? bgColor,
    String? location,
    List<String> mentions = const [],
    String? feeling,
    bool allowComments = true,
    bool allowReposts = true,
    bool hideLikeCount = false,
    bool bigTextBold = false,
    bool bigTextItalic = false,
    String bigTextAlign = 'center',
    double bigTextScale = 1.0,
  }) async {
    if (user.isDemo) return;
    final cleanText = text.trim();
    if (cleanText.isEmpty && mediaUrls.isEmpty) {
      throw Exception('Write something or add a photo/video first');
    }

    await _db.collection('posts').add({
      'authorId': user.uid,
      'authorName': user.name,
      'authorUsername': user.username,
      'authorAvatar': user.avatar,
      'authorVerified': user.isVerified,
      'text': cleanText,
      'media': mediaUrls,
      if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
      'type': type,
      'category': category,
      'privacy': privacy,
      if (bgColor != null && bgColor.isNotEmpty) 'bgColor': bgColor,
      'songTitle': songTitle ?? 'Original audio - ${user.name}',
      'songArtist': songArtist ?? user.name,
      if (songUrl != null && songUrl.trim().isNotEmpty) 'songUrl': songUrl.trim(),
      if (location != null && location.trim().isNotEmpty) 'location': location.trim(),
      if (mentions.isNotEmpty) 'mentions': mentions,
      if (feeling != null && feeling.trim().isNotEmpty) 'feeling': feeling.trim(),
      'allowComments': allowComments,
      'allowReposts': allowReposts,
      'hideLikeCount': hideLikeCount,
      if (bigTextBold) 'bigTextBold': true,
      if (bigTextItalic) 'bigTextItalic': true,
      if (bigTextAlign != 'center') 'bigTextAlign': bigTextAlign,
      if (bigTextScale != 1.0) 'bigTextScale': bigTextScale,
      'likesCount': 0,
      'commentsCount': 0,
      'repostsCount': 0,
      'favoritesCount': 0,
      'viewsCount': 0,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await _db.collection('users').doc(user.uid).set({
      'postsCount': FieldValue.increment(1),
    }, SetOptions(merge: true));
  }

  Future<void> createStory({
    required EnnvoUser user,
    required String text,
    String mediaUrl = '',
    String bgColor = '#0A84FF',
    String? songTitle,
    String? songUrl,
    String? location,
    List<String> mentions = const [],
  }) async {
    if (user.isDemo) return;
    final cleanText = text.trim();
    if (cleanText.isEmpty && mediaUrl.trim().isEmpty) {
      throw Exception('Add a photo, video, or caption for your story');
    }
    final expires = DateTime.now().add(const Duration(hours: 24));
    await _db.collection('stories').add({
      'authorId': user.uid,
      'authorName': user.name,
      'authorAvatar': user.avatar,
      'authorVerified': user.isVerified,
      'mediaUrl': mediaUrl.trim(),
      'mediaType': mediaUrl.trim().isNotEmpty ? 'image' : 'text',
      'text': cleanText,
      'bgColor': bgColor,
      if (songTitle != null && songTitle.trim().isNotEmpty) 'songTitle': songTitle.trim(),
      if (songUrl != null && songUrl.trim().isNotEmpty) 'songUrl': songUrl.trim(),
      if (location != null && location.trim().isNotEmpty) 'location': location.trim(),
      if (mentions.isNotEmpty) 'mentions': mentions,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(expires),
    });
  }

  Future<void> deletePost({required String postId, required EnnvoUser user}) async {
    if (user.isDemo || postId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    await _db.collection('posts').doc(postId).delete();
  }
}
