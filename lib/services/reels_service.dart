import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';

class ReelsService {
  ReelsService._();
  static final ReelsService instance = ReelsService._();

  static const String _cachedReelsKey = 'ennvo_cached_reels_v2';
  static const String _seenReelsKey = 'ennvo_seen_reels_v2';
  static const String _notInterestedKey = 'ennvo_not_interested_reels_v1';

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final Set<String> _viewedThisSession = <String>{};

  static final List<ReelPost> fallbackShowcaseReels = [
    ReelPost(
      id: 'showcase-reel-1',
      authorId: 'demo-creator-maya',
      authorName: 'Maya Lin',
      authorUsername: 'mayalin',
      authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      authorVerified: true,
      text: 'Golden hour skyline ride across downtown #travel #vibes #ennvo',
      media: ['https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4'],
      thumbnailUrl: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=600&auto=format&fit=crop',
      likesCount: 1420,
      commentsCount: 84,
      repostsCount: 39,
      favoritesCount: 210,
      viewsCount: 18500,
      songTitle: 'Aesthetic Sunset Beats',
      songArtist: 'Lofi Chillvibes',
      category: 'Lifestyle',
    ),
    ReelPost(
      id: 'showcase-reel-2',
      authorId: 'demo-creator-rafiul',
      authorName: 'Rafiul Islam',
      authorUsername: 'rafiul_dev',
      authorAvatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=200&auto=format&fit=crop',
      authorVerified: true,
      text: 'Super smooth 60fps mobile feed transitions built for Ennvo #tech #flutter',
      media: ['https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4'],
      thumbnailUrl: 'https://images.unsplash.com/photo-1518770660439-4636190af475?w=600&auto=format&fit=crop',
      likesCount: 980,
      commentsCount: 52,
      repostsCount: 24,
      favoritesCount: 145,
      viewsCount: 11200,
      songTitle: 'Midnight Highway Drive',
      songArtist: 'Synthwave Dreams',
      category: 'Tech',
    ),
    ReelPost(
      id: 'showcase-reel-3',
      authorId: 'demo-creator-zara',
      authorName: 'Zara Noor',
      authorUsername: 'zaranoor',
      authorAvatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=200&auto=format&fit=crop',
      authorVerified: false,
      text: 'Acoustic evening session with warm studio lights #music #live',
      media: ['https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerJoy.mp4'],
      thumbnailUrl: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=600&auto=format&fit=crop',
      likesCount: 2150,
      commentsCount: 130,
      repostsCount: 77,
      favoritesCount: 380,
      viewsCount: 29400,
      songTitle: 'Summer Breeze Acoustic',
      songArtist: 'Sunny Rhythms',
      category: 'Music',
    ),
  ];

