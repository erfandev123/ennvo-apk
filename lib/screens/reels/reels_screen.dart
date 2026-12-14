import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import 'comments_sheet.dart';
import 'share_sheet.dart';

class ReelsScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final bool isScreenVisible;
  final VoidCallback? onOpenSearch;
  final ValueChanged<EnnvoUser>? onOpenProfile;

  const ReelsScreen({
    super.key,
    required this.currentUser,
    this.isScreenVisible = true,
    this.onOpenSearch,
    this.onOpenProfile,
  });

  @override
  State<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends State<ReelsScreen> {
  static const List<String> _categories = [
    'All',
    'Trending',
    'Music',
    'Comedy',
    'Gaming',
    'Tech',
    'Lifestyle',
  ];

  final PageController _pageController = PageController();
  StreamSubscription<List<ReelPost>>? _reelsSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<ReelPost> _rawReels = [];
  Set<String> _seenIds = {};
  Set<String> _notInterestedIds = {};
  Set<String> _followingIds = {};

  bool _followingTab = false;
  String _selectedCategory = 'All';
  int _activeIndex = 0;
  bool _isMuted = false;
  bool _cleanZoom = false;
  Timer? _seenTimer;

  @override
  void initState() {
    super.initState();
    _bootstrapReels();
  }

  Future<void> _bootstrapReels() async {
    final cached = await ReelsService.instance.loadCachedReels();
    final seen = await ReelsService.instance.getSeenReelIds();
    final notInterested = await ReelsService.instance.getNotInterestedIds();
    if (mounted) {
      setState(() {
        _rawReels = cached;
        _seenIds = seen;
        _notInterestedIds = notInterested;
      });
    }

    _reelsSub = ReelsService.instance.subscribeReels().listen((fetched) {
      if (!mounted) return;
      setState(() => _rawReels = fetched);
    });

    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (!mounted) return;
      setState(() => _followingIds = ids);
    });
  }

  @override
  void dispose() {
    _seenTimer?.cancel();
    _reelsSub?.cancel();
    _followingSub?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  List<ReelPost> get _filteredReels => rankReelsFeed(
        _rawReels,
        seenIds: _seenIds,
        notInterestedIds: _notInterestedIds,
        followingIds: _followingIds,
        followingOnly: _followingTab,
        category: _selectedCategory,
      );

  void _onPageChanged(int index, List<ReelPost> reels) {
    setState(() => _activeIndex = index);
    _seenTimer?.cancel();
    if (index >= 0 && index < reels.length) {
      final reel = reels[index];
      _seenTimer = Timer(const Duration(milliseconds: 2000), () {
        ReelsService.instance.markReelAsSeen(reel.id);
        ReelsService.instance.incrementViewCount(reel.id, widget.currentUser.uid);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reels = _filteredReels;
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (reels.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.slow_motion_video_rounded, size: 58, color: EnnvoColors.skyAccent),
                    const SizedBox(height: 12),
                    Text(
                      _followingTab ? 'No reels from followed creators' : 'No reels available',
                      style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _followingTab
                          ? 'Follow creators in For You to build your feed.'
                          : 'Switch category to explore more videos.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13.5),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () {
                        setState(() {
                          _followingTab = false;
                          _selectedCategory = 'All';
                          _activeIndex = 0;
                        });
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Explore For You'),
                    ),
                  ],
                ),
              ),
            )
          else
            PageView.builder(
              controller: _pageController,
              scrollDirection: Axis.vertical,
              allowImplicitScrolling: true,
              itemCount: reels.length,
              onPageChanged: (idx) => _onPageChanged(idx, reels),
              itemBuilder: (context, index) {
                final reel = reels[index];
                final isActive = index == _activeIndex && widget.isScreenVisible;
                final shouldKeepAlive = (index - _activeIndex).abs() <= 1;

                if (!shouldKeepAlive) {
                  return const ColoredBox(color: Colors.black);
                }

                return RepaintBoundary(
                  child: _ReelPlayerCard(
                    key: ValueKey(reel.id),
                    reel: reel,
                    currentUser: widget.currentUser,
                    isActive: isActive,
                    isMuted: _isMuted,
                    cleanZoom: _cleanZoom,
                    onToggleMute: () => setState(() => _isMuted = !_isMuted),
                    onToggleCleanZoom: () => setState(() => _cleanZoom = !_cleanZoom),
                    onOpenProfile: widget.onOpenProfile,
                    onNotInterested: () {
                      ReelsService.instance.markNotInterested(reel.id);
                      setState(() => _notInterestedIds = {..._notInterestedIds, reel.id});
                    },
                    onDeleted: () {
                      setState(() => _rawReels = _rawReels.where((r) => r.id != reel.id).toList());
                    },
                  ),
                );
              },
            ),

          // Top Following / For You tabs + Search button + Category Strip
          AnimatedOpacity(
            opacity: _cleanZoom ? 0 : 1,
            duration: const Duration(milliseconds: 160),
            child: IgnorePointer(
              ignoring: _cleanZoom,
              child: Padding(
                padding: EdgeInsets.only(top: topPad + 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          const SizedBox(width: 36),
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _TopReelTab(
                                  label: 'Following',
                                  selected: _followingTab,
                                  onTap: () {
                                    setState(() {
                                      _followingTab = true;
                                      _activeIndex = 0;
                                    });
                                    if (_pageController.hasClients) _pageController.jumpToPage(0);
                                  },
                                ),
                                const SizedBox(width: 14),
                                _TopReelTab(
                                  label: 'For You',
                                  selected: !_followingTab,
                                  onTap: () {
                                    setState(() {
                                      _followingTab = false;
                                      _activeIndex = 0;
                                    });
                                    if (_pageController.hasClients) _pageController.jumpToPage(0);
                                  },
                                ),
                              ],
                            ),
                          ),
                          if (widget.onOpenSearch != null)
                            GestureDetector(
                              onTap: widget.onOpenSearch,
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.search_rounded, color: Colors.white, size: 20),
                              ),
                            )
                          else
                            const SizedBox(width: 36),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 28,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        scrollDirection: Axis.horizontal,
                        itemCount: _categories.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final cat = _categories[idx];
                          final selected = _selectedCategory == cat;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedCategory = cat;
                                _activeIndex = 0;
                              });
                              if (_pageController.hasClients) _pageController.jumpToPage(0);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              decoration: BoxDecoration(
                                color: selected
                                    ? EnnvoColors.primaryBlue
                                    : Colors.black.withValues(alpha: 0.36),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: selected
                                      ? EnnvoColors.skyAccent
                                      : Colors.white.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Text(
                                cat,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.white.withValues(alpha: selected ? 1.0 : 0.85),
                                  fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                                ),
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
          ),

          // Exit Clean Zoom floating button
          if (_cleanZoom)
            Positioned(
              top: topPad + 12,
              right: 14,
              child: GestureDetector(
                onTap: () => setState(() => _cleanZoom = false),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fullscreen_exit_rounded, color: Colors.white, size: 16),
                      SizedBox(width: 4),
                      Text('Show UI', style: TextStyle(color: Colors.white, fontSize: 12)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TopReelTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TopReelTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedScale(
        scale: selected ? 1.06 : 0.90,
        duration: const Duration(milliseconds: 170),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: selected ? 1.0 : 0.62),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
                ),
              ),
              const SizedBox(height: 3),
              AnimatedContainer(
                duration: const Duration(milliseconds: 170),
                width: selected ? 20 : 0,
                height: 2.5,
                decoration: BoxDecoration(
                  color: EnnvoColors.skyAccent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReelPlayerCard extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final bool isActive;
  final bool isMuted;
  final bool cleanZoom;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleCleanZoom;
  final ValueChanged<EnnvoUser>? onOpenProfile;
  final VoidCallback onNotInterested;
  final VoidCallback onDeleted;

  const _ReelPlayerCard({
    super.key,
    required this.reel,
    required this.currentUser,
    required this.isActive,
    required this.isMuted,
    required this.cleanZoom,
    required this.onToggleMute,
    required this.onToggleCleanZoom,
    this.onOpenProfile,
    required this.onNotInterested,
    required this.onDeleted,
  });

  @override
  State<_ReelPlayerCard> createState() => _ReelPlayerCardState();
}

class _ReelPlayerCardState extends State<_ReelPlayerCard> with SingleTickerProviderStateMixin {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _pausedByUser = false;
  bool _captionExpanded = false;
  bool _isSpeedBoost = false;

  late bool _liked;
  late int _likesCount;
  late bool _saved;
  late int _savesCount;
  late bool _reposted;
  late int _repostsCount;
  late int _commentsCount;
  bool _following = false;

  Offset? _heartBurstPos;
  late AnimationController _discController;

  @override
  void initState() {
    super.initState();
    _liked = false;
    _likesCount = widget.reel.likesCount;
    _saved = false;
    _savesCount = widget.reel.favoritesCount;
    _reposted = false;
    _repostsCount = widget.reel.repostsCount;
    _commentsCount = widget.reel.commentsCount;

    _discController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );

    _initVideo();
    _loadUserInteractions();
  }

  Future<void> _initVideo() async {
    final url = widget.reel.videoUrl;
    if (url.isEmpty) return;

    final ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
    _controller = ctrl;
    try {
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(widget.isMuted ? 0 : 1);
      if (!mounted) return;
      setState(() => _initialized = true);
      if (widget.isActive && !_pausedByUser) {
        await ctrl.play();
        _discController.repeat();
      }
    } catch (_) {}
  }

  Future<void> _loadUserInteractions() async {
    final state = await ReelsService.instance.fetchReelUserState(
      reelId: widget.reel.id,
      authorId: widget.reel.authorId,
      userId: widget.currentUser.uid,
    );
    if (!mounted) return;
    setState(() {
      _liked = state.liked;
      _saved = state.saved;
      _reposted = state.reposted;
      _following = state.following;
    });
  }

  @override
  void didUpdateWidget(covariant _ReelPlayerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ctrl = _controller;
    if (ctrl != null && _initialized) {
      if (oldWidget.isMuted != widget.isMuted) {
        ctrl.setVolume(widget.isMuted ? 0 : 1);
      }
      if (oldWidget.isActive != widget.isActive) {
        if (widget.isActive && !_pausedByUser) {
          ctrl.play();
          _discController.repeat();
        } else {
          ctrl.pause();
          _discController.stop();
        }
      }
    }
  }

  @override
  void dispose() {
    _discController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    final ctrl = _controller;
    if (ctrl == null || !_initialized) return;
    setState(() {
      _pausedByUser = !_pausedByUser;
      if (_pausedByUser) {
        ctrl.pause();
        _discController.stop();
      } else {
        ctrl.play();
        _discController.repeat();
      }
    });
  }

  void _handleDoubleTap(TapDownDetails details) {
    setState(() => _heartBurstPos = details.localPosition);
    Future.delayed(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _heartBurstPos = null);
    });
    if (!_liked) _toggleLike();
  }

  void _toggleLike() {
    final wasLiked = _liked;
    final next = applyOptimisticToggle(currentActive: wasLiked, currentCount: _likesCount);
    setState(() {
      _liked = next.active;
      _likesCount = next.count;
    });
    ReelsService.instance.toggleLike(
      postId: widget.reel.id,
      user: widget.currentUser,
      currentlyLiked: wasLiked,
    );
  }

  void _toggleSave() {
    final wasSaved = _saved;
    final next = applyOptimisticToggle(currentActive: wasSaved, currentCount: _savesCount);
    setState(() {
      _saved = next.active;
      _savesCount = next.count;
    });
    ReelsService.instance.toggleSave(
      postId: widget.reel.id,
      user: widget.currentUser,
      currentlySaved: wasSaved,
    );
  }

  void _toggleRepost() {
    final wasReposted = _reposted;
    final next = applyOptimisticToggle(currentActive: wasReposted, currentCount: _repostsCount);
    setState(() {
      _reposted = next.active;
      _repostsCount = next.count;
    });
    ReelsService.instance.toggleRepost(
      postId: widget.reel.id,
      user: widget.currentUser,
      currentlyReposted: wasReposted,
    );
  }

  void _toggleFollow() {
    final prev = _following;
    setState(() => _following = !prev);
    ReelsService.instance.toggleFollow(
      currentUser: widget.currentUser,
      targetUserId: widget.reel.authorId,
      targetName: widget.reel.authorName,
      targetAvatar: widget.reel.authorAvatar,
      currentlyFollowing: prev,
    );
  }

  void _openCreatorProfile() {
    if (widget.onOpenProfile == null) return;
    widget.onOpenProfile!(
      EnnvoUser(
        uid: widget.reel.authorId,
        name: widget.reel.authorName,
        username: widget.reel.authorUsername,
        email: '',
        avatar: widget.reel.authorAvatar,
        isVerified: widget.reel.authorVerified,
      ),
    );
  }

  void _openComments() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReelCommentsSheet(
        reel: widget.reel.copyWith(commentsCount: _commentsCount),
        currentUser: widget.currentUser,
        onCommentAdded: () => setState(() => _commentsCount += 1),
        onOpenProfile: widget.onOpenProfile,
      ),
    );
  }

  void _openShare() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReelShareSheet(
        reel: widget.reel,
        currentUser: widget.currentUser,
        isReposted: _reposted,
        isSaved: _saved,
        onToggleRepost: _toggleRepost,
        onToggleSave: _toggleSave,
        onNotInterested: widget.onNotInterested,
        onDelete: widget.reel.authorId == widget.currentUser.uid
            ? () async {
                await FeedService.instance.deletePost(postId: widget.reel.id, user: widget.currentUser);
                widget.onDeleted();
              }
            : null,
      ),
    );
  }

  void _openAudioSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0E121B),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: EnnvoColors.primaryBlue, width: 2),
                ),
                child: ClipOval(
                  child: CachedNetworkImage(
                    imageUrl: widget.reel.authorAvatar,
                    fit: BoxFit.cover,
                    memCacheWidth: 140,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.reel.songTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Audio by ${widget.reel.songArtist}',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onToggleMute();
                },
                child: Text(widget.isMuted ? 'Unmute' : 'Mute'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final isOwn = widget.reel.authorId == widget.currentUser.uid;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _togglePlayPause,
      onDoubleTapDown: _handleDoubleTap,
      onLongPressStart: (_) {
        if (ctrl != null && _initialized) {
          ctrl.setPlaybackSpeed(2.0);
          setState(() => _isSpeedBoost = true);
        }
      },
      onLongPressEnd: (_) {
        if (ctrl != null && _initialized) {
          ctrl.setPlaybackSpeed(1.0);
          setState(() => _isSpeedBoost = false);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (widget.reel.thumbnailUrl != null && widget.reel.thumbnailUrl!.isNotEmpty)
            CachedNetworkImage(
              imageUrl: widget.reel.thumbnailUrl!,
              fit: BoxFit.cover,
              memCacheWidth: 720,
              errorWidget: (_, __, ___) => const ColoredBox(color: Colors.black),
            ),

          if (ctrl != null && _initialized)
            FittedBox(
              fit: widget.reel.aspectRatioFit == 'contain' ? BoxFit.contain : BoxFit.cover,
              child: SizedBox(
                width: ctrl.value.size.width > 0 ? ctrl.value.size.width : 1080,
                height: ctrl.value.size.height > 0 ? ctrl.value.size.height : 1920,
                child: VideoPlayer(ctrl),
              ),
            )
          else
            const Center(
              child: SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(strokeWidth: 2.2, color: EnnvoColors.skyAccent),
              ),
            ),

          // Scrim
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.22, 0.65, 1.0],
                  colors: [
                    Colors.black.withValues(alpha: 0.42),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.72),
                  ],
                ),
              ),
            ),
          ),

          if (_pausedByUser)
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
              ),
            ),

          if (_isSpeedBoost)
            Positioned(
              top: MediaQuery.of(context).padding.top + 56,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text('2x Speed', style: TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ),
            ),

          if (_heartBurstPos != null)
            Positioned(
              left: _heartBurstPos!.dx - 46,
              top: _heartBurstPos!.dy - 46,
              child: const IgnorePointer(
                child: Icon(Icons.favorite_rounded, size: 92, color: EnnvoColors.primaryBlue),
              ),
            ),

          // Overlays
          AnimatedOpacity(
            opacity: widget.cleanZoom ? 0 : 1,
            duration: const Duration(milliseconds: 160),
            child: IgnorePointer(
              ignoring: widget.cleanZoom,
              child: SafeArea(
                bottom: false,
                child: Stack(
                  children: [
                    // Right Action Rail (Custom Ennvo Icons)
                    Positioned(
                      right: 10,
                      bottom: 20,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onTap: _toggleLike,
                            child: Column(
                              children: [
                                Icon(
                                  _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                  color: _liked ? EnnvoColors.primaryBlue : Colors.white,
                                  size: 31,
                                  shadows: const [Shadow(color: Colors.black45, blurRadius: 8)],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  formatCompactCount(_likesCount),
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          GestureDetector(
                            onTap: _openComments,
                            child: Column(
                              children: [
                                const EnnvoIonChatIcon(size: 29, color: Colors.white),
                                const SizedBox(height: 3),
                                Text(
                                  formatCompactCount(_commentsCount),
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          GestureDetector(
                            onTap: _toggleSave,
                            child: Column(
                              children: [
                                Icon(
                                  _saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                                  color: _saved ? EnnvoColors.primaryBlue : Colors.white,
                                  size: 29,
                                  shadows: const [Shadow(color: Colors.black45, blurRadius: 8)],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  formatCompactCount(_savesCount),
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          GestureDetector(
                            onTap: _openShare,
                            child: const Column(
                              children: [
                                EnnvoIonShareIcon(size: 28, color: Colors.white),
                                SizedBox(height: 3),
                                Text(
                                  'Share',
                                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          GestureDetector(
                            onTap: widget.onToggleCleanZoom,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.4),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                              ),
                              child: const Icon(Icons.fullscreen_rounded, size: 18, color: Colors.white),
                            ),
                          ),
                          const SizedBox(height: 12),
                          GestureDetector(
                            onTap: _openAudioSheet,
                            child: AnimatedBuilder(
                              animation: _discController,
                              builder: (_, child) => Transform.rotate(
                                angle: _discController.value * 2 * math.pi,
                                child: child,
                              ),
                              child: Container(
                                width: 38,
                                height: 38,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(colors: [Color(0xFF1E293B), Color(0xFF0F172A)]),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.5),
                                ),
                                child: ClipOval(
                                  child: CachedNetworkImage(
                                    imageUrl: widget.reel.authorAvatar,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 100,
                                    errorWidget: (_, __, ___) => const Icon(Icons.music_note, color: Colors.white, size: 15),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Bottom-Left Creator Row + Expandable Caption + Audio Pill
                    Positioned(
                      left: 14,
                      right: 78,
                      bottom: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              GestureDetector(
                                onTap: _openCreatorProfile,
                                child: EnnvoAvatar(
                                  imageUrl: widget.reel.authorAvatar,
                                  fallbackName: widget.reel.authorName,
                                  radius: 19,
                                  ringColor: Colors.white.withValues(alpha: 0.8),
                                  ringWidth: 1.5,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Flexible(
                                child: GestureDetector(
                                  onTap: _openCreatorProfile,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          widget.reel.authorName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      if (widget.reel.authorVerified) ...[
                                        const SizedBox(width: 5),
                                        const EnnvoVerifiedBadge(size: 15),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              if (!isOwn) ...[
                                const SizedBox(width: 9),
                                GestureDetector(
                                  onTap: _toggleFollow,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
                                    decoration: BoxDecoration(
                                      color: _following
                                          ? Colors.white.withValues(alpha: 0.16)
                                          : EnnvoColors.primaryBlue,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: _following
                                            ? Colors.white.withValues(alpha: 0.35)
                                            : EnnvoColors.primaryBlue,
                                      ),
                                    ),
                                    child: Text(
                                      _following ? 'Following' : 'Follow',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (widget.reel.text.trim().isNotEmpty) ...[
                            const SizedBox(height: 9),
                            GestureDetector(
                              onTap: () => setState(() => _captionExpanded = !_captionExpanded),
                              child: Text(
                                widget.reel.text,
                                maxLines: _captionExpanded ? 6 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.94),
                                  fontSize: 13.5,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 9),
                          GestureDetector(
                            onTap: _openAudioSheet,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.38),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.music_note_rounded, size: 13, color: EnnvoColors.skyAccent),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      widget.reel.songTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontSize: 11.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (ctrl != null && _initialized)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: VideoProgressIndicator(
                          ctrl,
                          allowScrubbing: true,
                          padding: const EdgeInsets.only(top: 6),
                          colors: VideoProgressColors(
                            playedColor: EnnvoColors.primaryBlue,
                            bufferedColor: Colors.white.withValues(alpha: 0.3),
                            backgroundColor: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
