import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'ennvo_security_service.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/ennvo_user.dart';
import '../models/song_track.dart';
import 'push_gateway_service.dart';

/// Real-time Firestore service for Ennvo Song Lab (Spotify-style music hub & creator remixing).
/// Handles curated/creator track streams, audio uploads, likes, comments, follow integration,
/// and automatic song publishing when creators upload Reels, Story videos, or Feed videos.
class SongLabService {
  SongLabService._();
  static final SongLabService instance = SongLabService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static final List<EnnvoSongTrack> fallbackStarterTracks = [
    EnnvoSongTrack(
      id: 'ennvo-song-midnight-dhaka',
      title: 'Midnight Dhaka',
      artist: 'Ennvo Studio',
      coverUrl: 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&auto=format&fit=crop',
      previewUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
      durationLabel: '1:24',
      authorId: 'ennvo-studio',
      authorName: 'Ennvo Studio',
      authorUsername: 'ennvostudio',
      authorVerified: true,
      category: 'Trending',
      likesCount: 342,
      commentsCount: 28,
      usesCount: 94,
      allowRemix: true,
    ),
    EnnvoSongTrack(
      id: 'ennvo-song-skyline-glow',
      title: 'Skyline Glow (Lo-Fi)',
      artist: 'Maya Lin',
      coverUrl: 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&auto=format&fit=crop',
      previewUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3',
      durationLabel: '1:45',
      authorId: 'demo-creator-maya',
      authorName: 'Maya Lin',
      authorUsername: 'mayalin',
      authorAvatar: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200&auto=format&fit=crop',
      authorVerified: true,
      category: 'Chill',
      likesCount: 215,
      commentsCount: 19,
      usesCount: 62,
      allowRemix: true,
    ),
    EnnvoSongTrack(
      id: 'ennvo-song-neon-pulse',
      title: 'Neon Pulse Drive',
      artist: 'Rafiul Synth',
      coverUrl: 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&auto=format&fit=crop',
      previewUrl: 'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3',
      durationLabel: '2:05',
      authorId: 'demo-creator-rafiul',
      authorName: 'Rafiul Islam',
      authorUsername: 'rafiul_dev',
      authorAvatar: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=200&auto=format&fit=crop',
      authorVerified: true,
      category: 'Electronic',
      likesCount: 184,
      commentsCount: 14,
      usesCount: 47,
      allowRemix: true,
    ),
  ];

  Stream<List<EnnvoSongTrack>> subscribeSongs({int limitCount = 80}) {
    return _db
        .collection('songs')
        .orderBy('createdAt', descending: true)
        .limit(limitCount)
        .snapshots()
        .map((snap) {
      final remote = snap.docs
          .map(EnnvoSongTrack.fromDoc)
          .where((s) => s.previewUrl.trim().isNotEmpty)
          .toList();
      if (remote.isEmpty) return fallbackStarterTracks;
      return remote;
    });
  }

  Future<EnnvoSongTrack?> fetchSongById(String songId) async {
    final cleanId = songId.trim();
    if (cleanId.isEmpty) return null;
    for (final s in fallbackStarterTracks) {
      if (s.id == cleanId) return s;
    }
    try {
      final doc = await _db.collection('songs').doc(cleanId).get();
      if (!doc.exists) return null;
      return EnnvoSongTrack.fromDoc(doc);
    } catch (_) {
      return null;
    }
  }

