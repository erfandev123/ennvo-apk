import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import '../models/ennvo_user.dart';
import '../services/drafts_and_songs_service.dart';
import '../services/search_service.dart';
import '../theme/ennvo_theme.dart';
import '../utils/discovery_logic.dart';
import 'ennvo_avatar.dart';
import 'ennvo_icons.dart';

LinearGradient ennvoSheetGradient(bool isDark) {
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: isDark
        ? const [Color(0xFF0B111E), Color(0xFF070A12), Color(0xFF04060B)]
        : const [Color(0xFFF3F8FF), Color(0xFFFAFDFE), Colors.white],
  );
}

const List<String> _presetLocations = [
  'Dhaka, Bangladesh',
  'Chattogram, Bangladesh',
  'Sylhet, Bangladesh',
  'Rajshahi, Bangladesh',
  'Khulna, Bangladesh',
  'Cox\'s Bazar, Bangladesh',
  'London, UK',
  'New York, USA',
  'Tokyo, Japan',
  'Dubai, UAE',
  'Singapore',
  'Toronto, Canada',
];

Future<String?> _detectGpsPlaceName() async {
  try {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 7),
      ),
    );
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'lat': pos.latitude.toStringAsFixed(5),
        'lon': pos.longitude.toStringAsFixed(5),
        'format': 'jsonv2',
        'accept-language': 'en',
      });
      final res = await http
          .get(uri, headers: {'User-Agent': 'EnnvoAndroid/2.2'})
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['address'] is Map) {
          final addr = data['address'] as Map;
          final city = (addr['city'] ??
                  addr['town'] ??
                  addr['village'] ??
                  addr['state_district'] ??
                  addr['state'] ??
                  '')
              .toString()
              .trim();
          final country = (addr['country'] ?? '').toString().trim();
          if (city.isNotEmpty && country.isNotEmpty) return '$city, $country';
          if (country.isNotEmpty) return country;
        }
      }
    } catch (_) {}
    return 'Near ${pos.latitude.toStringAsFixed(2)}, ${pos.longitude.toStringAsFixed(2)}';
  } catch (_) {
    return null;
  }
}

/// Unified swipe-up fullscreen Song Picker used across Reels, Stories, Text Stories & Post Maker.
Future<EnnvoSongItem?> showEnnvoSongPicker(
  BuildContext context, {
  String? currentUserId,
  String? initialSelectedTitle,
}) async {
  return showModalBottomSheet<EnnvoSongItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _EnnvoSongPickerSheet(
      currentUserId: currentUserId,
      initialSelectedTitle: initialSelectedTitle,
    ),
  );
}

class _EnnvoSongPickerSheet extends StatefulWidget {
  final String? currentUserId;
  final String? initialSelectedTitle;

  const _EnnvoSongPickerSheet({
    this.currentUserId,
    this.initialSelectedTitle,
  });

  @override
  State<_EnnvoSongPickerSheet> createState() => _EnnvoSongPickerSheetState();
}

