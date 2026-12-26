import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/ennvo_user.dart';
import '../models/song_track.dart';
import '../services/audio_playback_service.dart';
import '../services/song_lab_service.dart';
import '../theme/ennvo_theme.dart';
import 'ennvo_media_image.dart';

/// Picker launched from Chat's File/Attach menu -> Song button.
/// Shows user-uploaded Ennvo songs first, then live Song Lab API results.
/// Lets users preview in background OR invite a friend to Listen Together.
class ChatSongPickerSheet extends StatefulWidget {
  final String conversationId;
  final EnnvoUser currentUser;
  final VoidCallback? onSongStarted;

  const ChatSongPickerSheet({
    super.key,
    required this.conversationId,
    required this.currentUser,
    this.onSongStarted,
  });

  @override
  State<ChatSongPickerSheet> createState() => _ChatSongPickerSheetState();
}

class _ChatSongPickerSheetState extends State<ChatSongPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  List<EnnvoSongTrack> _userSongs = const [];
  List<EnnvoSongTrack> _apiSongs = const [];
  bool _loading = true;
  bool _searchingApi = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final cached = await SongLabService.instance.loadCachedSongs();
    if (mounted && cached.isNotEmpty) {
      setState(() {
        _userSongs = cached;
        _loading = false;
      });
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('songs')
          .orderBy('createdAt', descending: true)
          .limit(35)
          .get()
          .timeout(const Duration(seconds: 6));
      final loaded = snap.docs
          .map(EnnvoSongTrack.fromDoc)
          .where((t) => t.previewUrl.trim().isNotEmpty)
          .toList();
      if (loaded.isNotEmpty) {
        unawaited(SongLabService.instance.saveCachedSongs(loaded));
      }
      if (!mounted) return;
      setState(() {
        _userSongs = loaded.isNotEmpty
            ? loaded
            : (cached.isNotEmpty ? cached : SongLabService.fallbackStarterTracks);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (_userSongs.isEmpty) _userSongs = SongLabService.fallbackStarterTracks;
        _loading = false;
      });
    }
  }

  void _onQueryChanged(String value) {
    final q = value.trim();
    setState(() => _query = q);
    _debounce?.cancel();
    if (q.length < 2) {
      setState(() {
        _apiSongs = const [];
        _searchingApi = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      setState(() => _searchingApi = true);
      final hits = await SongLabService.instance.searchExternalSongs(q, limit: 14);
      if (!mounted || _query != q) return;
      setState(() {
        _apiSongs = hits;
        _searchingApi = false;
      });
    });
  }

  List<EnnvoSongTrack> _visibleSongs() {
    final q = _query.toLowerCase();
    final localMatches = q.isEmpty
        ? _userSongs
        : _userSongs
            .where((t) =>
                t.title.toLowerCase().contains(q) ||
                t.artist.toLowerCase().contains(q) ||
                t.category.toLowerCase().contains(q))
            .toList();
    final seen = localMatches.map((e) => e.id).toSet();
    final apiMatches = _apiSongs.where((t) => seen.add(t.id)).toList();
    return [...localMatches, ...apiMatches];
  }

  Future<void> _playSolo(EnnvoSongTrack track) async {
    await EnnvoAudioPlaybackService.instance.playUrl(
      track.previewUrl,
      ownerId: 'chat_song_${track.id}',
    );
    widget.onSongStarted?.call();
  }

  Future<void> _inviteListenTogether(EnnvoSongTrack track) async {
    await EnnvoAudioPlaybackService.instance.playUrl(
      track.previewUrl,
      ownerId: 'listen_together_${track.id}',
      toggleIfSame: false,
    );
    if (!widget.currentUser.isDemo && widget.conversationId.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('conversations')
            .doc(widget.conversationId)
            .set({
          'listenSession': {
            'songId': track.id,
            'title': track.title,
            'artist': track.artist,
            'coverUrl': track.coverUrl,
            'audioUrl': track.previewUrl,
            'hostUid': widget.currentUser.uid,
            'hostName': widget.currentUser.name,
            'status': 'pending',
            'acceptedBy': <String>[widget.currentUser.uid],
            'isPlaying': true,
            'updatedAt': FieldValue.serverTimestamp(),
          },
        }, SetOptions(merge: true));
      } catch (_) {}
    }
    widget.onSongStarted?.call();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final fg = isDark ? EnnvoColors.darkTextPrimary : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final chipBg = isDark ? EnnvoColors.darkCard : const Color(0xFFF1F5F9);
    final songs = _visibleSongs();

    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.72,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
              child: Row(
                children: [
                  const Icon(Icons.music_note_rounded, color: Color(0xFFEC4899), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Song & Listen Together',
                      style: TextStyle(color: fg, fontSize: 16.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: muted),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onQueryChanged,
                style: TextStyle(color: fg, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search Ennvo songs or Song Lab API...',
                  hintStyle: TextStyle(color: muted, fontSize: 13.5),
                  prefixIcon: Icon(Icons.search_rounded, color: muted, size: 19),
                  suffixIcon: _searchingApi
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                  filled: true,
                  fillColor: chipBg,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _loading && songs.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : songs.isEmpty
                      ? Center(
                          child: Text(
                            'No songs found. Try another keyword.',
                            style: TextStyle(color: muted),
                          ),
                        )
                      : ValueListenableBuilder<String?>(
                          valueListenable: EnnvoAudioPlaybackService.instance.activeUrl,
                          builder: (_, activeUrl, __) {
                            return ListView.separated(
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                              itemCount: songs.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 6),
                              itemBuilder: (_, idx) {
                                final track = songs[idx];
                                final isPlayingThis = activeUrl == track.previewUrl;
                                return Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isPlayingThis
                                        ? EnnvoColors.primaryBlue.withValues(alpha: 0.12)
                                        : chipBg.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: SizedBox(
                                          width: 46,
                                          height: 46,
                                          child: EnnvoMediaImage(
                                            source: track.coverUrl,
                                            fit: BoxFit.cover,
                                            memCacheWidth: 120,
                                            errorWidget: (_) => Container(
                                              color: EnnvoColors.primaryBlue.withValues(alpha: 0.2),
                                              child: const Icon(Icons.music_note_rounded, color: EnnvoColors.primaryBlue),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: fg,
                                                fontSize: 13.8,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${track.artist}${track.authorId == 'song_lab_api' ? ' • API' : ' • Ennvo'}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(color: muted, fontSize: 11.8),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Play in background',
                                        onPressed: () => _playSolo(track),
                                        icon: Icon(
                                          isPlayingThis
                                              ? Icons.pause_circle_filled_rounded
                                              : Icons.play_circle_filled_rounded,
                                          color: EnnvoColors.primaryBlue,
                                          size: 28,
                                        ),
                                      ),
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          backgroundColor: const Color(0xFFEC4899),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          minimumSize: Size.zero,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                        ),
                                        onPressed: () => _inviteListenTogether(track),
                                        child: const Text('Listen', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