  Future<String?> publishUploadedSong({
    required EnnvoUser author,
    required String title,
    required String artist,
    required String audioUrl,
    String coverUrl = '',
    String category = 'Music',
    String durationLabel = '0:00',
    int durationSeconds = 0,
    bool allowRemix = true,
    String privacy = 'public',
  }) async {
    if (author.isDemo || audioUrl.trim().isEmpty) return null;
    final cleanTitle = title.trim().isEmpty ? 'Original Song' : title.trim();
    final cleanArtist = artist.trim().isEmpty ? author.name : artist.trim();
    final resolvedCover = coverUrl.trim().isNotEmpty ? coverUrl.trim() : author.avatar;

    final autoCat = EnnvoSecurityService.instance.autoCategorize(
      title: cleanTitle,
      caption: cleanArtist,
      mediaType: 'song',
    );
    final resolvedCategory = category == 'Music' ? autoCat.category : category;
    final ref = await _db.collection('songs').add({
      'title': cleanTitle,
      'artist': cleanArtist,
      'coverUrl': resolvedCover,
      'previewUrl': audioUrl.trim(),
      'durationLabel': durationSeconds > 0 ? formatSongDuration(durationSeconds) : durationLabel,
      if (durationSeconds > 0) 'durationSeconds': durationSeconds,
      'authorId': author.uid,
      'authorName': author.name,
      'authorUsername': author.username,
      'authorAvatar': author.avatar,
      'authorVerified': author.isVerified,
      'category': resolvedCategory,
      'tags': autoCat.tags,
      'allowRemix': allowRemix,
      'privacy': privacy,
      'likesCount': 0,
      'commentsCount': 0,
      'usesCount': 0,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  /// Automatically registers an original song/audio entry in Song Lab whenever
  /// a creator posts a Reel, Story video, or Feed video post so others can discover
  /// & remix it (subject to `allowRemix`).
  Future<void> autoPublishSongFromMedia({
    required EnnvoUser author,
    required String audioOrVideoUrl,
    required String sourcePostId,
    required String sourcePostType, // 'reel' | 'story' | 'post'
    String? songTitle,
    String? songArtist,
    String? coverUrl,
    bool allowRemix = true,
  }) async {
    if (author.isDemo || audioOrVideoUrl.trim().isEmpty) return;
    try {
      final cleanTitle = (songTitle != null && songTitle.trim().isNotEmpty)
          ? songTitle.trim()
          : 'Original Audio · ${author.name}';
      final cleanArtist = (songArtist != null && songArtist.trim().isNotEmpty)
          ? songArtist.trim()
          : author.name;
      final resolvedCover = (coverUrl != null && coverUrl.trim().isNotEmpty)
          ? coverUrl.trim()
          : author.avatar;

      await _db.collection('songs').add({
        'title': cleanTitle,
        'artist': cleanArtist,
        'coverUrl': resolvedCover,
        'previewUrl': audioOrVideoUrl.trim(),
        'durationLabel': '0:30',
        'authorId': author.uid,
        'authorName': author.name,
        'authorUsername': author.username,
        'authorAvatar': author.avatar,
        'authorVerified': author.isVerified,
        'category': 'Original',
        'allowRemix': allowRemix,
        'sourcePostId': sourcePostId,
        'sourcePostType': sourcePostType,
        'likesCount': 0,
        'commentsCount': 0,
        'usesCount': 1,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Auto-publishing to Song Lab should never fail primary upload flow
    }
  }

  Future<bool> isLikedByMe({required String songId, required String uid}) async {
    if (songId.isEmpty || uid.isEmpty || uid.startsWith('demo-') || songId.startsWith('ennvo-song-')) {
      return false;
    }
    try {
      final doc = await _db.collection('songs').doc(songId).collection('likes').doc(uid).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  Future<void> toggleLike({
    required EnnvoSongTrack song,
    required EnnvoUser user,
    required bool currentlyLiked,
  }) async {
    if (user.isDemo || song.id.isEmpty || song.id.startsWith('ennvo-song-')) return;
    final songRef = _db.collection('songs').doc(song.id);
    final likeRef = songRef.collection('likes').doc(user.uid);
    if (currentlyLiked) {
      await Future.wait([
        likeRef.delete(),
        songRef.set({'likesCount': FieldValue.increment(-1)}, SetOptions(merge: true)),
      ]);
      return;
    }
    await Future.wait([
      likeRef.set({
        'userId': user.uid,
        'name': user.name,
        'avatar': user.avatar,
        'createdAt': FieldValue.serverTimestamp(),
      }),
      songRef.set({'likesCount': FieldValue.increment(1)}, SetOptions(merge: true)),
    ]);

    if (song.authorId.isNotEmpty &&
        song.authorId != user.uid &&
        !song.authorId.startsWith('demo-') &&
        song.authorId != 'ennvo-studio') {
      unawaited(
        _db.collection('notifications').doc(song.authorId).collection('items').add({
          'type': 'song_like',
          'targetType': 'song',
          'targetId': song.id,
          'songId': song.id,
          'actorId': user.uid,
          'actorName': user.name,
          'actorAvatar': user.avatar,
          'content': song.title,
          if (song.coverUrl.isNotEmpty) 'postMedia': song.coverUrl,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
      unawaited(
        PushGatewayService.instance.dispatchRemotePush(
          recipientUid: song.authorId,
          type: 'song',
          title: user.name.isNotEmpty ? user.name : 'Ennvo',
          body: 'liked your song "${song.title}"',
          avatar: user.avatar,
          songId: song.id,
          activityType: 'song_like',
          targetType: 'song',
          postMedia: song.coverUrl,
        ),
      );
    }
  }

  Stream<List<EnnvoSongComment>> subscribeComments(String songId) {
    if (songId.isEmpty || songId.startsWith('ennvo-song-')) {
      return Stream.value(const <EnnvoSongComment>[]);
    }
    return _db
        .collection('songs')
        .doc(songId)
        .collection('comments')
        .orderBy('createdAt', descending: false)
        .limit(120)
        .snapshots()
        .map((snap) => snap.docs.map(EnnvoSongComment.fromDoc).toList());
  }

  Future<void> addComment({
    required EnnvoSongTrack song,
    required EnnvoUser author,
    required String text,
  }) async {
    final clean = text.trim();
    if (author.isDemo || clean.isEmpty || song.id.isEmpty || song.id.startsWith('ennvo-song-')) {
      return;
    }
    final songRef = _db.collection('songs').doc(song.id);
    final commentRef = await songRef.collection('comments').add({
      'authorId': author.uid,
      'authorName': author.name,
      'authorAvatar': author.avatar,
      'authorVerified': author.isVerified,
      'text': clean,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await songRef.set({'commentsCount': FieldValue.increment(1)}, SetOptions(merge: true));

    if (song.authorId.isNotEmpty &&
        song.authorId != author.uid &&
        !song.authorId.startsWith('demo-') &&
        song.authorId != 'ennvo-studio') {
      unawaited(
        _db.collection('notifications').doc(song.authorId).collection('items').add({
          'type': 'song_comment',
          'targetType': 'song',
          'targetId': song.id,
          'songId': song.id,
          'commentId': commentRef.id,
          'actorId': author.uid,
          'actorName': author.name,
          'actorAvatar': author.avatar,
          'content': clean,
          if (song.coverUrl.isNotEmpty) 'postMedia': song.coverUrl,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        }),
      );
      unawaited(
        PushGatewayService.instance.dispatchRemotePush(
          recipientUid: song.authorId,
          type: 'song',
          title: author.name.isNotEmpty ? author.name : 'Ennvo',
          body: 'commented on "${song.title}": $clean',
          avatar: author.avatar,
          songId: song.id,
          commentId: commentRef.id,
          activityType: 'song_comment',
          targetType: 'song',
          postMedia: song.coverUrl,
        ),
      );
    }
  }

  Future<void> deleteComment({
    required String songId,
    required String commentId,
  }) async {
    if (songId.isEmpty || commentId.isEmpty || songId.startsWith('ennvo-song-')) return;
    final songRef = _db.collection('songs').doc(songId);
    await Future.wait([
      songRef.collection('comments').doc(commentId).delete(),
      songRef.set({'commentsCount': FieldValue.increment(-1)}, SetOptions(merge: true)),
    ]);
  }

  Future<void> updateAllowRemix({
    required String songId,
    required bool allowRemix,
  }) async {
    if (songId.isEmpty || songId.startsWith('ennvo-song-')) return;
    await _db.collection('songs').doc(songId).set({
      'allowRemix': allowRemix,
    }, SetOptions(merge: true));
  }

  Future<void> incrementUseCount(String songId) async {
    if (songId.isEmpty || songId.startsWith('ennvo-song-')) return;
    try {
      await _db.collection('songs').doc(songId).set({
        'usesCount': FieldValue.increment(1),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  Future<void> updateSongDuration(String songId, int durationSeconds) async {
    if (songId.isEmpty || songId.startsWith('ennvo-song-') || durationSeconds <= 0) return;
    try {
      await _db.collection('songs').doc(songId).update({
        'durationSeconds': durationSeconds,
        'durationLabel': formatSongDuration(durationSeconds),
      });
    } catch (_) {}
  }

  Future<List<EnnvoSongTrack>> fetchUserSongs(String uid) async {
    if (uid.isEmpty || uid.startsWith('demo-')) return const [];
    try {
      final snap = await _db
          .collection('songs')
          .where('authorId', isEqualTo: uid)
          .orderBy('createdAt', descending: true)
          .limit(60)
          .get()
          .timeout(const Duration(seconds: 6));
      return snap.docs.map(EnnvoSongTrack.fromDoc).toList();
    } catch (_) {
      try {
        final fallback = await _db
            .collection('songs')
            .where('authorId', isEqualTo: uid)
            .limit(60)
            .get();
        final list = fallback.docs.map(EnnvoSongTrack.fromDoc).toList()
          ..sort((a, b) => (b.createdAt?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.createdAt?.millisecondsSinceEpoch ?? 0));
        return list;
      } catch (_) {
        return const [];
      }
    }
  }

  static const String _kSongsCacheKey = 'ennvo_song_lab_cache_v1';

  Future<List<EnnvoSongTrack>> loadCachedSongs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kSongsCacheKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => EnnvoSongTrack.fromMap(Map<String, dynamic>.from(m)))
            .where((t) => t.previewUrl.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveCachedSongs(List<EnnvoSongTrack> tracks) async {
    if (tracks.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = tracks.take(40).map((t) => <String, dynamic>{
            'id': t.id,
            'title': t.title,
            'artist': t.artist,
            'coverUrl': t.coverUrl,
            'previewUrl': t.previewUrl,
            'durationLabel': t.durationLabel,
            'durationSeconds': t.durationSeconds,
            'authorId': t.authorId,
            'authorName': t.authorName,
            'authorUsername': t.authorUsername,
            'authorAvatar': t.authorAvatar,
            'authorVerified': t.authorVerified,
            'category': t.category,
            'likesCount': t.likesCount,
            'commentsCount': t.commentsCount,
            'usesCount': t.usesCount,
            'allowRemix': t.allowRemix,
          }).toList();
      await prefs.setString(_kSongsCacheKey, jsonEncode(encoded));
    } catch (_) {}
  }

  /// Searches full-length songs via Ennvo's live Song Lab API proxy
  /// (Audius, JioSaavn full 320kbps AAC, Deezer), with iTunes fallback.
  Future<List<EnnvoSongTrack>> searchExternalSongs(String query, {int limit = 20}) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    // 1. Primary: Ennvo server proxy returning full-length playable tracks
    try {
      final proxyUri = Uri.https('ennvo.vercel.app', '/api/song-lab/search', {
        'q': clean,
        'limit': '$limit',
      });
      final res = await http.get(proxyUri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final items = decoded is Map ? decoded['items'] : null;
        if (items is List && items.isNotEmpty) {
          final out = <EnnvoSongTrack>[];
          for (final raw in items) {
            if (raw is! Map) continue;
            final audioUrl = (raw['audioUrl'] ?? raw['previewUrl'] ?? '').toString().trim();
            if (audioUrl.isEmpty) continue;
            final trackId = (raw['id'] ?? audioUrl.hashCode).toString();
            final art = (raw['coverUrl'] ?? '').toString().trim();
            final secs = ((raw['duration'] as num?)?.toInt() ?? 180).clamp(1, 3600);
            out.add(EnnvoSongTrack(
              id: 'api_$trackId',
              title: (raw['title'] ?? 'Song').toString(),
              artist: (raw['artist'] ?? 'Artist').toString(),
              coverUrl: art,
              previewUrl: audioUrl,
              durationSeconds: secs,
              durationLabel: formatSongDuration(secs),
              authorId: 'song_lab_api',
              authorName: (raw['artist'] ?? 'Song Lab').toString(),
              authorAvatar: art,
              category: (raw['category'] ?? raw['genre'] ?? 'Full').toString(),
            ));
          }
          if (out.isNotEmpty) return out;
        }
      }
    } catch (_) {}

    // 2. Fallback: iTunes public search
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': clean,
        'media': 'music',
        'entity': 'song',
        'limit': '$limit',
      });
      final res = await http.get(uri).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      final results = (decoded is Map ? decoded['results'] : null);
      if (results is! List) return const [];
      final out = <EnnvoSongTrack>[];
      for (final raw in results) {
        if (raw is! Map) continue;
        final preview = (raw['previewUrl'] ?? '').toString().trim();
        if (preview.isEmpty) continue;
        final trackId = (raw['trackId'] ?? preview.hashCode).toString();
        final art = (raw['artworkUrl100'] ?? '')
            .toString()
            .replaceAll('100x100bb', '400x400bb');
        final millis = (raw['trackTimeMillis'] as num?)?.toInt() ?? 0;
        final secs = millis > 0 ? (millis ~/ 1000).clamp(1, 3600) : 30;
        out.add(EnnvoSongTrack(
          id: 'api_$trackId',
          title: (raw['trackName'] ?? 'Song').toString(),
          artist: (raw['artistName'] ?? 'Artist').toString(),
          coverUrl: art,
          previewUrl: preview,
          durationSeconds: secs,
          durationLabel: formatSongDuration(secs),
          authorId: 'song_lab_api',
          authorName: (raw['artistName'] ?? 'Song Lab').toString(),
          authorAvatar: art,
          category: (raw['primaryGenreName'] ?? 'API').toString(),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> deleteSong(String songId) async {
    if (songId.isEmpty || songId.startsWith('ennvo-song-') || songId.startsWith('api_')) return;
    await _db.collection('songs').doc(songId).delete();
  }

  Future<void> updateSongPrivacy(String songId, String privacy) async {
    if (songId.isEmpty || songId.startsWith('ennvo-song-') || songId.startsWith('api_')) return;
    await _db.collection('songs').doc(songId).set({
      'privacy': privacy,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
