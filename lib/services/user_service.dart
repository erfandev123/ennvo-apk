import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../utils/discovery_logic.dart';
import 'auth_service.dart';
import 'feed_service.dart';
import 'reels_service.dart';

class UserService {
  UserService._();
  static final UserService instance = UserService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Stream<EnnvoUser?> subscribeUser(String uid) {
    if (uid.isEmpty || uid.startsWith('demo-')) {
      return Stream.value(null);
    }
    return _db.collection('users').doc(uid).snapshots().map((snap) {
      if (!snap.exists) return null;
      return EnnvoUser.fromDoc(snap);
    });
  }

  Future<EnnvoUser?> fetchUser(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return null;
    try {
      final snap = await _db.collection('users').doc(uid).get();
      if (!snap.exists) return null;
      return EnnvoUser.fromDoc(snap);
    } catch (_) {
      return null;
    }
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
          .get();
      final list = snap.docs.map(ReelPost.fromDoc).toList();
      list.sort((a, b) {
        final ta = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return tb.compareTo(ta);
      });
      return list;
    } catch (_) {
      return const [];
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
          .get();
      final results = <ReelPost>[];
      for (final d in snap.docs) {
        final note = (d.data()['text'] ?? '').toString();
        final postSnap = await _db.collection('posts').doc(d.id).get();
        if (postSnap.exists) {
          final parsed = ReelPost.fromDoc(postSnap);
          if (parsed.privacy != 'private' || parsed.authorId == uid) {
            results.add(parsed.copyWith(repostNote: note.isNotEmpty ? note : null));
          }
        }
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  Future<List<ReelPost>> fetchSavedPosts(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    try {
      final favSnap = await _db.collection('users').doc(uid).collection('favorites').limit(50).get();
      final posts = <ReelPost>[];
      for (final d in favSnap.docs) {
        final pSnap = await _db.collection('posts').doc(d.id).get();
        if (pSnap.exists) posts.add(ReelPost.fromDoc(pSnap));
      }
      return posts;
    } catch (_) {
      return const [];
    }
  }

  Future<void> updatePostPrivacy({
    required String postId,
    required String privacy, // 'public' | 'private'
  }) async {
    if (postId.isEmpty || postId.startsWith('demo-') || postId.startsWith('showcase-')) return;
    await _db.collection('posts').doc(postId).update({'privacy': privacy});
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
    }
    await AuthService.instance.saveCachedUser(updated);
    return updated;
  }

  Future<void> blockUser({
    required String myUid,
    required String targetUid,
  }) async {
    if (myUid.isEmpty || myUid.startsWith('demo-') || targetUid.isEmpty) return;
    await _db.collection('users').doc(myUid).set({
      'blockedUserIds': FieldValue.arrayUnion([targetUid]),
    }, SetOptions(merge: true));
  }

  Future<void> unblockUser({
    required String myUid,
    required String targetUid,
  }) async {
    if (myUid.isEmpty || myUid.startsWith('demo-') || targetUid.isEmpty) return;
    await _db.collection('users').doc(myUid).set({
      'blockedUserIds': FieldValue.arrayRemove([targetUid]),
    }, SetOptions(merge: true));
  }

  Future<List<EnnvoUser>> fetchBlockedUsers(List<String> blockedIds) async {
    if (blockedIds.isEmpty) return const [];
    final out = <EnnvoUser>[];
    for (final uid in blockedIds.take(30)) {
      final u = await fetchUser(uid);
      if (u != null) out.add(u);
    }
    return out;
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
      final snap = await _db.collection('users').doc(uid).collection(col).limit(80).get();
      return snap.docs.map((d) {
        final data = d.data();
        return EnnvoUser(
          uid: d.id,
          name: (data['name'] ?? 'Ennvo User').toString(),
          username: (data['username'] ?? (data['name'] ?? 'user').toString().toLowerCase().replaceAll(' ', '')).toString(),
          email: '',
          avatar: (data['avatar'] ?? '').toString(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }
}
