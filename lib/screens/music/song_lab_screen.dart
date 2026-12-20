import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/ennvo_user.dart';
import '../../models/song_track.dart';
import '../../services/audio_playback_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/reels_service.dart';
import '../../services/song_lab_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../create/reel_story_studio_screen.dart';

class SongLabScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ValueChanged<EnnvoUser>? onOpenProfile;
  final VoidCallback? onRequireAccount;
  final String? initialSongId;
  final bool openComments;

  const SongLabScreen({
    super.key,
    required this.currentUser,
    this.onOpenProfile,
    this.onRequireAccount,
    this.initialSongId,
    this.openComments = false,
  });

  @override
  State<SongLabScreen> createState() => _SongLabScreenState();
}

class _SongLabScreenState extends State<SongLabScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  StreamSubscription<List<EnnvoSongTrack>>? _songsSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<EnnvoSongTrack> _songs = SongLabService.fallbackStarterTracks;
  Set<String> _followingIds = {};
  final Set<String> _likedSongIds = {};
  final Map<String, int> _likeDelta = {};

  String _tab = 'trending'; // 'trending' | 'for_you' | 'following' | 'my_songs'
  String _query = '';
  EnnvoSongTrack? _playingSong;
  bool _handledInitialTarget = false;

  @override
  void initState() {
    super.initState();
    _songsSub = SongLabService.instance.subscribeSongs().listen((list) {
      if (!mounted) return;
      setState(() => _songs = list);
      _hydrateLikes(list);
      _maybeHandleInitialTarget(list);
    }, onError: (_) {});

    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (mounted) setState(() => _followingIds = ids);
    }, onError: (_) {});
  }

  Future<void> _hydrateLikes(List<EnnvoSongTrack> list) async {
    if (widget.currentUser.isDemo || widget.currentUser.uid.isEmpty) return;
    final checks = list.take(24).toList();
    final results = await Future.wait(
      checks.map(
        (s) => SongLabService.instance.isLikedByMe(
          songId: s.id,
          uid: widget.currentUser.uid,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < checks.length; i++) {
        if (results[i]) {
          _likedSongIds.add(checks[i].id);
        } else {
          _likedSongIds.remove(checks[i].id);
        }
      }
    });
  }

  Future<void> _maybeHandleInitialTarget(List<EnnvoSongTrack> list) async {
    if (_handledInitialTarget) return;
    final targetId = (widget.initialSongId ?? '').trim();
    if (targetId.isEmpty) return;
    _handledInitialTarget = true;

    var match = list.where((s) => s.id == targetId).firstOrNull;
    match ??= await SongLabService.instance.fetchSongById(targetId);
    if (!mounted || match == null) return;

    await _togglePlaySong(match, autoOnly: true);
    if (!mounted) return;
    if (widget.openComments) {
      _openCommentsSheet(match);
    }
  }

  @override
  void dispose() {
    EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('song_lab_');
    _songsSub?.cancel();
    _followingSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _requireRealAccount(String action) {
    if (!widget.currentUser.isDemo) return true;
    widget.onRequireAccount?.call();
    if (widget.onRequireAccount == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Create an account to $action'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return false;
  }

  Future<void> _togglePlaySong(EnnvoSongTrack song, {bool autoOnly = false}) async {
    final url = song.previewUrl.trim();
    if (url.isEmpty) return;
    final audio = EnnvoAudioPlaybackService.instance;
    final isSameActive = _playingSong?.id == song.id && audio.activeUrl.value == url;
    if (autoOnly && isSameActive && audio.isPlaying.value) return;

    setState(() => _playingSong = song);
    await audio.setMuted(false);
    await audio.playUrl(
      url,
      loop: false,
      toggleIfSame: !autoOnly,
      ownerId: 'song_lab_${song.id}',
    );
  }

  Future<void> _toggleLike(EnnvoSongTrack song) async {
    if (!_requireRealAccount('like songs')) return;
    if (song.id.startsWith('ennvo-song-')) {
      setState(() {
        final liked = _likedSongIds.contains(song.id);
        if (liked) {
          _likedSongIds.remove(song.id);
          _likeDelta[song.id] = (_likeDelta[song.id] ?? 0) - 1;
        } else {
          _likedSongIds.add(song.id);
          _likeDelta[song.id] = (_likeDelta[song.id] ?? 0) + 1;
        }
      });
      return;
    }

    final currentlyLiked = _likedSongIds.contains(song.id);
    setState(() {
      if (currentlyLiked) {
        _likedSongIds.remove(song.id);
        _likeDelta[song.id] = (_likeDelta[song.id] ?? 0) - 1;
      } else {
        _likedSongIds.add(song.id);
        _likeDelta[song.id] = (_likeDelta[song.id] ?? 0) + 1;
      }
    });
    HapticFeedback.selectionClick();
    try {
      await SongLabService.instance.toggleLike(
        song: song,
        user: widget.currentUser,
        currentlyLiked: currentlyLiked,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (currentlyLiked) {
          _likedSongIds.add(song.id);
          _likeDelta[song.id] = (_likeDelta[song.id] ?? 0) + 1;
        } else {
          _likedSongIds.remove(song.id);
          _likeDelta[song.id] = (_likeDelta[song.id] ?? 0) - 1;
        }
      });
    }
  }

  Future<void> _toggleFollowCreator(EnnvoSongTrack song) async {
    if (song.authorId.isEmpty ||
        song.authorId == widget.currentUser.uid ||
        song.authorId == 'ennvo-studio') {
      return;
    }
    if (!_requireRealAccount('follow creators')) return;
    final currentlyFollowing = _followingIds.contains(song.authorId);
    setState(() {
      if (currentlyFollowing) {
        _followingIds = Set<String>.from(_followingIds)..remove(song.authorId);
      } else {
        _followingIds = Set<String>.from(_followingIds)..add(song.authorId);
      }
    });
    HapticFeedback.lightImpact();
    await ReelsService.instance.toggleFollow(
      currentUser: widget.currentUser,
      targetUserId: song.authorId,
      targetName: song.authorName,
      targetAvatar: song.authorAvatar,
      currentlyFollowing: currentlyFollowing,
    );
  }

  void _openCreatorProfile(EnnvoSongTrack song) {
    if (song.authorId.isEmpty || song.authorId == 'ennvo-studio') return;
    final live = UserService.instance.liveUsers.value[song.authorId];
    final target = live ??
        EnnvoUser(
          uid: song.authorId,
          name: song.authorName,
          username: song.authorUsername.isNotEmpty
              ? song.authorUsername
              : sanitizeUsername(song.authorName),
          email: '',
          avatar: song.authorAvatar,
          isVerified: song.authorVerified,
        );
    widget.onOpenProfile?.call(target);
  }

  void _useSongInStudio(EnnvoSongTrack song) {
    if (!canRemixSong(
      allowRemix: song.allowRemix,
      ownerId: song.authorId,
      viewerId: widget.currentUser.uid,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Creator disabled remixing for this original track'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!_requireRealAccount('use songs in Studio')) return;
    unawaited(SongLabService.instance.incrementUseCount(song.id));
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReelStoryStudioScreen(
          currentUser: widget.currentUser,
          initialMode: 'Reel',
          initialSongTitle: song.title,
          initialSongArtist: song.artist,
          initialSongUrl: song.previewUrl,
        ),
      ),
    );
  }

  Future<void> _shareSong(EnnvoSongTrack song) async {
    await SharePlus.instance.share(
      ShareParams(
        text: 'Listen to "${song.title}" by ${song.artist} on Ennvo Song Lab: https://ennvo.vercel.app',
      ),
    );
  }

  void _openCommentsSheet(EnnvoSongTrack song) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SongCommentsSheet(
        song: song,
        currentUser: widget.currentUser,
        onOpenProfile: (u) {
          Navigator.of(ctx).pop();
          widget.onOpenProfile?.call(u);
        },
        onRequireAccount: () => _requireRealAccount('comment on songs'),
      ),
    );
  }

  Future<void> _openPostSongSheet() async {
    if (!_requireRealAccount('post songs to Song Lab')) return;
    final createdId = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PostSongSheet(currentUser: widget.currentUser),
    );
    if (createdId != null && createdId.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Song published to Song Lab'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final cardBg = isDark ? const Color(0xFF111827) : Colors.white;
    final bgTop = isDark ? const Color(0xFF0A1D3D) : const Color(0xFFE0F0FF);
    final bgBottom = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F9FF);

    final filtered = filterAndSortSongLabTracks(
      tracks: _songs,
      tab: _tab,
      viewerId: widget.currentUser.uid,
      followingIds: _followingIds,
      query: _query,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bgBottom,
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.32, 1.0],
              colors: [bgTop, bgBottom, bgBottom],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                // Top Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: fg),
                      ),
                      Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [EnnvoColors.primaryBlue, Color(0xFF38BDF8)],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Song Lab',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                color: fg,
                                letterSpacing: -0.3,
                              ),
                            ),
                            Text(
                              'Stream, upload & remix creator audio',
                              style: TextStyle(fontSize: 11.5, color: muted),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _openPostSongSheet,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: EnnvoColors.primaryBlue,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        icon: const Icon(Icons.upload_rounded, size: 17),
                        label: const Text(
                          'Post Song',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),

                // Search Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 14, color: fg),
                    decoration: InputDecoration(
                      hintText: 'Search tracks, artists, or original sounds...',
                      hintStyle: TextStyle(color: muted, fontSize: 13.5),
                      prefixIcon: Icon(Icons.search_rounded, size: 20, color: muted),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                              icon: Icon(Icons.close_rounded, size: 18, color: muted),
                            )
                          : null,
                      filled: true,
                      fillColor: isDark ? const Color(0xFF151E30) : Colors.white,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),

                // Tabs Strip
                SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final item in const [
                        ('trending', 'Trending'),
                        ('for_you', 'For You'),
                        ('following', 'Following'),
                        ('my_songs', 'My Songs'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(item.$2),
                            selected: _tab == item.$1,
                            onSelected: (_) => setState(() => _tab = item.$1),
                            selectedColor: EnnvoColors.primaryBlue,
                            backgroundColor: isDark ? const Color(0xFF151E30) : Colors.white,
                            side: BorderSide.none,
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: _tab == item.$1 ? Colors.white : fg,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                // Song Feed
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.library_music_outlined, size: 46, color: muted),
                                const SizedBox(height: 10),
                                Text(
                                  _tab == 'my_songs'
                                      ? 'You have not posted any songs yet'
                                      : 'No tracks match your filter',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: fg,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Post a track directly or upload a Reel/Video to add audio automatically.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12.5, color: muted),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            6,
                            16,
                            _playingSong != null ? 136 : 28,
                          ),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final track = filtered[idx];
                            final liked = _likedSongIds.contains(track.id);
                            final likesCount =
                                (track.likesCount + (_likeDelta[track.id] ?? 0)).clamp(0, 9999999);
                            final canRemix = canRemixSong(
                              allowRemix: track.allowRemix,
                              ownerId: track.authorId,
                              viewerId: widget.currentUser.uid,
                            );
                            final isSelf = track.authorId == widget.currentUser.uid;
                            final isFollowingCreator = _followingIds.contains(track.authorId);

                            return ValueListenableBuilder<String?>(
                              valueListenable: EnnvoAudioPlaybackService.instance.activeUrl,
                              builder: (_, activeUrl, __) {
                                return ValueListenableBuilder<bool>(
                                  valueListenable: EnnvoAudioPlaybackService.instance.isPlaying,
                                  builder: (_, playing, __) {
                                    final isThisPlaying =
                                        activeUrl == track.previewUrl.trim() && playing;

                                    return Container(
                                      padding: const EdgeInsets.all(13),
                                      decoration: BoxDecoration(
                                        color: cardBg,
                                        borderRadius: BorderRadius.circular(22),
                                        border: Border.all(
                                          color: isThisPlaying
                                              ? EnnvoColors.primaryBlue.withValues(alpha: 0.55)
                                              : (isDark
                                                  ? Colors.white.withValues(alpha: 0.06)
                                                  : const Color(0xFFE2E8F0)),
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              // Cover Art + Play/Pause overlay
                                              GestureDetector(
                                                onTap: () => _togglePlaySong(track),
                                                child: Stack(
                                                  alignment: Alignment.center,
                                                  children: [
                                                    ClipRRect(
                                                      borderRadius: BorderRadius.circular(14),
                                                      child: SizedBox(
                                                        width: 58,
                                                        height: 58,
                                                        child: track.coverUrl.isNotEmpty
                                                            ? EnnvoMediaImage(
                                                                source: track.coverUrl,
                                                                fit: BoxFit.cover,
                                                                memCacheWidth: 200,
                                                              )
                                                            : Container(
                                                                decoration: const BoxDecoration(
                                                                  gradient: LinearGradient(
                                                                    colors: [
                                                                      EnnvoColors.primaryBlue,
                                                                      Color(0xFF38BDF8),
                                                                    ],
                                                                  ),
                                                                ),
                                                                child: const Icon(
                                                                  Icons.music_note_rounded,
                                                                  color: Colors.white,
                                                                  size: 28,
                                                                ),
                                                              ),
                                                      ),
                                                    ),
                                                    Container(
                                                      width: 30,
                                                      height: 30,
                                                      decoration: BoxDecoration(
                                                        color: Colors.black.withValues(alpha: 0.56),
                                                        shape: BoxShape.circle,
                                                      ),
                                                      child: Icon(
                                                        isThisPlaying
                                                            ? Icons.pause_rounded
                                                            : Icons.play_arrow_rounded,
                                                        color: Colors.white,
                                                        size: 20,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 12),

                                              // Track Info + Creator
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      track.title,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        fontWeight: FontWeight.w700,
                                                        color: isThisPlaying
                                                            ? EnnvoColors.primaryBlue
                                                            : fg,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    GestureDetector(
                                                      onTap: () => _openCreatorProfile(track),
                                                      child: Row(
                                                        children: [
                                                          EnnvoAvatar(
                                                            imageUrl: track.authorAvatar,
                                                            fallbackName: track.authorName,
                                                            radius: 9,
                                                          ),
                                                          const SizedBox(width: 5),
                                                          Flexible(
                                                            child: Text(
                                                              track.authorName,
                                                              maxLines: 1,
                                                              overflow: TextOverflow.ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 12.5,
                                                                fontWeight: FontWeight.w600,
                                                                color: muted,
                                                              ),
                                                            ),
                                                          ),
                                                          if (track.authorVerified) ...[
                                                            const SizedBox(width: 3),
                                                            const Icon(
                                                              Icons.verified_rounded,
                                                              size: 13,
                                                              color: EnnvoColors.primaryBlue,
                                                            ),
                                                          ],
                                                          Text(
                                                            ' · ${track.durationLabel}',
                                                            style: TextStyle(
                                                              fontSize: 11.5,
                                                              color: muted,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),

                                              // Follow Creator Chip
                                              if (!isSelf &&
                                                  track.authorId.isNotEmpty &&
                                                  track.authorId != 'ennvo-studio')
                                                TextButton(
                                                  onPressed: () => _toggleFollowCreator(track),
                                                  style: TextButton.styleFrom(
                                                    backgroundColor: isFollowingCreator
                                                        ? (isDark
                                                            ? Colors.white.withValues(alpha: 0.08)
                                                            : const Color(0xFFF1F5F9))
                                                        : EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                                                    foregroundColor: isFollowingCreator
                                                        ? muted
                                                        : EnnvoColors.primaryBlue,
                                                    padding: const EdgeInsets.symmetric(
                                                      horizontal: 11,
                                                      vertical: 6,
                                                    ),
                                                    minimumSize: Size.zero,
                                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius: BorderRadius.circular(999),
                                                    ),
                                                  ),
                                                  child: Text(
                                                    isFollowingCreator ? 'Following' : 'Follow',
                                                    style: const TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              if (isSelf && !track.id.startsWith('ennvo-song-'))
                                                IconButton(
                                                  tooltip: track.allowRemix
                                                      ? 'Remix On (tap to disable)'
                                                      : 'Remix Off (tap to allow)',
                                                  onPressed: () async {
                                                    await SongLabService.instance.updateAllowRemix(
                                                      songId: track.id,
                                                      allowRemix: !track.allowRemix,
                                                    );
                                                  },
                                                  icon: Icon(
                                                    track.allowRemix
                                                        ? Icons.lock_open_rounded
                                                        : Icons.lock_outline_rounded,
                                                    size: 18,
                                                    color: track.allowRemix
                                                        ? EnnvoColors.primaryBlue
                                                        : muted,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 11),
                                          Row(
                                            children: [
                                              // Like
                                              _ActionPill(
                                                icon: liked
                                                    ? Icons.favorite_rounded
                                                    : Icons.favorite_border_rounded,
                                                color: liked ? EnnvoColors.danger : muted,
                                                label: formatCompactCount(likesCount),
                                                onTap: () => _toggleLike(track),
                                              ),
                                              const SizedBox(width: 14),
                                              // Comment
                                              _ActionPill(
                                                icon: Icons.chat_bubble_outline_rounded,
                                                color: muted,
                                                label: formatCompactCount(track.commentsCount),
                                                onTap: () => _openCommentsSheet(track),
                                              ),
                                              const SizedBox(width: 14),
                                              // Share
                                              _ActionPill(
                                                icon: Icons.ios_share_rounded,
                                                color: muted,
                                                label: 'Share',
                                                onTap: () => _shareSong(track),
                                              ),
                                              const Spacer(),
                                              // Use Song CTA
                                              ElevatedButton.icon(
                                                onPressed: canRemix
                                                    ? () => _useSongInStudio(track)
                                                    : null,
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: EnnvoColors.primaryBlue,
                                                  disabledBackgroundColor: isDark
                                                      ? Colors.white.withValues(alpha: 0.08)
                                                      : const Color(0xFFE2E8F0),
                                                  foregroundColor: Colors.white,
                                                  disabledForegroundColor: muted,
                                                  elevation: 0,
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 7,
                                                  ),
                                                  minimumSize: Size.zero,
                                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(999),
                                                  ),
                                                ),
                                                icon: Icon(
                                                  canRemix
                                                      ? Icons.video_call_rounded
                                                      : Icons.block_rounded,
                                                  size: 16,
                                                ),
                                                label: Text(
                                                  canRemix ? 'Use Song' : 'Remix Off',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _playingSong == null
            ? null
            : _SongLabMiniPlayer(
                song: _playingSong!,
                onStop: () {
                  EnnvoAudioPlaybackService.instance.stop();
                  setState(() => _playingSong = null);
                },
                onUseSong: () => _useSongInStudio(_playingSong!),
              ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const _ActionPill({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _SongLabMiniPlayer extends StatelessWidget {
  final EnnvoSongTrack song;
  final VoidCallback onStop;
  final VoidCallback onUseSong;

  const _SongLabMiniPlayer({
    required this.song,
    required this.onStop,
    required this.onUseSong,
  });

  String _fmt(Duration d) {
    final s = d.inSeconds;
    final m = s ~/ 60;
    final r = (s % 60).toString().padLeft(2, '0');
    return '$m:$r';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final audio = EnnvoAudioPlaybackService.instance;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF101827) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 42,
                      height: 42,
                      child: song.coverUrl.isNotEmpty
                          ? EnnvoMediaImage(source: song.coverUrl, fit: BoxFit.cover)
                          : Container(
                              color: EnnvoColors.primaryBlue,
                              child: const Icon(Icons.music_note_rounded, color: Colors.white),
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg),
                        ),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                      ],
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: audio.isPlaying,
                    builder: (_, playing, __) {
                      return IconButton(
                        onPressed: () {
                          if (playing) {
                            audio.pause();
                          } else {
                            audio.playUrl(
                              song.previewUrl,
                              toggleIfSame: false,
                              ownerId: 'song_lab_${song.id}',
                            );
                          }
                        },
                        icon: Icon(
                          playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                          color: EnnvoColors.primaryBlue,
                          size: 34,
                        ),
                      );
                    },
                  ),
                  IconButton(
                    onPressed: onStop,
                    icon: Icon(Icons.close_rounded, color: muted, size: 20),
                  ),
                ],
              ),
              ValueListenableBuilder<Duration>(
                valueListenable: audio.duration,
                builder: (_, dur, __) {
                  return ValueListenableBuilder<Duration>(
                    valueListenable: audio.position,
                    builder: (_, pos, __) {
                      final totalMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
                      final valMs = pos.inMilliseconds.toDouble().clamp(0.0, totalMs);
                      return Row(
                        children: [
                          Text(_fmt(pos), style: TextStyle(fontSize: 10.5, color: muted)),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2.5,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
                              ),
                              child: Slider(
                                value: valMs,
                                max: totalMs,
                                activeColor: EnnvoColors.primaryBlue,
                                inactiveColor: muted.withValues(alpha: 0.25),
                                onChanged: (v) => audio.seek(Duration(milliseconds: v.round())),
                              ),
                            ),
                          ),
                          Text(_fmt(dur), style: TextStyle(fontSize: 10.5, color: muted)),
                        ],
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PostSongSheet extends StatefulWidget {
  final EnnvoUser currentUser;
  const _PostSongSheet({required this.currentUser});

  @override
  State<_PostSongSheet> createState() => _PostSongSheetState();
}

class _PostSongSheetState extends State<_PostSongSheet> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _artistCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  String _category = 'Music';
  bool _allowRemix = true;
  String? _audioPath;
  String _audioName = '';
  String? _coverPath;
  bool _uploading = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _artistCtrl.text = widget.currentUser.name;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAudio() async {
    final files = await FilePicker.pickFiles(type: FileType.audio);
    if (files.isEmpty || !mounted) return;
    final f = files.first;
    final path = f.path;
    if (path == null || path.isEmpty) return;
    setState(() {
      _audioPath = path;
      _audioName = f.name;
      if (_titleCtrl.text.trim().isEmpty) {
        _titleCtrl.text = f.name.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
      }
    });
  }

  Future<void> _pickCover() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 88);
    if (picked == null || !mounted) return;
    setState(() => _coverPath = picked.path);
  }

  Future<void> _publish() async {
    if (_uploading || _audioPath == null) return;
    setState(() {
      _uploading = true;
      _progress = 0.08;
    });
    try {
      final audioUrl = await EnnvoMediaUploadService.instance.uploadFilePath(
        filePath: _audioPath!,
        filename: _audioName.isNotEmpty
            ? _audioName
            : 'song_${DateTime.now().millisecondsSinceEpoch}.mp3',
        pathPrefix: 'songs/audio',
        mimeTypeHint: 'audio/mpeg',
        onProgress: (p) {
          if (mounted) setState(() => _progress = 0.1 + (p * 0.72));
        },
      );

      var coverUrl = '';
      if (_coverPath != null) {
        coverUrl = await EnnvoMediaUploadService.instance.uploadFilePath(
          filePath: _coverPath!,
          filename: 'cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
          pathPrefix: 'songs/covers',
        );
      }

      if (mounted) setState(() => _progress = 0.92);
      final songId = await SongLabService.instance.publishUploadedSong(
        author: widget.currentUser,
        title: _titleCtrl.text,
        artist: _artistCtrl.text,
        audioUrl: audioUrl,
        coverUrl: coverUrl,
        category: _category,
        allowRemix: _allowRemix,
      );
      if (mounted) Navigator.of(context).pop(songId);
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not publish song: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 22 + bottomInset),
      decoration: BoxDecoration(
        gradient: ennvoSheetGradient(isDark),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Post Song to Song Lab',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                GestureDetector(
                  onTap: _uploading ? null : _pickCover,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: _coverPath != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: EnnvoMediaImage(source: _coverPath!, fit: BoxFit.cover),
                          )
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.image_outlined, color: EnnvoColors.primaryBlue, size: 22),
                              SizedBox(height: 3),
                              Text('Cover', style: TextStyle(fontSize: 10.5, color: EnnvoColors.primaryBlue)),
                            ],
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _uploading ? null : _pickAudio,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    icon: const Icon(Icons.audio_file_rounded, color: EnnvoColors.primaryBlue),
                    label: Text(
                      _audioName.isNotEmpty ? _audioName : 'Choose MP3 / M4A Audio',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleCtrl,
              enabled: !_uploading,
              style: TextStyle(color: fg),
              decoration: InputDecoration(
                labelText: 'Song Title',
                filled: true,
                fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _artistCtrl,
              enabled: !_uploading,
              style: TextStyle(color: fg),
              decoration: InputDecoration(
                labelText: 'Artist Name',
                filled: true,
                fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _category,
              decoration: InputDecoration(
                labelText: 'Genre / Vibe',
                filled: true,
                fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              items: const ['Music', 'Trending', 'Chill', 'Electronic', 'Original']
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: _uploading ? null : (v) => setState(() => _category = v ?? 'Music'),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeColor: EnnvoColors.primaryBlue,
              title: Text(
                'Allow Song Remix',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: fg),
              ),
              subtitle: Text(
                'Let creators use this audio in Reels & Stories',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              value: _allowRemix,
              onChanged: _uploading ? null : (v) => setState(() => _allowRemix = v),
            ),
            if (_uploading) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _progress, color: EnnvoColors.primaryBlue),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: (_uploading || _audioPath == null) ? null : _publish,
                style: ElevatedButton.styleFrom(
                  backgroundColor: EnnvoColors.primaryBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                child: Text(
                  _uploading ? 'Uploading Song...' : 'Publish Song',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SongCommentsSheet extends StatefulWidget {
  final EnnvoSongTrack song;
  final EnnvoUser currentUser;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final VoidCallback onRequireAccount;

  const _SongCommentsSheet({
    required this.song,
    required this.currentUser,
    required this.onOpenProfile,
    required this.onRequireAccount,
  });

  @override
  State<_SongCommentsSheet> createState() => _SongCommentsSheetState();
}

class _SongCommentsSheetState extends State<_SongCommentsSheet> {
  final TextEditingController _ctrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (widget.currentUser.isDemo) {
      widget.onRequireAccount();
      return;
    }
    final clean = _ctrl.text.trim();
    if (clean.isEmpty || _sending) return;
    setState(() => _sending = true);
    _ctrl.clear();
    try {
      await SongLabService.instance.addComment(
        song: widget.song,
        author: widget.currentUser,
        text: clean,
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.65,
      padding: EdgeInsets.only(bottom: bottomInset),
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
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Comments · ${widget.song.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: muted),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<EnnvoSongComment>>(
                stream: SongLabService.instance.subscribeComments(widget.song.id),
                builder: (_, snap) {
                  final list = snap.data ?? const <EnnvoSongComment>[];
                  if (list.isEmpty) {
                    return Center(
                      child: Text(
                        'No comments yet. Be the first!',
                        style: TextStyle(color: muted, fontSize: 13.5),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, idx) {
                      final c = list[idx];
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () => widget.onOpenProfile(
                              EnnvoUser(
                                uid: c.authorId,
                                name: c.authorName,
                                username: sanitizeUsername(c.authorName),
                                email: '',
                                avatar: c.authorAvatar,
                                isVerified: c.authorVerified,
                              ),
                            ),
                            child: EnnvoAvatar(
                              imageUrl: c.authorAvatar,
                              fallbackName: c.authorName,
                              radius: 17,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      c.authorName,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: fg,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      formatRelativeTime(c.createdAt),
                                      style: TextStyle(fontSize: 11, color: muted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(c.text, style: TextStyle(fontSize: 13.5, color: fg)),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1A2232) : Colors.white,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        style: TextStyle(color: fg, fontSize: 14),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: 'Add a comment on this track...',
                          hintStyle: TextStyle(color: muted, fontSize: 13.5),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: _send,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          color: EnnvoColors.primaryBlue,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: const EnnvoSendIcon(size: 16, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
