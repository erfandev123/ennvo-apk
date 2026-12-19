import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../utils/discovery_logic.dart';
import '../utils/ennvo_formatters.dart';
import 'auth_service.dart';
import 'feed_service.dart';
import 'reels_service.dart';

class UserService {
  UserService._();
  static final UserService instance = UserService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final ValueNotifier<Map<String, EnnvoUser>> liveUsers = ValueNotifier<Map<String, EnnvoUser>>({});
  final Map<String, EnnvoUser> _usersByUsername = {};
  final Map<String, List<ProfileViewerEntry>> _localProfileViewers = {};

  final Map<String, Future<EnnvoUser?>> _inFlightUserFetches = {};

  void clearSessionMemory() {
    _usersByUsername.clear();
    _localProfileViewers.clear();
    _inFlightUserFetches.clear();
    liveUsers.value = const {};
  }

  static bool _differs(EnnvoUser a, EnnvoUser b) {
    return a.name != b.name ||
        a.username != b.username ||
        a.avatar != b.avatar ||
        a.banner != b.banner ||
        a.bio != b.bio ||
        a.location != b.location ||
        a.isVerified != b.isVerified ||
        a.isCeo != b.isCeo ||
        a.isCreator != b.isCreator ||
        a.isOnline != b.isOnline ||
        a.isPrivate != b.isPrivate ||
        a.isDeactivated != b.isDeactivated ||
        a.privacyMode != b.privacyMode ||
        a.whoCanMessage != b.whoCanMessage ||
        a.whoCanComment != b.whoCanComment ||
        a.statusNote != b.statusNote ||
        a.followersCount != b.followersCount ||
        a.followingCount != b.followingCount ||
        !listEquals(a.blockedUserIds, b.blockedUserIds) ||
        !listEquals(a.highlights, b.highlights);
  }

  void publishUser(EnnvoUser user) {
    if (user.uid.isEmpty) return;
    final cleanHandle = user.username.trim().toLowerCase();
    if (cleanHandle.isNotEmpty) {
      _usersByUsername[cleanHandle] = user;
    }
    final existing = liveUsers.value[user.uid];
    if (existing != null && !_differs(existing, user)) return;
    liveUsers.value = {...liveUsers.value, user.uid: user};
  }

  void seedUsers(Iterable<EnnvoUser> users) {
    final next = Map<String, EnnvoUser>.from(liveUsers.value);
    var changed = false;
    for (final u in users) {
      if (u.uid.isEmpty) continue;
      final cleanHandle = u.username.trim().toLowerCase();
      if (cleanHandle.isNotEmpty) {
        _usersByUsername[cleanHandle] = u;
      }
      final existing = next[u.uid];
      if (existing == null || _differs(existing, u)) {
        next[u.uid] = u;
        changed = true;
      }
    }
    if (changed) {
      liveUsers.value = next;
    }
  }

  EnnvoUser? resolveLiveUser(String uid, {EnnvoUser? fallback}) {
    if (uid.isEmpty) return fallback;
    return liveUsers.value[uid] ?? fallback;
  }

  EnnvoUser? resolveLiveUserByHandle(String username) {
    final clean = username.trim().replaceFirst('@', '').toLowerCase();
    if (clean.isEmpty) return null;
    final cached = _usersByUsername[clean];
    if (cached != null) return liveUsers.value[cached.uid] ?? cached;
    for (final u in liveUsers.value.values) {
      if (u.username.trim().toLowerCase() == clean) return u;
    }
    return null;
  }

  Future<EnnvoUser?> fetchUserByUsername(String username) async {
    final clean = username.trim().replaceFirst('@', '').toLowerCase();
    if (clean.isEmpty) return null;
    final local = resolveLiveUserByHandle(clean);
    if (local != null) return local;
    try {
      final snap = await _db
          .collection('users')
          .where('username', isEqualTo: clean)
          .limit(1)
          .get();
      if (snap.docs.isEmpty) return null;
      final u = EnnvoUser.fromDoc(snap.docs.first);
      publishUser(u);
      return u;
    } catch (_) {
      return null;
    }
  }

