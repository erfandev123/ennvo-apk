import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import 'user_service.dart';

class SearchService {
  SearchService._();
  static final SearchService instance = SearchService._();

  static const String _cachedUsersKey = 'ennvo_cached_search_users_v1';
  static const String _cachedDiscoverKey = 'ennvo_cached_search_posts_v1';

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  List<EnnvoUser> _cachedUsers = const [];
  List<ReelPost> _cachedDiscoverPosts = const [];

  List<EnnvoUser> get cachedUsers => _cachedUsers;

  List<EnnvoUser> cachedUsersForViewer({bool allowDemoFallback = false}) =>
      _cachedUsers.isNotEmpty
          ? _cachedUsers
          : (allowDemoFallback ? fallbackCreators : const []);

  List<ReelPost> get cachedDiscoverPosts => _cachedDiscoverPosts;

  void clearSessionMemory() {
    _cachedUsers = const [];
    _cachedDiscoverPosts = const [];
  }

  static const List<EnnvoUser> fallbackCreators = [
    EnnvoUser(
      uid: 'demo-creator-maya',
      name: 'Maya Lin',
      username: 'mayalin',
      email: 'maya@ennvo.app',
      avatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      bio: 'Visual storyteller & travel creator',
      location: 'Dhaka, Bangladesh',
      locationCity: 'Dhaka',
      locationCountry: 'Bangladesh',
      locationLat: 23.8103,
      locationLng: 90.4125,
      isVerified: true,
      isOnline: true,
      followersCount: 14800,
      followingCount: 210,
      postsCount: 64,
      isDemo: true,
    ),
    EnnvoUser(
      uid: 'demo-creator-rafiul',
      name: 'Rafiul Islam',
      username: 'rafiul_dev',
      email: 'rafiul@ennvo.app',
      avatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=200&auto=format&fit=crop',
      bio: 'Android & web engineer crafting Ennvo',
      location: 'Chattogram, Bangladesh',
      locationCity: 'Chattogram',
      locationCountry: 'Bangladesh',
      locationLat: 22.3569,
      locationLng: 91.7832,
      isVerified: true,
      isOnline: true,
      followersCount: 9200,
      followingCount: 145,
      postsCount: 42,
      isDemo: true,
    ),
    EnnvoUser(
      uid: 'demo-creator-zara',
      name: 'Zara Noor',
      username: 'zaranoor',
      email: 'zara@ennvo.app',
      avatar: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=200&auto=format&fit=crop',
      bio: 'Acoustic sessions & sunset aesthetics',
      location: 'Sylhet, Bangladesh',
      locationCity: 'Sylhet',
      locationCountry: 'Bangladesh',
      locationLat: 24.8949,
      locationLng: 91.8687,
      isVerified: false,
      isOnline: false,
      followersCount: 6400,
      followingCount: 312,
      postsCount: 31,
      isDemo: true,
    ),
  ];

  Future<List<EnnvoUser>> loadCachedUsersDirectory({bool allowDemoFallback = false}) async {
    if (_cachedUsers.isNotEmpty) return _cachedUsers;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedUsersKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List && decoded.isNotEmpty) {
          final parsed = decoded
              .whereType<Map>()
              .map((m) => EnnvoUser.fromMap(Map<String, dynamic>.from(m)))
              .toList();
          if (parsed.isNotEmpty) {
            _cachedUsers = parsed;
            UserService.instance.seedUsers(parsed);
            return parsed;
          }
        }
      }
    } catch (_) {}
    if (allowDemoFallback) {
      UserService.instance.seedUsers(fallbackCreators);
      return fallbackCreators;
    }
    return const [];
  }

  Future<void> _saveCachedUsersDirectory(List<EnnvoUser> users) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cachedUsersKey,
        jsonEncode(users.take(80).map((u) => u.toCacheMap()).toList()),
      );
    } catch (_) {}
  }

  Future<List<ReelPost>> loadCachedDiscoverPosts() async {
    if (_cachedDiscoverPosts.isNotEmpty) return _cachedDiscoverPosts;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedDiscoverKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List && decoded.isNotEmpty) {
          final parsed = decoded
              .whereType<Map>()
              .map((m) => ReelPost.fromMap(Map<String, dynamic>.from(m)))
              .toList();
          if (parsed.isNotEmpty) {
            _cachedDiscoverPosts = parsed;
            return parsed;
          }
        }
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _saveCachedDiscoverPosts(List<ReelPost> posts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cachedDiscoverKey,
        jsonEncode(posts.take(60).map((p) => p.toCacheMap()).toList()),
      );
    } catch (_) {}
  }

  Future<List<EnnvoUser>> fetchUsersDirectory({
    int limitCount = 80,
    bool allowDemoFallback = false,
  }) async {
    try {
      final snap = await _db
          .collection('users')
          .limit(limitCount)
          .get()
          .timeout(const Duration(seconds: 4));
      final list = snap.docs
          .map(EnnvoUser.fromDoc)
          .where((u) => !u.isDeactivated)
          .toList();
      final resolved = list.isNotEmpty
          ? list
          : (allowDemoFallback ? fallbackCreators : const <EnnvoUser>[]);
      if (resolved.isNotEmpty) {
        _cachedUsers = resolved;
        UserService.instance.seedUsers(resolved);
      }
      if (list.isNotEmpty) {
        _saveCachedUsersDirectory(list);
      }
      return resolved;
    } catch (_) {
      final fallback = _cachedUsers.isNotEmpty
          ? _cachedUsers
          : (allowDemoFallback ? fallbackCreators : const <EnnvoUser>[]);
      if (fallback.isNotEmpty) {
        UserService.instance.seedUsers(fallback);
      }
      return fallback;
    }
  }

  Future<List<ReelPost>> fetchDiscoverPosts({int limitCount = 80}) async {
    try {
      final snap = await _db
          .collection('posts')
          .orderBy('createdAt', descending: true)
          .limit(limitCount)
          .get()
          .timeout(const Duration(seconds: 4));
      final list = snap.docs
          .map(ReelPost.fromDoc)
          .where((p) => p.privacy != 'private')
          .toList();
      if (list.isNotEmpty) {
        _cachedDiscoverPosts = list;
        _saveCachedDiscoverPosts(list);
        return list;
      }
    } catch (_) {}
    return _cachedDiscoverPosts;
  }
}
