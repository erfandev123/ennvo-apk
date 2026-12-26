import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';
import '../models/photo_lab_item.dart';

class PhotoLabPageResult {
  final List<PhotoLabItem> items;
  final String? nextCursor;
  const PhotoLabPageResult({required this.items, this.nextCursor});
}

/// Manages Ennvo Photo Lab aesthetic feeds, videos, search, rich suggestions,
/// Pinterest-style personalization affinity, offline saved photos, user uploads, likes & comments.
class PhotoLabService {
  PhotoLabService._();
  static final PhotoLabService instance = PhotoLabService._();

  static const String _apiBase = 'https://ennvo-api.vercel.app/api';
  static const String _kHomeCacheKey = 'ennvo_photolab_home_cache_v2';
  static const String _kSavedKey = 'ennvo_photolab_saved_v1';
  static const String _kAffinityKey = 'ennvo_photolab_affinity_v1';

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  final ValueNotifier<List<PhotoLabItem>> savedItems =
      ValueNotifier<List<PhotoLabItem>>(const []);
  final ValueNotifier<int> savedVersion = ValueNotifier<int>(0);
  final Set<String> _savedIds = {};
  final Map<String, double> _affinityScores = {};
  bool _localLoaded = false;

  static const Set<String> _stopWords = {
    'the', 'and', 'for', 'with', 'this', 'that', 'from', 'your', 'you',
    'are', 'not', 'but', 'all', 'can', 'has', 'have', 'was', 'were',
    'will', 'more', 'very', 'just', 'like', 'into', 'photo', 'image',
    'pic', 'ennvo', 'visual', 'studio', 'uploaded', 'user', 'by', 'of',
    'in', 'on', 'at', 'to', 'a', 'an', 'is', 'it', 'as', 'or', 'be',
    'explore', 'aesthetic', 'wallpaper', 'video', 'reel',
  };

  /// Curated aesthetic Pinterest-style seed queries so For You never looks random.
  static const List<String> _aestheticHomeSeeds = [
    'anime aesthetic wallpaper',
    'dreamy aesthetic photography',
    'bangladesh dhaka aesthetic sunset',
    'india aesthetic photography',
    'phonk dark edit aesthetic',
    'soft dreamy sky wallpaper',
    'anime edit dark aesthetic',
    'minimalist aesthetic wallpaper',
    'cinematic golden hour edit',
    'neon night aesthetic edit',
    'kawaii pastel anime art',
    'vintage film photography mood',
  ];

  /// Real HLS video seed queries verified to return playable videos on ennvo-api.
  static const List<String> _videoHomeSeeds = [
    'anime edit video',
    'phonk edit video',
    'aesthetic reel video',
    'dreamy sunset video',
    'bangladesh nature video',
    'india cinematic video',
    'dark aesthetic edit video',
    'wallpaper live aesthetic',
  ];

  static const List<String> curatedTopics = [
    'Minimalist',
    'Sunset',
    'Streetwear',
    'Coffee',
    'Nature',
    'Film Photo',
    'Wallpaper',
    'Travel',
    'Anime Art',
    'Architecture',
    'Soft Vibe',
    'Cars',
  ];