  Future<EnnvoUser?> loadCachedUser(String uid) async {
    if (uid.isEmpty) return null;
    final mem = liveUsers.value[uid];
    if (mem != null) return mem;
    if (uid.startsWith('demo-')) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('ennvo_cached_user_$uid');
      final parsed = EnnvoUser.fromJsonString(raw);
      if (parsed != null) {
        publishUser(parsed);
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveCachedUserDoc(EnnvoUser user) async {
    if (user.uid.isEmpty || user.isDemo) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('ennvo_cached_user_${user.uid}', user.toJsonString());
    } catch (_) {}
  }

  Future<List<ReelPost>> _loadCachedPostList(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => ReelPost.fromMap(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _saveCachedPostList(String key, List<ReelPost> posts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode(posts.take(40).map((e) => e.toCacheMap()).toList()),
      );
    } catch (_) {}
  }

  Future<List<ReelPost>> loadCachedUserPosts(String uid) async {
    if (uid.isEmpty) return const [];
    if (uid.startsWith('demo-')) {
      return [
        ...FeedService.fallbackFeedPosts.where((p) => p.authorId == uid),
        ...ReelsService.fallbackShowcaseReels.where((r) => r.authorId == uid),
      ];
    }
    return _loadCachedPostList('ennvo_cached_user_posts_$uid');
  }

  Future<List<ReelPost>> loadCachedUserReposts(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    return _loadCachedPostList('ennvo_cached_user_reposts_$uid');
  }

  Future<List<ReelPost>> loadCachedSavedPosts(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    return _loadCachedPostList('ennvo_cached_user_saved_$uid');
  }

  Stream<EnnvoUser?> subscribeUser(String uid) {
    if (uid.isEmpty || uid.startsWith('demo-')) {
      return Stream.value(liveUsers.value[uid]);
    }
    return _db.collection('users').doc(uid).snapshots().map((snap) {
      if (!snap.exists) return null;
      final user = EnnvoUser.fromDoc(snap);
      publishUser(user);
      _saveCachedUserDoc(user);
      return user;
    });
  }

  Future<EnnvoUser?> fetchUser(String uid) {
    if (uid.isEmpty || uid.startsWith('demo-')) {
      return Future.value(liveUsers.value[uid]);
    }
    final existing = _inFlightUserFetches[uid];
    if (existing != null) return existing;
    final fut = () async {
      try {
        final snap = await _db
            .collection('users')
            .doc(uid)
            .get()
            .timeout(const Duration(seconds: 4));
        if (!snap.exists) return null;
        final user = EnnvoUser.fromDoc(snap);
        publishUser(user);
        _saveCachedUserDoc(user);
        return user;
      } catch (_) {
        return liveUsers.value[uid];
      } finally {
        _inFlightUserFetches.remove(uid);
      }
    }();
    _inFlightUserFetches[uid] = fut;
    return fut;
  }

  Future<List<ReelPost>> fetchUserPosts(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) {
      return [
        ...FeedService.fallbackFeedPosts.where((p) => p.authorId == uid),
        ...ReelsService.fallbackShowcaseReels.where((r) => r.authorId == uid),
      ];
    }
    try {
      final snap = await _db
          .collection('posts')
          .where('authorId', isEqualTo: uid)
          .limit(80)
          .get()
          .timeout(const Duration(seconds: 5));
      final list = snap.docs.map(ReelPost.fromDoc).toList();
      list.sort((a, b) {
        final ta = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return tb.compareTo(ta);
      });
      _saveCachedPostList('ennvo_cached_user_posts_$uid', list);
      return list;
    } catch (_) {
      return loadCachedUserPosts(uid);
    }
  }

  Future<List<ReelPost>> fetchUserReposts(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    try {
      final snap = await _db
          .collection('users')
          .doc(uid)
          .collection('reposts')
          .orderBy('createdAt', descending: true)
          .limit(40)
          .get()
          .timeout(const Duration(seconds: 5));
      final results = <ReelPost>[];
      final fetched = await Future.wait(
        snap.docs.map((d) async {
          final note = (d.data()['text'] ?? '').toString();
          final postSnap = await _db.collection('posts').doc(d.id).get().timeout(const Duration(seconds: 4));
          if (!postSnap.exists) return null;
          final parsed = ReelPost.fromDoc(postSnap);
          if (parsed.privacy == 'private' && parsed.authorId != uid) return null;
          return parsed.copyWith(repostNote: note.isNotEmpty ? note : null);
        }),
      );
      for (final item in fetched) {
        if (item != null) results.add(item);
      }
      _saveCachedPostList('ennvo_cached_user_reposts_$uid', results);
      return results;
    } catch (_) {
      return loadCachedUserReposts(uid);
    }
  }