class _EnnvoSongPickerSheetState extends State<_EnnvoSongPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  int _tab = 0; // 0 = Discover, 1 = Saved
  List<EnnvoSongItem> _tracks = SavedSongsService.curatedSongs;
  List<EnnvoSongItem> _saved = const [];
  bool _loading = true;

  VideoPlayerController? _audioCtrl;
  String? _playingKey;
  bool _loadingAudio = false;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final results = await Future.wait([
      SavedSongsService.instance.searchOnlineSongs(''),
      SavedSongsService.instance.getSavedSongs(),
    ]);
    if (!mounted) return;
    setState(() {
      _tracks = results[0];
      _saved = results[1];
      _loading = false;
    });
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 380), () async {
      if (!mounted) return;
      setState(() => _loading = true);
      final found = await SavedSongsService.instance.searchOnlineSongs(value);
      if (!mounted) return;
      setState(() {
        _tracks = found;
        _loading = false;
      });
    });
  }

  Future<void> _togglePreview(EnnvoSongItem song) async {
    if (song.previewUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Selected "${song.title}"'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1000),
        ),
      );
      return;
    }

    if (_playingKey == song.normalizedKey) {
      await _stopPreview();
      return;
    }

    await _stopPreview();
    setState(() {
      _playingKey = song.normalizedKey;
      _loadingAudio = true;
    });

    final ctrl = VideoPlayerController.networkUrl(Uri.parse(song.previewUrl));
    _audioCtrl = ctrl;
    try {
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.play();
      if (mounted) setState(() => _loadingAudio = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _playingKey = null;
          _loadingAudio = false;
        });
      }
    }
  }

  Future<void> _stopPreview() async {
    final prev = _audioCtrl;
    _audioCtrl = null;
    if (mounted) {
      setState(() {
        _playingKey = null;
        _loadingAudio = false;
      });
    }
    try {
      await prev?.dispose();
    } catch (_) {}
  }

  Future<void> _toggleSave(EnnvoSongItem song) async {
    await SavedSongsService.instance.toggleSaveSong(
      song,
      userId: widget.currentUserId,
    );
    final updated = await SavedSongsService.instance.getSavedSongs();
    if (mounted) setState(() => _saved = updated);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _audioCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final query = _searchCtrl.text.trim().toLowerCase();

    final list = _tab == 1
        ? _saved.where((s) =>
            query.isEmpty ||
            s.title.toLowerCase().contains(query) ||
            s.artist.toLowerCase().contains(query)).toList()
        : _tracks;

    final savedKeys = _saved.map((e) => e.normalizedKey).toSet();

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.97,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 14, 6),
                child: Row(
                  children: [
                    const Icon(Icons.music_note_rounded, color: EnnvoColors.primaryBlue, size: 22),
                    const SizedBox(width: 8),
                    Text(
                      'Add Song',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () {
                        _stopPreview();
                        Navigator.of(ctx).pop();
                      },
                      icon: Icon(Icons.close_rounded, color: muted),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) {
                    if (_tab == 0) {
                      _onSearchChanged(v);
                    } else {
                      setState(() {});
                    }
                  },
                  style: TextStyle(color: fg, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search any song, mood or artist...',
                    hintStyle: TextStyle(color: muted, fontSize: 13.5),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 8),
                      child: EnnvoSearchIcon(size: 17, color: muted, bold: true),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.clear_rounded, color: muted, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              _onSearchChanged('');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.05),
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final entry in [(0, 'Discover'), (1, 'Saved (${_saved.length})')])
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: GestureDetector(
                          onTap: () => setState(() => _tab = entry.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: _tab == entry.$1
                                  ? EnnvoColors.primaryBlue
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : Colors.black.withValues(alpha: 0.06)),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              entry.$2,
                              style: TextStyle(
                                color: _tab == entry.$1 ? Colors.white : fg,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _loading && _tab == 0
                    ? const Center(child: CircularProgressIndicator())
                    : list.isEmpty
                        ? Center(
                            child: Text(
                              _tab == 1
                                  ? 'No saved songs yet. Tap bookmark on any song!'
                                  : 'No songs matched your search.',
                              style: TextStyle(color: muted, fontSize: 13.5),
                            ),
                          )
                        : ListView.separated(
                            controller: scrollCtrl,
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            itemCount: list.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              color: muted.withValues(alpha: 0.14),
                            ),
                            itemBuilder: (_, idx) {
                              final track = list[idx];
                              final isPlaying = _playingKey == track.normalizedKey;
                              final isSaved = savedKeys.contains(track.normalizedKey);
                              final isSelected = widget.initialSelectedTitle == track.title;

                              return InkWell(
                                onTap: () => _togglePreview(track),
                                borderRadius: BorderRadius.circular(14),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  child: Row(
                                    children: [
                                      Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(12),
                                            child: track.coverUrl.isNotEmpty
                                                ? Image.network(
                                                    track.coverUrl,
                                                    width: 48,
                                                    height: 48,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, __, ___) => _fallbackArt(),
                                                  )
                                                : _fallbackArt(),
                                          ),
                                          Container(
                                            width: 48,
                                            height: 48,
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(
                                                alpha: isPlaying ? 0.45 : 0.22,
                                              ),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: isPlaying && _loadingAudio
                                                ? const Center(
                                                    child: SizedBox(
                                                      width: 18,
                                                      height: 18,
                                                      child: CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  )
                                                : Icon(
                                                    isPlaying
                                                        ? Icons.pause_rounded
                                                        : Icons.play_arrow_rounded,
                                                    color: Colors.white,
                                                    size: 24,
                                                  ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w600,
                                                color: isSelected
                                                    ? EnnvoColors.primaryBlue
                                                    : fg,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${track.artist} · ${track.durationLabel}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 12.2, color: muted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => _toggleSave(track),
                                        icon: EnnvoBookmarkIcon(
                                          size: 20,
                                          color: isSaved ? const Color(0xFFFACC15) : muted,
                                          filled: isSaved,
                                          glow: false,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      GestureDetector(
                                        onTap: () {
                                          _stopPreview();
                                          Navigator.of(ctx).pop(track);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 7,
                                          ),
                                          decoration: BoxDecoration(
                                            color: EnnvoColors.primaryBlue,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: const Text(
                                            'Use',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fallbackArt() {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: EnnvoColors.primaryBlue.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(Icons.music_note_rounded, color: EnnvoColors.primaryBlue),
    );
  }
}

/// Song Action Menu shown when tapping ANY song badge/disc on Reels, Feed, or Stories.
Future<void> showEnnvoSongActionSheet(
  BuildContext context, {
  required String currentUserId,
  required String songTitle,
  required String songArtist,
  String? songUrl,
  String? coverUrl,
  bool? isReelMuted,
  VoidCallback? onToggleReelMute,
  required void Function(EnnvoSongItem song) onUseSong,
}) async {
  final song = EnnvoSongItem(
    id: '${songTitle.hashCode}',
    title: songTitle.trim().isNotEmpty ? songTitle.trim() : 'Original Audio',
    artist: songArtist.trim().isNotEmpty ? songArtist.trim() : 'Ennvo Creator',
    coverUrl: coverUrl ?? '',
    previewUrl: songUrl ?? '',
  );

  await showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _EnnvoSongActionSheet(
      currentUserId: currentUserId,
      song: song,
      isReelMuted: isReelMuted,
      onToggleReelMute: onToggleReelMute,
      onUseSong: onUseSong,
    ),
  );
}

class _EnnvoSongActionSheet extends StatefulWidget {
  final String currentUserId;
  final EnnvoSongItem song;
  final bool? isReelMuted;
  final VoidCallback? onToggleReelMute;
  final void Function(EnnvoSongItem song) onUseSong;

  const _EnnvoSongActionSheet({
    required this.currentUserId,
    required this.song,
    this.isReelMuted,
    this.onToggleReelMute,
    required this.onUseSong,
  });

  @override
  State<_EnnvoSongActionSheet> createState() => _EnnvoSongActionSheetState();
}

class _EnnvoSongActionSheetState extends State<_EnnvoSongActionSheet> {
  bool _isSaved = false;
  VideoPlayerController? _previewCtrl;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _checkSaved();
  }

  Future<void> _checkSaved() async {
    final s = await SavedSongsService.instance.isSongSaved(
      widget.song.title,
      widget.song.artist,
    );
    if (mounted) setState(() => _isSaved = s);
  }

  Future<void> _togglePreview() async {
    if (widget.song.previewUrl.isEmpty) return;
    if (_playing) {
      await _previewCtrl?.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    if (_previewCtrl == null) {
      final ctrl = VideoPlayerController.networkUrl(Uri.parse(widget.song.previewUrl));
      _previewCtrl = ctrl;
      try {
        await ctrl.initialize();
        await ctrl.setLooping(true);
      } catch (_) {}
    }
    await _previewCtrl?.play();
    if (mounted) setState(() => _playing = true);
  }

  @override
  void dispose() {
    _previewCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Container(
      decoration: BoxDecoration(
        gradient: ennvoSheetGradient(isDark),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [EnnvoColors.primaryBlue, Color(0xFF38BDF8)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (widget.song.previewUrl.isNotEmpty)
                    IconButton(
                      onPressed: _togglePreview,
                      icon: Icon(
                        _playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                        color: EnnvoColors.primaryBlue,
                        size: 36,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onUseSong(widget.song);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      icon: const Icon(Icons.video_call_rounded, size: 20),
                      label: const Text(
                        'Use this song',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final saved = await SavedSongsService.instance.toggleSaveSong(
                          widget.song,
                          userId: widget.currentUserId,
                        );
                        if (!mounted) return;
                        setState(() => _isSaved = saved);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(saved ? 'Song saved to your library' : 'Removed from saved songs'),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(milliseconds: 1200),
                            ),
                          );
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _isSaved ? const Color(0xFFEAB308) : fg,
                        side: BorderSide(
                          color: _isSaved
                              ? const Color(0xFFEAB308)
                              : muted.withValues(alpha: 0.35),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      icon: EnnvoBookmarkIcon(
                        size: 18,
                        color: _isSaved ? const Color(0xFFFACC15) : fg,
                        filled: _isSaved,
                        glow: false,
                      ),
                      label: Text(
                        _isSaved ? 'Saved' : 'Save song',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
              if (widget.onToggleReelMute != null && widget.isReelMuted != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onToggleReelMute!.call();
                    },
                    icon: Icon(
                      widget.isReelMuted! ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                      color: muted,
                    ),
                    label: Text(
                      widget.isReelMuted! ? 'Unmute Video Audio' : 'Mute Video Audio',
                      style: TextStyle(color: muted, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Unified swipe-up fullscreen Borderless Location Picker.
Future<String?> showEnnvoLocationPicker(
  BuildContext context, {
  String? currentLocation,
}) async {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _EnnvoLocationPickerSheet(currentLocation: currentLocation),
  );
}

class _EnnvoLocationPickerSheet extends StatefulWidget {
  final String? currentLocation;
  const _EnnvoLocationPickerSheet({this.currentLocation});

  @override
  State<_EnnvoLocationPickerSheet> createState() => _EnnvoLocationPickerSheetState();
}

class _EnnvoLocationPickerSheetState extends State<_EnnvoLocationPickerSheet> {
  final TextEditingController _ctrl = TextEditingController();
  bool _detecting = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final query = _ctrl.text.trim();
    final filtered = query.isEmpty
        ? _presetLocations
        : _presetLocations
            .where((c) => c.toLowerCase().contains(query.toLowerCase()))
            .toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.76,
      minChildSize: 0.5,
      maxChildSize: 0.97,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_rounded, color: EnnvoColors.primaryBlue),
                    const SizedBox(width: 8),
                    Text(
                      'Add Location',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg),
                    ),
                    const Spacer(),
                    if (widget.currentLocation != null)
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(''),
                        child: const Text('Remove', style: TextStyle(color: EnnvoColors.danger)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _ctrl,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (v) {
                    if (v.trim().isNotEmpty) Navigator.of(ctx).pop(v.trim());
                  },
                  style: TextStyle(color: fg, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search city or neighborhood...',
                    hintStyle: TextStyle(color: muted, fontSize: 13.5),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 8),
                      child: EnnvoSearchIcon(size: 17, color: muted, bold: true),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    filled: true,
                    fillColor: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.05),
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              // Borderless flat list rows directly on sheet canvas
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: const Icon(Icons.my_location_rounded, color: EnnvoColors.primaryBlue),
                      title: Text(
                        _detecting ? 'Detecting GPS location...' : 'Use Current GPS Location',
                        style: const TextStyle(
                          color: EnnvoColors.primaryBlue,
                          fontWeight: FontWeight.w600,
                          fontSize: 14.5,
                        ),
                      ),
                      trailing: _detecting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                      onTap: _detecting
                          ? null
                          : () async {
                              setState(() => _detecting = true);
                              final place = await _detectGpsPlaceName();
                              if (!mounted) return;
                              setState(() => _detecting = false);
                              if (place != null && ctx.mounted) {
                                Navigator.of(ctx).pop(place);
                              }
                            },
                    ),
                    Divider(height: 1, color: muted.withValues(alpha: 0.14)),
                    if (query.isNotEmpty) ...[
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: const Icon(Icons.add_location_alt_rounded, color: EnnvoColors.primaryBlue),
                        title: Text(
                          'Use "$query"',
                          style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 14.5),
                        ),
                        onTap: () => Navigator.of(ctx).pop(query),
                      ),
                      Divider(height: 1, color: muted.withValues(alpha: 0.14)),
                    ],
                    for (final city in filtered) ...[
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: Icon(Icons.place_outlined, color: muted, size: 21),
                        title: Text(
                          city,
                          style: TextStyle(
                            color: widget.currentLocation == city ? EnnvoColors.primaryBlue : fg,
                            fontWeight: widget.currentLocation == city
                                ? FontWeight.w600
                                : FontWeight.w400,
                            fontSize: 14.5,
                          ),
                        ),
                        trailing: widget.currentLocation == city
                            ? const Icon(Icons.check_rounded, color: EnnvoColors.primaryBlue)
                            : null,
                        onTap: () => Navigator.of(ctx).pop(city),
                      ),
                      Divider(height: 1, color: muted.withValues(alpha: 0.12)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unified swipe-up fullscreen Borderless Mention Friends Picker.
Future<List<EnnvoUser>?> showEnnvoMentionPicker(
  BuildContext context, {
  required String currentUid,
  required List<EnnvoUser> initialSelected,
}) async {
  return showModalBottomSheet<List<EnnvoUser>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _EnnvoMentionPickerSheet(
      currentUid: currentUid,
      initialSelected: initialSelected,
    ),
  );
}

class _EnnvoMentionPickerSheet extends StatefulWidget {
  final String currentUid;
  final List<EnnvoUser> initialSelected;

  const _EnnvoMentionPickerSheet({
    required this.currentUid,
    required this.initialSelected,
  });

  @override
  State<_EnnvoMentionPickerSheet> createState() => _EnnvoMentionPickerSheetState();
}

class _EnnvoMentionPickerSheetState extends State<_EnnvoMentionPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late List<EnnvoUser> _selected;
  List<EnnvoUser> _candidates = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _selected = List<EnnvoUser>.from(widget.initialSelected);
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    final cached = SearchService.instance.cachedUsers
        .where((u) => u.uid != widget.currentUid)
        .toList();
    if (cached.isNotEmpty && mounted) {
      setState(() {
        _candidates = cached;
        _loading = false;
      });
    }
    final all = await SearchService.instance.fetchUsersDirectory(limitCount: 80);
    if (!mounted) return;
    setState(() {
      _candidates = all.where((u) => u.uid != widget.currentUid).toList();
      _loading = false;
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final filtered = filterUsersByQuery(_candidates, _searchCtrl.text);

    return DraggableScrollableSheet(
      initialChildSize: 0.76,
      minChildSize: 0.5,
      maxChildSize: 0.97,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
                child: Row(
                  children: [
                    const Icon(Icons.alternate_email_rounded, color: EnnvoColors.primaryBlue),
                    const SizedBox(width: 8),
                    Text(
                      'Mention Friends',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(_selected),
                      child: const Text(
                        'Done',
                        style: TextStyle(
                          color: EnnvoColors.primaryBlue,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: fg, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search friends by name or @username...',
                    hintStyle: TextStyle(color: muted, fontSize: 13.5),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 8),
                      child: EnnvoSearchIcon(size: 17, color: muted, bold: true),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    filled: true,
                    fillColor: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.05),
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              // Borderless flat list rows directly on sheet canvas
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: muted.withValues(alpha: 0.14),
                        ),
                        itemBuilder: (_, idx) {
                          final friend = filtered[idx];
                          final picked = _selected.any((f) => f.uid == friend.uid);
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            leading: EnnvoAvatar(
                              imageUrl: friend.avatar,
                              fallbackName: friend.name,
                              radius: 21,
                            ),
                            title: Text(
                              friend.name,
                              style: TextStyle(color: fg, fontWeight: FontWeight.w500, fontSize: 14.5),
                            ),
                            subtitle: Text(
                              '@${friend.username}',
                              style: TextStyle(color: muted, fontSize: 12.5),
                            ),
                            trailing: Icon(
                              picked
                                  ? Icons.check_circle_rounded
                                  : Icons.add_circle_outline_rounded,
                              color: picked ? EnnvoColors.primaryBlue : muted,
                            ),
                            onTap: () {
                              setState(() {
                                if (picked) {
                                  _selected.removeWhere((f) => f.uid == friend.uid);
                                } else {
                                  _selected.add(friend);
                                }
                              });
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