  Future<List<ReelPost>> loadCachedReels() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedReelsKey);
      if (raw == null || raw.isEmpty) return fallbackShowcaseReels;
      final list = jsonDecode(raw);
      if (list is List && list.isNotEmpty) {
        return list
            .whereType<Map<String, dynamic>>()
            .map((m) => ReelPost.fromMap(m))
            .toList();
      }
    } catch (_) {}
    return fallbackShowcaseReels;
  }

  Future<void> saveCachedReels(List<ReelPost> reels) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = reels.take(30).map((r) => r.toCacheMap()).toList();
      await prefs.setString(_cachedReelsKey, jsonEncode(trimmed));
    } catch (_) {}
  }

  Future<Set<String>> getSeenReelIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_seenReelsKey);
      return list != null ? list.toSet() : <String>{};
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> markReelAsSeen(String reelId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = (prefs.getStringList(_seenReelsKey) ?? <String>[]).toSet();
      current.add(reelId);
      final bounded = current.toList();
      if (bounded.length > 250) {
        bounded.removeRange(0, bounded.length - 250);
      }
      await prefs.setStringList(_seenReelsKey, bounded);
    } catch (_) {}
  }

  Future<Set<String>> getNotInterestedIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_notInterestedKey) ?? <String>[]).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> markNotInterested(String reelId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = (prefs.getStringList(_notInterestedKey) ?? <String>[]).toSet();
      current.add(reelId);
      await prefs.setStringList(_notInterestedKey, current.toList());
    } catch (_) {}
  }

  Stream<List<ReelPost>> subscribeReels({int pageSize = 30}) {
    return _db
        .collection('posts')
        .where('type', isEqualTo: 'reel')
        .limit(pageSize * 2)
        .snapshots()
        .map((snap) {
      final parsed = snap.docs.map(ReelPost.fromDoc).where((r) => r.videoUrl.isNotEmpty).toList();
      if (parsed.isEmpty) {
        return fallbackShowcaseReels;
      }
      saveCachedReels(parsed);
      return parsed;
    });
  }

  Stream<Set<String>> subscribeFollowingIds(String userId) {
    if (userId.isEmpty || userId.startsWith('demo-')) {
      return Stream.value(<String>{});
    }
    return _db
        .collection('users')
        .doc(userId)
        .collection('following')
        .snapshots()
        .map((snap) => snap.docs.map((d) => d.id).toSet());
  }

  Future<({bool liked, bool saved, bool reposted, bool following})> fetchReelUserState({
    required String reelId,
    required String authorId,
    required String userId,
  }) async {
    if (userId.isEmpty || userId.startsWith('demo-') || reelId.startsWith('showcase-')) {
      return (liked: false, saved: false, reposted: false, following: false);
    }
    try {
      final results = await Future.wait<DocumentSnapshot<Map<String, dynamic>>?>([
        _db
            .collection('posts')
            .doc(reelId)
            .collection('likes')
            .doc(userId)
            .get()
            .then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d),
        _db
            .collection('users')
            .doc(userId)
            .collection('favorites')
            .doc(reelId)
            .get()
            .then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d),
        _db
            .collection('posts')
            .doc(reelId)
            .collection('reposts')
            .doc(userId)
            .get()
            .then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d),
        if (authorId.isNotEmpty && authorId != userId)
          _db
              .collection('users')
              .doc(userId)
              .collection('following')
              .doc(authorId)
              .get()
              .then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d)
        else
          Future<DocumentSnapshot<Map<String, dynamic>>?>.value(null),
      ]);
      return (
        liked: results[0]?.exists == true,
        saved: results[1]?.exists == true,
        reposted: results[2]?.exists == true,
        following: results[3]?.exists == true,
      );
    } catch (_) {
      return (liked: false, saved: false, reposted: false, following: false);
    }
  }

  Future<void> toggleLike({
    required String postId,
    required EnnvoUser user,
    required bool currentlyLiked,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-')) return;
    final likeRef = _db.collection('posts').doc(postId).collection('likes').doc(user.uid);
    final postRef = _db.collection('posts').doc(postId);
    if (currentlyLiked) {
      await likeRef.delete();
      await postRef.update({'likesCount': FieldValue.increment(-1)});
    } else {
      await likeRef.set({
        'createdAt': FieldValue.serverTimestamp(),
        'userId': user.uid,
        'userName': user.name,
        'userAvatar': user.avatar,
      });
      await postRef.update({'likesCount': FieldValue.increment(1)});
    }
  }

  Future<void> toggleSave({
    required String postId,
    required EnnvoUser user,
    required bool currentlySaved,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-')) return;
    final favRef = _db.collection('users').doc(user.uid).collection('favorites').doc(postId);
    final postRef = _db.collection('posts').doc(postId);
    if (currentlySaved) {
      await favRef.delete();
      await postRef.update({'favoritesCount': FieldValue.increment(-1)});
    } else {
      await favRef.set({'createdAt': FieldValue.serverTimestamp()});
      await postRef.update({'favoritesCount': FieldValue.increment(1)});
    }
  }

  Future<void> toggleRepost({
    required String postId,
    required EnnvoUser user,
    required bool currentlyReposted,
    String? note,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-')) return;
    final repostRef = _db.collection('posts').doc(postId).collection('reposts').doc(user.uid);
    final userRepostRef = _db.collection('users').doc(user.uid).collection('reposts').doc(postId);
    final postRef = _db.collection('posts').doc(postId);

    if (currentlyReposted && note == null) {
      await repostRef.delete();
      await userRepostRef.delete();
      await postRef.update({'repostsCount': FieldValue.increment(-1)});
    } else {
      final payload = {
        'createdAt': FieldValue.serverTimestamp(),
        'userId': user.uid,
        'userName': user.name,
        'userAvatar': user.avatar,
        'text': (note ?? '').trim(),
      };
      await repostRef.set(payload);
      await userRepostRef.set(payload);
      if (!currentlyReposted) {
        await postRef.update({'repostsCount': FieldValue.increment(1)});
      }
    }
  }

  Future<void> toggleFollow({
    required EnnvoUser currentUser,
    required String targetUserId,
    required String targetName,
    required String targetAvatar,
    required bool currentlyFollowing,
  }) async {
    if (currentUser.isDemo || targetUserId.isEmpty || currentUser.uid == targetUserId) return;
    final followingRef = _db.collection('users').doc(currentUser.uid).collection('following').doc(targetUserId);
    final followerRef = _db.collection('users').doc(targetUserId).collection('followers').doc(currentUser.uid);
    final meRef = _db.collection('users').doc(currentUser.uid);
    final themRef = _db.collection('users').doc(targetUserId);

    if (currentlyFollowing) {
      await followingRef.delete();
      await followerRef.delete();
      await meRef.set({'followingCount': FieldValue.increment(-1)}, SetOptions(merge: true));
      await themRef.set({'followersCount': FieldValue.increment(-1)}, SetOptions(merge: true));
    } else {
      await followingRef.set({
        'createdAt': FieldValue.serverTimestamp(),
        'name': targetName,
        'avatar': targetAvatar,
      });
      await followerRef.set({
        'createdAt': FieldValue.serverTimestamp(),
        'name': currentUser.name,
        'avatar': currentUser.avatar,
      });
      await meRef.set({'followingCount': FieldValue.increment(1)}, SetOptions(merge: true));
      await themRef.set({'followersCount': FieldValue.increment(1)}, SetOptions(merge: true));
    }
  }

  Stream<List<ReelComment>> subscribeComments(String postId) {
    if (postId.startsWith('showcase-')) {
      return Stream.value([
        ReelComment(
          id: 'demo-c1',
          authorId: 'demo-creator-maya',
          authorName: 'Maya Lin',
          authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=150&auto=format&fit=crop',
          text: 'Super smooth playback and blue theme!',
          likesCount: 14,
          createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
        ),
        ReelComment(
          id: 'demo-c2',
          authorId: 'demo-creator-rafiul',
          authorName: 'Rafiul Islam',
          authorAvatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=150&auto=format&fit=crop',
          text: 'Love how instant everything feels on Android.',
          likesCount: 8,
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      ]);
    }
    return _db
        .collection('posts')
        .doc(postId)
        .collection('comments')
        .orderBy('createdAt', descending: true)
        .limit(80)
        .snapshots()
        .map((snap) => snap.docs.map((d) => ReelComment.fromMap(d.data(), fallbackId: d.id)).toList());
  }

  Future<void> addComment({
    required String postId,
    required EnnvoUser user,
    required String text,
    String? parentId,
    String? replyToName,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-')) return;
    final clean = text.trim();
    if (clean.isEmpty) return;

    await _db.collection('posts').doc(postId).collection('comments').add({
      'authorId': user.uid,
      'authorName': user.name,
      'authorAvatar': user.avatar,
      'text': clean,
      'likesCount': 0,
      'parentId': parentId,
      if (replyToName != null) 'replyToName': replyToName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await _db.collection('posts').doc(postId).update({
      'commentsCount': FieldValue.increment(1),
    });
  }

  Future<void> toggleCommentLike({
    required String postId,
    required String commentId,
    required String userId,
  }) async {
    if (userId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    final likeRef = _db
        .collection('posts')
        .doc(postId)
        .collection('comments')
        .doc(commentId)
        .collection('likes')
        .doc(userId);
    final commentRef = _db.collection('posts').doc(postId).collection('comments').doc(commentId);
    final snap = await likeRef.get();
    if (snap.exists) {
      await likeRef.delete();
      await commentRef.update({'likesCount': FieldValue.increment(-1)});
    } else {
      await likeRef.set({'createdAt': FieldValue.serverTimestamp()});
      await commentRef.update({'likesCount': FieldValue.increment(1)});
    }
  }

  Future<void> editComment({
    required String postId,
    required String commentId,
    required String newText,
  }) async {
    final clean = newText.trim();
    if (clean.isEmpty || postId.startsWith('showcase-') || commentId.startsWith('local_')) return;
    await _db
        .collection('posts')
        .doc(postId)
        .collection('comments')
        .doc(commentId)
        .update({'text': clean, 'editedAt': FieldValue.serverTimestamp()});
  }

  Future<void> deleteComment({
    required String postId,
    required String commentId,
  }) async {
    if (postId.startsWith('showcase-') || commentId.startsWith('local_')) return;
    await _db.collection('posts').doc(postId).collection('comments').doc(commentId).delete();
    await _db.collection('posts').doc(postId).update({'commentsCount': FieldValue.increment(-1)});
  }

  Future<void> reportComment({
    required String postId,
    required String commentId,
    required String reporterId,
    required String reason,
  }) async {
    if (reporterId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    await _db.collection('reports').add({
      'postId': postId,
      'commentId': commentId,
      'reporterId': reporterId,
      'reason': reason,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<({List<ReelInteractionActor> likes, List<ReelInteractionActor> reposts})> fetchReelInteractions(
    String postId,
  ) async {
    if (postId.startsWith('showcase-')) {
      return (
        likes: const [
          ReelInteractionActor(
            uid: 'demo-creator-maya',
            name: 'Maya Lin',
            avatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=180&auto=format&fit=crop',
            type: 'like',
          ),
          ReelInteractionActor(
            uid: 'demo-creator-rafiul',
            name: 'Rafiul Islam',
            avatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=180&auto=format&fit=crop',
            type: 'like',
          ),
          ReelInteractionActor(
            uid: 'demo-creator-zara',
            name: 'Zara Noor',
            avatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=180&auto=format&fit=crop',
            type: 'like',
          ),
        ],
        reposts: const [
          ReelInteractionActor(
            uid: 'demo-creator-rafiul',
            name: 'Rafiul Islam',
            avatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=180&auto=format&fit=crop',
            type: 'repost',
          ),
        ],
      );
    }

    try {
      final results = await Future.wait([
        _db.collection('posts').doc(postId).collection('likes').limit(30).get(),
        _db.collection('posts').doc(postId).collection('reposts').limit(30).get(),
      ]);
      final likes = results[0].docs.map((d) {
        final m = d.data();
        return ReelInteractionActor(
          uid: (m['userId'] ?? d.id).toString(),
          name: (m['userName'] ?? 'Friend').toString(),
          avatar: (m['userAvatar'] ?? '').toString(),
          type: 'like',
        );
      }).toList();
      final reposts = results[1].docs.map((d) {
        final m = d.data();
        return ReelInteractionActor(
          uid: (m['userId'] ?? d.id).toString(),
          name: (m['userName'] ?? 'Friend').toString(),
          avatar: (m['userAvatar'] ?? '').toString(),
          type: 'repost',
        );
      }).toList();
      return (likes: likes, reposts: reposts);
    } catch (_) {
      return (likes: const <ReelInteractionActor>[], reposts: const <ReelInteractionActor>[]);
    }
  }

  Future<void> incrementViewCount(String postId, String userId) async {
    if (userId.isEmpty || userId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    final key = '${postId}_$userId';
    if (_viewedThisSession.contains(key)) return;
    _viewedThisSession.add(key);

    try {
      final viewRef = _db.collection('posts').doc(postId).collection('views').doc(userId);
      final snap = await viewRef.get();
      if (!snap.exists) {
        await viewRef.set({'createdAt': FieldValue.serverTimestamp(), 'userId': userId});
        await _db.collection('posts').doc(postId).update({'viewsCount': FieldValue.increment(1)});
      }
    } catch (_) {}
  }
}

class ReelInteractionActor {
  final String uid;
  final String name;
  final String avatar;
  final String type; // 'like' | 'repost'

  const ReelInteractionActor({
    required this.uid,
    required this.name,
    required this.avatar,
    required this.type,
  });
}