  Future<List<ReelPost>> fetchSavedPosts(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    try {
      final favSnap = await _db
          .collection('users')
          .doc(uid)
          .collection('favorites')
          .limit(50)
          .get()
          .timeout(const Duration(seconds: 5));
      final fetched = await Future.wait(
        favSnap.docs.map((d) async {
          final pSnap = await _db.collection('posts').doc(d.id).get().timeout(const Duration(seconds: 4));
          return pSnap.exists ? ReelPost.fromDoc(pSnap) : null;
        }),
      );
      final list = fetched.whereType<ReelPost>().toList();
      _saveCachedPostList('ennvo_cached_user_saved_$uid', list);
      return list;
    } catch (_) {
      return loadCachedSavedPosts(uid);
    }
  }

  Future<void> updatePostPrivacy({
    required String postId,
    required String privacy, // 'public' | 'friends' | 'private'
  }) async {
    if (postId.isEmpty || postId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    await _db.collection('posts').doc(postId).update({'privacy': privacy});
  }

  Future<void> updatePostSettings({
    required String postId,
    String? privacy,
    bool? allowComments,
    bool? allowReposts,
    bool? hideLikeCount,
  }) async {
    if (postId.isEmpty || postId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    final updates = <String, dynamic>{};
    if (privacy != null) updates['privacy'] = privacy;
    if (allowComments != null) updates['allowComments'] = allowComments;
    if (allowReposts != null) updates['allowReposts'] = allowReposts;
    if (hideLikeCount != null) updates['hideLikeCount'] = hideLikeCount;
    if (updates.isEmpty) return;
    await _db.collection('posts').doc(postId).update(updates);
  }

  Future<void> reportPost({
    required String postId,
    required String reporterUid,
    required String authorId,
    required String reason,
  }) async {
    if (reporterUid.isEmpty || reporterUid.startsWith('demo-') || postId.isEmpty) return;
    await _db.collection('reports').add({
      'postId': postId,
      'authorId': authorId,
      'reporterId': reporterUid,
      'reason': reason.trim(),
      'type': 'content',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<EnnvoUser> updateProfile({
    required EnnvoUser currentUser,
    required String name,
    String? username,
    required String bio,
    String? link,
    required String location,
    String? avatar,
    String? banner,
    List<String>? highlights,
  }) async {
    final cleanUsername = username != null && username.trim().isNotEmpty
        ? username.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '')
        : currentUser.username;
    if (!canClaimUsername(
      cleanUsername,
      existingUsername: currentUser.username,
      isCeo: currentUser.isCeo,
    )) {
      throw Exception('Username @$cleanUsername is reserved and cannot be used');
    }
    final updated = currentUser.copyWith(
      name: name.trim().isNotEmpty ? name.trim() : currentUser.name,
      username: cleanUsername.isNotEmpty ? cleanUsername : currentUser.username,
      bio: bio.trim(),
      link: link != null ? link.trim() : currentUser.link,
      location: location.trim().isNotEmpty ? location.trim() : currentUser.location,
      avatar: avatar != null && avatar.trim().isNotEmpty ? avatar.trim() : currentUser.avatar,
      banner: banner != null ? banner.trim() : currentUser.banner,
      highlights: highlights ?? currentUser.highlights,
    );
    if (!currentUser.isDemo) {
      await _db.collection('users').doc(currentUser.uid).set({
        'name': updated.name,
        'username': updated.username,
        'bio': updated.bio,
        'link': updated.link,
        'location': updated.location,
        'avatar': updated.avatar,
        'banner': updated.banner,
        'bannerUrl': updated.banner,
        'highlights': updated.highlights,
      }, SetOptions(merge: true));
      unawaited(_propagateAuthorUpdateToPosts(updated));
    }
    publishUser(updated);
    await AuthService.instance.saveCachedUser(updated);
    return updated;
  }

  Future<void> _propagateAuthorUpdateToPosts(EnnvoUser updated) async {
    if (updated.isDemo || updated.uid.isEmpty) return;
    try {
      final snap = await _db
          .collection('posts')
          .where('authorId', isEqualTo: updated.uid)
          .limit(35)
          .get();
      if (snap.docs.isEmpty) return;
      final batch = _db.batch();
      for (final d in snap.docs) {
        batch.update(d.reference, {
          'authorName': updated.name,
          'authorUsername': updated.username,
          'authorAvatar': updated.avatar,
          'authorVerified': updated.isVerified,
          'authorCeo': updated.isCeo,
          'authorCreator': updated.isCreator,
        });
      }
      await batch.commit();
    } catch (_) {}
  }

  Future<void> blockUser({
    required String myUid,
    required String targetUid,
  }) async {
    if (myUid.isEmpty || myUid.startsWith('demo-') || targetUid.isEmpty || myUid == targetUid) return;
    await AuthService.instance.ensureFirebaseAuthSession();

    await _db.collection('users').doc(myUid).set({
      'blockedUserIds': FieldValue.arrayUnion([targetUid]),
    }, SetOptions(merge: true));

    // Sync with Web followService schema (users/{uid}/blockedUsers + blockedPairs + unfollow)
    await Future.wait([
      _db
          .collection('users')
          .doc(myUid)
          .collection('blockedUsers')
          .doc(targetUid)
          .set({
        'uid': targetUid,
        'blockedAt': FieldValue.serverTimestamp(),
      }).catchError((_) {}),
      _db.collection('blockedPairs').doc('${myUid}_$targetUid').set({
        'blockerId': myUid,
        'blockedId': targetUid,
        'createdAt': FieldValue.serverTimestamp(),
      }).catchError((_) {}),
      _db.collection('users').doc(myUid).collection('following').doc(targetUid).delete().catchError((_) {}),
      _db.collection('users').doc(targetUid).collection('followers').doc(myUid).delete().catchError((_) {}),
      _db.collection('users').doc(targetUid).collection('following').doc(myUid).delete().catchError((_) {}),
      _db.collection('users').doc(myUid).collection('followers').doc(targetUid).delete().catchError((_) {}),
    ]);

    final cur = liveUsers.value[myUid];
    if (cur != null) {
      final updated = cur.blockedUserIds.contains(targetUid)
          ? cur
          : cur.copyWith(blockedUserIds: [...cur.blockedUserIds, targetUid]);
      publishUser(updated);
      final cached = await AuthService.instance.getCachedUser();
      if (cached?.uid == myUid) {
        await AuthService.instance.saveCachedUser(updated);
      }
    }
  }

  Future<void> unblockUser({
    required String myUid,
    required String targetUid,
  }) async {
    if (myUid.isEmpty || myUid.startsWith('demo-') || targetUid.isEmpty) return;
    await AuthService.instance.ensureFirebaseAuthSession();

    await _db.collection('users').doc(myUid).set({
      'blockedUserIds': FieldValue.arrayRemove([targetUid]),
    }, SetOptions(merge: true));

    await Future.wait([
      _db
          .collection('users')
          .doc(myUid)
          .collection('blockedUsers')
          .doc(targetUid)
          .delete()
          .catchError((_) {}),
      _db.collection('blockedPairs').doc('${myUid}_$targetUid').delete().catchError((_) {}),
    ]);

    final cur = liveUsers.value[myUid];
    if (cur != null) {
      final updated = cur.copyWith(
        blockedUserIds: cur.blockedUserIds.where((id) => id != targetUid).toList(),
      );
      publishUser(updated);
      final cached = await AuthService.instance.getCachedUser();
      if (cached?.uid == myUid) {
        await AuthService.instance.saveCachedUser(updated);
      }
    }
  }

  Future<EnnvoUser> markEmailVerified({
    required EnnvoUser user,
    String? verifiedEmail,
  }) async {
    final next = user.copyWith(isEmailVerified: true);
    if (!user.isDemo) {
      await _db.collection('users').doc(user.uid).set({
        'isEmailVerified': true,
        'emailVerified': true,
        if (verifiedEmail != null && verifiedEmail.trim().isNotEmpty)
          'email': verifiedEmail.trim().toLowerCase(),
      }, SetOptions(merge: true));
    }
    publishUser(next);
    await AuthService.instance.saveCachedUser(next);
    return next;
  }

  Future<EnnvoUser> saveAndVerifyPhone({
    required EnnvoUser user,
    required String phone,
  }) async {
    final cleanPhone = phone.trim();
    final next = user.copyWith(
      phone: cleanPhone,
      isPhoneVerified: cleanPhone.isNotEmpty,
    );
    if (!user.isDemo) {
      await _db.collection('users').doc(user.uid).set({
        'phone': cleanPhone,
        'isPhoneVerified': cleanPhone.isNotEmpty,
        'phoneVerified': cleanPhone.isNotEmpty,
      }, SetOptions(merge: true));
    }
    publishUser(next);
    await AuthService.instance.saveCachedUser(next);
    return next;
  }

  Future<void> deactivateAccount(EnnvoUser user) async {
    if (user.isDemo || user.uid.isEmpty) return;
    await _db.collection('users').doc(user.uid).set({
      'isOnline': false,
      'isPrivate': true,
      'deactivated': true,
      'isDeactivated': true,
      'deactivatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> deleteUserAccountData(EnnvoUser user) async {
    if (user.isDemo || user.uid.isEmpty) return;
    try {
      await _db.collection('users').doc(user.uid).delete();
    } catch (_) {
      try {
        await _db.collection('users').doc(user.uid).set({
          'deactivated': true,
          'deleted': true,
          'isOnline': false,
          'isPrivate': true,
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  Future<List<EnnvoUser>> fetchBlockedUsers(
    List<String> blockedIds, {
    String? myUid,
  }) async {
    final ids = <String>{...blockedIds.where((id) => id.trim().isNotEmpty)};
    if (myUid != null && myUid.isNotEmpty && !myUid.startsWith('demo-')) {
      try {
        final subSnap = await _db
            .collection('users')
            .doc(myUid)
            .collection('blockedUsers')
            .limit(40)
            .get()
            .timeout(const Duration(seconds: 4));
        for (final d in subSnap.docs) {
          if (d.id.trim().isNotEmpty) ids.add(d.id.trim());
        }
      } catch (_) {}
    }
    if (ids.isEmpty) return const [];
    final fetched = await Future.wait(ids.take(40).map(fetchUser));
    return fetched.whereType<EnnvoUser>().toList();
  }

  Future<void> submitVerificationRequest({
    required EnnvoUser user,
    required String badgeType, // 'verified' | 'creator'
    required String category,
    required String reason,
  }) async {
    if (user.isDemo) return;
    await _db.collection('verification_requests').doc(user.uid).set({
      'uid': user.uid,
      'name': user.name,
      'username': user.username,
      'avatar': user.avatar,
      'badgeType': badgeType,
      'category': category,
      'reason': reason.trim(),
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
    await _db.collection('users').doc(user.uid).set({
      'verificationStatus': 'pending',
    }, SetOptions(merge: true));
  }

  Future<List<EnnvoUser>> fetchFollowConnections(String uid, {required bool followers}) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    final col = followers ? 'followers' : 'following';
    try {
      final snap = await _db
          .collection('users')
          .doc(uid)
          .collection(col)
          .limit(80)
          .get()
          .timeout(const Duration(seconds: 4));
      final missingIds = <String>[];
      for (final d in snap.docs) {
        if (resolveLiveUser(d.id) == null) {
          missingIds.add(d.id);
        }
      }
      if (missingIds.isNotEmpty) {
        await Future.wait(missingIds.take(25).map(fetchUser));
      }
      final list = snap.docs.map((d) {
        final data = d.data();
        final cached = resolveLiveUser(d.id);
        if (cached != null) return cached;
        final rawName = (data['name'] ?? data['displayName'] ?? '').toString().trim();
        final resolvedName = rawName.isNotEmpty ? rawName : 'Ennvo User';
        final rawUsername = (data['username'] ?? '').toString().trim();
        return EnnvoUser(
          uid: d.id,
          name: resolvedName,
          username: rawUsername.isNotEmpty ? rawUsername : sanitizeUsername(resolvedName, fallbackSeed: d.id),
          email: '',
          avatar: (data['avatar'] ?? data['photoURL'] ?? '').toString(),
        );
      }).toList();
      seedUsers(list);
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<Set<String>> fetchFollowerIds(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const <String>{};
    try {
      final snap = await _db
          .collection('users')
          .doc(uid)
          .collection('followers')
          .limit(200)
          .get()
          .timeout(const Duration(seconds: 4));
      return snap.docs.map((d) => d.id).toSet();
    } catch (_) {
      return const <String>{};
    }
  }

  Future<bool> isFollowedByUser({
    required String myUid,
    required String targetUid,
  }) async {
    if (myUid.isEmpty || targetUid.isEmpty || myUid.startsWith('demo-')) return false;
    try {
      final doc = await _db
          .collection('users')
          .doc(myUid)
          .collection('followers')
          .doc(targetUid)
          .get()
          .timeout(const Duration(seconds: 4));
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  Future<void> recordProfileView({
    required String profileUid,
    required EnnvoUser viewer,
  }) async {
    if (profileUid.isEmpty || viewer.uid.isEmpty || profileUid == viewer.uid) return;
    final entry = ProfileViewerEntry(
      uid: viewer.uid,
      name: viewer.name,
      username: viewer.username,
      avatar: viewer.avatar,
      isVerified: viewer.isVerified || viewer.isCeo,
      viewedAt: DateTime.now(),
    );
    final local = List<ProfileViewerEntry>.from(_localProfileViewers[profileUid] ?? const []);
    local.removeWhere((e) => e.uid == viewer.uid);
    local.insert(0, entry);
    _localProfileViewers[profileUid] = local.take(30).toList();

    if (profileUid.startsWith('demo-') || viewer.isDemo) return;
    try {
      await _db
          .collection('users')
          .doc(profileUid)
          .collection('profile_views')
          .doc(viewer.uid)
          .set({
        'uid': viewer.uid,
        'name': viewer.name,
        'username': viewer.username,
        'avatar': viewer.avatar,
        'isVerified': viewer.isVerified || viewer.isCeo,
        'viewedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<List<ProfileViewerEntry>> fetchProfileViewers(
    String profileUid, {
    int limit = 30,
  }) async {
    final local = _localProfileViewers[profileUid] ?? const <ProfileViewerEntry>[];
    if (profileUid.isEmpty || profileUid.startsWith('demo-')) {
      if (local.isNotEmpty) return local;
      return [
        ProfileViewerEntry(
          uid: 'demo-creator-maya',
          name: 'Maya Lin',
          username: 'mayalin',
          avatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=180&auto=format&fit=crop',
          isVerified: true,
          viewedAt: DateTime.now().subtract(const Duration(minutes: 9)),
        ),
        ProfileViewerEntry(
          uid: 'demo-creator-rafiul',
          name: 'Rafiul Islam',
          username: 'rafiul',
          avatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=180&auto=format&fit=crop',
          isVerified: false,
          viewedAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      ];
    }
    try {
      final snap = await _db
          .collection('users')
          .doc(profileUid)
          .collection('profile_views')
          .orderBy('viewedAt', descending: true)
          .limit(limit)
          .get()
          .timeout(const Duration(seconds: 4));
      final list = snap.docs.map(ProfileViewerEntry.fromDoc).toList();
      if (list.isNotEmpty) {
        _localProfileViewers[profileUid] = list;
        return list;
      }
      return local;
    } catch (_) {
      return local;
    }
  }
}

class ProfileViewerEntry {
  final String uid;
  final String name;
  final String username;
  final String avatar;
  final bool isVerified;
  final DateTime viewedAt;

  const ProfileViewerEntry({
    required this.uid,
    required this.name,
    required this.username,
    required this.avatar,
    this.isVerified = false,
    required this.viewedAt,
  });

  factory ProfileViewerEntry.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const <String, dynamic>{};
    DateTime parsed = DateTime.now();
    final rawTs = map['viewedAt'];
    if (rawTs is Timestamp) {
      parsed = rawTs.toDate();
    } else if (rawTs is int) {
      parsed = DateTime.fromMillisecondsSinceEpoch(rawTs);
    }
    return ProfileViewerEntry(
      uid: (map['uid'] ?? doc.id).toString(),
      name: (map['name'] ?? 'Ennvo User').toString(),
      username: (map['username'] ?? 'user').toString(),
      avatar: (map['avatar'] ?? '').toString(),
      isVerified: map['isVerified'] == true,
      viewedAt: parsed,
    );
  }
}

