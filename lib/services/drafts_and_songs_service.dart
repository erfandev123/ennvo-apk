import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class EnnvoSongItem {
  final String id;
  final String title;
  final String artist;
  final String coverUrl;
  final String previewUrl;
  final String durationLabel;

  const EnnvoSongItem({
    required this.id,
    required this.title,
    required this.artist,
    this.coverUrl = '',
    this.previewUrl = '',
    this.durationLabel = '0:30',
  });

  String get normalizedKey =>
      '${title.trim().toLowerCase()}__${artist.trim().toLowerCase()}';

  factory EnnvoSongItem.fromMap(Map<String, dynamic> map) {
    return EnnvoSongItem(
      id: (map['id'] ?? '').toString(),
      title: (map['title'] ?? 'Original Audio').toString(),
      artist: (map['artist'] ?? 'Ennvo Creator').toString(),
      coverUrl: (map['coverUrl'] ?? '').toString(),
      previewUrl: (map['previewUrl'] ?? '').toString(),
      durationLabel: (map['durationLabel'] ?? '0:30').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'artist': artist,
        'coverUrl': coverUrl,
        'previewUrl': previewUrl,
        'durationLabel': durationLabel,
      };
}

class EnnvoDraftItem {
  final String id;
  final String kind; // 'reel' | 'story' | 'post'
  final String mediaMode; // 'video' | 'photo' | 'text'
  final String title;
  final List<String> photoDataUris;
  final String? videoPath;
  final String coverDataUri;
  final String bgColor;
  final String songTitle;
  final String songArtist;
  final String songUrl;
  final String? location;
  final List<String> mentions;
  final String category;
  final String privacy;
  final bool allowComments;
  final bool allowReposts;
  final bool hideLikeCount;
  final DateTime updatedAt;

  const EnnvoDraftItem({
    required this.id,
    required this.kind,
    this.mediaMode = 'video',
    required this.title,
    this.photoDataUris = const [],
    this.videoPath,
    this.coverDataUri = '',
    this.bgColor = '',
    this.songTitle = '',
    this.songArtist = '',
    this.songUrl = '',
    this.location,
    this.mentions = const [],
    this.category = 'Trending',
    this.privacy = 'public',
    this.allowComments = true,
    this.allowReposts = true,
    this.hideLikeCount = false,
    required this.updatedAt,
  });

  factory EnnvoDraftItem.fromMap(Map<String, dynamic> map) {
    final photosRaw = map['photoDataUris'];
    final mentionsRaw = map['mentions'];
    return EnnvoDraftItem(
      id: (map['id'] ?? '').toString(),
      kind: (map['kind'] ?? 'reel').toString(),
      mediaMode: (map['mediaMode'] ?? 'video').toString(),
      title: (map['title'] ?? '').toString(),
      photoDataUris: photosRaw is List
          ? photosRaw.map((e) => e.toString()).toList()
          : const [],
      videoPath: map['videoPath']?.toString(),
      coverDataUri: (map['coverDataUri'] ?? '').toString(),
      bgColor: (map['bgColor'] ?? '').toString(),
      songTitle: (map['songTitle'] ?? '').toString(),
      songArtist: (map['songArtist'] ?? '').toString(),
      songUrl: (map['songUrl'] ?? '').toString(),
      location: map['location']?.toString(),
      mentions: mentionsRaw is List
          ? mentionsRaw.map((e) => e.toString()).toList()
          : const [],
      category: (map['category'] ?? 'Trending').toString(),
      privacy: (map['privacy'] ?? 'public').toString(),
      allowComments: map['allowComments'] != false,
      allowReposts: map['allowReposts'] != false,
      hideLikeCount: map['hideLikeCount'] == true,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updatedAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind,
        'mediaMode': mediaMode,
        'title': title,
        'photoDataUris': photoDataUris,
        if (videoPath != null) 'videoPath': videoPath,
        'coverDataUri': coverDataUri,
        'bgColor': bgColor,
        'songTitle': songTitle,
        'songArtist': songArtist,
        'songUrl': songUrl,
        if (location != null) 'location': location,
        'mentions': mentions,
        'category': category,
        'privacy': privacy,
        'allowComments': allowComments,
        'allowReposts': allowReposts,
        'hideLikeCount': hideLikeCount,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };
}

class DraftsService {
  DraftsService._();
  static final DraftsService instance = DraftsService._();

  static const String _draftsKey = 'ennvo_studio_drafts_v1';
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  Future<List<EnnvoDraftItem>> loadDrafts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_draftsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final items = decoded
            .whereType<Map>()
            .map((e) => EnnvoDraftItem.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return items;
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveDraft(EnnvoDraftItem item) async {
    final current = (await loadDrafts()).toList();
    current.removeWhere((d) => d.id == item.id);
    current.insert(0, item);
    if (current.length > 20) {
      current.removeRange(20, current.length);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _draftsKey,
      jsonEncode(current.map((e) => e.toMap()).toList()),
    );
    version.value += 1;
  }

  Future<void> deleteDraft(String id) async {
    final current = (await loadDrafts()).toList();
    current.removeWhere((d) => d.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _draftsKey,
      jsonEncode(current.map((e) => e.toMap()).toList()),
    );
    version.value += 1;
  }
}

class SavedSongsService {
  SavedSongsService._();
  static final SavedSongsService instance = SavedSongsService._();

  static const String _savedSongsKey = 'ennvo_saved_songs_v1';
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  static const List<EnnvoSongItem> curatedSongs = [
    EnnvoSongItem(
      id: 'curated-1',
      title: 'Aesthetic Sunset Beats',
      artist: 'Lofi Chillvibes',
      coverUrl: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=300&auto=format&fit=crop',
      durationLabel: '0:30',
    ),
    EnnvoSongItem(
      id: 'curated-2',
      title: 'Midnight Highway Drive',
      artist: 'Synthwave Dreams',
      coverUrl: 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=300&auto=format&fit=crop',
      durationLabel: '0:28',
    ),
    EnnvoSongItem(
      id: 'curated-3',
      title: 'Summer Breeze Acoustic',
      artist: 'Sunny Rhythms',
      coverUrl: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=300&auto=format&fit=crop',
      durationLabel: '0:30',
    ),
    EnnvoSongItem(
      id: 'curated-4',
      title: 'Blue Sky Horizon',
      artist: 'Ennvo Originals',
      coverUrl: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=300&auto=format&fit=crop',
      durationLabel: '0:30',
    ),
    EnnvoSongItem(
      id: 'curated-5',
      title: 'Dhaka Rain Echoes',
      artist: 'City Ambient',
      coverUrl: 'https://images.unsplash.com/photo-1518609878373-06d740f60d8b?w=300&auto=format&fit=crop',
      durationLabel: '0:25',
    ),
    EnnvoSongItem(
      id: 'curated-6',
      title: 'Urban Flow Beat',
      artist: 'Metro Sounds',
      coverUrl: 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=300&auto=format&fit=crop',
      durationLabel: '0:30',
    ),
  ];

  Future<List<EnnvoSongItem>> getSavedSongs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_savedSongsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => EnnvoSongItem.fromMap(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<bool> isSongSaved(String title, String artist) async {
    final target = '${title.trim().toLowerCase()}__${artist.trim().toLowerCase()}';
    final saved = await getSavedSongs();
    return saved.any((s) => s.normalizedKey == target);
  }

  Future<bool> toggleSaveSong(
    EnnvoSongItem song, {
    String? userId,
  }) async {
    final current = (await getSavedSongs()).toList();
    final idx = current.indexWhere((s) => s.normalizedKey == song.normalizedKey);
    final bool nowSaved;
    if (idx >= 0) {
      current.removeAt(idx);
      nowSaved = false;
    } else {
      current.insert(0, song);
      nowSaved = true;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _savedSongsKey,
      jsonEncode(current.map((e) => e.toMap()).toList()),
    );
    version.value += 1;

    if (userId != null && userId.isNotEmpty && !userId.startsWith('demo-')) {
      try {
        final docId = song.id.isNotEmpty
            ? song.id
            : song.normalizedKey.replaceAll(RegExp(r'[^a-z0-9_]'), '_');
        final ref = FirebaseFirestore.instance
            .collection('users')
            .doc(userId)
            .collection('saved_songs')
            .doc(docId);
        if (nowSaved) {
          await ref.set({
            ...song.toMap(),
            'savedAt': FieldValue.serverTimestamp(),
          });
        } else {
          await ref.delete();
        }
      } catch (_) {}
    }
    return nowSaved;
  }

  Future<List<EnnvoSongItem>> searchOnlineSongs(String query) async {
    final clean = query.trim();
    final term = clean.isEmpty ? 'trending pop lofi' : clean;
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': term,
        'media': 'music',
        'entity': 'song',
        'limit': '24',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final results = decoded is Map ? decoded['results'] : null;
        if (results is List) {
          final parsed = <EnnvoSongItem>[];
          for (final item in results) {
            if (item is! Map) continue;
            final preview = (item['previewUrl'] ?? '').toString();
            final title = (item['trackName'] ?? '').toString().trim();
            final artist = (item['artistName'] ?? '').toString().trim();
            if (title.isEmpty) continue;
            final art = (item['artworkUrl100'] ?? '')
                .toString()
                .replaceAll('100x100bb', '300x300bb');
            parsed.add(
              EnnvoSongItem(
                id: 'itunes-${item['trackId'] ?? title.hashCode}',
                title: title,
                artist: artist.isNotEmpty ? artist : 'Artist',
                coverUrl: art,
                previewUrl: preview,
                durationLabel: '0:30',
              ),
            );
          }
          if (parsed.isNotEmpty) return parsed;
        }
      }
    } catch (_) {}

    if (clean.isEmpty) return curatedSongs;
    final lower = clean.toLowerCase();
    return curatedSongs
        .where((s) =>
            s.title.toLowerCase().contains(lower) ||
            s.artist.toLowerCase().contains(lower))
        .toList();
  }

  final Map<String, String> _resolvedPreviewCache = <String, String>{};

  Future<String> resolvePlayableUrl(EnnvoSongItem song) async {
    final direct = song.previewUrl.trim();
    if (direct.isNotEmpty) return direct;
    final key = song.normalizedKey;
    final cached = _resolvedPreviewCache[key];
    if (cached != null && cached.isNotEmpty) return cached;

    try {
      for (final query in ['${song.title} ${song.artist}', song.title]) {
        final q = query.trim();
        if (q.isEmpty) continue;
        final matches = await searchOnlineSongs(q);
        for (final item in matches) {
          if (item.previewUrl.trim().isNotEmpty) {
            _resolvedPreviewCache[key] = item.previewUrl.trim();
            return item.previewUrl.trim();
          }
        }
      }
    } catch (_) {}
    return '';
  }
}
