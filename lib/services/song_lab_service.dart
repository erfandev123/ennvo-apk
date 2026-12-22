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
  }) async {
    if (author.isDemo || audioUrl.trim().isEmpty) return null;
    final cleanTitle = title.trim().isEmpty ? 'Original Song' : title.trim();
    final cleanArtist = artist.trim().isEmpty ? author.name : artist.trim();
    final resolvedCover = coverUrl.trim().isNotEmpty ? coverUrl.trim() : author.avatar;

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
      'category': category,
      'allowRemix': allowRemix,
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
}
