import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:video_player/video_player.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../models/song_track.dart';
import '../../services/admin_config_service.dart';
import '../../services/app_prefs_service.dart';
import '../../services/audio_playback_service.dart';
import '../../services/chat_service.dart';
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
import '../../widgets/ennvo_photo_lab_picker_sheet.dart';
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
  final PageController _reelPageCtrl = PageController();
  StreamSubscription<List<EnnvoSongTrack>>? _songsSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<EnnvoSongTrack> _songs = const [];
  Set<String> _followingIds = {};
  final Set<String> _likedSongIds = {};
  final Set<String> _deletedSongIds = {};
  final Map<String, String> _privacyOverrides = {};
  final Map<String, int> _likeDelta = {};

  bool _reelsMode = true; // Default: full-screen vertical Reels-style scroll
  int _activeReelIndex = 0;
  String _tab = 'trending'; // 'trending' | 'for_you' | 'following' | 'my_songs'
  String _query = '';
  Timer? _searchDebounce;
  List<EnnvoSongTrack> _liveApiSongs = const [];
  EnnvoSongTrack? _playingSong;
  bool _handledInitialTarget = false;

  @override
  void initState() {
    super.initState();
    SongLabService.instance.loadCachedSongs().then((cached) {
      if (mounted && _songs.isEmpty && cached.isNotEmpty) {
        setState(() => _songs = cached);
      }
    });
    _songsSub = SongLabService.instance.subscribeSongs().listen((list) {
      if (!mounted) return;
      setState(() => _songs = list);
      if (list.isNotEmpty) {
        unawaited(SongLabService.instance.saveCachedSongs(list));
      }
      _hydrateLikes(list);
      _maybeHandleInitialTarget(list);
    }, onError: (_) {});

    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (mounted) setState(() => _followingIds = ids);
    }, onError: (_) {});
  }

  List<EnnvoSongTrack> _filteredSongs() {
    final privacySafe = _songs.where((s) {
      if (_deletedSongIds.contains(s.id)) return false;
      final effPrivacy = _privacyOverrides[s.id] ?? s.privacy;
      final isMine = s.authorId == widget.currentUser.uid || widget.currentUser.isCeo;
      if (isMine) return true;
      if (effPrivacy == 'only_me') return false;
      if (effPrivacy == 'friends') return _followingIds.contains(s.authorId);
      return true;
    }).toList();
    final local = filterAndSortSongLabTracks(
      tracks: privacySafe,
      tab: _tab,
      viewerId: widget.currentUser.uid,
      followingIds: _followingIds,
      query: _query,
    );
    // Online API songs only appear when approved & ticked in Admin Panel (`appConfig/songLab`)
    final approvedRaw = AdminConfigService.instance.config.value.approvedApiSongs;
    final q = _query.trim().toLowerCase();
    final approvedTracks = approvedRaw
        .map((m) => EnnvoSongTrack.fromMap(m))
        .where((t) => t.previewUrl.isNotEmpty)
        .where((t) =>
            q.isEmpty ||
            t.title.toLowerCase().contains(q) ||
            t.artist.toLowerCase().contains(q) ||
            t.category.toLowerCase().contains(q))
        .toList();
    final seen = local.map((e) => e.id).toSet();
    final extra = approvedTracks.where((e) => seen.add(e.id)).toList();
    final liveExtra = q.isNotEmpty
        ? _liveApiSongs.where((e) => seen.add(e.id)).toList()
        : const <EnnvoSongTrack>[];
    return [...local, ...extra, ...liveExtra];
  }

  void _handleSearchChanged(String v) {
    setState(() => _query = v);
    _searchDebounce?.cancel();
    final trimmed = v.trim();
    if (trimmed.length < 2) {
      if (_liveApiSongs.isNotEmpty) {
        setState(() => _liveApiSongs = const []);
      }
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 340), () async {
      final hits = await SongLabService.instance.searchExternalSongs(trimmed, limit: 20);
      if (!mounted || _query.trim() != trimmed) return;
      setState(() => _liveApiSongs = hits);
    });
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

    final filtered = _filteredSongs();
    final idx = filtered.indexWhere((s) => s.id == match!.id);
    if (idx >= 0) {
      setState(() => _activeReelIndex = idx);
      if (_reelPageCtrl.hasClients) {
        _reelPageCtrl.jumpToPage(idx);
      }
    }

    await _togglePlaySong(match, autoOnly: true);
    if (!mounted) return;
    if (widget.openComments) {
      _openCommentsSheet(match);
    }
  }

  @override
  void dispose() {
    if (!AppPrefsService.instance.backgroundSongPlay) {
      EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('song_lab_');
    }
    _searchDebounce?.cancel();
    _songsSub?.cancel();
    _followingSub?.cancel();
    _reelPageCtrl.dispose();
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
    // Instant stop/play toggle — never wait on network/mute before responding
    if (isSameActive && !autoOnly) {
      if (audio.isPlaying.value) {
        unawaited(audio.pause());
      } else {
        unawaited(audio.resume());
      }
      return;
    }
    setState(() => _playingSong = song);
    if (audio.isMuted.value) {
      unawaited(audio.setMuted(false));
    }
    unawaited(
      audio.playUrl(
        url,
        loop: _reelsMode,
        toggleIfSame: false,
        ownerId: 'song_lab_${song.id}',
      ),
    );
  }

  Future<void> _toggleLike(EnnvoSongTrack song, {bool onlyLike = false}) async {
    if (!_requireRealAccount('like songs')) return;
    final currentlyLiked = _likedSongIds.contains(song.id);
    if (onlyLike && currentlyLiked) return;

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
    if (song.id.startsWith('ennvo-song-')) return;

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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ShareSongSheet(
        song: song,
        initialPrivacy: _privacyOverrides[song.id] ?? song.privacy,
        currentUser: widget.currentUser,
        onRequireAccount: () => _requireRealAccount('share songs to friends'),
        onPrivacyChanged: (next) {
          if (mounted) setState(() => _privacyOverrides[song.id] = next);
        },
        onDeleted: () {
          if (!mounted) return;
          setState(() {
            _deletedSongIds.add(song.id);
            _songs = _songs.where((e) => e.id != song.id).toList();
          });
          if (_playingSong?.id == song.id) {
            EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('songlab_');
            setState(() => _playingSong = null);
          }
        },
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
    final createdId = await Navigator.of(context).push<String?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _PostSongFullScreenPage(currentUser: widget.currentUser),
      ),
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

  void _switchMode(bool reels, {int? targetIndex}) {
    HapticFeedback.selectionClick();
    setState(() {
      _reelsMode = reels;
      if (targetIndex != null) {
        _activeReelIndex = targetIndex;
      }
    });
    if (reels && targetIndex != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_reelPageCtrl.hasClients) {
          _reelPageCtrl.jumpToPage(targetIndex);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _filteredSongs();

    if (_reelsMode) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: ennvoSystemOverlayStyle(isDarkSurface: true),
        child: Scaffold(
          backgroundColor: const Color(0xFF06080D),
          body: Stack(
            children: [
              if (filtered.isEmpty)
                _EmptySongState(
                  fg: Colors.white,
                  muted: Colors.white.withValues(alpha: 0.62),
                  message: _tab == 'my_songs'
                      ? 'You have not posted any songs yet'
                      : 'No tracks match your filter',
                )
              else
                RepaintBoundary(
                  child: PageView.builder(
                    controller: _reelPageCtrl,
                    scrollDirection: Axis.vertical,
                    physics: const BouncingScrollPhysics(
                      parent: PageScrollPhysics(),
                    ),
                    itemCount: filtered.length,
                    onPageChanged: (idx) {
                      setState(() => _activeReelIndex = idx);
                      if (_playingSong != null) {
                        unawaited(_togglePlaySong(filtered[idx], autoOnly: true));
                      }
                    },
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

                      return _SongReelSlide(
                        key: ValueKey('song_reel_${track.id}'),
                        track: track,
                        index: idx,
                        isActiveSlide: idx == _activeReelIndex,
                        liked: liked,
                        likesCount: likesCount,
                        canRemix: canRemix,
                        isSelf: isSelf,
                        isFollowingCreator: isFollowingCreator,
                        onTogglePlay: () => _togglePlaySong(track),
                        onLike: () => _toggleLike(track),
                        onDoubleTapLike: () => _toggleLike(track, onlyLike: true),
                        onComment: () => _openCommentsSheet(track),
                        onShare: () => _shareSong(track),
                        onUseSong: () => _useSongInStudio(track),
                        onToggleFollow: () => _toggleFollowCreator(track),
                        onOpenProfile: () => _openCreatorProfile(track),
                        onToggleAllowRemix: (isSelf && !track.id.startsWith('ennvo-song-'))
                            ? () => SongLabService.instance.updateAllowRemix(
                                  songId: track.id,
                                  allowRemix: !track.allowRemix,
                                )
                            : null,
                      );
                    },
                  ),
                ),

              // Floating minimal top bar
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const Spacer(),
                        _ModeSwitchPill(
                          reelsMode: true,
                          isDarkSurface: true,
                          onSelect: (reels) => _switchMode(reels),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: _openPostSongSheet,
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: const BoxDecoration(
                              color: EnnvoColors.primaryBlue,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.add_rounded, size: 22, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Ultra-Clean Adaptive Browse Mode
    final fg = isDark ? EnnvoColors.darkTextPrimary : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final bg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFFAFAFC);
    final surface = isDark ? EnnvoColors.darkSurface : Colors.white;
    final chipBg = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF0F3F8);
    final featured = filtered.take(6).toList();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Clean minimal header
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: chipBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: fg),
                      ),
                    ),
                    const Spacer(),
                    _ModeSwitchPill(
                      reelsMode: false,
                      isDarkSurface: isDark,
                      onSelect: (reels) => _switchMode(reels),
                    ),
                    const Spacer(),
                    ValueListenableBuilder<int>(
                      valueListenable: AppPrefsService.instance.version,
                      builder: (_, __, ___) {
                        final bgOn = AppPrefsService.instance.backgroundSongPlay;
                        return GestureDetector(
                          onTap: () async {
                            await AppPrefsService.instance.setBool(
                              AppPrefsService.prefBackgroundSongPlay,
                              !bgOn,
                              uid: widget.currentUser.uid,
                            );
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(!bgOn
                                    ? 'Background play ON (auto-pauses on videos)'
                                    : 'Background play OFF'),
                                duration: const Duration(seconds: 2),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          },
                          child: Container(
                            width: 38,
                            height: 38,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: bgOn
                                  ? EnnvoColors.primaryBlue.withValues(alpha: 0.16)
                                  : chipBg,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              bgOn ? Icons.headphones_rounded : Icons.headset_off_rounded,
                              size: 19,
                              color: bgOn ? EnnvoColors.primaryBlue : muted,
                            ),
                          ),
                        );
                      },
                    ),
                    GestureDetector(
                      onTap: _openPostSongSheet,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          color: EnnvoColors.primaryBlue,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.add_rounded, size: 22, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),

              // Search Pill
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: _handleSearchChanged,
                  style: TextStyle(fontSize: 14, color: fg),
                  decoration: InputDecoration(
                    hintText: 'Search songs, artists, or moods...',
                    hintStyle: TextStyle(color: muted, fontSize: 13.5),
                    prefixIcon: Icon(Icons.search_rounded, size: 19, color: muted),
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

              // Airy Filter Tabs
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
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
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _tab = item.$1);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(horizontal: 15),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _tab == item.$1 ? EnnvoColors.primaryBlue : chipBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              item.$2,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _tab == item.$1 ? Colors.white : fg,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Main scrollable list
              Expanded(
                child: filtered.isEmpty
                    ? _EmptySongState(
                        fg: fg,
                        muted: muted,
                        message: _tab == 'my_songs'
                            ? 'You have not posted any songs yet'
                            : 'No tracks match your filter',
                      )
                    : CustomScrollView(
                        physics: const BouncingScrollPhysics(),
                        slivers: [
                          if (_query.trim().isEmpty && featured.length >= 2) ...[
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                                child: Text(
                                  'Quick Picks',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: fg,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                              ),
                            ),
                            SliverToBoxAdapter(
                              child: SizedBox(
                                height: 158,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  itemCount: featured.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                                  itemBuilder: (_, i) {
                                    final track = featured[i];
                                    final grad = _trackGradient(i, track.category);
                                    return RepaintBoundary(
                                      child: GestureDetector(
                                        onTap: () => _togglePlaySong(track),
                                        child: SizedBox(
                                          width: 118,
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(18),
                                                child: SizedBox(
                                                  width: 118,
                                                  height: 112,
                                                  child: Stack(
                                                    fit: StackFit.expand,
                                                    children: [
                                                      track.coverUrl.isNotEmpty
                                                          ? EnnvoMediaImage(
                                                              source: track.coverUrl,
                                                              fit: BoxFit.cover,
                                                              memCacheWidth: 260,
                                                            )
                                                          : Container(
                                                              decoration: BoxDecoration(
                                                                gradient: LinearGradient(
                                                                  begin: Alignment.topLeft,
                                                                  end: Alignment.bottomRight,
                                                                  colors: grad,
                                                                ),
                                                              ),
                                                              child: const Icon(
                                                                Icons.graphic_eq_rounded,
                                                                color: Colors.white,
                                                                size: 36,
                                                              ),
                                                            ),
                                                      Positioned(
                                                        right: 8,
                                                        bottom: 8,
                                                        child: Container(
                                                          width: 28,
                                                          height: 28,
                                                          decoration: BoxDecoration(
                                                            color: Colors.black.withValues(alpha: 0.48),
                                                            shape: BoxShape.circle,
                                                          ),
                                                          child: const Icon(
                                                            Icons.play_arrow_rounded,
                                                            color: Colors.white,
                                                            size: 18,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                track.artist,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: fg.withValues(alpha: 0.85),
                                                ),
                                              ),
                                              Text(
                                                track.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(fontSize: 12, color: muted),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            const SliverToBoxAdapter(child: SizedBox(height: 16)),
                          ],
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: Text(
                                'All Tracks',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: fg,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              0,
                              16,
                              _playingSong != null ? 118 : 28,
                            ),
                            sliver: SliverList.builder(
                              itemCount: filtered.length,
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

                                return RepaintBoundary(
                                  child: ValueListenableBuilder<String?>(
                                    valueListenable: EnnvoAudioPlaybackService.instance.activeUrl,
                                    builder: (_, activeUrl, __) {
                                      return ValueListenableBuilder<bool>(
                                        valueListenable: EnnvoAudioPlaybackService.instance.isPlaying,
                                        builder: (_, playing, __) {
                                          final isCurrent = activeUrl == track.previewUrl.trim();
                                          final isThisPlaying = isCurrent && playing;

                                          return GestureDetector(
                                            onTap: () => _togglePlaySong(track),
                                            child: AnimatedContainer(
                                              duration: const Duration(milliseconds: 160),
                                              margin: const EdgeInsets.only(bottom: 8),
                                              padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
                                              decoration: BoxDecoration(
                                                color: isCurrent
                                                    ? EnnvoColors.primaryBlue.withValues(alpha: isDark ? 0.16 : 0.08)
                                                    : surface,
                                                borderRadius: BorderRadius.circular(18),
                                              ),
                                              child: Row(
                                                children: [
                                                  Stack(
                                                    alignment: Alignment.center,
                                                    children: [
                                                      ClipRRect(
                                                        borderRadius: BorderRadius.circular(12),
                                                        child: SizedBox(
                                                          width: 48,
                                                          height: 48,
                                                          child: track.coverUrl.isNotEmpty
                                                              ? EnnvoMediaImage(
                                                                  source: track.coverUrl,
                                                                  fit: BoxFit.cover,
                                                                  memCacheWidth: 160,
                                                                )
                                                              : Container(
                                                                  decoration: BoxDecoration(
                                                                    gradient: LinearGradient(
                                                                      colors: _trackGradient(idx, track.category),
                                                                    ),
                                                                  ),
                                                                  child: const Icon(
                                                                    Icons.music_note_rounded,
                                                                    color: Colors.white,
                                                                    size: 22,
                                                                  ),
                                                                ),
                                                        ),
                                                      ),
                                                      if (isThisPlaying)
                                                        Container(
                                                          width: 48,
                                                          height: 48,
                                                          decoration: BoxDecoration(
                                                            color: Colors.black.withValues(alpha: 0.44),
                                                            borderRadius: BorderRadius.circular(12),
                                                          ),
                                                          alignment: Alignment.center,
                                                          child: const _AnimatedEqualizerBars(
                                                            playing: true,
                                                            color: Colors.white,
                                                            height: 15,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Row(
                                                          children: [
                                                            Flexible(
                                                              child: Text(
                                                                track.artist,
                                                                maxLines: 1,
                                                                overflow: TextOverflow.ellipsis,
                                                                style: TextStyle(
                                                                  fontSize: 12,
                                                                  fontWeight: FontWeight.w700,
                                                                  color: muted,
                                                                ),
                                                              ),
                                                            ),
                                                            if (track.authorVerified) ...[
                                                              const SizedBox(width: 4),
                                                              const Icon(Icons.verified_rounded, size: 13, color: Color(0xFF1DB954)),
                                                            ],
                                                          ],
                                                        ),
                                                        const SizedBox(height: 1),
                                                        Text(
                                                          track.title,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 14.5,
                                                            fontWeight: FontWeight.w700,
                                                            color: isCurrent ? EnnvoColors.primaryBlue : fg,
                                                          ),
                                                        ),
                                                        const SizedBox(height: 2),
                                                        Text(
                                                          '${formatCompactCount(likesCount)} likes · ${track.durationLabel}',
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(fontSize: 11.5, color: muted),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  IconButton(
                                                    visualDensity: VisualDensity.compact,
                                                    onPressed: () => _toggleLike(track),
                                                    icon: Icon(
                                                      liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                                      size: 19,
                                                      color: liked ? EnnvoColors.unreadRed : muted,
                                                    ),
                                                  ),
                                                  IconButton(
                                                    visualDensity: VisualDensity.compact,
                                                    tooltip: canRemix ? 'Use in Reel' : 'Remix off',
                                                    onPressed: canRemix ? () => _useSongInStudio(track) : null,
                                                    icon: Icon(
                                                      canRemix ? Icons.video_call_rounded : Icons.lock_outline_rounded,
                                                      size: 20,
                                                      color: canRemix
                                                          ? EnnvoColors.primaryBlue
                                                          : muted.withValues(alpha: 0.45),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
              ),
            ],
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
                onOpenReels: () {
                  final idx = filtered.indexWhere((s) => s.id == _playingSong!.id);
                  _switchMode(true, targetIndex: idx >= 0 ? idx : 0);
                },
              ),
      ),
    );
  }
}

List<Color> _trackGradient(int index, String category) {
  final palettes = <List<Color>>[
    const [Color(0xFF0A84FF), Color(0xFF1E3A8A)],
    const [Color(0xFF6366F1), Color(0xFF1E1B4B)],
    const [Color(0xFFEC4899), Color(0xFF4A044E)],
    const [Color(0xFF06B6D4), Color(0xFF0C4A6E)],
    const [Color(0xFFF59E0B), Color(0xFF451A03)],
    const [Color(0xFF10B981), Color(0xFF064E3B)],
  ];
  final hash = (index + category.hashCode.abs()) % palettes.length;
  return palettes[hash];
}

class _ModeSwitchPill extends StatelessWidget {
  final bool reelsMode;
  final bool isDarkSurface;
  final ValueChanged<bool> onSelect;

  const _ModeSwitchPill({
    required this.reelsMode,
    required this.isDarkSurface,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDarkSurface
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.06);
    final inactiveColor = isDarkSurface ? Colors.white.withValues(alpha: 0.72) : const Color(0xFF475569);

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill('Reels', reelsMode, inactiveColor, () => onSelect(true)),
          _pill('Browse', !reelsMode, inactiveColor, () => onSelect(false)),
        ],
      ),
    );
  }

  Widget _pill(String label, bool active, Color inactiveColor, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: active ? EnnvoColors.primaryBlue : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : inactiveColor,
          ),
        ),
      ),
    );
  }
}

class _EmptySongState extends StatelessWidget {
  final Color fg;
  final Color muted;
  final String message;

  const _EmptySongState({
    required this.fg,
    required this.muted,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.library_music_outlined, size: 48, color: muted),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: fg),
            ),
            const SizedBox(height: 6),
            Text(
              'Tap + to upload a track or publish a Reel to add creator audio.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen vertical Spotify × Reels song slide — buttery smooth with RepaintBoundary
/// and zero BackdropFilter blur overhead.
class _SongReelSlide extends StatefulWidget {
  final EnnvoSongTrack track;
  final int index;
  final bool isActiveSlide;
  final bool liked;
  final int likesCount;
  final bool canRemix;
  final bool isSelf;
  final bool isFollowingCreator;
  final VoidCallback onTogglePlay;
  final VoidCallback onLike;
  final VoidCallback onDoubleTapLike;
  final VoidCallback onComment;
  final VoidCallback onShare;
  final VoidCallback onUseSong;
  final VoidCallback onToggleFollow;
  final VoidCallback onOpenProfile;
  final VoidCallback? onToggleAllowRemix;

  const _SongReelSlide({
    super.key,
    required this.track,
    required this.index,
    required this.isActiveSlide,
    required this.liked,
    required this.likesCount,
    required this.canRemix,
    required this.isSelf,
    required this.isFollowingCreator,
    required this.onTogglePlay,
    required this.onLike,
    required this.onDoubleTapLike,
    required this.onComment,
    required this.onShare,
    required this.onUseSong,
    required this.onToggleFollow,
    required this.onOpenProfile,
    this.onToggleAllowRemix,
  });

  @override
  State<_SongReelSlide> createState() => _SongReelSlideState();
}

class _SongReelSlideState extends State<_SongReelSlide> {
  bool _showHeartBurst = false;
  bool _showPlayPulse = false;
  bool _pulseIsPlaying = true;
  Timer? _heartTimer;
  Timer? _pulseTimer;

  @override
  void dispose() {
    _heartTimer?.cancel();
    _pulseTimer?.cancel();
    super.dispose();
  }

  void _triggerHeartBurst() {
    widget.onDoubleTapLike();
    HapticFeedback.mediumImpact();
    _heartTimer?.cancel();
    setState(() => _showHeartBurst = true);
    _heartTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _showHeartBurst = false);
    });
  }

  void _handleCanvasTap(bool currentlyPlaying) {
    widget.onTogglePlay();
    _pulseTimer?.cancel();
    setState(() {
      _pulseIsPlaying = !currentlyPlaying;
      _showPlayPulse = true;
    });
    _pulseTimer = Timer(const Duration(milliseconds: 620), () {
      if (mounted) setState(() => _showPlayPulse = false);
    });
  }

  String _fmt(Duration d) {
    final s = d.inSeconds.clamp(0, 36000);
    final m = s ~/ 60;
    final r = (s % 60).toString().padLeft(2, '0');
    return '$m:$r';
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final gradColors = _trackGradient(widget.index, track.category);
    final audio = EnnvoAudioPlaybackService.instance;
    const spotifyGreen = EnnvoColors.primaryBlue;
    final size = MediaQuery.sizeOf(context);
    final discSize = (size.width * 0.68).clamp(220.0, 290.0);

    return ValueListenableBuilder<String?>(
      valueListenable: audio.activeUrl,
      builder: (_, activeUrl, __) {
        return ValueListenableBuilder<bool>(
          valueListenable: audio.isPlaying,
          builder: (_, playing, __) {
            final isThisActive =
                widget.isActiveSlide && activeUrl == track.previewUrl.trim();
            final isThisPlaying = isThisActive && playing;

            return GestureDetector(
              onTap: () => _handleCanvasTap(isThisPlaying),
              onDoubleTap: _triggerHeartBurst,
              behavior: HitTestBehavior.opaque,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Spotify ambient gradient backdrop + subtle art tint (no expensive blur)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          gradColors[0].withValues(alpha: 0.72),
                          gradColors[1],
                          const Color(0xFF06090F),
                        ],
                        stops: const [0.0, 0.48, 1.0],
                      ),
                    ),
                  ),
                  if (track.coverUrl.isNotEmpty)
                    Opacity(
                      opacity: 0.16,
                      child: EnnvoMediaImage(
                        source: track.coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 420,
                      ),
                    ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x66000000),
                          Color(0x11000000),
                          Color(0xCC06090F),
                        ],
                        stops: [0.0, 0.4, 1.0],
                      ),
                    ),
                  ),

                  // Center Sleek Rounded Cover Showcase (ultra-fast, crisp modern aesthetic)
                  Positioned(
                    top: size.height * 0.19,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: RepaintBoundary(
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            AnimatedScale(
                              scale: isThisPlaying ? 1.0 : 0.94,
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              child: Container(
                                width: discSize,
                                height: discSize,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(32),
                                  boxShadow: [
                                    BoxShadow(
                                      color: gradColors[0].withValues(alpha: isThisPlaying ? 0.36 : 0.16),
                                      blurRadius: 36,
                                      offset: const Offset(0, 18),
                                    ),
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: track.coverUrl.isNotEmpty
                                    ? EnnvoMediaImage(
                                        source: track.coverUrl,
                                        fit: BoxFit.cover,
                                        memCacheWidth: 520,
                                      )
                                    : Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: gradColors,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.graphic_eq_rounded,
                                          color: Colors.white,
                                          size: 76,
                                        ),
                                      ),
                              ),
                            ),
                            if (_showPlayPulse || !isThisPlaying)
                              AnimatedOpacity(
                                opacity: (_showPlayPulse || !isThisPlaying) ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 160),
                                child: Container(
                                  width: 60,
                                  height: 60,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    (!isThisPlaying && !_showPlayPulse)
                                        ? Icons.play_arrow_rounded
                                        : (_pulseIsPlaying
                                            ? Icons.play_arrow_rounded
                                            : Icons.pause_rounded),
                                    color: Colors.white,
                                    size: 34,
                                  ),
                                ),
                              ),
                            if (_showHeartBurst)
                              const Icon(
                                Icons.favorite_rounded,
                                color: Color(0xFFFB7185),
                                size: 92,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Right-side Reels Action Rail
                  Positioned(
                    right: 12,
                    bottom: 126 + MediaQuery.of(context).padding.bottom,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Creator Avatar + Follow badge
                        GestureDetector(
                          onTap: widget.onOpenProfile,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 1.8),
                                ),
                                child: EnnvoAvatar(
                                  imageUrl: track.authorAvatar,
                                  fallbackName: track.authorName,
                                  radius: 21,
                                ),
                              ),
                              if (!widget.isSelf &&
                                  track.authorId.isNotEmpty &&
                                  track.authorId != 'ennvo-studio' &&
                                  !widget.isFollowingCreator)
                                Positioned(
                                  bottom: -8,
                                  child: GestureDetector(
                                    onTap: widget.onToggleFollow,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: const BoxDecoration(
                                        color: spotifyGreen,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.add_rounded, size: 15, color: Colors.white),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        _ReelRailButton(
                          icon: EnnvoHeartIcon(
                            size: 31,
                            filled: widget.liked,
                            color: widget.liked ? EnnvoColors.primaryBlue : Colors.white,
                          ),
                          label: formatCompactCount(widget.likesCount),
                          onTap: widget.onLike,
                        ),
                        const SizedBox(height: 15),
                        _ReelRailButton(
                          icon: const EnnvoIonChatIcon(size: 36, color: Colors.white),
                          label: formatCompactCount(track.commentsCount),
                          onTap: widget.onComment,
                        ),
                        const SizedBox(height: 15),
                        _ReelRailButton(
                          icon: const EnnvoIonShareIcon(size: 29.5, color: Colors.white),
                          label: 'Share',
                          onTap: widget.onShare,
                        ),
                      ],
                    ),
                  ),

                  // Bottom Metadata, Scrubber, Use in Reel & Remix Controls
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 22 + MediaQuery.of(context).padding.bottom,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _AnimatedEqualizerBars(
                                    playing: isThisPlaying,
                                    color: spotifyGreen,
                                    height: 11,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    track.category.isNotEmpty ? track.category : 'Original',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.only(right: 68),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GestureDetector(
                                onTap: widget.onOpenProfile,
                                child: Row(
                                  children: [
                                    EnnvoAvatar(
                                      imageUrl: track.authorAvatar,
                                      fallbackName: track.artist,
                                      radius: 13,
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    if (track.authorVerified) ...[
                                      const SizedBox(width: 5),
                                      const Icon(
                                        Icons.verified_rounded,
                                        size: 15,
                                        color: spotifyGreen,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white.withValues(alpha: 0.94),
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Spotify-style Playback Scrubber
                        ValueListenableBuilder<Duration>(
                          valueListenable: audio.duration,
                          builder: (_, dur, __) {
                            return ValueListenableBuilder<Duration>(
                              valueListenable: audio.position,
                              builder: (_, pos, __) {
                                final totalMs = isThisActive && dur.inMilliseconds > 0
                                    ? dur.inMilliseconds.toDouble()
                                    : 1.0;
                                final valMs = isThisActive
                                    ? pos.inMilliseconds.toDouble().clamp(0.0, totalMs)
                                    : 0.0;
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 3,
                                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                      ),
                                      child: Slider(
                                        value: valMs,
                                        max: totalMs,
                                        activeColor: spotifyGreen,
                                        inactiveColor: Colors.white.withValues(alpha: 0.24),
                                        onChanged: isThisActive
                                            ? (v) => audio.seek(Duration(milliseconds: v.round()))
                                            : null,
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            isThisActive ? _fmt(pos) : '0:00',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Colors.white.withValues(alpha: 0.7),
                                            ),
                                          ),
                                          Builder(
                                            builder: (_) {
                                              if (isThisActive && dur.inSeconds > 0 && track.durationSeconds != dur.inSeconds) {
                                                unawaited(SongLabService.instance.updateSongDuration(track.id, dur.inSeconds));
                                              }
                                              return Text(
                                                isThisActive && dur.inSeconds > 0
                                                    ? _fmt(dur)
                                                    : track.durationLabel,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.white.withValues(alpha: 0.7),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: widget.canRemix ? widget.onUseSong : null,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: spotifyGreen,
                                  disabledBackgroundColor: Colors.white.withValues(alpha: 0.14),
                                  foregroundColor: Colors.white,
                                  disabledForegroundColor: Colors.white60,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                icon: Icon(
                                  widget.canRemix ? Icons.music_video_rounded : Icons.block_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  widget.canRemix ? 'Use in Reel' : 'Remix Disabled',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            if (widget.onToggleAllowRemix != null) ...[
                              const SizedBox(width: 10),
                              GestureDetector(
                                onTap: widget.onToggleAllowRemix,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  decoration: BoxDecoration(
                                    color: track.allowRemix
                                        ? spotifyGreen.withValues(alpha: 0.22)
                                        : Colors.white.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: track.allowRemix
                                          ? spotifyGreen.withValues(alpha: 0.65)
                                          : Colors.white.withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        track.allowRemix
                                            ? Icons.lock_open_rounded
                                            : Icons.lock_outline_rounded,
                                        size: 16,
                                        color: track.allowRemix ? const Color(0xFF93C5FD) : Colors.white70,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        track.allowRemix ? 'Remix On' : 'Remix Off',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ReelRailButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final VoidCallback onTap;

  const _ReelRailButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 44,
            height: 38,
            child: Center(child: icon),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              shadows: [
                Shadow(color: Colors.black54, blurRadius: 6),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedEqualizerBars extends StatefulWidget {
  final bool playing;
  final Color color;
  final double height;

  const _AnimatedEqualizerBars({
    required this.playing,
    required this.color,
    this.height = 14,
  });

  @override
  State<_AnimatedEqualizerBars> createState() => _AnimatedEqualizerBarsState();
}

class _AnimatedEqualizerBarsState extends State<_AnimatedEqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    );
    if (widget.playing) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant _AnimatedEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.playing && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        return SizedBox(
          height: widget.height,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(3, (i) {
              final phase = (_ctrl.value * 2 * math.pi) + (i * 1.4);
              final factor = widget.playing
                  ? (0.35 + 0.65 * ((math.sin(phase) + 1) / 2))
                  : (i == 1 ? 0.6 : 0.35);
              return Container(
                width: 2.6,
                height: (widget.height * factor).clamp(3.0, widget.height),
                margin: const EdgeInsets.symmetric(horizontal: 1.1),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}

class _SongLabMiniPlayer extends StatelessWidget {
  final EnnvoSongTrack song;
  final VoidCallback onStop;
  final VoidCallback onOpenReels;

  const _SongLabMiniPlayer({
    required this.song,
    required this.onStop,
    required this.onOpenReels,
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
    const spotifyGreen = EnnvoColors.primaryBlue;

    return GestureDetector(
      onTap: onOpenReels,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF121822) : Colors.white,
          border: Border(
            top: BorderSide(
              color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0),
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.08),
              blurRadius: 16,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 6),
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
                                color: spotifyGreen,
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
                            playing
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_fill_rounded,
                            color: spotifyGreen,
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
                                  activeColor: spotifyGreen,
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
      ),
    );
  }
}

class _ShareSongSheet extends StatefulWidget {
  final EnnvoSongTrack song;
  final String? initialPrivacy;
  final EnnvoUser currentUser;
  final VoidCallback onRequireAccount;
  final ValueChanged<String>? onPrivacyChanged;
  final VoidCallback? onDeleted;

  const _ShareSongSheet({
    required this.song,
    this.initialPrivacy,
    required this.currentUser,
    required this.onRequireAccount,
    this.onPrivacyChanged,
    this.onDeleted,
  });

  @override
  State<_ShareSongSheet> createState() => _ShareSongSheetState();
}

class _ShareSongSheetState extends State<_ShareSongSheet> {
  final Set<String> _sentTo = {};
  final Set<String> _sendingTo = {};
  String _search = '';
  late String _selectedPrivacy = widget.initialPrivacy ?? widget.song.privacy;

  Future<void> _sendToFriend(ChatConversation conv) async {
    if (widget.currentUser.isDemo) {
      widget.onRequireAccount();
      return;
    }
    if (_sentTo.contains(conv.id) || _sendingTo.contains(conv.id)) return;
    setState(() => _sendingTo.add(conv.id));
    try {
      final peerId = conv.otherParticipantId(widget.currentUser.uid);
      await ChatService.instance.sendMessage(
        conversationId: conv.id,
        sender: widget.currentUser,
        recipientId: peerId,
        conversation: conv,
        type: 'song',
        content: widget.song.title,
        mediaUrl: widget.song.coverUrl.isNotEmpty ? widget.song.coverUrl : null,
        songId: widget.song.id,
        songTitle: widget.song.title,
        songArtist: widget.song.artist,
        songUrl: widget.song.previewUrl,
        postAuthorName: widget.song.artist,
        postPreviewText: widget.song.title,
      );
      if (mounted) {
        HapticFeedback.lightImpact();
        setState(() {
          _sendingTo.remove(conv.id);
          _sentTo.add(conv.id);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _sendingTo.remove(conv.id));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not send song right now'),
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
    final fieldBg = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9);

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.62,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0E131E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Share Song',
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: fg),
                        ),
                        Text(
                          '${widget.song.title} · ${widget.song.artist}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      SharePlus.instance.share(
                        ShareParams(
                          text:
                              'Listen to "${widget.song.title}" by ${widget.song.artist} on Ennvo Song Lab: https://ennvo.vercel.app',
                        ),
                      );
                    },
                    icon: const Icon(Icons.ios_share_rounded, size: 17),
                    label: const Text('More'),
                  ),
                ],
              ),
            ),
            if ((widget.song.authorId == widget.currentUser.uid || widget.currentUser.isCeo) &&
                !widget.song.id.startsWith('ennvo-song-') &&
                !widget.song.id.startsWith('api_'))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(
                  children: [
                    for (final opt in const [
                      ('public', 'Public'),
                      ('friends', 'Friends'),
                      ('only_me', 'Only Me'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 11.5)),
                          selected: _selectedPrivacy == opt.$1,
                          onSelected: (_) async {
                            final prev = _selectedPrivacy;
                            setState(() => _selectedPrivacy = opt.$1);
                            try {
                              await SongLabService.instance.updateSongPrivacy(widget.song.id, opt.$1);
                              widget.onPrivacyChanged?.call(opt.$1);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Song privacy set to ${opt.$2}'), behavior: SnackBarBehavior.floating),
                                );
                              }
                            } catch (e) {
                              if (mounted) setState(() => _selectedPrivacy = prev);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Could not update privacy: $e'), behavior: SnackBarBehavior.floating),
                                );
                              }
                            }
                          },
                        ),
                      ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Delete song',
                      icon: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger),
                      onPressed: () async {
                        try {
                          await SongLabService.instance.deleteSong(widget.song.id);
                          widget.onDeleted?.call();
                          if (context.mounted) {
                            Navigator.of(context).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Song deleted'), behavior: SnackBarBehavior.floating),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Could not delete song: $e'), behavior: SnackBarBehavior.floating),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
                style: TextStyle(color: fg, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search friends or groups...',
                  hintStyle: TextStyle(color: muted, fontSize: 13.5),
                  prefixIcon: Icon(Icons.search_rounded, color: muted, size: 20),
                  filled: true,
                  fillColor: fieldBg,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<ChatConversation>>(
                stream: ChatService.instance.subscribeConversations(widget.currentUser.uid),
                builder: (_, snap) {
                  final convs = (snap.data ?? const <ChatConversation>[]).where((c) {
                    if (_search.isEmpty) return true;
                    return c.displayTitle(widget.currentUser.uid).toLowerCase().contains(_search);
                  }).toList();
                  if (convs.isEmpty) {
                    return Center(
                      child: Text(
                        'No conversations found',
                        style: TextStyle(color: muted, fontSize: 13.5),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    itemCount: convs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final conv = convs[idx];
                      final title = conv.displayTitle(widget.currentUser.uid);
                      final avatar = conv.displayAvatar(widget.currentUser.uid);
                      final sent = _sentTo.contains(conv.id);
                      final sending = _sendingTo.contains(conv.id);
                      return Row(
                        children: [
                          EnnvoAvatar(imageUrl: avatar, fallbackName: title, radius: 22),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: fg,
                              ),
                            ),
                          ),
                          ElevatedButton(
                            onPressed: sent || sending ? null : () => _sendToFriend(conv),
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  sent ? Colors.grey.withValues(alpha: 0.25) : EnnvoColors.primaryBlue,
                              foregroundColor: sent ? muted : Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            child: Text(
                              sent ? 'Sent' : (sending ? '...' : 'Send'),
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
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

class _PostSongFullScreenPage extends StatefulWidget {
  final EnnvoUser currentUser;
  const _PostSongFullScreenPage({required this.currentUser});

  @override
  State<_PostSongFullScreenPage> createState() => _PostSongFullScreenPageState();
}

class _PostSongFullScreenPageState extends State<_PostSongFullScreenPage> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _artistCtrl = TextEditingController();
  int _durationSeconds = 0;
  bool _isFromVideo = false;
  final ImagePicker _picker = ImagePicker();

  static const List<String> _genres = ['Music', 'Trending', 'Chill', 'Electronic', 'Original'];

  String _category = 'Music';
  bool _allowRemix = true;
  String _privacy = 'public';
  bool _previewPlaying = false;
  String? _audioPath;
  String _audioName = '';
  String? _coverPath;
  String? _coverRemoteUrl;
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
    var detectedSec = 0;
    try {
      final probe = AudioPlayer();
      await probe.setSourceDeviceFile(path);
      final dur = await probe.getDuration().timeout(const Duration(seconds: 3));
      detectedSec = dur?.inSeconds ?? 0;
      await probe.dispose();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _audioPath = path;
      _audioName = f.name;
      _isFromVideo = false;
      _durationSeconds = detectedSec;
      if (_titleCtrl.text.trim().isEmpty) {
        _titleCtrl.text = f.name.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
      }
    });
  }

  Future<void> _pickFromVideo() async {
    final video = await _picker.pickVideo(source: ImageSource.gallery);
    if (video == null || !mounted) return;
    var detectedSec = 0;
    try {
      final vCtrl = VideoPlayerController.file(File(video.path));
      await vCtrl.initialize();
      detectedSec = vCtrl.value.duration.inSeconds;
      await vCtrl.dispose();
    } catch (_) {}
    String? autoCover;
    try {
      final thumbPath =
          '${Directory.systemTemp.path}/song_vcover_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final ok = await FcNativeVideoThumbnail().saveThumbnailToFile(
        srcFile: video.path,
        destFile: thumbPath,
        width: 720,
        height: 720,
        quality: 86,
      );
      if (ok && File(thumbPath).existsSync()) {
        autoCover = thumbPath;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _audioPath = video.path;
      _audioName = video.name;
      _isFromVideo = true;
      _durationSeconds = detectedSec;
      if (_coverPath == null && autoCover != null) {
        _coverPath = autoCover;
      }
      if (_titleCtrl.text.trim().isEmpty) {
        _titleCtrl.text = video.name.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
      }
    });
  }

  Future<void> _pickCover() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: sheetBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Choose Song Cover', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: fg)),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1F0A84FF),
                  child: Icon(Icons.photo_library_rounded, color: EnnvoColors.primaryBlue),
                ),
                title: Text('Photo from Device', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.of(ctx).pop('device'),
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1F8B5CF6),
                  child: Icon(Icons.auto_awesome_rounded, color: Color(0xFF8B5CF6)),
                ),
                title: Text('Choose from Photo Lab', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.of(ctx).pop('photolab'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'device') {
      final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 88);
      if (picked == null || !mounted) return;
      setState(() {
        _coverPath = picked.path;
        _coverRemoteUrl = null;
      });
    } else if (choice == 'photolab') {
      final item = await showEnnvoPhotoLabPickerSheet(
        context,
        title: 'Pick Cover from Photo Lab',
        mediaFilter: 'image',
      );
      if (item == null || item.imageUrl.isEmpty || !mounted) return;
      setState(() {
        _coverRemoteUrl = item.imageUrl;
        _coverPath = null;
      });
    }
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
        mimeTypeHint: _isFromVideo ? 'video/mp4' : 'audio/mpeg',
        onProgress: (p) {
          if (mounted) setState(() => _progress = 0.1 + (p * 0.72));
        },
      );

      var coverUrl = _coverRemoteUrl ?? '';
      if (coverUrl.isEmpty && _coverPath != null) {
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
        durationSeconds: _durationSeconds,
        durationLabel: _durationSeconds > 0 ? formatSongDuration(_durationSeconds) : '0:00',
        allowRemix: _allowRemix,
        privacy: _privacy,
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
    final bg = isDark ? const Color(0xFF070A12) : const Color(0xFFF6F8FC);
    final card = isDark ? const Color(0xFF111726) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          onPressed: _uploading ? null : () => Navigator.of(context).pop(),
          icon: Icon(Icons.close_rounded, color: fg),
        ),
        title: Text(
          'Upload Song',
          style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: fg),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton(
              onPressed: (_uploading || _audioPath == null) ? null : _publish,
              style: TextButton.styleFrom(
                backgroundColor: (_uploading || _audioPath == null)
                    ? Colors.grey.withValues(alpha: 0.18)
                    : EnnvoColors.primaryBlue,
                foregroundColor: Colors.white,
                disabledForegroundColor: muted,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              child: Text(
                _uploading ? '${(_progress * 100).round()}%' : 'Publish',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            // Cover Art Studio Card
            Center(
              child: GestureDetector(
                onTap: _uploading ? null : _pickCover,
                child: Container(
                  width: 172,
                  height: 172,
                  decoration: BoxDecoration(
                    color: card,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: EnnvoColors.primaryBlue.withValues(alpha: isDark ? 0.20 : 0.10),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: (_coverPath != null || (_coverRemoteUrl?.isNotEmpty ?? false))
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: EnnvoMediaImage(
                            source: _coverPath ?? _coverRemoteUrl!,
                            fit: BoxFit.cover,
                          ),
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.add_photo_alternate_outlined,
                                color: EnnvoColors.primaryBlue,
                                size: 26,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Add Cover Art',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: fg,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Square 1:1 recommended',
                              style: TextStyle(fontSize: 11.5, color: muted),
                            ),
                          ],
                        ),
                ),
              ),
            ),
            const SizedBox(height: 22),

            // Audio File Selector Card
            GestureDetector(
              onTap: _uploading ? null : _pickAudio,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: _audioPath != null
                        ? EnnvoColors.primaryBlue.withValues(alpha: 0.55)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06)),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        _audioPath != null ? Icons.audiotrack_rounded : Icons.upload_file_rounded,
                        color: EnnvoColors.primaryBlue,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _audioName.isNotEmpty ? _audioName : 'Choose Audio File',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: fg,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _audioPath != null
                                ? 'Tap to change audio track'
                                : 'Supports MP3, M4A, WAV & AAC',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ),
                    if (_audioPath != null)
                      IconButton(
                        tooltip: 'Preview audio',
                        onPressed: () async {
                          final audio = EnnvoAudioPlaybackService.instance;
                          if (_previewPlaying) {
                            await audio.pause();
                            if (mounted) setState(() => _previewPlaying = false);
                          } else {
                            await audio.playUrl(_audioPath!, ownerId: 'upload_preview', toggleIfSame: false);
                            if (mounted) setState(() => _previewPlaying = true);
                          }
                        },
                        icon: Icon(
                          _previewPlaying
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_filled_rounded,
                          color: EnnvoColors.primaryBlue,
                          size: 32,
                        ),
                      )
                    else
                      Icon(Icons.chevron_right_rounded, color: muted),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text('Privacy:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: muted)),
                const SizedBox(width: 10),
                for (final opt in const [
                  ('public', 'Public'),
                  ('friends', 'Friends'),
                  ('only_me', 'Only Me'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                      selected: _privacy == opt.$1,
                      onSelected: (_) => setState(() => _privacy = opt.$1),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _uploading ? null : _pickFromVideo,
                    icon: const Icon(Icons.video_library_outlined, size: 18),
                    label: Text(
                      _isFromVideo && _durationSeconds > 0
                          ? 'Video (${formatSongDuration(_durationSeconds)})'
                          : 'Extract from Video',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: EnnvoColors.primaryBlue,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
                if (_durationSeconds > 0) ...[
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      formatSongDuration(_durationSeconds),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: EnnvoColors.primaryBlue,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 18),

            // Details Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _titleCtrl,
                    enabled: !_uploading,
                    style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      labelText: 'Song Title',
                      labelStyle: TextStyle(color: muted),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withValues(alpha: 0.05)
                          : const Color(0xFFF3F6FB),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _artistCtrl,
                    enabled: !_uploading,
                    style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      labelText: 'Artist Name',
                      labelStyle: TextStyle(color: muted),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withValues(alpha: 0.05)
                          : const Color(0xFFF3F6FB),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Genre / Vibe',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: muted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _genres.map((g) {
                      final selected = _category == g;
                      return GestureDetector(
                        onTap: _uploading ? null : () => setState(() => _category = g),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: selected
                                ? EnnvoColors.primaryBlue
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.07)
                                    : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            g,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : fg,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Remix Toggle Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(22),
              ),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: EnnvoColors.primaryBlue,
                title: Text(
                  'Allow Remix in Reels & Stories',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: fg),
                ),
                subtitle: Text(
                  'Other creators can pick this song for their videos',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                value: _allowRemix,
                onChanged: _uploading ? null : (v) => setState(() => _allowRemix = v),
              ),
            ),

            if (_uploading) ...[
              const SizedBox(height: 18),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 6,
                  color: EnnvoColors.primaryBlue,
                  backgroundColor: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  'Uploading song (${(_progress * 100).round()}%)...',
                  style: TextStyle(fontSize: 12.5, color: muted, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: (_uploading || _audioPath == null) ? null : _publish,
                style: ElevatedButton.styleFrom(
                  backgroundColor: EnnvoColors.primaryBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                icon: const Icon(Icons.publish_rounded, size: 20),
                label: Text(
                  _uploading ? 'Publishing...' : 'Publish to Song Lab',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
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
  late Stream<List<EnnvoSongComment>> _commentsStream;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _commentsStream = SongLabService.instance.subscribeComments(widget.song.id);
  }

  @override
  void didUpdateWidget(covariant _SongCommentsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id) {
      _commentsStream = SongLabService.instance.subscribeComments(widget.song.id);
    }
  }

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
      height: MediaQuery.sizeOf(context).height * 0.62,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0E131E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.32),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 10, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Comments',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: fg),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: muted, size: 21),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<EnnvoSongComment>>(
                stream: _commentsStream,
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
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 3, 5, 3),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : Colors.black.withValues(alpha: 0.08),
                  ),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ],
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
                          hintText: 'Add a comment...',
                          hintStyle: TextStyle(color: muted, fontSize: 13.5),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 9),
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
