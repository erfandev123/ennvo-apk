import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../utils/discovery_logic.dart';
import 'user_service.dart';

class ReelsService {
  ReelsService._();
  static final ReelsService instance = ReelsService._();

  static const String _cachedReelsKey = 'ennvo_cached_reels_v2';
  static const String _seenReelsKey = 'ennvo_seen_reels_v2';
  static const String _notInterestedKey = 'ennvo_not_interested_reels_v1';
  static const String _moodWeightsKey = 'ennvo_mood_weights_v1';
  static const String _suppressedAuthorsKey = 'ennvo_suppressed_authors_v1';
  static const String _suppressedCatsKey = 'ennvo_suppressed_cats_v1';

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final Set<String> _viewedThisSession = <String>{};

  void clearSessionMemory() {
    _viewedThisSession.clear();
  }

  static final List<ReelPost> fallbackShowcaseReels = [
    ReelPost(
      id: 'showcase-reel-1',
      authorId: 'demo-creator-maya',
      authorName: 'Maya Lin',
      authorUsername: 'mayalin',
      authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      authorVerified: true,
      authorCreator: true,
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

  Future<ReelPost?> fetchPostById(String postId) async {
    if (postId.isEmpty) return null;
    for (final s in fallbackShowcaseReels) {
      if (s.id == postId) return s;
    }
    try {
      final doc = await _db.collection('posts').doc(postId).get();
      if (!doc.exists) return null;
      return ReelPost.fromDoc(doc);
    } catch (_) {
      return null;
    }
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

  /// Loads persisted mood weights & suppressed creators/categories for Reels recommendation engine.
  Future<({
    Map<String, double> moodWeights,
    Set<String> suppressedAuthors,
    Set<String> suppressedCategories,
  })> loadMoodProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawMap = prefs.getString(_moodWeightsKey);
      final weights = <String, double>{};
      if (rawMap != null && rawMap.isNotEmpty) {
        final decoded = jsonDecode(rawMap);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) weights[k.toString()] = v.toDouble();
          });
        }
      }
      final sAuthors = (prefs.getStringList(_suppressedAuthorsKey) ?? const <String>[]).toSet();
      final sCats = (prefs.getStringList(_suppressedCatsKey) ?? const <String>[]).toSet();
      return (
        moodWeights: weights,
        suppressedAuthors: sAuthors,
        suppressedCategories: sCats,
      );
    } catch (_) {
      return (
        moodWeights: <String, double>{},
        suppressedAuthors: <String>{},
        suppressedCategories: <String>{},
      );
    }
  }

  Future<Map<String, double>> recordMoodSignal({
    required ReelPost reel,
    required double delta,
  }) async {
    try {
      final profile = await loadMoodProfile();
      final updated = applyMoodSignalUpdate(profile.moodWeights, reel: reel, delta: delta);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_moodWeightsKey, jsonEncode(updated));
      return updated;
    } catch (_) {
      return const {};
    }
  }

  Future<void> recordNotInterestedContext(ReelPost reel) async {
    await markNotInterested(reel.id);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (reel.authorId.isNotEmpty) {
        final authors = (prefs.getStringList(_suppressedAuthorsKey) ?? <String>[]).toSet();
        authors.add(reel.authorId);
        await prefs.setStringList(_suppressedAuthorsKey, authors.toList());
      }
      final rawCat = (reel.category ?? '').trim().toLowerCase();
      if (rawCat.isNotEmpty) {
        final cats = (prefs.getStringList(_suppressedCatsKey) ?? <String>[]).toSet();
        cats.add(rawCat);
        await prefs.setStringList(_suppressedCatsKey, cats.toList());
      }
      await recordMoodSignal(reel: reel, delta: -2.0);
    } catch (_) {}
  }

  Future<List<ReelPost>> fetchFreshReels({int pageSize = 50}) async {
    try {
      final snap = await _db
          .collection('posts')
          .where('type', isEqualTo: 'reel')
          .limit(pageSize * 2)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 7));
      final parsed = snap.docs.map(ReelPost.fromDoc).where((r) => r.videoUrl.isNotEmpty).toList();
      if (parsed.isNotEmpty) {
        unawaited(saveCachedReels(parsed));
        return parsed;
      }
    } catch (_) {}
    return fallbackShowcaseReels;
  }

  String? _extractPhotoLabId(String postId) {
    if (postId.startsWith('pl_post_')) return postId.substring('pl_post_'.length);
    if (postId.startsWith('curated_post_')) return postId.substring('curated_post_'.length);
    return null;
  }

  Stream<List<ReelPost>> subscribeReels({int pageSize = 40}) {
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

  Future<bool> isFollowing({
    required String currentUserId,
    required String targetUserId,
  }) async {
    if (currentUserId.isEmpty ||
        targetUserId.isEmpty ||
        currentUserId.startsWith('demo-') ||
        targetUserId.startsWith('demo-')) {
      return false;
    }
    try {
      final doc = await _db
          .collection('users')
          .doc(currentUserId)
          .collection('following')
          .doc(targetUserId)
          .get()
          .timeout(const Duration(seconds: 4));
      return doc.exists;
    } catch (_) {
      return false;
    }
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
        _db.collection('posts').doc(reelId).collection('likes').doc(userId).get().then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d),
        _db.collection('users').doc(userId).collection('favorites').doc(reelId).get().then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d),
        _db.collection('posts').doc(reelId).collection('reposts').doc(userId).get().then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d),
        if (authorId.isNotEmpty && authorId != userId)
          _db.collection('users').doc(userId).collection('following').doc(authorId).get().then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d)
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

  Future<void> _emitActivityNotification({
    String? recipientUid,
    required EnnvoUser actor,
    required String type,
    String targetType = 'post',
    String? postId,
    String? postMedia,
    String? targetId,
    String? commentId,
    String? parentId,
    String content = '',
    String? docId,
  }) async {
    if (actor.isDemo || actor.uid.isEmpty) return;
    if (postId != null && (postId.startsWith('showcase-') || postId.startsWith('demo-'))) return;
    try {
      var targetOwner = (recipientUid ?? '').trim();
      var media = (postMedia ?? '').trim();
      var resolvedTargetType = targetType;

      if ((targetOwner.isEmpty || media.isEmpty) && postId != null && postId.isNotEmpty) {
        final pDoc = await _db.collection('posts').doc(postId).get();
        if (pDoc.exists) {
          final p = ReelPost.fromDoc(pDoc);
          if (targetOwner.isEmpty) targetOwner = p.authorId;
          if (media.isEmpty) {
            media = p.thumbnailUrl ?? (p.media.isNotEmpty ? p.media.first : '');
          }
          if (resolvedTargetType == 'post' && p.type == 'reel') {
            resolvedTargetType = 'reel';
          }
        }
      }

      if (targetOwner.isEmpty || targetOwner == actor.uid || targetOwner.startsWith('demo-')) return;

      final notifCol = _db.collection('notifications').doc(targetOwner).collection('items');
      final notifPayload = <String, dynamic>{
        'type': type,
        'targetType': resolvedTargetType,
        'actorId': actor.uid,
        'actorName': actor.name,
        'actorAvatar': actor.avatar,
        'content': content.trim(),
        if (postId != null && postId.isNotEmpty) 'postId': postId,
        if (media.isNotEmpty) 'postMedia': media,
        if (targetId != null && targetId.isNotEmpty) 'targetId': targetId,
        if (commentId != null && commentId.isNotEmpty) 'commentId': commentId,
        if (parentId != null && parentId.isNotEmpty) 'parentId': parentId,
        'isRead': false,
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (docId != null && docId.isNotEmpty) {
        await notifCol.doc(docId).set(notifPayload);
      } else {
        await notifCol.add(notifPayload);
      }
    } catch (_) {}
  }

  Future<void> _deleteActivityNotification({
    required String postId,
    required String docId,
  }) async {
    try {
      final pDoc = await _db.collection('posts').doc(postId).get();
      final ownerId = (pDoc.data()?['authorId'] ?? '').toString();
      if (ownerId.isEmpty || ownerId.startsWith('demo-')) return;
      await _db
          .collection('notifications')
          .doc(ownerId)
          .collection('items')
          .doc(docId)
          .delete();
    } catch (_) {}
  }

  /// Atomic 1-account = 1-like transaction preventing double counts & cleaning up Activity on unlike.
  Future<void> toggleLike({
    required String postId,
    required EnnvoUser user,
    required bool currentlyLiked,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-')) return;
    final plId = _extractPhotoLabId(postId);
    if (plId != null && plId.isNotEmpty) {
      final statsRef = _db.collection('photoLabStats').doc(plId);
      final plLikeRef = statsRef.collection('likes').doc(user.uid);
      if (currentlyLiked) {
        await plLikeRef.delete();
        await statsRef.set({'likesCount': FieldValue.increment(-1)}, SetOptions(merge: true));
      } else {
        await plLikeRef.set({
          'uid': user.uid,
          'name': user.name,
          'createdAt': FieldValue.serverTimestamp(),
        });
        await statsRef.set({'likesCount': FieldValue.increment(1)}, SetOptions(merge: true));
      }
      return;
    }
    final likeRef = _db.collection('posts').doc(postId).collection('likes').doc(user.uid);
    final postRef = _db.collection('posts').doc(postId);
    final notifId = 'like_${postId}_${user.uid}';
    bool changed = false;

    await _db.runTransaction((tx) async {
      final likeSnap = await tx.get(likeRef);
      final postSnap = await tx.get(postRef);
      if (!postSnap.exists) return;
      final currentCount = ((postSnap.data()?['likesCount']) as num?)?.toInt() ?? 0;

      if (currentlyLiked) {
        if (likeSnap.exists) {
          tx.delete(likeRef);
          tx.update(postRef, {'likesCount': currentCount > 0 ? currentCount - 1 : 0});
          changed = true;
        }
      } else {
        if (!likeSnap.exists) {
          tx.set(likeRef, {
            'createdAt': FieldValue.serverTimestamp(),
            'userId': user.uid,
            'userName': user.name,
            'userAvatar': user.avatar,
          });
          tx.update(postRef, {'likesCount': currentCount + 1});
          changed = true;
        }
      }
    });

    if (!changed) return;
    if (currentlyLiked) {
      unawaited(_deleteActivityNotification(postId: postId, docId: notifId));
    } else {
      unawaited(
        _emitActivityNotification(
          actor: user,
          type: 'like',
          postId: postId,
          docId: notifId,
        ),
      );
    }
  }

  /// Atomic 1-account = 1-favorite transaction preventing double counts & cleaning up Activity on unsave.
  Future<void> toggleSave({
    required String postId,
    required EnnvoUser user,
    required bool currentlySaved,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-')) return;
    final plId = _extractPhotoLabId(postId);
    if (plId != null && plId.isNotEmpty) {
      final favRef = _db.collection('users').doc(user.uid).collection('favorites').doc(postId);
      final statsRef = _db.collection('photoLabStats').doc(plId);
      if (currentlySaved) {
        await favRef.delete();
        await statsRef.set({'favoritesCount': FieldValue.increment(-1)}, SetOptions(merge: true));
      } else {
        await favRef.set({'createdAt': FieldValue.serverTimestamp()});
        await statsRef.set({'favoritesCount': FieldValue.increment(1)}, SetOptions(merge: true));
      }
      return;
    }
    final favRef = _db.collection('users').doc(user.uid).collection('favorites').doc(postId);
    final postRef = _db.collection('posts').doc(postId);
    final notifId = 'save_${postId}_${user.uid}';
    bool changed = false;

    await _db.runTransaction((tx) async {
      final favSnap = await tx.get(favRef);
      final postSnap = await tx.get(postRef);
      if (!postSnap.exists) return;
      final currentCount = ((postSnap.data()?['favoritesCount']) as num?)?.toInt() ?? 0;

      if (currentlySaved) {
        if (favSnap.exists) {
          tx.delete(favRef);
          tx.update(postRef, {'favoritesCount': currentCount > 0 ? currentCount - 1 : 0});
          changed = true;
        }
      } else {
        if (!favSnap.exists) {
          tx.set(favRef, {'createdAt': FieldValue.serverTimestamp()});
          tx.update(postRef, {'favoritesCount': currentCount + 1});
          changed = true;
        }
      }
    });

    if (!changed) return;
    if (currentlySaved) {
      unawaited(_deleteActivityNotification(postId: postId, docId: notifId));
    } else {
      unawaited(
        _emitActivityNotification(
          actor: user,
          type: 'save',
          postId: postId,
          docId: notifId,
        ),
      );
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
      try {
        await postRef.update({'repostsCount': FieldValue.increment(-1)});
      } catch (_) {}
    } else {
      final cleanNote = (note ?? '').trim();
      final payload = {
        'createdAt': FieldValue.serverTimestamp(),
        'userId': user.uid,
        'userName': user.name,
        'userAvatar': user.avatar,
        'text': cleanNote,
      };
      await repostRef.set(payload);
      await userRepostRef.set(payload);
      if (!currentlyReposted) {
        try {
          await postRef.update({'repostsCount': FieldValue.increment(1)});
        } catch (_) {}
        unawaited(
          _emitActivityNotification(
            actor: user,
            type: 'repost',
            postId: postId,
            content: cleanNote,
          ),
        );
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
      unawaited(
        _emitActivityNotification(
          recipientUid: targetUserId,
          actor: currentUser,
          type: 'follow',
          targetType: 'profile',
          content: 'started following you',
        ),
      );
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
          authorVerified: true,
          authorCreator: true,
          text: 'Super smooth playback and blue theme!',
          likesCount: 14,
          createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
        ),
        ReelComment(
          id: 'demo-c2',
          authorId: 'demo-creator-rafiul',
          authorName: 'Rafiul Islam',
          authorAvatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=150&auto=format&fit=crop',
          authorVerified: true,
          text: 'Love how instant everything feels on Android.',
          likesCount: 8,
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      ]);
    }
    final plId = _extractPhotoLabId(postId);
    if (plId != null && plId.isNotEmpty) {
      return _db
          .collection('photoLabStats')
          .doc(plId)
          .collection('comments')
          .orderBy('createdAt', descending: true)
          .limit(80)
          .snapshots()
          .map((snap) => snap.docs.map((d) => ReelComment.fromMap(d.data(), fallbackId: d.id)).toList());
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
    String mediaType = 'text',
    String? mediaUrl,
    String? stickerType,
    int? audioDurationSec,
    String? bigEmoji,
    String? parentId,
    String? replyToName,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-')) return;
    final clean = text.trim();
    if (clean.isEmpty && mediaUrl == null && bigEmoji == null) return;

    final plId = _extractPhotoLabId(postId);
    if (plId != null && plId.isNotEmpty) {
      final statsRef = _db.collection('photoLabStats').doc(plId);
      await statsRef.collection('comments').add({
        'authorId': user.uid,
        'authorName': user.name,
        'authorAvatar': user.avatar,
        'authorVerified': user.isVerified,
        'text': clean,
        'mediaType': mediaType,
        if (mediaUrl != null) 'mediaUrl': mediaUrl,
        if (bigEmoji != null) 'bigEmoji': bigEmoji,
        'likesCount': 0,
        'parentId': parentId,
        if (replyToName != null) 'replyToName': replyToName,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await statsRef.set({'commentsCount': FieldValue.increment(1)}, SetOptions(merge: true));
      return;
    }

    final addedRef = await _db.collection('posts').doc(postId).collection('comments').add({
      'authorId': user.uid,
      'authorName': user.name,
      'authorAvatar': user.avatar,
      'authorVerified': user.isVerified,
      'authorCeo': user.isCeo,
      'authorCreator': user.isCreator,
      'text': clean,
      'mediaType': mediaType,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (mediaType == 'image' && mediaUrl != null) 'imageUrl': mediaUrl,
      if (mediaType == 'gif' && mediaUrl != null) 'gifUrl': mediaUrl,
      if (mediaType == 'sticker' && mediaUrl != null) 'stickerUrl': mediaUrl,
      if (mediaType == 'audio' && mediaUrl != null) 'audioUrl': mediaUrl,
      if (stickerType != null) 'stickerType': stickerType,
      if (audioDurationSec != null) 'audioDurationSec': audioDurationSec,
      if (bigEmoji != null) 'bigEmoji': bigEmoji,
      'likesCount': 0,
      'parentId': parentId,
      if (replyToName != null) 'replyToName': replyToName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    try {
      await _db.collection('posts').doc(postId).update({
        'commentsCount': FieldValue.increment(1),
      });
    } catch (_) {}

    final preview = clean.isNotEmpty ? clean : 'Sent a $mediaType';
    unawaited(() async {
      // Notify post owner for top-level comment, or parent comment author + post owner for replies
      if (parentId != null && parentId.isNotEmpty) {
        try {
          final parentSnap = await _db
              .collection('posts')
              .doc(postId)
              .collection('comments')
              .doc(parentId)
              .get();
          final parentAuthor = parentSnap.data()?['authorId']?.toString();
          await _emitActivityNotification(
            recipientUid: parentAuthor,
            actor: user,
            type: 'comment_reply',
            targetType: 'comment',
            postId: postId,
            targetId: addedRef.id,
            commentId: addedRef.id,
            parentId: parentId,
            content: preview,
          );
        } catch (_) {}
      } else {
        await _emitActivityNotification(
          actor: user,
          type: 'comment',
          postId: postId,
          targetId: addedRef.id,
          commentId: addedRef.id,
          content: preview,
          docId: 'comment_${postId}_${addedRef.id}',
        );
      }

      // Notify @mentioned handles inside comment
      final handles = extractMentionHandles(clean);
      for (final h in handles.take(5)) {
        final mentioned = await UserService.instance.fetchUserByUsername(h);
        if (mentioned != null && mentioned.uid != user.uid) {
          await _emitActivityNotification(
            recipientUid: mentioned.uid,
            actor: user,
            type: 'comment_mention',
            targetType: 'comment',
            postId: postId,
            targetId: addedRef.id,
            commentId: addedRef.id,
            parentId: parentId,
            content: preview,
          );
        }
      }
    }());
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
      try {
        await commentRef.update({'likesCount': FieldValue.increment(-1)});
      } catch (_) {}
    } else {
      await likeRef.set({'createdAt': FieldValue.serverTimestamp()});
      try {
        await commentRef.update({'likesCount': FieldValue.increment(1)});
      } catch (_) {}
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
    try {
      await _db.collection('posts').doc(postId).update({'commentsCount': FieldValue.increment(-1)});
    } catch (_) {}
    unawaited(
      _deleteActivityNotification(
        postId: postId,
        docId: 'comment_${postId}_$commentId',
      ),
    );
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
    String postId, {
    String? currentUserId,
  }) async {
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
            note: 'This edit hits different at night!',
            likesCount: 6,
            repliesCount: 1,
          ),
          ReelInteractionActor(
            uid: 'demo-creator-zara',
            name: 'Zara Noor',
            avatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=180&auto=format&fit=crop',
            type: 'repost',
            note: 'Saving this sound right now',
            likesCount: 4,
            repliesCount: 0,
          ),
        ],
      );
    }

    try {
      final results = await Future.wait([
        _db.collection('posts').doc(postId).collection('likes').limit(40).get(),
        _db.collection('posts').doc(postId).collection('reposts').limit(40).get(),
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

      final reposts = <ReelInteractionActor>[];
      for (final d in results[1].docs) {
        final m = d.data();
        bool likedByMe = false;
        if (currentUserId != null &&
            currentUserId.isNotEmpty &&
            !currentUserId.startsWith('demo-')) {
          try {
            final myLike = await d.reference.collection('likes').doc(currentUserId).get();
            likedByMe = myLike.exists;
          } catch (_) {}
        }
        reposts.add(
          ReelInteractionActor(
            uid: (m['userId'] ?? d.id).toString(),
            name: (m['userName'] ?? 'Friend').toString(),
            avatar: (m['userAvatar'] ?? '').toString(),
            type: 'repost',
            note: (m['text'] ?? m['note'] ?? '').toString(),
            likesCount: (m['likesCount'] as num?)?.toInt() ?? 0,
            likedByMe: likedByMe,
            repliesCount: (m['repliesCount'] as num?)?.toInt() ?? 0,
          ),
        );
      }
      return (likes: likes, reposts: reposts);
    } catch (_) {
      return (likes: const <ReelInteractionActor>[], reposts: const <ReelInteractionActor>[]);
    }
  }

  Future<void> toggleRepostLike({
    required String postId,
    required String repostOwnerId,
    required EnnvoUser user,
    required bool currentlyLiked,
  }) async {
    if (user.isDemo || postId.startsWith('showcase-') || repostOwnerId.startsWith('demo-')) {
      return;
    }
    final repostRef = _db.collection('posts').doc(postId).collection('reposts').doc(repostOwnerId);
    final likeRef = repostRef.collection('likes').doc(user.uid);
    if (currentlyLiked) {
      await likeRef.delete();
      try {
        await repostRef.set({'likesCount': FieldValue.increment(-1)}, SetOptions(merge: true));
      } catch (_) {}
    } else {
      await likeRef.set({'createdAt': FieldValue.serverTimestamp(), 'userId': user.uid});
      try {
        await repostRef.set({'likesCount': FieldValue.increment(1)}, SetOptions(merge: true));
      } catch (_) {}
      unawaited(
        _emitActivityNotification(
          recipientUid: repostOwnerId,
          actor: user,
          type: 'repost_like',
          targetType: 'repost',
          postId: postId,
        ),
      );
    }
  }

  Stream<List<ReelRepostReply>> subscribeRepostReplies(String postId, String repostOwnerId) {
    if (postId.startsWith('showcase-') || repostOwnerId.startsWith('demo-')) {
      if (repostOwnerId == 'demo-creator-rafiul') {
        return Stream.value([
          ReelRepostReply(
            id: 'demo-rr-1',
            authorId: 'demo-creator-maya',
            authorName: 'Maya Lin',
            authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=180&auto=format&fit=crop',
            text: 'Agreed 100%, the blue tones look unreal!',
            createdAt: DateTime.now().subtract(const Duration(minutes: 9)),
          ),
        ]);
      }
      return Stream.value(const []);
    }
    return _db
        .collection('posts')
        .doc(postId)
        .collection('reposts')
        .doc(repostOwnerId)
        .collection('replies')
        .orderBy('createdAt', descending: false)
        .limit(40)
        .snapshots()
        .map((snap) => snap.docs.map((d) => ReelRepostReply.fromMap(d.data(), fallbackId: d.id)).toList());
  }

  Future<void> addRepostReply({
    required String postId,
    required String repostOwnerId,
    required EnnvoUser user,
    required String text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty || user.isDemo || postId.startsWith('showcase-')) return;
    final repostRef = _db.collection('posts').doc(postId).collection('reposts').doc(repostOwnerId);
    final added = await repostRef.collection('replies').add({
      'authorId': user.uid,
      'authorName': user.name,
      'authorAvatar': user.avatar,
      'text': clean,
      'createdAt': FieldValue.serverTimestamp(),
    });
    try {
      await repostRef.set({'repliesCount': FieldValue.increment(1)}, SetOptions(merge: true));
    } catch (_) {}
    unawaited(
      _emitActivityNotification(
        recipientUid: repostOwnerId,
        actor: user,
        type: 'repost_reply',
        targetType: 'repost',
        postId: postId,
        targetId: added.id,
        content: clean,
      ),
    );
  }

  Future<void> editRepostReply({
    required String postId,
    required String repostOwnerId,
    required String replyId,
    required String newText,
  }) async {
    final clean = newText.trim();
    if (clean.isEmpty || postId.startsWith('showcase-') || replyId.startsWith('demo-')) return;
    await _db
        .collection('posts')
        .doc(postId)
        .collection('reposts')
        .doc(repostOwnerId)
        .collection('replies')
        .doc(replyId)
        .update({'text': clean, 'editedAt': FieldValue.serverTimestamp()});
  }

  Future<void> deleteRepostReply({
    required String postId,
    required String repostOwnerId,
    required String replyId,
  }) async {
    if (postId.startsWith('showcase-') || replyId.startsWith('demo-')) return;
    final repostRef = _db.collection('posts').doc(postId).collection('reposts').doc(repostOwnerId);
    await repostRef.collection('replies').doc(replyId).delete();
    await repostRef.set({'repliesCount': FieldValue.increment(-1)}, SetOptions(merge: true));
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
  final String note;
  final int likesCount;
  final bool likedByMe;
  final int repliesCount;

  const ReelInteractionActor({
    required this.uid,
    required this.name,
    required this.avatar,
    required this.type,
    this.note = '',
    this.likesCount = 0,
    this.likedByMe = false,
    this.repliesCount = 0,
  });

  ReelInteractionActor copyWith({
    String? name,
    String? avatar,
    String? note,
    int? likesCount,
    bool? likedByMe,
    int? repliesCount,
  }) {
    return ReelInteractionActor(
      uid: uid,
      name: name ?? this.name,
      avatar: avatar ?? this.avatar,
      type: type,
      note: note ?? this.note,
      likesCount: likesCount ?? this.likesCount,
      likedByMe: likedByMe ?? this.likedByMe,
      repliesCount: repliesCount ?? this.repliesCount,
    );
  }
}

class ReelRepostReply {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final String text;
  final DateTime? createdAt;

  const ReelRepostReply({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    required this.text,
    this.createdAt,
  });

  factory ReelRepostReply.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    DateTime? parsed;
    final rawTs = map['createdAt'];
    if (rawTs is Timestamp) parsed = rawTs.toDate();
    if (rawTs is int) parsed = DateTime.fromMillisecondsSinceEpoch(rawTs);
    return ReelRepostReply(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      authorId: (map['authorId'] ?? '').toString(),
      authorName: (map['authorName'] ?? 'Friend').toString(),
      authorAvatar: (map['authorAvatar'] ?? '').toString(),
      text: (map['text'] ?? '').toString(),
      createdAt: parsed,
    );
  }
}