  /// Loads cached saved items and personalized affinity weights immediately (works offline).
  Future<void> ensureLocalLoaded() async {
    if (_localLoaded) return;
    _localLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedRaw = prefs.getString(_kSavedKey);
      if (savedRaw != null && savedRaw.isNotEmpty) {
        final decoded = jsonDecode(savedRaw);
        if (decoded is List) {
          final items = decoded
              .whereType<Map>()
              .map((m) => PhotoLabItem.fromMap(Map<String, dynamic>.from(m)))
              .where((it) => it.imageUrl.isNotEmpty)
              .toList();
          _savedIds
            ..clear()
            ..addAll(items.map((e) => e.id));
          savedItems.value = items;
          savedVersion.value++;
        }
      }
      final affRaw = prefs.getString(_kAffinityKey);
      if (affRaw != null && affRaw.isNotEmpty) {
        final decoded = jsonDecode(affRaw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) _affinityScores[k.toString()] = v.toDouble();
          });
        }
      }
    } catch (_) {}
  }

  /// Syncs saved items from Firestore when signed in while preserving offline cache.
  Future<void> syncSavedFromCloud(String uid) async {
    await ensureLocalLoaded();
    if (uid.isEmpty || uid.startsWith('demo-')) return;
    try {
      final snap = await _db
          .collection('users')
          .doc(uid)
          .collection('savedPhotoLab')
          .orderBy('savedAtMs', descending: true)
          .limit(120)
          .get()
          .timeout(const Duration(seconds: 5));
      if (snap.docs.isEmpty) return;
      final cloudItems = snap.docs
          .map((d) => PhotoLabItem.fromMap({...d.data(), 'id': d.id}))
          .where((it) => it.imageUrl.isNotEmpty)
          .toList();
      final merged = <String, PhotoLabItem>{};
      for (final it in savedItems.value) {
        merged[it.id] = it;
      }
      for (final it in cloudItems) {
        merged[it.id] = it;
      }
      final list = merged.values.toList();
      _savedIds
        ..clear()
        ..addAll(list.map((e) => e.id));
      savedItems.value = list;
      savedVersion.value++;
      await _persistSavedLocal(list);
    } catch (_) {}
  }

  bool isSaved(String itemId) => _savedIds.contains(itemId);

  Future<bool> toggleSave(PhotoLabItem item, {String? userId}) async {
    await ensureLocalLoaded();
    final current = List<PhotoLabItem>.from(savedItems.value);
    final exists = _savedIds.contains(item.id);
    if (exists) {
      _savedIds.remove(item.id);
      current.removeWhere((e) => e.id == item.id);
    } else {
      _savedIds.add(item.id);
      current.removeWhere((e) => e.id == item.id);
      current.insert(0, item);
      unawaited(recordInterest(item.title, category: item.category, weight: 4.0));
    }
    savedItems.value = current;
    savedVersion.value++;
    await _persistSavedLocal(current);

    if (userId != null && userId.isNotEmpty && !userId.startsWith('demo-')) {
      final docRef = _db
          .collection('users')
          .doc(userId)
          .collection('savedPhotoLab')
          .doc(item.id);
      unawaited(
        (exists
                ? docRef.delete()
                : docRef.set({
                    ...item.toMap(),
                    'savedAtMs': DateTime.now().millisecondsSinceEpoch,
                  }))
            .catchError((_) {}),
      );
    }
    return !exists;
  }

  Future<void> _persistSavedLocal(List<PhotoLabItem> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = items.length > 150 ? items.sublist(0, 150) : items;
      await prefs.setString(
        _kSavedKey,
        jsonEncode(trimmed.map((e) => e.toMap()).toList()),
      );
    } catch (_) {}
  }

  /// Tracks user interest keywords strongly so frequently opened styles dominate For You.
  Future<void> recordInterest(
    String rawText, {
    String category = '',
    double weight = 2.0,
    String? userId,
  }) async {
    await ensureLocalLoaded();
    final combined = '$rawText $category'.toLowerCase();
    final words = RegExp(r'[a-z]{3,16}')
        .allMatches(combined)
        .map((m) => m.group(0)!)
        .where((w) => !_stopWords.contains(w))
        .toSet()
        .take(5);
    if (words.isEmpty) return;
    _affinityScores.updateAll((_, v) => v * 0.97);
    for (final w in words) {
      _affinityScores[w] = (_affinityScores[w] ?? 0.0) + weight;
    }
    if (_affinityScores.length > 48) {
      final sorted = _affinityScores.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      _affinityScores
        ..clear()
        ..addEntries(sorted.take(36));
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kAffinityKey, jsonEncode(_affinityScores));
    } catch (_) {}
    if (userId != null && userId.isNotEmpty && !userId.startsWith('demo-')) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .collection('preferences')
          .doc('algorithm')
          .set({
            'photoAffinity': _affinityScores,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .catchError((_) {});
    }
  }

  Future<void> syncAffinityFromCloud(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return;
    await ensureLocalLoaded();
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('preferences')
          .doc('algorithm')
          .get()
          .timeout(const Duration(seconds: 4));
      final data = snap.data();
      final remote = data?['photoAffinity'];
      if (remote is Map) {
        remote.forEach((k, v) {
          if (v is num) {
            final key = k.toString();
            final cur = _affinityScores[key] ?? 0.0;
            if (v.toDouble() > cur) _affinityScores[key] = v.toDouble();
          }
        });
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kAffinityKey, jsonEncode(_affinityScores));
      }
    } catch (_) {}
  }

  List<String> getTopInterests({int limit = 3}) {
    if (_affinityScores.isEmpty) return const [];
    final sorted = _affinityScores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(limit).map((e) => e.key).toList();
  }

  Future<List<PhotoLabItem>> loadCachedHome() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kHomeCacheKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => PhotoLabItem.fromMap(Map<String, dynamic>.from(e)))
            .where((it) => it.imageUrl.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _saveCachedHome(List<PhotoLabItem> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = items.take(48).toList();
      await prefs.setString(
        _kHomeCacheKey,
        jsonEncode(trimmed.map((e) => e.toMap()).toList()),
      );
    } catch (_) {}
  }

  String _extractNextCursor(Map<String, dynamic> json) {
    final c = json['cursor'] ?? json['nextCursor'] ?? '';
    return c?.toString() ?? '';
  }

  Future<List<PhotoLabItem>> _fetchApiSearchBatch(
    String query, {
    int limit = 16,
    String media = 'all',
  }) async {
    try {
      final uri = Uri.parse(
        '$_apiBase/search?q=${Uri.encodeComponent(query)}&limit=$limit&media=${Uri.encodeComponent(media)}',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 9));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawList = (decoded['items'] is List) ? decoded['items'] as List : const [];
      return rawList
          .whereType<Map>()
          .map((m) => PhotoLabItem.fromApiJson(Map<String, dynamic>.from(m), fallbackCategory: query))
          .where((it) => it.imageUrl.isNotEmpty && !(it.width > 0 && it.height > 0 && (it.width < 180 || it.height < 180)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  int _homeRefreshOffset = 0;

  void rotateHomeSeeds() {
    _homeRefreshOffset = (_homeRefreshOffset + 1) % 1000;
  }

  Future<PhotoLabPageResult> fetchHome({
    String cursor = '0',
    int limit = 28,
    String media = 'all',
    bool refresh = false,
  }) async {
    await ensureLocalLoaded();
    if (refresh) {
      rotateHomeSeeds();
    }
    final page = int.tryParse(cursor) ?? 0;
    final isFirstPage = page == 0;
    final seedShift = page * 2 + _homeRefreshOffset;

    // Dedicated real-HLS video feed when Videos tab is active
    if (media == 'video') {
      final seedA = _videoHomeSeeds[seedShift % _videoHomeSeeds.length];
      final seedB = _videoHomeSeeds[(seedShift + 1) % _videoHomeSeeds.length];
      final top = getTopInterests(limit: 1);
      final videoQueries = <String>[
        if (isFirstPage && top.isNotEmpty) '${top.first} video',
        seedA,
        seedB,
      ];
      final results = await Future.wait<dynamic>([
        for (final q in videoQueries) _fetchApiSearchBatch(q, limit: 12, media: 'video'),
        if (isFirstPage) _fetchUserUploads(limit: 16),
      ]);
      final seen = <String>{};
      final merged = <PhotoLabItem>[];
      void add(PhotoLabItem it) {
        if (it.imageUrl.isEmpty || !it.isVideo) return;
        if (seen.add(it.id)) merged.add(it);
      }
      if (isFirstPage) {
        final uploads = results.last as List<PhotoLabItem>;
        for (final u in uploads) {
          add(u);
        }
      }
      final batches = results.take(videoQueries.length).cast<List<PhotoLabItem>>().toList();
      final maxLen = batches.fold<int>(0, (m, b) => b.length > m ? b.length : m);
      for (var i = 0; i < maxLen; i++) {
        for (final b in batches) {
          if (i < b.length) add(b[i]);
        }
      }
      final next = (page + 1 < 8) ? '${page + 1}' : null;
      return PhotoLabPageResult(items: merged, nextCursor: next);
    }

    // Aesthetic Pinterest-style personalized For You / Photos feed
    final topInterests = getTopInterests(limit: 2);
    final seedA = _aestheticHomeSeeds[seedShift % _aestheticHomeSeeds.length];
    final seedB = _aestheticHomeSeeds[(seedShift + 1) % _aestheticHomeSeeds.length];

    final queries = <String>[
      if (topInterests.isNotEmpty)
        page.isEven ? '${topInterests.first} aesthetic' : '${topInterests.first} photography',
      if (topInterests.length > 1 && isFirstPage) '${topInterests[1]} aesthetic',
      seedA,
      seedB,
    ];

    final futures = <Future<dynamic>>[
      for (final q in queries)
        _fetchApiSearchBatch(q, limit: 12, media: media == 'photo' ? 'photo' : 'all'),
      if (isFirstPage) _fetchUserUploads(limit: 18),
    ];

    final results = await Future.wait(futures);
    final batches = results.take(queries.length).cast<List<PhotoLabItem>>().toList();
    final userUploads = isFirstPage ? (results.last as List<PhotoLabItem>) : const <PhotoLabItem>[];

    final seen = <String>{};
    final merged = <PhotoLabItem>[];
    void addUnique(PhotoLabItem it) {
      if (it.imageUrl.isEmpty) return;
      if (media == 'photo' && it.isVideo) return;
      if (media == 'video' && !it.isVideo) return;
      if (seen.add(it.id)) merged.add(it);
    }

    for (final u in userUploads) {
      addUnique(u);
    }

    // Interleave personal affinity batches heavily (first 2 batches dominate just like Pinterest)
    final maxLen = batches.fold<int>(0, (m, b) => b.length > m ? b.length : m);
    for (var i = 0; i < maxLen; i++) {
      for (var bi = 0; bi < batches.length; bi++) {
        if (i < batches[bi].length) addUnique(batches[bi][i]);
      }
    }

    if (isFirstPage && media == 'all' && merged.isNotEmpty) {
      unawaited(_saveCachedHome(merged));
    }
    final next = (page + 1 < 12) ? '${page + 1}' : null;
    return PhotoLabPageResult(items: merged, nextCursor: next);
  }

  Future<PhotoLabPageResult> search({
    required String query,
    String cursor = '',
    int limit = 24,
    String media = 'all',
  }) async {
    final cleanQ = query.trim();
    if (cleanQ.isEmpty) {
      return fetchHome(cursor: cursor.isEmpty ? '0' : cursor, limit: limit, media: media);
    }
    final apiQuery = (media == 'video' && !cleanQ.toLowerCase().contains('video'))
        ? '$cleanQ video'
        : cleanQ;
    final uri = Uri.parse(
      '$_apiBase/search?q=${Uri.encodeComponent(apiQuery)}&limit=$limit&cursor=${Uri.encodeComponent(cursor)}&media=${Uri.encodeComponent(media)}',
    );
    final futures = <Future<dynamic>>[
      http.get(uri).timeout(const Duration(seconds: 10)),
      if (cursor.isEmpty) _fetchUserUploads(limit: 20, query: cleanQ),
    ];
    final results = await Future.wait(futures);
    final resp = results[0] as http.Response;
    final items = <PhotoLabItem>[];
    final seen = <String>{};
    String? nextCursor;

    if (cursor.isEmpty && results.length > 1) {
      for (final u in (results[1] as List<PhotoLabItem>)) {
        if (media == 'photo' && u.isVideo) continue;
        if (media == 'video' && !u.isVideo) continue;
        if (seen.add(u.id)) items.add(u);
      }
    }

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawList = (decoded['items'] is List) ? decoded['items'] as List : const [];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final item = PhotoLabItem.fromApiJson(
          Map<String, dynamic>.from(raw),
          fallbackCategory: cleanQ,
        );
        if (item.imageUrl.isEmpty) continue;
        if (media == 'video' && !item.isVideo) continue;
        if (media == 'photo' && item.isVideo) continue;
        if (seen.add(item.id)) items.add(item);
      }
      final c = _extractNextCursor(decoded);
      nextCursor = c.isNotEmpty ? c : null;
    }

    return PhotoLabPageResult(items: items, nextCursor: nextCursor);
  }

  /// Fetches rich autocomplete suggestions (`suggestions[]` with text, label, image, color).
  Future<List<PhotoLabSuggestion>> fetchSuggestions(String query) async {
    final cleanQ = query.trim();
    if (cleanQ.length < 2) return const [];
    try {
      final resp = await http
          .get(Uri.parse('$_apiBase/suggest?q=${Uri.encodeComponent(cleanQ)}&limit=8'))
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
      final decoded = jsonDecode(resp.body);
      final list = decoded is Map && decoded['suggestions'] is List
          ? decoded['suggestions'] as List
          : (decoded is List
              ? decoded
              : (decoded is Map && decoded['items'] is List ? decoded['items'] as List : const []));
      final seen = <String>{};
      final out = <PhotoLabSuggestion>[];
      for (final raw in list) {
        final s = PhotoLabSuggestion.fromJson(raw);
        if (s.text.isEmpty) continue;
        if (seen.add(s.text.toLowerCase())) out.add(s);
        if (out.length >= 8) break;
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> fetchTrendingTopics() async {
    try {
      final resp = await http
          .get(Uri.parse('$_apiBase/trending'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final raw = decoded['trending'];
        if (raw is List && raw.isNotEmpty) {
          final apiTopics = raw
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty && s.length <= 24)
              .take(8)
              .toList();
          final merged = <String>[];
          final seen = <String>{};
          for (final t in [...curatedTopics, ...apiTopics]) {
            if (seen.add(t.toLowerCase())) merged.add(t);
          }
          return merged.take(14).toList();
        }
      }
    } catch (_) {}
    return curatedTopics;
  }

  /// Pinterest-style visually similar items using clean ASCII keywords + fallback to `/api/search`.
  Future<List<PhotoLabItem>> fetchRelated(PhotoLabItem item, {int limit = 18}) async {
    final seedQuery = PhotoLabItem.extractRelatedKeywords(item, maxWords: 4);
    final seen = <String>{item.id};
    final out = <PhotoLabItem>[];

    void addAll(List<PhotoLabItem> list) {
      for (final it in list) {
        if (it.imageUrl.isEmpty) continue;
        if (seen.add(it.id)) out.add(it);
      }
    }

    try {
      final uri = Uri.parse(
        '$_apiBase/related?q=${Uri.encodeComponent(seedQuery)}&exclude=${Uri.encodeComponent(item.id)}&limit=$limit',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final raw = decoded['items'];
        if (raw is List) {
          addAll(
            raw
                .whereType<Map>()
                .map((m) => PhotoLabItem.fromApiJson(Map<String, dynamic>.from(m), fallbackCategory: seedQuery))
                .toList(),
          );
        }
      }
    } catch (_) {}

    if (out.length < 8) {
      final searchMedia = item.isVideo ? 'video' : 'all';
      final fallback = await _fetchApiSearchBatch(
        item.isVideo ? '$seedQuery video' : seedQuery,
        limit: limit,
        media: searchMedia,
      );
      addAll(fallback);
    }

    if (out.length < 4) {
      final firstWord = seedQuery.split(' ').firstWhere((w) => w.length >= 3, orElse: () => 'aesthetic');
      final broader = await _fetchApiSearchBatch(firstWord, limit: limit, media: 'all');
      addAll(broader);
    }

    return out.take(limit).toList();
  }

  Future<PhotoLabItem?> fetchById(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    try {
      final doc = await _db.collection('photoLabPosts').doc(cleanId).get();
      if (doc.exists) return PhotoLabItem.fromFirestoreDoc(doc);
    } catch (_) {}
    try {
      final resp = await http
          .get(Uri.parse('$_apiBase/pin?id=${Uri.encodeComponent(cleanId)}'))
          .timeout(const Duration(seconds: 7));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        final map = decoded is Map && decoded['item'] is Map
            ? Map<String, dynamic>.from(decoded['item'] as Map)
            : (decoded is Map ? Map<String, dynamic>.from(decoded) : null);
        if (map != null && (map['image'] != null || map['medium'] != null)) {
          return PhotoLabItem.fromApiJson(map);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Resolves the fastest playable video URL.
  /// Direct HLS `.m3u8` URLs play natively in Android ExoPlayer with relative segment URLs
  /// (avoiding root-relative `/api/hls` rewrite failures on Vercel proxy).
  String resolvePlayableVideoUrl(PhotoLabItem item) {
    return item.videoUrl.trim();
  }

  /// Optional proxy fallback URL if a device/network blocks direct CDN HLS.
  String resolveProxyVideoUrl(PhotoLabItem item) {
    final raw = item.videoUrl.trim();
    if (raw.isEmpty) return '';
    if (raw.contains('.m3u8')) {
      return '$_apiBase/hls?url=${Uri.encodeComponent(raw)}';
    }
    return raw;
  }

  /// Resolves a downloadable URL for curated items.
  String resolveDownloadUrl(PhotoLabItem item) {
    if (item.isVideo && item.videoUrl.isNotEmpty) {
      if (item.videoUrl.contains('.m3u8')) {
        return '$_apiBase/video?url=${Uri.encodeComponent(item.videoUrl)}&name=${Uri.encodeComponent(item.title)}';
      }
      return item.videoUrl;
    }
    return item.imageUrl;
  }

  Future<List<PhotoLabItem>> _fetchUserUploads({int limit = 20, String query = ''}) async {
    try {
      final snap = await _db
          .collection('photoLabPosts')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .get()
          .timeout(const Duration(seconds: 5));
      var list = snap.docs.map(PhotoLabItem.fromFirestoreDoc).where((e) => e.imageUrl.isNotEmpty).toList();
      if (query.trim().isNotEmpty) {
        final q = query.trim().toLowerCase();
        list = list.where((e) =>
            e.title.toLowerCase().contains(q) ||
            e.description.toLowerCase().contains(q) ||
            e.category.toLowerCase().contains(q) ||
            e.authorName.toLowerCase().contains(q)).toList();
      }
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<List<PhotoLabItem>> fetchUserUploadsByUid(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    try {
      final snap = await _db
          .collection('photoLabPosts')
          .where('authorId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(60)
          .get()
          .timeout(const Duration(seconds: 6));
      return snap.docs.map(PhotoLabItem.fromFirestoreDoc).toList();
    } catch (_) {
      try {
        final fallback = await _db
            .collection('photoLabPosts')
            .where('authorId', isEqualTo: uid)
            .limit(60)
            .get();
        final list = fallback.docs.map(PhotoLabItem.fromFirestoreDoc).toList()
          ..sort((a, b) => (b.createdAt?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.createdAt?.millisecondsSinceEpoch ?? 0));
        return list;
      } catch (_) {
        return const [];
      }
    }
  }

  Future<String?> publishUserPhoto({
    required EnnvoUser author,
    required String title,
    required String imageUrl,
    String description = '',
    String category = 'Aesthetic',
    String videoUrl = '',
    bool isVideo = false,
    int width = 4,
    int height = 5,
  }) async {
    if (author.isDemo || imageUrl.trim().isEmpty) return null;
    final cleanTitle = title.trim().isEmpty ? 'Ennvo Visual' : title.trim();
    final ref = await _db.collection('photoLabPosts').add({
      'title': cleanTitle,
      'description': description.trim(),
      'imageUrl': imageUrl.trim(),
      'mediumUrl': imageUrl.trim(),
      'smallUrl': imageUrl.trim(),
      'thumbnailUrl': imageUrl.trim(),
      'videoUrl': videoUrl.trim(),
      'isVideo': isVideo,
      'width': width,
      'height': height,
      'authorId': author.uid,
      'authorName': author.name,
      'authorAvatar': author.avatar,
      'category': category.trim().isEmpty ? 'Aesthetic' : category.trim(),
      'likesCount': 0,
      'commentsCount': 0,
      'isUserUpload': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> deleteUserPhoto(PhotoLabItem item, EnnvoUser currentUser) async {
    if (!item.isUserUpload || currentUser.isDemo) return;
    if (item.authorId != currentUser.uid && !currentUser.isCeo) {
      throw StateError('Only the owner can delete this upload');
    }
    await _db.collection('photoLabPosts').doc(item.id).delete();
  }

  DocumentReference<Map<String, dynamic>> _statsDoc(PhotoLabItem item) {
    return item.isUserUpload
        ? _db.collection('photoLabPosts').doc(item.id)
        : _db.collection('photoLabStats').doc(item.id);
  }

  Stream<int> watchLikesCount(PhotoLabItem item) {
    return _statsDoc(item).snapshots().map(
          (snap) => (snap.data()?['likesCount'] as num?)?.toInt() ?? item.likesCount,
        );
  }

  Stream<bool> watchIsLiked(PhotoLabItem item, String uid) {
    if (uid.isEmpty || uid.startsWith('demo-')) return Stream.value(false);
    return _statsDoc(item).collection('likes').doc(uid).snapshots().map((d) => d.exists);
  }

  Future<bool> toggleLike(PhotoLabItem item, EnnvoUser user) async {
    if (user.isDemo || user.uid.isEmpty) return false;
    final stats = _statsDoc(item);
    final likeRef = stats.collection('likes').doc(user.uid);
    final existing = await likeRef.get();
    if (existing.exists) {
      await likeRef.delete();
      await stats.set({'likesCount': FieldValue.increment(-1)}, SetOptions(merge: true));
      return false;
    }
    await likeRef.set({
      'uid': user.uid,
      'name': user.name,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await stats.set({'likesCount': FieldValue.increment(1)}, SetOptions(merge: true));
    unawaited(recordInterest(item.title, category: item.category, weight: 3.5));
    return true;
  }

  Stream<List<PhotoLabComment>> watchComments(PhotoLabItem item) {
    return _statsDoc(item)
        .collection('comments')
        .orderBy('createdAt', descending: false)
        .limit(100)
        .snapshots()
        .map((s) => s.docs.map(PhotoLabComment.fromDoc).toList());
  }

  Future<void> addComment(PhotoLabItem item, EnnvoUser user, String text) async {
    final clean = text.trim();
    if (clean.isEmpty || user.isDemo) return;
    final stats = _statsDoc(item);
    await stats.collection('comments').add({
      'authorId': user.uid,
      'authorName': user.name,
      'authorAvatar': user.avatar,
      'authorVerified': user.isVerified,
      'text': clean,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await stats.set({'commentsCount': FieldValue.increment(1)}, SetOptions(merge: true));
    unawaited(recordInterest(item.title, category: item.category, weight: 2.5));
  }
}
