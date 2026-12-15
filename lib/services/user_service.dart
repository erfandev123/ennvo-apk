import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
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
          .limit(60)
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

  Future<List<ReelPost>> fetchSavedPosts(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    try {
      final favSnap = await _db.collection('users').doc(uid).collection('favorites').limit(40).get();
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

  Future<EnnvoUser> updateProfile({
    required EnnvoUser currentUser,
    required String name,
    required String bio,
    required String location,
    String? avatar,
    String? banner,
  }) async {
    final updated = currentUser.copyWith(
      name: name.trim().isNotEmpty ? name.trim() : currentUser.name,
      bio: bio.trim(),
      location: location.trim().isNotEmpty ? location.trim() : currentUser.location,
      avatar: avatar != null && avatar.trim().isNotEmpty ? avatar.trim() : currentUser.avatar,
      banner: banner != null ? banner.trim() : currentUser.banner,
    );
    if (!currentUser.isDemo) {
      await _db.collection('users').doc(currentUser.uid).set({
        'name': updated.name,
        'bio': updated.bio,
        'location': updated.location,
        'avatar': updated.avatar,
        'banner': updated.banner,
      }, SetOptions(merge: true));
    }
    await AuthService.instance.saveCachedUser(updated);
    return updated;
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
