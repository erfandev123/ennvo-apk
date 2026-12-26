import 'ennvo_security_service.dart';
import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../models/story_item.dart';
import '../utils/discovery_logic.dart';
import 'media_upload_service.dart';

class FeedService {
  FeedService._();
  static final FeedService instance = FeedService._();

  static const String _cachedFeedKey = 'ennvo_cached_feed_posts_v2';
  static const String _cachedStoriesKey = 'ennvo_cached_stories_v1';
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> clearSessionMemory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cachedFeedKey);
      await prefs.remove(_cachedStoriesKey);
    } catch (_) {}
  }

  static final List<ReelPost> fallbackFeedPosts = [
    ReelPost(
      id: 'demo-post-1',
      authorId: 'demo-creator-maya',
      authorName: 'Maya Lin',
      authorUsername: 'mayalin',
      authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      authorVerified: true,
      authorCreator: true,
      type: 'post',
      text: 'Morning sunlight & clean minimal architecture in downtown Dhaka. Love how peaceful the blue sky feels today #travel #dhaka #ennvo',
      media: ['https://images.unsplash.com/photo-1507525428034-b723cf961d3e?w=1600&auto=format&fit=crop'],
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
      media: [
        'https://images.unsplash.com/photo-1555066931-4365d14bab8c?w=1400&auto=format&fit=crop',
        'https://images.unsplash.com/photo-1498050108023-c5249f4df085?w=1400&auto=format&fit=crop',
      ],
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
      authorCreator: true,
      mediaUrl: 'https://images.unsplash.com/photo-1519681393784-d120267933ba?w=1200&auto=format&fit=crop',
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
      mediaUrl: 'https://images.unsplash.com/photo-1498050108023-c5249f4df085?w=1200&auto=format&fit=crop',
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

  Stream<List<ReelPost>> subscribeFeedPosts({int limitCount = 100}) {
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

  Future<List<ReelPost>> refreshFeedPosts({int limitCount = 100}) async {
    try {
      final snap = await _db
          .collection('posts')
          .orderBy('createdAt', descending: true)
          .limit(limitCount)
          .get()
          .timeout(const Duration(seconds: 4));
      final list = snap.docs
          .map(ReelPost.fromDoc)
          .where((p) => p.privacy != 'private' && p.type != 'reel')
          .toList();
      if (list.isNotEmpty) {
        await _saveCachedFeedPosts(list);
        return list;
      }
    } catch (_) {}
    return loadCachedFeedPosts();
  }

  Future<List<StoryItem>> loadCachedStories() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedStoriesKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List && decoded.isNotEmpty) {
        return decoded
            .whereType<Map>()
            .map((m) => StoryItem.fromMap(Map<String, dynamic>.from(m)))
            .where((s) => !s.isExpired)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _saveCachedStories(List<StoryItem> stories) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cachedStoriesKey,
        jsonEncode(stories.take(30).map((e) => e.toCacheMap()).toList()),
      );
    } catch (_) {}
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
      _saveCachedStories(active);
      return active;
    });
  }

  /// Fetches the top friend or recent comment to preview right under a feed post card (Facebook style).
  Future<ReelComment?> fetchPreviewComment({
    required String postId,
    Set<String> followingIds = const {},
  }) async {
    if (postId.isEmpty) return null;
    if (postId.startsWith('demo-')) {
      return ReelComment(
        id: 'preview-$postId',
        authorId: 'demo-creator-maya',
        authorName: 'Maya Lin',
        authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=180&auto=format&fit=crop',
        authorVerified: true,
        text: 'This looks super clean!',
        createdAt: DateTime.now().subtract(const Duration(minutes: 14)),
      );
    }
    try {
      final snap = await _db
          .collection('posts')
          .doc(postId)
          .collection('comments')
          .orderBy('createdAt', descending: true)
          .limit(8)
          .get()
          .timeout(const Duration(seconds: 4));
      if (snap.docs.isEmpty) return null;
      final list = snap.docs.map((d) => ReelComment.fromMap(d.data(), fallbackId: d.id)).toList();
      for (final c in list) {
        if (followingIds.contains(c.authorId)) return c;
      }
      return list.first;
    } catch (_) {
      return null;
    }
  }

  Future<String?> createPost({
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
    bool allowRemix = true,
    bool hideLikeCount = false,
    bool bigTextBold = false,
    bool bigTextItalic = false,
    String bigTextAlign = 'center',
    double bigTextScale = 1.0,
    double? mediaAspectRatio,
  }) async {
    if (user.isDemo) return null;
    final cleanText = text.trim();
    if (cleanText.isEmpty && mediaUrls.isEmpty) {
      throw Exception('Write something or add a photo/video first');
    }

    final resolvedCategory = autoCategorizeContent(
      text: cleanText,
      songTitle: songTitle ?? '',
      currentCategory: category,
    );

    final deepMeta = EnnvoSecurityService.instance.autoCategorize(
      title: songTitle ?? '',
      caption: cleanText,
      mediaType: type,
    );
    final docRef = await _db.collection('posts').add({
      'autoCategory': deepMeta.category,
      'autoTags': deepMeta.tags,
      'keywords': deepMeta.tags,
      'mediaKind': type,
      'analyzedAt': FieldValue.serverTimestamp(),
      'authorId': user.uid,
      'authorName': user.name,
      'authorUsername': user.username,
      'authorAvatar': user.avatar,
      'authorVerified': user.isVerified,
      'authorCeo': user.isCeo,
      'authorCreator': user.isCreator,
      'text': cleanText,
      'media': mediaUrls,
      if (thumbnailUrl != null && thumbnailUrl.isNotEmpty) 'thumbnailUrl': thumbnailUrl,
      if (mediaAspectRatio != null) 'mediaAspectRatio': mediaAspectRatio,
      'type': type,
      'category': resolvedCategory,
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
      'allowRemix': allowRemix,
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
    return docRef.id;
  }

  Future<String?> createStory({
    required EnnvoUser user,
    required String text,
    String mediaUrl = '',
    String mediaType = '',
    String? thumbnailUrl,
    String bgColor = '#0A84FF',
    String? songTitle,
    String? songArtist,
    String? songUrl,
    String? location,
    List<String> mentions = const [],
    bool allowRemix = true,
  }) async {
    if (user.isDemo) return null;
    final cleanText = text.trim();
    if (cleanText.isEmpty && mediaUrl.trim().isEmpty) {
      throw Exception('Add a photo, video, or caption for your story');
    }
    final expires = DateTime.now().add(const Duration(hours: 24));
    final cleanUrl = mediaUrl.trim();
    final resolvedType = mediaType.isNotEmpty
        ? mediaType
        : (cleanUrl.isEmpty
            ? 'text'
            : (cleanUrl.toLowerCase().contains('.mp4') || cleanUrl.toLowerCase().contains('.mov'))
                ? 'video'
                : 'image');

    final docRef = await _db.collection('stories').add({
      'authorId': user.uid,
      'authorName': user.name,
      'authorAvatar': user.avatar,
      'authorVerified': user.isVerified,
      'authorCeo': user.isCeo,
      'authorCreator': user.isCreator,
      'mediaUrl': cleanUrl,
      'mediaType': resolvedType,
      if (thumbnailUrl != null && thumbnailUrl.trim().isNotEmpty) 'thumbnailUrl': thumbnailUrl.trim(),
      'text': cleanText,
      'bgColor': bgColor,
      if (songTitle != null && songTitle.trim().isNotEmpty) 'songTitle': songTitle.trim(),
      if (songArtist != null && songArtist.trim().isNotEmpty) 'songArtist': songArtist.trim(),
      if (songUrl != null && songUrl.trim().isNotEmpty) 'songUrl': songUrl.trim(),
      if (location != null && location.trim().isNotEmpty) 'location': location.trim(),
      if (mentions.isNotEmpty) 'mentions': mentions,
      'allowRemix': allowRemix,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(expires),
    });
    return docRef.id;
  }

  Future<void> deleteStory({required String storyId, required EnnvoUser user}) async {
    if (user.isDemo || storyId.startsWith('demo-')) return;
    final docRef = _db.collection('stories').doc(storyId);
    final urlsToDelete = <String>[];
    try {
      final snap = await docRef.get();
      if (snap.exists) {
        final data = snap.data() ?? const <String, dynamic>{};
        final m = (data['mediaUrl'] ?? '').toString();
        final thumb = (data['thumbnailUrl'] ?? '').toString();
        if (m.startsWith('http')) urlsToDelete.add(m);
        if (thumb.startsWith('http')) urlsToDelete.add(thumb);
      }
    } catch (_) {}
    await docRef.delete();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedStoriesKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final filtered = decoded
              .whereType<Map>()
              .where((m) => (m['id'] ?? '').toString() != storyId)
              .toList();
          await prefs.setString(_cachedStoriesKey, jsonEncode(filtered));
        }
      }
    } catch (_) {}
    if (urlsToDelete.isNotEmpty) {
      await EnnvoMediaUploadService.instance.deleteMediaUrls(urlsToDelete);
    }
  }

  Future<void> deletePost({required String postId, required EnnvoUser user}) async {
    if (user.isDemo || postId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    final postRef = _db.collection('posts').doc(postId);
    final urlsToDelete = <String>[];
    String? authorId;
    try {
      final snap = await postRef.get();
      if (snap.exists) {
        final data = snap.data() ?? const <String, dynamic>{};
        authorId = data['authorId']?.toString();
        final rawMedia = data['media'];
        if (rawMedia is List) {
          for (final item in rawMedia) {
            final s = item?.toString() ?? '';
            if (s.startsWith('http')) urlsToDelete.add(s);
          }
        }
        final thumb = (data['thumbnailUrl'] ?? '').toString();
        if (thumb.startsWith('http')) urlsToDelete.add(thumb);
      }
    } catch (_) {}

    await postRef.delete();

    final targetAuthor = (authorId != null && authorId.isNotEmpty) ? authorId : user.uid;
    if (targetAuthor.isNotEmpty && !targetAuthor.startsWith('demo-')) {
      try {
        await _db.collection('users').doc(targetAuthor).set({
          'postsCount': FieldValue.increment(-1),
        }, SetOptions(merge: true));
      } catch (_) {}
    }

    if (urlsToDelete.isNotEmpty) {
      EnnvoMediaUploadService.instance.deleteMediaUrls(urlsToDelete);
    }
  }

  /// Idempotently records a story view under `stories/{storyId}/views/{viewer.uid}`
  /// and increments `viewsCount` only on the viewer's first view.
  Future<void> recordStoryView({
    required String storyId,
    required EnnvoUser viewer,
  }) async {
    if (viewer.isDemo || storyId.isEmpty || storyId.startsWith('demo-')) return;
    final viewRef = _db.collection('stories').doc(storyId).collection('views').doc(viewer.uid);
    try {
      final existing = await viewRef.get();
      if (existing.exists) return;
      await Future.wait([
        viewRef.set({
          'viewerId': viewer.uid,
          'name': viewer.name,
          'username': viewer.username,
          'avatar': viewer.avatar,
          'isVerified': viewer.isVerified,
          'viewedAt': FieldValue.serverTimestamp(),
        }),
        _db.collection('stories').doc(storyId).set({
          'viewsCount': FieldValue.increment(1),
        }, SetOptions(merge: true)),
      ]);
    } catch (_) {}
  }

  Stream<List<StoryViewEntry>> subscribeStoryViews(String storyId) {
    if (storyId.isEmpty || storyId.startsWith('demo-')) {
      return Stream.value(const <StoryViewEntry>[]);
    }
    return _db
        .collection('stories')
        .doc(storyId)
        .collection('views')
        .orderBy('viewedAt', descending: true)
        .limit(150)
        .snapshots()
        .map((snap) => snap.docs.map(StoryViewEntry.fromDoc).toList());
  }

  /// Saves a story comment/reply under `stories/{storyId}/comments` (shown on screen
  /// ONLY to the story owner) and notifies the owner via Activity + push gateway.
  Future<void> addStoryComment({
    required StoryItem story,
    required EnnvoUser author,
    required String text,
  }) async {
    final clean = text.trim();
    if (author.isDemo || story.id.isEmpty || story.id.startsWith('demo-') || clean.isEmpty) {
      return;
    }
    final commentsRef = _db.collection('stories').doc(story.id).collection('comments');
    await commentsRef.add({
      'authorId': author.uid,
      'authorName': author.name,
      'authorAvatar': author.avatar,
      'authorVerified': author.isVerified,
      'text': clean,
      'createdAt': FieldValue.serverTimestamp(),
    });

    if (story.authorId.isNotEmpty &&
        story.authorId != author.uid &&
        !story.authorId.startsWith('demo-')) {
      final previewMedia = (story.thumbnailUrl ?? '').trim().isNotEmpty
          ? story.thumbnailUrl!.trim()
          : story.mediaUrl.trim();
      unawaited(
        _db.collection('notifications').doc(story.authorId).collection('items').add({
          'actorId': author.uid,
          'actorName': author.name,
          'actorAvatar': author.avatar,
          'actorVerified': author.isVerified,
          'type': 'story_reply',
          'targetType': 'story',
          'postId': story.id,
          if (previewMedia.isNotEmpty) 'postMedia': previewMedia,
          'content': clean,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
    }
  }

  Stream<List<StoryCommentEntry>> subscribeStoryComments(String storyId) {
    if (storyId.isEmpty || storyId.startsWith('demo-')) {
      return Stream.value(const <StoryCommentEntry>[]);
    }
    return _db
        .collection('stories')
        .doc(storyId)
        .collection('comments')
        .orderBy('createdAt', descending: false)
        .limit(80)
        .snapshots()
        .map((snap) => snap.docs.map(StoryCommentEntry.fromDoc).toList());
  }

  /// Records/removes a story like properly (without spamming DM chats with blue hearts)
  /// and sends a real-time `story_like` activity notification + push alert.
  Future<void> toggleStoryLike({
    required StoryItem story,
    required EnnvoUser user,
    required bool currentlyLiked,
  }) async {
    if (user.isDemo || story.id.isEmpty || story.id.startsWith('demo-')) return;
    final likeRef = _db.collection('stories').doc(story.id).collection('likes').doc(user.uid);
    final storyRef = _db.collection('stories').doc(story.id);
    try {
      if (currentlyLiked) {
        await Future.wait([
          likeRef.delete(),
          storyRef.set({
            'likesCount': FieldValue.increment(-1),
          }, SetOptions(merge: true)),
        ]);
      } else {
        await Future.wait([
          likeRef.set({
            'userId': user.uid,
            'name': user.name,
            'avatar': user.avatar,
            'createdAt': FieldValue.serverTimestamp(),
          }),
          storyRef.set({
            'likesCount': FieldValue.increment(1),
          }, SetOptions(merge: true)),
        ]);

        if (story.authorId.isNotEmpty &&
            story.authorId != user.uid &&
            !story.authorId.startsWith('demo-')) {
          final previewMedia = (story.thumbnailUrl ?? '').trim().isNotEmpty
              ? story.thumbnailUrl!.trim()
              : story.mediaUrl.trim();
          unawaited(
            _db.collection('notifications').doc(story.authorId).collection('items').add({
              'actorId': user.uid,
              'actorName': user.name,
              'actorAvatar': user.avatar,
              'actorVerified': user.isVerified,
              'type': 'story_like',
              'targetType': 'story',
              'postId': story.id,
              if (previewMedia.isNotEmpty) 'postMedia': previewMedia,
              'content': 'liked your story',
              'isRead': false,
              'createdAt': FieldValue.serverTimestamp(),
            }),
          );
        }
      }
    } catch (_) {}
  }
}
