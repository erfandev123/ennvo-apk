import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/app_prefs_service.dart';
import '../../services/audio_playback_service.dart';
import '../../utils/reel_colors.dart';
import '../../services/feed_service.dart';
import '../../services/offline_media_cache_service.dart';
import '../../services/reels_service.dart';
import '../../services/search_service.dart';
import '../../services/upload_progress_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../../widgets/ennvo_rich_text.dart';
import '../create/reel_story_studio_screen.dart';
import '../search/search_screen.dart';
import 'comments_sheet.dart';
import 'share_sheet.dart';

class ReelsScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final bool isScreenVisible;
  final bool hasFloatingGlassNav;
  final VoidCallback? onOpenSearch;
  final ValueChanged<EnnvoUser>? onOpenProfile;
  final VoidCallback? onOpenSettings;
  final ValueChanged<String>? onRequireAccount;
  final ValueChanged<bool>? onCommentsSheetChanged;
  final ValueChanged<VoidCallback?>? onRegisterCloseComments;
  final List<ReelPost>? initialReels;
  final int initialIndex;
  final bool showBackButton;
  final bool openCommentsOnLaunch;
  final String? highlightCommentId;
  final String? highlightParentId;
  final bool openRepostSheetOnLaunch;
  final int refreshNonce;

  const ReelsScreen({
    super.key,
    required this.currentUser,
    this.isScreenVisible = true,
    this.hasFloatingGlassNav = false,
    this.onOpenSearch,
    this.onOpenProfile,
    this.onOpenSettings,
    this.onRequireAccount,
    this.onCommentsSheetChanged,
    this.onRegisterCloseComments,
    this.initialReels,
    this.initialIndex = 0,
    this.showBackButton = false,
    this.openCommentsOnLaunch = false,
    this.highlightCommentId,
    this.highlightParentId,
    this.openRepostSheetOnLaunch = false,
    this.refreshNonce = 0,
  });

  @override
  State<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends State<ReelsScreen> {
  late final PageController _pageController;
  StreamSubscription<List<ReelPost>>? _reelsSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<ReelPost> _rawReels = [];
  List<ReelPost> _orderedReels = [];
  Set<String> _seenIds = {};
  Set<String> _notInterestedIds = {};
  Set<String> _followingIds = {};
  Map<String, double> _moodWeights = {};
  Set<String> _suppressedAuthors = {};
  Set<String> _suppressedCategories = {};

  bool _followingTab = false;
  int _refreshSeed = 0;
  bool _refreshing = false;
  late int _activeIndex;
  int _reelEnterMs = 0;
  bool _isMuted = false;
  bool _anyCommentsOpen = false;
  bool _anyHoldBoost = false;
  Timer? _seenTimer;
  VoidCallback? _activeCloseComments;

  @override
  void initState() {
    super.initState();
    _activeIndex = widget.initialIndex;
    _reelEnterMs = DateTime.now().millisecondsSinceEpoch;
    _pageController = PageController(initialPage: widget.initialIndex);
    _bootstrapReels();
  }

  Future<void> _bootstrapReels() async {
    // Pre-warm friends directory so Share Sheet opens instantaneously
    SearchService.instance.fetchUsersDirectory(limitCount: 40);

    if (widget.initialReels != null && widget.initialReels!.isNotEmpty) {
      setState(() {
        _rawReels = widget.initialReels!;
        _orderedReels = widget.initialReels!;
      });
      _precacheAdjacentThumbnails(_activeIndex, _orderedReels);
      _followingSub = ReelsService.instance
          .subscribeFollowingIds(widget.currentUser.uid)
          .listen((ids) {
        if (mounted) setState(() => _followingIds = ids);
      });
      return;
    }

    final results = await Future.wait([
      ReelsService.instance.loadCachedReels(),
      ReelsService.instance.getSeenReelIds(),
      ReelsService.instance.getNotInterestedIds(),
      ReelsService.instance.loadMoodProfile(),
    ]);
    final cached = results[0] as List<ReelPost>;
    final seen = results[1] as Set<String>;
    final notInterested = results[2] as Set<String>;
    final mood = results[3] as ({
      Map<String, double> moodWeights,
      Set<String> suppressedAuthors,
      Set<String> suppressedCategories,
    });

    if (mounted) {
      setState(() {
        _rawReels = cached;
        _seenIds = seen;
        _notInterestedIds = notInterested;
        _moodWeights = mood.moodWeights;
        _suppressedAuthors = mood.suppressedAuthors;
        _suppressedCategories = mood.suppressedCategories;
        _orderedReels = _computeRankedReels();
      });
      _precacheAdjacentThumbnails(_activeIndex, _orderedReels);
    }

    _reelsSub = ReelsService.instance.subscribeReels().listen((fetched) {
      if (!mounted) return;
      setState(() {
        _rawReels = fetched;
        _syncUpcomingWithMood();
      });
      _precacheAdjacentThumbnails(_activeIndex, _orderedReels);
    });

    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (!mounted) return;
      setState(() {
        _followingIds = ids;
        if (_followingTab) {
          _orderedReels = _computeRankedReels();
        }
      });
    });
  }

  void _precacheAdjacentThumbnails(int idx, List<ReelPost> reels) {
    if (!mounted || reels.isEmpty) return;
    final upcomingVideoUrls = <String>[];
    for (var i = idx - 1; i <= idx + 2; i++) {
      if (i < 0 || i >= reels.length) continue;
      final reel = reels[i];
      final url = reel.thumbnailUrl?.trim() ?? '';
      if (url.startsWith('http')) {
        precacheImage(CachedNetworkImageProvider(url), context);
      }
      if (i >= idx && i <= idx + 2) {
        final vUrl = reel.videoUrl.trim();
        if (vUrl.startsWith('http')) {
          upcomingVideoUrls.add(vUrl);
        }
      }
    }
    if (upcomingVideoUrls.isNotEmpty) {
      OfflineMediaCacheService.instance.precacheBatch(upcomingVideoUrls, maxCount: 2);
    }
  }

  @override
  void didUpdateWidget(covariant ReelsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentUser.uid != widget.currentUser.uid) {
      _seenTimer?.cancel();
      _reelsSub?.cancel();
      _followingSub?.cancel();
      setState(() {
        _rawReels = [];
        _orderedReels = [];
        _followingIds = {};
        _activeIndex = 0;
        _anyCommentsOpen = false;
      });
      _bootstrapReels();
    }
  }

  List<ReelPost> _filterAllowedReels(List<ReelPost> raw) {
    final liveMap = UserService.instance.liveUsers.value;
    final filterSensitive = AppPrefsService.instance.sensitiveFilter;
    return raw.where((r) {
      if (widget.currentUser.blockedUserIds.contains(r.authorId)) return false;
      final author = liveMap[r.authorId];
      if (author != null) {
        if (author.isDeactivated) return false;
        if (author.blockedUserIds.contains(widget.currentUser.uid)) return false;
        if (!canViewPrivateAccount(
          viewer: widget.currentUser,
          target: author,
          isFollowing: _followingIds.contains(r.authorId),
        )) {
          return false;
        }
      }
      if (filterSensitive) {
        final lower = r.text.toLowerCase();
        if (lower.contains('#nsfw') ||
            lower.contains('#18+') ||
            lower.contains('gore') ||
            lower.contains('explicit')) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  Future<void> _refreshReels() async {
    if (_refreshing) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _refreshing = true;
      _refreshSeed += 1;
    });
    try {
      final fetched = await ReelsService.instance.fetchFreshReels();
      if (!mounted) return;
      final source = fetched.isNotEmpty ? fetched : _rawReels;
      final rng = math.Random(DateTime.now().millisecondsSinceEpoch ^ _refreshSeed);
      final shuffled = List<ReelPost>.from(source)..shuffle(rng);
      // Put unseen reels ahead of previously seen ones so fresh videos appear first!
      final unseen = shuffled.where((r) => !_seenIds.contains(r.id)).toList();
      final seen = shuffled.where((r) => _seenIds.contains(r.id)).toList();
      final combined = unseen.isNotEmpty ? [...unseen, ...seen] : shuffled;
      // Rotate away from whatever was previously at index 0 if possible
      if (combined.length > 1 && _orderedReels.isNotEmpty && combined.first.id == _orderedReels.first.id) {
        final first = combined.removeAt(0);
        combined.add(first);
      }
      setState(() {
        _rawReels = source;
        _orderedReels = _filterAllowedReels(combined);
        _activeIndex = 0;
        _refreshing = false;
      });
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
      _precacheAdjacentThumbnails(0, _orderedReels);
    } catch (_) {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  void dispose() {
    _seenTimer?.cancel();
    _reelsSub?.cancel();
    _followingSub?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  List<ReelPost> _computeRankedReels() {
    final allowed = _filterAllowedReels(_rawReels);
    if (widget.initialReels != null && widget.initialReels!.isNotEmpty) {
      return allowed;
    }
    return rankReelsFeed(
      allowed,
      seenIds: _seenIds,
      notInterestedIds: _notInterestedIds,
      followingIds: _followingIds,
      followingOnly: _followingTab,
      category: 'All',
      moodWeights: _moodWeights,
      suppressedAuthors: _suppressedAuthors,
      suppressedCategories: _suppressedCategories,
    );
  }

  /// Keeps the currently visible & already passed reels locked in place so PageView never jumps,
  /// while dynamically re-ranking all upcoming reels after [_activeIndex] to match live user mood.
  void _syncUpcomingWithMood({bool forceFullReset = false}) {
    if (widget.initialReels != null && widget.initialReels!.isNotEmpty) {
      _orderedReels = _filterAllowedReels(_rawReels);
      return;
    }
    if (forceFullReset || _orderedReels.isEmpty) {
      _orderedReels = _computeRankedReels();
      return;
    }
    final prefixEnd = (_activeIndex + 1).clamp(0, _orderedReels.length);
    final allowedRaw = _filterAllowedReels(_rawReels);
    final rawById = <String, ReelPost>{for (final r in allowedRaw) r.id: r};
    final keptPrefix = <ReelPost>[];
    final keptIds = <String>{};
    for (var i = 0; i < prefixEnd; i++) {
      final existing = _orderedReels[i];
      if (_notInterestedIds.contains(existing.id)) continue;
      final updated = rawById[existing.id];
      if (updated == null) continue;
      keptPrefix.add(updated);
      keptIds.add(updated.id);
    }
    final remaining = allowedRaw.where((r) => !keptIds.contains(r.id)).toList();
    final rankedTail = rankReelsFeed(
      remaining,
      seenIds: _seenIds,
      notInterestedIds: _notInterestedIds,
      followingIds: _followingIds,
      followingOnly: _followingTab,
      category: 'All',
      moodWeights: _moodWeights,
      suppressedAuthors: _suppressedAuthors,
      suppressedCategories: _suppressedCategories,
    );
    _orderedReels = [...keptPrefix, ...rankedTail];
  }

  Future<void> _recordMoodSignalAndRerank(ReelPost reel, double delta) async {
    final updated = await ReelsService.instance.recordMoodSignal(reel: reel, delta: delta);
    if (!mounted) return;
    setState(() {
      _moodWeights = updated;
      _syncUpcomingWithMood();
    });
  }

  void _onPageChanged(int index, List<ReelPost> reels) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final prevIndex = _activeIndex;
    if (prevIndex != index && prevIndex >= 0 && prevIndex < reels.length && _reelEnterMs > 0) {
      final prevReel = reels[prevIndex];
      final watchedMs = now - _reelEnterMs;
      if (watchedMs < 2200) {
        unawaited(_recordMoodSignalAndRerank(prevReel, -0.5));
      } else if (watchedMs >= 5500) {
        unawaited(_recordMoodSignalAndRerank(prevReel, 0.8));
      }
    }

    setState(() {
      _activeIndex = index;
      _reelEnterMs = now;
      _anyCommentsOpen = false;
      _anyHoldBoost = false;
      _activeCloseComments = null;
    });
    widget.onCommentsSheetChanged?.call(false);
    widget.onRegisterCloseComments?.call(null);
    _precacheAdjacentThumbnails(index, reels);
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
    final reels = _orderedReels.isNotEmpty || _rawReels.isEmpty ? _orderedReels : _computeRankedReels();
    final topPad = MediaQuery.of(context).padding.top;
    final hideTopTabs = _anyCommentsOpen || _anyHoldBoost;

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
                          : 'Pull or check back soon for new videos.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13.5),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () {
                        setState(() {
                          _followingTab = false;
                          _activeIndex = 0;
                          _syncUpcomingWithMood(forceFullReset: true);
                        });
                        if (_pageController.hasClients) _pageController.jumpToPage(0);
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
            RefreshIndicator(
              color: const Color(0xFFFF2D55),
              backgroundColor: const Color(0xFF0F172A),
              edgeOffset: topPad + 44,
              notificationPredicate: (n) => _activeIndex == 0 && n.depth == 0,
              onRefresh: _refreshReels,
              child: PageView.builder(
              controller: _pageController,
              physics: _anyCommentsOpen
                  ? const NeverScrollableScrollPhysics()
                  : const AlwaysScrollableScrollPhysics(parent: PageScrollPhysics()),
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
                    hasFloatingGlassNav: widget.hasFloatingGlassNav,
                    showExternalCommentBar: widget.showBackButton || widget.initialReels != null,
                    openCommentsOnLaunch: widget.openCommentsOnLaunch && index == widget.initialIndex,
                    highlightCommentId: index == widget.initialIndex ? widget.highlightCommentId : null,
                    highlightParentId: index == widget.initialIndex ? widget.highlightParentId : null,
                    openRepostSheetOnLaunch: widget.openRepostSheetOnLaunch && index == widget.initialIndex,
                    onToggleMute: () => setState(() => _isMuted = !_isMuted),
                    onCommentsVisibilityChanged: (open) {
                      if (mounted && _anyCommentsOpen != open) {
                        setState(() => _anyCommentsOpen = open);
                      }
                      widget.onCommentsSheetChanged?.call(open);
                    },
                    onRegisterCloseComments: (cb) {
                      if (index == _activeIndex) {
                        _activeCloseComments = cb;
                        widget.onRegisterCloseComments?.call(() => _activeCloseComments?.call());
                      }
                    },
                    onHoldBoostChanged: (holding) {
                      if (mounted && _anyHoldBoost != holding) {
                        setState(() => _anyHoldBoost = holding);
                      }
                    },
                    onOpenProfile: widget.onOpenProfile,
                    onOpenSettings: widget.onOpenSettings,
                    onRequireAccount: widget.onRequireAccount,
                    onMoodSignal: (delta) => _recordMoodSignalAndRerank(reel, delta),
                    onNotInterested: () {
                      unawaited(ReelsService.instance.recordNotInterestedContext(reel));
                      final cat = (reel.category ?? '').trim().toLowerCase();
                      setState(() {
                        _notInterestedIds = {..._notInterestedIds, reel.id};
                        if (reel.authorId.isNotEmpty) {
                          _suppressedAuthors = {..._suppressedAuthors, reel.authorId};
                        }
                        if (cat.isNotEmpty) {
                          _suppressedCategories = {..._suppressedCategories, cat};
                        }
                        _orderedReels = _orderedReels.where((r) => r.id != reel.id).toList();
                        _syncUpcomingWithMood();
                      });
                    },
                    onDeleted: () {
                      setState(() {
                        _rawReels = _rawReels.where((r) => r.id != reel.id).toList();
                        _orderedReels = _orderedReels.where((r) => r.id != reel.id).toList();
                      });
                    },
                  ),
                );
              },
              ),
            ),


          // Top Compact "For You" & "Following" tabs + Search icon on Right (or Back button on left when opened from Search/Profile/Activity)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedOpacity(
              opacity: hideTopTabs ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 140),
              child: IgnorePointer(
                ignoring: hideTopTabs,
                child: Padding(
                  padding: EdgeInsets.only(top: topPad + 10, left: 16, right: 16),
                  child: Row(
                  children: [
                    if (widget.showBackButton)
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.38),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                        ),
                      )
                    else
                      const SizedBox(width: 36),
                    Expanded(
                      child: widget.initialReels != null
                          ? Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: EdgeInsets.only(left: widget.showBackButton ? 10 : 0),
                                child: const Text(
                                  'Reels',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                                  ),
                                ),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _TopReelTab(
                                  label: 'Following',
                                  selected: _followingTab,
                                  onTap: () {
                                    setState(() {
                                      _followingTab = true;
                                      _activeIndex = 0;
                                      _syncUpcomingWithMood(forceFullReset: true);
                                    });
                                    if (_pageController.hasClients) _pageController.jumpToPage(0);
                                  },
                                ),
                                const SizedBox(width: 8),
                                _TopReelTab(
                                  label: 'For You',
                                  selected: !_followingTab,
                                  onTap: () {
                                    setState(() {
                                      _followingTab = false;
                                      _activeIndex = 0;
                                      _syncUpcomingWithMood(forceFullReset: true);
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
                        behavior: HitTestBehavior.opaque,
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.34),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: const EnnvoSearchIcon(size: 21.5, color: Colors.white, bold: true),
                        ),
                      )
                    else
                      const SizedBox(width: 38),
                  ],
                ),
              ),
            ),
            ),
          ),
          if (!hideTopTabs)
            Positioned(
              top: topPad + 56,
              left: 16,
              right: 16,
              child: ValueListenableBuilder<List<EnnvoPendingUpload>>(
                valueListenable: UploadProgressService.instance.uploads,
                builder: (_, items, __) {
                  if (items.isEmpty) return const SizedBox.shrink();
                  final active = items.first;
                  final done = active.status == EnnvoUploadStatus.success;
                  final failed = active.status == EnnvoUploadStatus.failed;
                  return Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 320),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: failed
                              ? EnnvoColors.danger.withValues(alpha: 0.65)
                              : (done
                                  ? EnnvoColors.success.withValues(alpha: 0.65)
                                  : Colors.white.withValues(alpha: 0.16)),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 15,
                            height: 15,
                            child: done
                                ? const Icon(Icons.check_circle_rounded, color: EnnvoColors.success, size: 15)
                                : (failed
                                    ? const Icon(Icons.error_rounded, color: EnnvoColors.danger, size: 15)
                                    : CircularProgressIndicator(
                                        value: active.progress,
                                        strokeWidth: 2,
                                        color: EnnvoColors.skyAccent,
                                        backgroundColor: Colors.white24,
                                      )),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              active.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (failed) ...[
                            if (active.onRetry != null) ...[
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () => UploadProgressService.instance.retry(active.id),
                                child: const Text(
                                  'Retry',
                                  style: TextStyle(
                                    color: EnnvoColors.skyAccent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () => UploadProgressService.instance.remove(active.id),
                              child: const Icon(Icons.close_rounded, color: Colors.white70, size: 15),
                            ),
                          ] else if (!done) ...[
                            const SizedBox(width: 8),
                            Text(
                              '${(active.progress * 100).round()}%',
                              style: const TextStyle(
                                color: EnnvoColors.skyAccent,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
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
        scale: selected ? 1.04 : 0.94,
        duration: const Duration(milliseconds: 150),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: selected ? 1.0 : 0.62),
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
                ),
              ),
              const SizedBox(height: 3),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: selected ? 18 : 0,
                height: 2.2,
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

class _HeartBurstParticle {
  final int id;
  final Offset origin;
  final Color color;
  final double driftX;
  final double rotation;

  const _HeartBurstParticle({
    required this.id,
    required this.origin,
    required this.color,
    required this.driftX,
    required this.rotation,
  });
}

class _ReelPlayerCard extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final bool isActive;
  final bool isMuted;
  final bool hasFloatingGlassNav;
  final bool showExternalCommentBar;
  final bool openCommentsOnLaunch;
  final String? highlightCommentId;
  final String? highlightParentId;
  final bool openRepostSheetOnLaunch;
  final VoidCallback onToggleMute;
  final ValueChanged<bool> onCommentsVisibilityChanged;
  final ValueChanged<VoidCallback?>? onRegisterCloseComments;
  final ValueChanged<bool> onHoldBoostChanged;
  final ValueChanged<EnnvoUser>? onOpenProfile;
  final VoidCallback? onOpenSettings;
  final ValueChanged<String>? onRequireAccount;
  final VoidCallback onNotInterested;
  final VoidCallback onDeleted;
  final ValueChanged<double>? onMoodSignal;

  const _ReelPlayerCard({
    super.key,
    required this.reel,
    required this.currentUser,
    required this.isActive,
    required this.isMuted,
    required this.hasFloatingGlassNav,
    this.showExternalCommentBar = false,
    this.openCommentsOnLaunch = false,
    this.highlightCommentId,
    this.highlightParentId,
    this.openRepostSheetOnLaunch = false,
    required this.onToggleMute,
    required this.onCommentsVisibilityChanged,
    this.onRegisterCloseComments,
    required this.onHoldBoostChanged,
    this.onOpenProfile,
    this.onOpenSettings,
    this.onRequireAccount,
    required this.onNotInterested,
    required this.onDeleted,
    this.onMoodSignal,
  });

  @override
  State<_ReelPlayerCard> createState() => _ReelPlayerCardState();
}

class _ReelPlayerCardState extends State<_ReelPlayerCard> with TickerProviderStateMixin {
  static const List<Color> _heartColors = [
    EnnvoColors.primaryBlue,
    Color(0xFFEF4444), // Red
    Color(0xFFFACC15), // Yellow
    Color(0xFF22C55E), // Green
    Color(0xFF38BDF8), // Sky Blue
    Color(0xFFF97316), // Amber
  ];

  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _pausedByUser = false;
  bool _captionExpanded = false;
  bool _isSpeedBoost = false;
  bool _isScrubbing = false;
  bool _commentsOpen = false;
  bool _autoFocusComments = false;
  double _scrubRatio = 0.0;
  int _photoSlideIndex = 0;

  late bool _liked;
  late int _likesCount;
  late bool _saved;
  late int _savesCount;
  late bool _reposted;
  late int _repostsCount;
  late int _commentsCount;
  bool _following = false;
  bool _followBurst = false;

  List<ReelInteractionActor> _likeActors = [];
  List<ReelInteractionActor> _repostActors = [];

  int _lastTapMs = 0;
  int _heartCounter = 0;
  final List<_HeartBurstParticle> _heartParticles = [];

  int? _activePointerId;
  Offset? _pointerDownPos;
  int _pointerDownMs = 0;
  bool _pointerMoved = false;
  bool _holdTriggeredThisPress = false;

  final Map<int, Offset> _pointers = {};
  double _pinchStartDistance = 0.0;
  double _pinchStartScale = 1.0;
  Offset _pinchStartMidpoint = Offset.zero;
  Offset _pinchStartPan = Offset.zero;
  double _pinchScale = 1.0;
  Offset _pinchPan = Offset.zero;
  bool _wasPinchingThisGesture = false;
  Size _viewportSize = const Size(390, 844);
  late AnimationController _pinchResetCtrl;
  Animation<double>? _pinchScaleAnim;
  Animation<Offset>? _pinchPanAnim;

  bool get _isPinchZooming => _pointers.length >= 2 || _pinchScale > 1.015;

  late AnimationController _discController;
  late AnimationController _floatCtrl;
  bool _likePop = false;
  bool _savePop = false;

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
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5400),
    )..repeat(reverse: true);
    _pinchResetCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    )..addListener(() {
        if (!mounted) return;
        setState(() {
          if (_pinchScaleAnim != null) _pinchScale = _pinchScaleAnim!.value;
          if (_pinchPanAnim != null) _pinchPan = _pinchPanAnim!.value;
        });
      });

    _initVideo();
    _loadUserInteractions();
    _loadSocialBubbles();
    if (widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onRegisterCloseComments?.call(_closeComments);
        if (widget.openCommentsOnLaunch) {
          _openComments(autoFocus: false);
        } else if (widget.openRepostSheetOnLaunch) {
          _openSocialActorsSheet(initialTab: 0);
        }
      });
    }
  }

  Future<void> _initVideo() async {
    final thumb = widget.reel.thumbnailUrl?.trim() ?? '';
    if (mounted && thumb.startsWith('http')) {
      unawaited(precacheImage(CachedNetworkImageProvider(thumb), context));
    }
    final url = widget.reel.videoUrl.trim();
    if (url.isEmpty || url.startsWith('data:image')) return;

    VideoPlayerController ctrl;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      final cachedFile = await OfflineMediaCacheService.instance.getCachedFile(url);
      if (!mounted) return;
      if (cachedFile != null) {
        ctrl = VideoPlayerController.file(cachedFile);
      } else {
        ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
        unawaited(OfflineMediaCacheService.instance.precacheVideo(url));
      }
    } else {
      ctrl = VideoPlayerController.file(File(url.replaceFirst('file://', '')));
    }
    _controller = ctrl;
    try {
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(widget.isMuted ? 0 : 1);
      if (!mounted) return;
      final allowAutoplay = AppPrefsService.instance.autoplayMedia;
      setState(() {
        _initialized = true;
        if (!allowAutoplay) _pausedByUser = true;
      });
      if (widget.isActive && !_pausedByUser && allowAutoplay) {
        await EnnvoAudioPlaybackService.instance.pauseForVideoPlayback();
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

  Future<void> _loadSocialBubbles() async {
    final info = await ReelsService.instance.fetchReelInteractions(
      widget.reel.id,
      currentUserId: widget.currentUser.uid,
    );
    if (!mounted) return;
    setState(() {
      _likeActors = info.likes;
      _repostActors = info.reposts;
    });
  }

  @override
  void didUpdateWidget(covariant _ReelPlayerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reel.commentsCount != widget.reel.commentsCount) {
      _commentsCount = widget.reel.commentsCount;
    }
    if (oldWidget.reel.likesCount != widget.reel.likesCount) {
      _likesCount = widget.reel.likesCount;
    }
    if (oldWidget.reel.repostsCount != widget.reel.repostsCount) {
      _repostsCount = widget.reel.repostsCount;
    }
    if (oldWidget.reel.favoritesCount != widget.reel.favoritesCount) {
      _savesCount = widget.reel.favoritesCount;
    }
    if (widget.isActive && !oldWidget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRegisterCloseComments?.call(_closeComments);
      });
    }
    final ctrl = _controller;
    if (ctrl != null && _initialized) {
      if (oldWidget.isMuted != widget.isMuted) {
        ctrl.setVolume(widget.isMuted ? 0 : 1);
      }
      if (oldWidget.isActive != widget.isActive) {
        if (widget.isActive && !_pausedByUser && AppPrefsService.instance.autoplayMedia) {
          unawaited(EnnvoAudioPlaybackService.instance.pauseForVideoPlayback());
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
    _pinchResetCtrl.dispose();
    _floatCtrl.dispose();
    _discController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  bool _requireRealAccount(String actionLabel) {
    if (widget.currentUser.isDemo) {
      widget.onRequireAccount?.call(actionLabel);
      return false;
    }
    return true;
  }

  void _setPaused(bool pause) {
    final ctrl = _controller;
    if (ctrl == null || !_initialized) return;
    setState(() => _pausedByUser = pause);
    if (pause) {
      ctrl.pause();
      _discController.stop();
    } else {
      ctrl.play();
      _discController.repeat();
    }
  }

  void _resetPinchSmoothly() {
    if ((_pinchScale - 1.0).abs() < 0.005 && _pinchPan == Offset.zero) {
      setState(() {
        _pinchScale = 1.0;
        _pinchPan = Offset.zero;
      });
      return;
    }
    _pinchResetCtrl.stop();
    final curve = CurvedAnimation(parent: _pinchResetCtrl, curve: Curves.easeOutCubic);
    _pinchScaleAnim = Tween<double>(begin: _pinchScale, end: 1.0).animate(curve);
    _pinchPanAnim = Tween<Offset>(begin: _pinchPan, end: Offset.zero).animate(curve);
    _pinchResetCtrl.forward(from: 0.0);
  }

  /// Raw pointer tap + 2-finger pinch detection inside vertical PageView so rapid
  /// multi-taps AND 2-finger pinch-to-zoom both respond instantaneously.
  void _onVideoPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length >= 2) {
      _pinchResetCtrl.stop();
      _wasPinchingThisGesture = true;
      _pointerMoved = true;
      if (_isSpeedBoost) {
        final ctrl = _controller;
        if (ctrl != null && _initialized) ctrl.setPlaybackSpeed(1.0);
        setState(() => _isSpeedBoost = false);
        widget.onHoldBoostChanged(false);
      }
      final pts = _pointers.values.take(2).toList();
      _pinchStartDistance = (pts[0] - pts[1]).distance.clamp(12.0, double.infinity);
      _pinchStartScale = _pinchScale;
      _pinchStartMidpoint = (pts[0] + pts[1]) / 2.0;
      _pinchStartPan = _pinchPan;
      setState(() {});
      return;
    }

    _wasPinchingThisGesture = false;
    _activePointerId = e.pointer;
    _pointerDownPos = e.localPosition;
    _pointerDownMs = DateTime.now().millisecondsSinceEpoch;
    _pointerMoved = false;
    _holdTriggeredThisPress = false;
  }

  void _onVideoPointerMove(PointerMoveEvent e) {
    if (_pointers.containsKey(e.pointer)) {
      _pointers[e.pointer] = e.localPosition;
    }
    if (_pointers.length >= 2) {
      final pts = _pointers.values.take(2).toList();
      final dist = (pts[0] - pts[1]).distance;
      final mid = (pts[0] + pts[1]) / 2.0;
      final nextScale = clampPinchZoomScale(
        _pinchStartScale * (dist / _pinchStartDistance),
      );
      final rawPan = _pinchStartPan + (mid - _pinchStartMidpoint);
      final clampedPan = clampPinchPanOffset(
        pan: rawPan,
        scale: nextScale,
        viewport: _viewportSize,
      );
      setState(() {
        _pinchScale = nextScale;
        _pinchPan = clampedPan;
      });
      return;
    }

    if (_activePointerId != e.pointer || _pointerDownPos == null) return;
    if ((e.localPosition - _pointerDownPos!).distance > 18.0) {
      _pointerMoved = true;
    }
  }

  void _onVideoPointerUp(PointerUpEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2 && (_wasPinchingThisGesture || _pinchScale > 1.005)) {
      _resetPinchSmoothly();
      if (_pointers.isEmpty) {
        _wasPinchingThisGesture = false;
      }
      if (_activePointerId == e.pointer) _activePointerId = null;
      return;
    }
    if (_activePointerId != e.pointer) return;
    _activePointerId = null;
    final elapsed = DateTime.now().millisecondsSinceEpoch - _pointerDownMs;
    if (_pointerMoved || _holdTriggeredThisPress || _wasPinchingThisGesture || elapsed > 360) return;

    if (_commentsOpen) {
      _closeComments();
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final isRapidTap = (now - _lastTapMs) <= 340;
    _lastTapMs = now;

    if (isRapidTap) {
      if (_pausedByUser) _setPaused(false);
      _spawnMultiColorHeart(e.localPosition);
      if (!_liked && !widget.currentUser.isDemo) _toggleLike();
    } else {
      _setPaused(!_pausedByUser);
    }
  }

  void _onVideoPointerCancel(PointerCancelEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2 && (_wasPinchingThisGesture || _pinchScale > 1.005)) {
      _resetPinchSmoothly();
      if (_pointers.isEmpty) _wasPinchingThisGesture = false;
    }
    if (_activePointerId == e.pointer) {
      _activePointerId = null;
    }
  }

  void _spawnMultiColorHeart(Offset pos) {
    final idx = _heartCounter++;
    final color = _heartColors[idx % _heartColors.length];
    final drift = ((idx % 5) - 2) * 14.0;
    final rot = ((idx % 3) - 1) * 0.16;
    final p = _HeartBurstParticle(
      id: idx,
      origin: pos,
      color: color,
      driftX: drift,
      rotation: rot,
    );

    setState(() {
      _heartParticles.add(p);
      if (_heartParticles.length > 10) {
        _heartParticles.removeAt(0);
      }
    });

    Future.delayed(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      setState(() => _heartParticles.removeWhere((item) => item.id == p.id));
    });
  }

  void _toggleLike() {
    if (!_requireRealAccount('like reels')) return;
    HapticFeedback.selectionClick();
    final wasLiked = _liked;
    final next = applyOptimisticToggle(currentActive: wasLiked, currentCount: _likesCount);
    setState(() {
      _liked = next.active;
      _likesCount = next.count;
      _likePop = true;
      if (next.active) {
        _likeActors = [
          ReelInteractionActor(
            uid: widget.currentUser.uid,
            name: widget.currentUser.name,
            avatar: widget.currentUser.avatar,
            type: 'like',
          ),
          ..._likeActors.where((a) => a.uid != widget.currentUser.uid),
        ];
      } else {
        _likeActors = _likeActors.where((a) => a.uid != widget.currentUser.uid).toList();
      }
    });
    Future.delayed(const Duration(milliseconds: 170), () {
      if (mounted) setState(() => _likePop = false);
    });
    if (!wasLiked) {
      widget.onMoodSignal?.call(1.2);
    }
    unawaited(
      ReelsService.instance
          .toggleLike(
            postId: widget.reel.id,
            user: widget.currentUser,
            currentlyLiked: wasLiked,
          )
          .catchError((_) {}),
    );
  }

  void _toggleSave() {
    if (!_requireRealAccount('save reels')) return;
    HapticFeedback.selectionClick();
    final wasSaved = _saved;
    final next = applyOptimisticToggle(currentActive: wasSaved, currentCount: _savesCount);
    setState(() {
      _saved = next.active;
      _savesCount = next.count;
      _savePop = true;
    });
    Future.delayed(const Duration(milliseconds: 170), () {
      if (mounted) setState(() => _savePop = false);
    });
    if (!wasSaved) {
      widget.onMoodSignal?.call(1.5);
    }
    unawaited(
      ReelsService.instance
          .toggleSave(
            postId: widget.reel.id,
            user: widget.currentUser,
            currentlySaved: wasSaved,
          )
          .catchError((_) {}),
    );
  }

  Future<void> _openRepostPrompt() async {
    if (!_requireRealAccount('repost reels')) return;
    if (!widget.reel.allowReposts) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Creator disabled reposts on this reel'), behavior: SnackBarBehavior.floating),
      );
      return;
    }

    final noteCtrl = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0E121B) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(color: muted.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const EnnvoRepostIcon(size: 21, color: EnnvoColors.primaryBlue, active: true),
                  const SizedBox(width: 8),
                  Text(
                    _reposted ? 'Update or Remove Repost' : 'Repost with a Note',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: fg),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                maxLength: 100,
                style: TextStyle(color: fg, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Write a quick thought for friends (optional)...',
                  hintStyle: TextStyle(color: muted, fontSize: 13.5),
                  counterText: '',
                  filled: true,
                  fillColor: isDark ? Colors.white.withValues(alpha: 0.07) : const Color(0xFFF1F5F9),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (_reposted) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _executeRepost(removeOnly: true);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: EnnvoColors.danger,
                          side: const BorderSide(color: EnnvoColors.danger),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        child: const Text('Remove Repost'),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        final text = noteCtrl.text.trim();
                        Navigator.of(ctx).pop();
                        _executeRepost(note: text);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(_reposted ? 'Save Note' : 'Repost Now'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    noteCtrl.dispose();
  }

  void _executeRepost({String? note, bool removeOnly = false}) {
    HapticFeedback.selectionClick();
    final wasReposted = _reposted;
    if (removeOnly || (wasReposted && (note == null || note.isEmpty))) {
      if (!wasReposted) return;
      setState(() {
        _reposted = false;
        _repostsCount = _repostsCount > 0 ? _repostsCount - 1 : 0;
        _repostActors = _repostActors.where((a) => a.uid != widget.currentUser.uid).toList();
      });
      unawaited(
        ReelsService.instance
            .toggleRepost(
              postId: widget.reel.id,
              user: widget.currentUser,
              currentlyReposted: true,
            )
            .catchError((_) {}),
      );
      return;
    }

    final cleanNote = (note ?? '').trim();
    setState(() {
      _reposted = true;
      if (!wasReposted) _repostsCount += 1;
      _repostActors = [
        ReelInteractionActor(
          uid: widget.currentUser.uid,
          name: widget.currentUser.name,
          avatar: widget.currentUser.avatar,
          type: 'repost',
          note: cleanNote,
        ),
        ..._repostActors.where((a) => a.uid != widget.currentUser.uid),
      ];
    });
    widget.onMoodSignal?.call(1.5);
    unawaited(
      ReelsService.instance
          .toggleRepost(
            postId: widget.reel.id,
            user: widget.currentUser,
            currentlyReposted: wasReposted,
            note: cleanNote,
          )
          .catchError((_) {}),
    );
  }

  void _toggleFollow() {
    if (!_requireRealAccount('follow creators')) return;
    HapticFeedback.lightImpact();
    final prev = _following;
    setState(() {
      _following = !prev;
      _followBurst = true;
    });
    Future.delayed(const Duration(milliseconds: 260), () {
      if (mounted) setState(() => _followBurst = false);
    });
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
        isCeo: widget.reel.authorCeo,
        isCreator: widget.reel.authorCreator,
      ),
    );
  }

  void _openComments({bool autoFocus = false}) {
    setState(() {
      _autoFocusComments = autoFocus;
      _commentsOpen = true;
    });
    widget.onCommentsVisibilityChanged(true);
    widget.onRegisterCloseComments?.call(_closeComments);
  }

  void _closeComments() {
    setState(() {
      _commentsOpen = false;
      _autoFocusComments = false;
    });
    widget.onCommentsVisibilityChanged(false);
  }

  void _openShare() {
    if (!_requireRealAccount('share or send reels to friends')) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReelShareSheet(
        reel: widget.reel,
        currentUser: widget.currentUser,
        isReposted: _reposted,
        isSaved: _saved,
        onToggleRepost: _openRepostPrompt,
        onToggleSave: _toggleSave,
        onNotInterested: widget.onNotInterested,
        onOpenSettings: widget.onOpenSettings,
        onDelete: widget.reel.authorId == widget.currentUser.uid
            ? () async {
                await FeedService.instance.deletePost(postId: widget.reel.id, user: widget.currentUser);
                widget.onDeleted();
              }
            : null,
      ),
    );
  }

  void _openSocialActorsSheet({int initialTab = 0}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF0E121B) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => _ReelSocialActorsSheet(
        reel: widget.reel,
        currentUser: widget.currentUser,
        initialTab: initialTab,
        initialLikes: _likeActors,
        initialReposts: _repostActors,
        onOpenProfile: (user) {
          Navigator.of(ctx).pop();
          widget.onOpenProfile?.call(user);
        },
        onRepostUpdated: (updated) {
          if (!mounted) return;
          setState(() => _repostActors = updated);
        },
      ),
    );
  }

  void _openAudioSheet() {
    showEnnvoSongActionSheet(
      context,
      currentUserId: widget.currentUser.uid,
      songTitle: widget.reel.songTitle,
      songArtist: widget.reel.songArtist,
      songUrl: widget.reel.songUrl,
      coverUrl: widget.reel.authorAvatar,
      allowRemix: canRemixSong(
        allowRemix: widget.reel.allowRemix,
        ownerId: widget.reel.authorId,
        viewerId: widget.currentUser.uid,
      ),
      isReelMuted: widget.isMuted,
      onToggleReelMute: widget.onToggleMute,
      onUseSong: (song) {
        if (!_requireRealAccount('create with this song')) return;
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
      },
    );
  }

  void _openHashtagSearch(String tag) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          currentUser: widget.currentUser,
          onOpenProfile: widget.onOpenProfile ?? (_) {},
          initialQuery: tag,
          initialTab: 'Reels',
        ),
      ),
    );
  }

  Future<void> _openMentionProfile(String rawMention) async {
    if (widget.onOpenProfile == null) return;
    final user = await UserService.instance.fetchUserByUsername(rawMention);
    if (!mounted || user == null) return;
    widget.onOpenProfile!(user);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final isOwn = widget.reel.authorId == widget.currentUser.uid;
    final mediaPad = MediaQuery.of(context).padding;
    final topPad = mediaPad.top;

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final liveCreator = liveMap[widget.reel.authorId];
        final creatorName = liveCreator?.name ?? widget.reel.authorName;
        final creatorAvatar = liveCreator?.avatar ?? widget.reel.authorAvatar;
        final creatorVerified = liveCreator?.isVerified ?? widget.reel.authorVerified;
        final creatorCeo = liveCreator?.isCeo ?? widget.reel.authorCeo;
        final creatorBadge = liveCreator?.isCreator ?? widget.reel.authorCreator;

        // Combine max 3 unique social bubbles (Likes / Reposts) synced with live profiles
        final socialBubbles = <ReelInteractionActor>[];
        final seenSocialUids = <String>{};
        for (final a in [..._repostActors, ..._likeActors]) {
          if (seenSocialUids.add(a.uid)) {
            final lu = liveMap[a.uid];
            socialBubbles.add(
              lu != null
                  ? a.copyWith(name: lu.name, avatar: lu.avatar)
                  : a,
            );
            if (socialBubbles.length >= 3) break;
          }
        }

        final captionBody = (widget.reel.category != null &&
                widget.reel.category!.isNotEmpty &&
                !widget.reel.text.contains('#'))
            ? '${widget.reel.text}  #${widget.reel.category!.toLowerCase().replaceAll(' ', '')}'.trim()
            : widget.reel.text;

        return LayoutBuilder(
          builder: (context, constraints) {
            final viewW = constraints.maxWidth;
            final viewH = constraints.maxHeight;
            _viewportSize = Size(viewW, viewH);
            final sysBottom = MediaQuery.of(context).viewPadding.bottom;
            final glassInsets = computeReelGlassBottomInsets(
              hasFloatingGlassNav: widget.hasFloatingGlassNav,
              showExternalCommentBar: widget.showExternalCommentBar,
              sysBottom: sysBottom,
            );
            final bottomClearance = glassInsets.bottomClearance;
            final timelineBottom = glassInsets.timelineBottom;
            final splitVideoHeight = (viewH * 0.30).clamp(170.0, 250.0);
            final isPhotoReel = widget.reel.videoUrl.startsWith('data:image') ||
                (widget.reel.videoUrl.isEmpty && widget.reel.media.isNotEmpty) ||
                (widget.reel.media.length > 1 && widget.reel.media.every((u) => !isVideoUrl(u)));
            final thumb = widget.reel.thumbnailUrl?.trim() ?? '';

            return Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  height: _commentsOpen ? splitVideoHeight : viewH,
                  width: viewW,
                  color: Colors.black,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Interactive video/photo surface with 2-finger pinch zoom
                      Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: _onVideoPointerDown,
                        onPointerMove: _onVideoPointerMove,
                        onPointerUp: _onVideoPointerUp,
                        onPointerCancel: _onVideoPointerCancel,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onLongPressStart: (details) {
                            if (_commentsOpen || _isPinchZooming) return;
                            if (details.localPosition.dx >= viewW * 0.42 && ctrl != null && _initialized) {
                              _holdTriggeredThisPress = true;
                              ctrl.setPlaybackSpeed(2.0);
                              setState(() => _isSpeedBoost = true);
                              widget.onHoldBoostChanged(true);
                            }
                          },
                          onLongPressEnd: (_) {
                            if (_isSpeedBoost) {
                              if (ctrl != null && _initialized) ctrl.setPlaybackSpeed(1.0);
                              setState(() => _isSpeedBoost = false);
                              widget.onHoldBoostChanged(false);
                            }
                          },
                          child: ColoredBox(
                            color: Colors.black,
                            child: Padding(
                              padding: EdgeInsets.only(bottom: _commentsOpen ? 0.0 : 68.0),
                              child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..translate(_pinchPan.dx, _pinchPan.dy)
                                ..scale(_pinchScale, _pinchScale, 1.0),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (isPhotoReel && widget.reel.media.isNotEmpty)
                                    PageView.builder(
                                      physics: _isPinchZooming
                                          ? const NeverScrollableScrollPhysics()
                                          : const BouncingScrollPhysics(),
                                      itemCount: widget.reel.media.length,
                                      onPageChanged: (idx) {
                                        if (mounted && idx != _photoSlideIndex) {
                                          setState(() => _photoSlideIndex = idx);
                                        }
                                      },
                                      itemBuilder: (_, idx) => EnnvoMediaImage(
                                        source: widget.reel.media[idx],
                                        fit: BoxFit.contain,
                                        errorWidget: (_) => const ColoredBox(color: Colors.black),
                                      ),
                                    )
                                  else ...[
                                    if (thumb.isNotEmpty)
                                      Positioned.fill(
                                        child: Center(
                                          child: SizedBox.expand(
                                            child: EnnvoMediaImage(
                                              source: thumb,
                                              fit: BoxFit.contain,
                                              errorWidget: (_) => const ColoredBox(color: Colors.black),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (ctrl != null)
                                      Positioned.fill(
                                        child: AnimatedOpacity(
                                          opacity: _initialized ? 1.0 : 0.0,
                                          duration: const Duration(milliseconds: 180),
                                          curve: Curves.easeOut,
                                          child: _initialized
                                              ? SizedBox.expand(
                                                  child: FittedBox(
                                                    fit: BoxFit.contain,
                                                    child: SizedBox(
                                                      width: ctrl.value.size.width > 0 ? ctrl.value.size.width : 1080,
                                                      height: ctrl.value.size.height > 0 ? ctrl.value.size.height : 1920,
                                                      child: VideoPlayer(ctrl),
                                                    ),
                                                  ),
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                      ),
                                    if (!_initialized && thumb.isEmpty)
                                      const Positioned.fill(
                                        child: ColoredBox(
                                          color: Color(0xFF06080F),
                                          child: Center(
                                            child: SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.0,
                                                color: EnnvoColors.skyAccent,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                            ),
                          ),
                        ),
                      ),

                  // Subtle edge scrim (hidden in 2x hold or 2-finger pinch zoom)
                  if (!_isSpeedBoost && !_isPinchZooming && !_commentsOpen)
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
                              Colors.black.withValues(alpha: 0.74),
                            ],
                          ),
                        ),
                      ),
                    ),

                  if (_pausedByUser && !_commentsOpen)
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.46),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
                        ),
                      ),
                    ),

                  if (_isSpeedBoost)
                    Positioned(
                      top: topPad + 16,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.52),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text('2x Speed', style: TextStyle(color: Colors.white, fontSize: 11.5)),
                        ),
                      ),
                    ),

                  // Multi-photo slide counter + dot indicators
                  if (isPhotoReel && widget.reel.media.length > 1 && !_commentsOpen && !_isPinchZooming) ...[
                    Positioned(
                      top: topPad + 56,
                      right: 14,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.52),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${_photoSlideIndex + 1}/${widget.reel.media.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: bottomClearance + 92,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.34),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: List.generate(
                                widget.reel.media.length.clamp(0, 12),
                                (i) => AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  margin: const EdgeInsets.symmetric(horizontal: 2.5),
                                  width: i == _photoSlideIndex ? 16 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: i == _photoSlideIndex
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.48),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],

                  // Multi-color floating animated hearts on rapid taps
                  for (final p in _heartParticles)
                    _AnimatedFloatingHeart(key: ValueKey(p.id), particle: p),

                  // Regular Overlays positioned strictly inside viewH (so Classic & Glass Nav NEVER cover them)
                  if (!_commentsOpen)
                    AnimatedOpacity(
                      opacity: (_isSpeedBoost || _isPinchZooming) ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 130),
                      child: IgnorePointer(
                        ignoring: _isSpeedBoost || _isPinchZooming,
                        child: Stack(
                          children: [
                            // Right Action Rail (supports Classic & TikTok Style + Multi-color Like/Favorite)
                            Positioned(
                              right: AppPrefsService.instance.reelStyle == 'tiktok' ? 2 : 10,
                              bottom: bottomClearance,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (AppPrefsService.instance.reelStyle == 'tiktok') ...[
                                    SizedBox(
                                      width: 62,
                                      height: 68,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        alignment: Alignment.topCenter,
                                        children: [
                                          GestureDetector(
                                            onTap: _openCreatorProfile,
                                            child: SizedBox(
                                              width: 58,
                                              height: 58,
                                              child: CustomPaint(
                                                painter: const _EnnvoHollowRingPainter(
                                                  strokeWidth: 2.9,
                                                  colors: [
                                                    Color(0xFF00F2FE),
                                                    Color(0xFF8B5CF6),
                                                    Color(0xFFFF2D75),
                                                    Color(0xFFFF7A18),
                                                    Color(0xFFFDE047),
                                                    Color(0xFF00F2FE),
                                                  ],
                                                ),
                                                child: Center(
                                                  child: EnnvoAvatar(
                                                    imageUrl: creatorAvatar,
                                                    fallbackName: creatorName,
                                                    radius: 22.0,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (!isOwn)
                                            Positioned(
                                              bottom: 1,
                                              child: GestureDetector(
                                                onTap: _toggleFollow,
                                                child: AnimatedScale(
                                                  scale: _followBurst ? 1.32 : (_following ? 0.94 : 1.0),
                                                  duration: const Duration(milliseconds: 220),
                                                  curve: Curves.easeOutBack,
                                                  child: AnimatedContainer(
                                                    duration: const Duration(milliseconds: 220),
                                                    curve: Curves.easeOutCubic,
                                                    width: 23,
                                                    height: 23,
                                                    decoration: BoxDecoration(
                                                      gradient: _following
                                                          ? const LinearGradient(
                                                              colors: [Color(0xFF10B981), Color(0xFF059669)],
                                                            )
                                                          : const LinearGradient(
                                                              begin: Alignment.topLeft,
                                                              end: Alignment.bottomRight,
                                                              colors: [Color(0xFFFF2D55), Color(0xFFFF006E)],
                                                            ),
                                                      shape: BoxShape.circle,
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: (_following
                                                                  ? const Color(0xFF10B981)
                                                                  : const Color(0xFFFF2D55))
                                                              .withValues(alpha: _followBurst ? 0.95 : 0.72),
                                                          blurRadius: _followBurst ? 18 : 10,
                                                          spreadRadius: _followBurst ? 3 : 0.8,
                                                        ),
                                                      ],
                                                    ),
                                                    child: AnimatedSwitcher(
                                                      duration: const Duration(milliseconds: 190),
                                                      transitionBuilder: (child, anim) =>
                                                          ScaleTransition(scale: anim, child: child),
                                                      child: _following
                                                          ? const Icon(
                                                              Icons.check_rounded,
                                                              key: ValueKey('f_yes'),
                                                              color: Colors.white,
                                                              size: 14,
                                                            )
                                                          : const Icon(
                                                              Icons.add_rounded,
                                                              key: ValueKey('f_no'),
                                                              color: Colors.white,
                                                              size: 16,
                                                            ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                  _ReelRailButton(
                                    onTap: _toggleLike,
                                    icon: AnimatedScale(
                                      scale: _likePop ? 1.24 : 1.0,
                                      duration: const Duration(milliseconds: 165),
                                      curve: Curves.easeOutBack,
                                      child: EnnvoHeartIcon(
                                        size: 31,
                                        filled: _liked,
                                        color: _liked ? reelLikeColor(widget.reel.id) : Colors.white,
                                      ),
                                    ),
                                    label: formatCompactCount(_likesCount),
                                  ),
                                  SizedBox(height: AppPrefsService.instance.reelStyle == 'tiktok' ? 8 : 15),
                                  _ReelRailButton(
                                    onTap: _openComments,
                                    icon: const EnnvoIonChatIcon(size: 36, color: Colors.white),
                                    label: formatCompactCount(_commentsCount),
                                  ),
                                  SizedBox(height: AppPrefsService.instance.reelStyle == 'tiktok' ? 8 : 15),
                                  _ReelRailButton(
                                    onTap: _toggleSave,
                                    icon: AnimatedScale(
                                      scale: _savePop ? 1.22 : 1.0,
                                      duration: const Duration(milliseconds: 165),
                                      curve: Curves.easeOutBack,
                                      child: EnnvoBookmarkIcon(
                                        size: 29,
                                        filled: _saved,
                                        color: _saved ? reelFavoriteColor(widget.reel.id) : Colors.white,
                                      ),
                                    ),
                                    label: formatCompactCount(_savesCount),
                                  ),
                                  if (AppPrefsService.instance.reelStyle != 'tiktok') ...[
                                    const SizedBox(height: 15),
                                    _ReelRailButton(
                                      onTap: _openRepostPrompt,
                                      icon: EnnvoRepostIcon(
                                        size: 29,
                                        active: _reposted,
                                        color: _reposted ? EnnvoColors.skyAccent : Colors.white,
                                      ),
                                      label: formatCompactCount(_repostsCount),
                                    ),
                                  ],
                                  SizedBox(height: AppPrefsService.instance.reelStyle == 'tiktok' ? 8 : 15),
                                  _ReelRailButton(
                                    onTap: _openShare,
                                    icon: AppPrefsService.instance.reelStyle == 'tiktok'
                                        ? const EnnvoNavMessageIcon(size: 26, color: Colors.white)
                                        : const EnnvoIonShareIcon(size: 29, color: Colors.white),
                                    label: 'Share',
                                  ),
                                  SizedBox(height: AppPrefsService.instance.reelStyle == 'tiktok' ? 8 : 14),
                                  GestureDetector(
                                    onTap: _openAudioSheet,
                                    child: AnimatedBuilder(
                                      animation: _discController,
                                      builder: (_, child) => Transform.rotate(
                                        angle: _discController.value * 2 * math.pi,
                                        child: child,
                                      ),
                                      child: Container(
                                        width: 39,
                                        height: 39,
                                        padding: const EdgeInsets.all(5),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: const LinearGradient(
                                            colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withValues(alpha: 0.38),
                                            width: 1.5,
                                          ),
                                        ),
                                        child: ClipOval(
                                          child: EnnvoMediaImage(
                                            source: creatorAvatar,
                                            fit: BoxFit.cover,
                                            memCacheWidth: 100,
                                            errorWidget: (_) =>
                                                const Icon(Icons.music_note, color: Colors.white, size: 15),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Bottom-Left Triangular Floating Friend Cluster + Creator Row + Title/Hashtags + Marquee Song
                            Positioned(
                              left: 14,
                              right: 80,
                              bottom: bottomClearance,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (socialBubbles.isNotEmpty) ...[
                                    GestureDetector(
                                      onTap: () => _openSocialActorsSheet(initialTab: 0),
                                      behavior: HitTestBehavior.opaque,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          _SocialTriangleCluster(
                                            actors: socialBubbles,
                                            floatAnimation: _floatCtrl,
                                          ),
                                          if (_repostActors.any((r) => r.note.isNotEmpty)) ...[
                                            const SizedBox(width: 9),
                                            Flexible(
                                              child: Builder(
                                                builder: (_) {
                                                  final firstRepost = _repostActors.firstWhere((r) => r.note.isNotEmpty);
                                                  final lu = liveMap[firstRepost.uid];
                                                  return _RepostNoteBubble(
                                                    actor: lu != null
                                                        ? firstRepost.copyWith(name: lu.name, avatar: lu.avatar)
                                                        : firstRepost,
                                                  );
                                                },
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                  ] else if ((widget.reel.repostNote ?? '').trim().isNotEmpty) ...[
                                    _RepostNoteBubble(
                                      actor: ReelInteractionActor(
                                        uid: widget.reel.authorId,
                                        name: creatorName,
                                        avatar: creatorAvatar,
                                        type: 'repost',
                                        note: widget.reel.repostNote!.trim(),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  Row(
                                    children: [
                                      if (AppPrefsService.instance.reelStyle != 'tiktok') ...[
                                        GestureDetector(
                                          onTap: _openCreatorProfile,
                                          child: EnnvoAvatar(
                                            imageUrl: creatorAvatar,
                                            fallbackName: creatorName,
                                            radius: 19,
                                            ringColor: Colors.white.withValues(alpha: 0.8),
                                            ringWidth: 1.5,
                                          ),
                                        ),
                                        const SizedBox(width: 9),
                                      ],
                                      Flexible(
                                        child: GestureDetector(
                                          onTap: _openCreatorProfile,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  creatorName,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                    shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                                                  ),
                                                ),
                                              ),
                                              EnnvoUserBadges(
                                                isVerified: creatorVerified,
                                                isCeo: creatorCeo,
                                                isCreator: creatorBadge,
                                                size: 15,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (!isOwn && AppPrefsService.instance.reelStyle != 'tiktok') ...[
                                        const SizedBox(width: 9),
                                        GestureDetector(
                                          onTap: _toggleFollow,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4.5),
                                            decoration: BoxDecoration(
                                              color: _following
                                                  ? Colors.white.withValues(alpha: 0.18)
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
                                  if (captionBody.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Builder(
                                      builder: (_) {
                                        final preview = formatReelCaptionPreview(
                                          captionBody,
                                          expanded: _captionExpanded,
                                        );
                                        final baseStyle = TextStyle(
                                          color: Colors.white.withValues(alpha: 0.96),
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w400,
                                          height: 1.36,
                                          shadows: const [Shadow(color: Colors.black54, blurRadius: 6)],
                                        );
                                        return GestureDetector(
                                          onTap: preview.truncated
                                              ? () => setState(() => _captionExpanded = !_captionExpanded)
                                              : null,
                                          behavior: HitTestBehavior.opaque,
                                          child: EnnvoRichText(
                                            text: preview.text,
                                            style: baseStyle,
                                            accentColor: EnnvoColors.skyAccent,
                                            maxLines: _captionExpanded ? 8 : 2,
                                            overflow: TextOverflow.ellipsis,
                                            onHashtagTap: _openHashtagSearch,
                                            onMentionTap: _openMentionProfile,
                                            suffixText: preview.truncated
                                                ? (_captionExpanded ? '  less' : '... more..')
                                                : null,
                                            suffixStyle: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.78),
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                            onSuffixTap: preview.truncated
                                                ? () => setState(() => _captionExpanded = !_captionExpanded)
                                                : null,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                  const SizedBox(height: 7),
                                  GestureDetector(
                                    onTap: _openAudioSheet,
                                    behavior: HitTestBehavior.opaque,
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(maxWidth: viewW * 0.58),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.music_note_rounded,
                                            size: 13.5,
                                            color: Colors.white,
                                            shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                                          ),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: _MarqueeSongLabel(
                                              text: '${widget.reel.songTitle} · ${widget.reel.songArtist}',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Inset Slim Rounded Scrubbable Timeline (only for reels longer than 1 minute)
                            if (ctrl != null && _initialized && shouldShowReelTimeline(ctrl.value.duration))
                              Positioned(
                                left: 18,
                                right: 18,
                                bottom: timelineBottom,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onHorizontalDragStart: (d) {
                                    final trackW = (viewW - 36).clamp(1.0, viewW);
                                    final ratio = (d.localPosition.dx / trackW).clamp(0.0, 1.0);
                                    setState(() {
                                      _isScrubbing = true;
                                      _scrubRatio = ratio;
                                    });
                                  },
                                  onHorizontalDragUpdate: (d) {
                                    final trackW = (viewW - 36).clamp(1.0, viewW);
                                    final ratio = (d.localPosition.dx / trackW).clamp(0.0, 1.0);
                                    setState(() => _scrubRatio = ratio);
                                    final dur = ctrl.value.duration;
                                    if (dur.inMilliseconds > 0) {
                                      ctrl.seekTo(Duration(
                                        milliseconds: (dur.inMilliseconds * ratio).round(),
                                      ));
                                    }
                                  },
                                  onHorizontalDragEnd: (_) {
                                    setState(() => _isScrubbing = false);
                                  },
                                  child: Container(
                                    height: 22,
                                    alignment: Alignment.bottomCenter,
                                    child: AnimatedOpacity(
                                      opacity: (_pausedByUser || _isScrubbing) ? 1.0 : 0.0,
                                      duration: const Duration(milliseconds: 140),
                                      child: ValueListenableBuilder<VideoPlayerValue>(
                                        valueListenable: ctrl,
                                        builder: (_, value, __) {
                                          final totalMs = value.duration.inMilliseconds;
                                          final progress = _isScrubbing
                                              ? _scrubRatio
                                              : (totalMs > 0
                                                  ? (value.position.inMilliseconds / totalMs).clamp(0.0, 1.0)
                                                  : 0.0);
                                          return Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_isScrubbing && totalMs > 0)
                                                Container(
                                                  margin: const EdgeInsets.only(bottom: 4),
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black.withValues(alpha: 0.65),
                                                    borderRadius: BorderRadius.circular(999),
                                                  ),
                                                  child: Text(
                                                    '${_formatDuration(Duration(milliseconds: (totalMs * progress).round()))} / ${_formatDuration(value.duration)}',
                                                    style: const TextStyle(color: Colors.white, fontSize: 11),
                                                  ),
                                                ),
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(999),
                                                child: Container(
                                                  height: _isScrubbing ? 4.5 : 3.0,
                                                  width: double.infinity,
                                                  color: Colors.white.withValues(alpha: 0.22),
                                                  child: FractionallySizedBox(
                                                    alignment: Alignment.centerLeft,
                                                    widthFactor: progress,
                                                    child: Container(
                                                      decoration: BoxDecoration(
                                                        color: EnnvoColors.primaryBlue,
                                                        borderRadius: BorderRadius.circular(999),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.showExternalCommentBar)
                              Positioned(
                                left: 12,
                                right: 12,
                                bottom: sysBottom + 8,
                                child: GestureDetector(
                                  onTap: () => _openComments(autoFocus: true),
                                  behavior: HitTestBehavior.opaque,
                                  child: Container(
                                    height: 44,
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.68),
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                                    ),
                                    child: Row(
                                      children: [
                                        EnnvoAvatar(
                                          imageUrl: (liveMap[widget.currentUser.uid] ?? widget.currentUser).avatar,
                                          fallbackName: (liveMap[widget.currentUser.uid] ?? widget.currentUser).name,
                                          radius: 13.5,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Add a comment...',
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.78),
                                              fontSize: 13.5,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          Icons.sticky_note_2_outlined,
                                          color: Colors.white.withValues(alpha: 0.72),
                                          size: 18,
                                        ),
                                        const SizedBox(width: 8),
                                        Icon(
                                          Icons.emoji_emotions_outlined,
                                          color: Colors.white.withValues(alpha: 0.78),
                                          size: 19,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Embedded Split Comments Sheet underneath the shrunken Reel video (bottom nav is automatically hidden by AppShell)
            if (_commentsOpen)
              Expanded(
                child: ReelCommentsSheet(
                  reel: widget.reel.copyWith(commentsCount: _commentsCount),
                  currentUser: widget.currentUser,
                  embedded: true,
                  autoFocusComposer: _autoFocusComments,
                  highlightCommentId: widget.highlightCommentId,
                  highlightParentId: widget.highlightParentId,
                  onClose: _closeComments,
                  onCommentAdded: () => setState(() => _commentsCount += 1),
                  onCommentDeleted: () {
                    setState(() => _commentsCount = _commentsCount > 0 ? _commentsCount - 1 : 0);
                  },
                  onOpenProfile: widget.onOpenProfile,
                  onRequireAccount: widget.onRequireAccount,
                ),
              ),
          ],
        );
      },
    );
      },
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _ReelRailButton extends StatelessWidget {
  final VoidCallback onTap;
  final Widget icon;
  final String label;

  const _ReelRailButton({required this.onTap, required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          icon,
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedFloatingHeart extends StatefulWidget {
  final _HeartBurstParticle particle;

  const _AnimatedFloatingHeart({super.key, required this.particle});

  @override
  State<_AnimatedFloatingHeart> createState() => _AnimatedFloatingHeartState();
}

class _AnimatedFloatingHeartState extends State<_AnimatedFloatingHeart>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 680))..forward();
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
      builder: (_, child) {
        final t = Curves.easeOut.transform(_ctrl.value);
        final opacity = t < 0.2 ? (t / 0.2) : (1.0 - (t - 0.2) / 0.8);
        final scale = t < 0.25 ? (0.55 + (t / 0.25) * 0.65) : (1.2 - (t - 0.25) * 0.22);
        return Positioned(
          left: widget.particle.origin.dx - 44 + (widget.particle.driftX * t),
          top: widget.particle.origin.dy - 44 - (72 * t),
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: widget.particle.rotation,
                child: Transform.scale(scale: scale, child: child),
              ),
            ),
          ),
        );
      },
      child: Icon(
        Icons.favorite_rounded,
        size: 86,
        color: widget.particle.color,
        shadows: [
          Shadow(color: widget.particle.color.withValues(alpha: 0.45), blurRadius: 16),
        ],
      ),
    );
  }
}

class _SocialTriangleCluster extends StatelessWidget {
  final List<ReelInteractionActor> actors;
  final Animation<double> floatAnimation;

  const _SocialTriangleCluster({
    required this.actors,
    required this.floatAnimation,
  });

  @override
  Widget build(BuildContext context) {
    final count = actors.length.clamp(0, 3);
    if (count == 0) return const SizedBox.shrink();

    // Generous vertical separation for top avatar so bubbles breathe calmly
    final List<Offset> positions = switch (count) {
      1 => const [Offset(2, 6)],
      2 => const [Offset(0, 14), Offset(32, 0)],
      _ => const [Offset(0, 28), Offset(22, 0), Offset(44, 28)],
    };

    final double boxW = switch (count) {
      1 => 42,
      2 => 72,
      _ => 84,
    };
    final double boxH = switch (count) {
      1 => 44,
      2 => 54,
      _ => 70,
    };

    return SizedBox(
      width: boxW,
      height: boxH,
      child: AnimatedBuilder(
        animation: floatAnimation,
        builder: (_, __) {
          final phase = floatAnimation.value * 2 * math.pi;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < count; i++)
                _buildActorNode(
                  actors[i],
                  positions[i],
                  dx: math.cos(phase + i * 1.4) * 0.85,
                  dy: math.sin(phase + i * 1.1) * 1.15,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildActorNode(
    ReelInteractionActor actor,
    Offset base, {
    required double dx,
    required double dy,
  }) {
    final isRepost = actor.type == 'repost';
    return Positioned(
      left: base.dx + dx,
      top: base.dy + dy,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          EnnvoAvatar(
            imageUrl: actor.avatar,
            fallbackName: actor.name,
            radius: 17,
            ringColor: Colors.white,
            ringWidth: 1.8,
          ),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                color: isRepost ? const Color(0xFF0EA5E9) : EnnvoColors.primaryBlue,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.4),
                boxShadow: const [
                  BoxShadow(color: Colors.black38, blurRadius: 4),
                ],
              ),
              alignment: Alignment.center,
              child: isRepost
                  ? const EnnvoRepostIcon(size: 10.5, color: Colors.white)
                  : const EnnvoHeartIcon(size: 10.5, color: Colors.white, filled: true, glow: false),
            ),
          ),
        ],
      ),
    );
  }
}

class _RepostNoteBubble extends StatelessWidget {
  final ReelInteractionActor actor;
  const _RepostNoteBubble({required this.actor});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 196),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const EnnvoRepostIcon(size: 10, color: EnnvoColors.skyAccent, active: true),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    '${actor.name.split(' ').first} reposted',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.80),
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      shadows: const [Shadow(color: Colors.black87, blurRadius: 6)],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 1),
            Text(
              actor.note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.96),
                fontSize: 11.4,
                height: 1.24,
                shadows: const [Shadow(color: Colors.black87, blurRadius: 8)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReelSocialActorsSheet extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final int initialTab;
  final List<ReelInteractionActor> initialLikes;
  final List<ReelInteractionActor> initialReposts;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final ValueChanged<List<ReelInteractionActor>> onRepostUpdated;

  const _ReelSocialActorsSheet({
    required this.reel,
    required this.currentUser,
    required this.initialTab,
    required this.initialLikes,
    required this.initialReposts,
    required this.onOpenProfile,
    required this.onRepostUpdated,
  });

  @override
  State<_ReelSocialActorsSheet> createState() => _ReelSocialActorsSheetState();
}

class _ReelSocialActorsSheetState extends State<_ReelSocialActorsSheet> {
  late List<ReelInteractionActor> _likes;
  late List<ReelInteractionActor> _reposts;
  String? _replyingRepostUid;
  String? _editingReplyRepostUid;
  String? _editingReplyId;
  final TextEditingController _replyCtrl = TextEditingController();
  final Map<String, List<ReelRepostReply>> _localReplies = {};
  final Map<String, String> _editedReplyText = {};
  final Set<String> _deletedReplyIds = {};
  final Set<String> _expandedReplyRepostUids = {};
  final Set<String> _likedBackActorIds = {};

  @override
  void initState() {
    super.initState();
    _likes = List<ReelInteractionActor>.from(widget.initialLikes);
    _reposts = List<ReelInteractionActor>.from(widget.initialReposts);
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  void _toggleRepostLike(ReelInteractionActor actor) {
    final idx = _reposts.indexWhere((r) => r.uid == actor.uid);
    if (idx < 0) return;
    final nextLiked = !actor.likedByMe;
    final nextCount = nextLiked
        ? actor.likesCount + 1
        : (actor.likesCount > 0 ? actor.likesCount - 1 : 0);
    setState(() {
      _reposts[idx] = actor.copyWith(likedByMe: nextLiked, likesCount: nextCount);
    });
    widget.onRepostUpdated(_reposts);
    unawaited(
      ReelsService.instance
          .toggleRepostLike(
            postId: widget.reel.id,
            repostOwnerId: actor.uid,
            user: widget.currentUser,
            currentlyLiked: actor.likedByMe,
          )
          .catchError((_) {}),
    );
  }

  void _sendRepostReply(ReelInteractionActor actor) {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty) return;

    if (_editingReplyId != null && _editingReplyRepostUid == actor.uid) {
      final replyId = _editingReplyId!;
      _replyCtrl.clear();
      setState(() {
        _editedReplyText[replyId] = text;
        _editingReplyId = null;
        _editingReplyRepostUid = null;
        _replyingRepostUid = null;
      });
      unawaited(
        ReelsService.instance
            .editRepostReply(
              postId: widget.reel.id,
              repostOwnerId: actor.uid,
              replyId: replyId,
              newText: text,
            )
            .catchError((_) {}),
      );
      return;
    }

    _replyCtrl.clear();
    final localReply = ReelRepostReply(
      id: 'local-${DateTime.now().millisecondsSinceEpoch}',
      authorId: widget.currentUser.uid,
      authorName: widget.currentUser.name,
      authorAvatar: widget.currentUser.avatar,
      text: text,
      createdAt: DateTime.now(),
    );
    setState(() {
      _localReplies[actor.uid] = [...(_localReplies[actor.uid] ?? const []), localReply];
      _expandedReplyRepostUids.add(actor.uid);
    });
    unawaited(
      ReelsService.instance
          .addRepostReply(
            postId: widget.reel.id,
            repostOwnerId: actor.uid,
            user: widget.currentUser,
            text: text,
          )
          .catchError((_) {}),
    );
  }

  void _deleteReply(String repostOwnerId, ReelRepostReply rep) {
    setState(() {
      _deletedReplyIds.add(rep.id);
    });
    unawaited(
      ReelsService.instance
          .deleteRepostReply(
            postId: widget.reel.id,
            repostOwnerId: repostOwnerId,
            replyId: rep.id,
          )
          .catchError((_) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        return DefaultTabController(
          length: 2,
          initialIndex: widget.initialTab,
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.64,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TabBar(
                    dividerColor: Colors.transparent,
                    labelColor: EnnvoColors.primaryBlue,
                    unselectedLabelColor: muted,
                    indicatorColor: EnnvoColors.primaryBlue,
                    indicatorWeight: 2.4,
                    tabs: [
                      Tab(text: 'Reposts (${_reposts.length})'),
                      Tab(text: 'Likes (${_likes.length})'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _reposts.isEmpty
                            ? Center(child: Text('No friend reposts yet', style: TextStyle(color: muted)))
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                                itemCount: _reposts.length,
                                separatorBuilder: (_, __) => Divider(
                                  height: 16,
                                  color: muted.withValues(alpha: 0.10),
                                ),
                                itemBuilder: (_, idx) {
                                  final actor = _reposts[idx];
                                  final liveActor = liveMap[actor.uid];
                                  final actorName = liveActor?.name ?? actor.name;
                                  final actorAvatar = liveActor?.avatar ?? actor.avatar;
                                  final isReplying = _replyingRepostUid == actor.uid;
                                  final extraReplies = _localReplies[actor.uid] ?? const <ReelRepostReply>[];
                                  final expanded = _expandedReplyRepostUids.contains(actor.uid);

                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          GestureDetector(
                                            onTap: () => widget.onOpenProfile(
                                              liveActor ??
                                                  EnnvoUser(
                                                    uid: actor.uid,
                                                    name: actorName,
                                                    username: sanitizeUsername(actorName),
                                                    email: '',
                                                    avatar: actorAvatar,
                                                  ),
                                            ),
                                            child: EnnvoAvatar(
                                              imageUrl: actorAvatar,
                                              fallbackName: actorName,
                                              radius: 19,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        actorName,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: TextStyle(
                                                          fontWeight: FontWeight.w600,
                                                          fontSize: 14,
                                                          color: fg,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    const EnnvoRepostIcon(
                                                      size: 13,
                                                      color: EnnvoColors.primaryBlue,
                                                      active: true,
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  actor.note.isNotEmpty ? actor.note : 'Reposted this reel',
                                                  style: TextStyle(
                                                    color: actor.note.isNotEmpty ? fg : muted,
                                                    fontSize: 13.5,
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                GestureDetector(
                                                  onTap: () => setState(() {
                                                    if (isReplying) {
                                                      _replyingRepostUid = null;
                                                      _editingReplyId = null;
                                                      _editingReplyRepostUid = null;
                                                      _replyCtrl.clear();
                                                    } else {
                                                      _replyingRepostUid = actor.uid;
                                                      _editingReplyId = null;
                                                      _editingReplyRepostUid = null;
                                                      _replyCtrl.clear();
                                                    }
                                                  }),
                                                  child: Text(
                                                    isReplying ? 'Close' : 'Reply',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: EnnvoColors.primaryBlue,
                                                      fontWeight: FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          // Right-aligned Repost Like button
                                          GestureDetector(
                                            onTap: () => _toggleRepostLike(actor),
                                            behavior: HitTestBehavior.opaque,
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  EnnvoHeartIcon(
                                                    size: 18,
                                                    filled: actor.likedByMe,
                                                    color: actor.likedByMe ? EnnvoColors.primaryBlue : muted,
                                                    glow: actor.likedByMe,
                                                  ),
                                                  if (actor.likesCount > 0) ...[
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      '${actor.likesCount}',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w500,
                                                        color: actor.likedByMe
                                                            ? EnnvoColors.primaryBlue
                                                            : muted,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      StreamBuilder<List<ReelRepostReply>>(
                                        stream: ReelsService.instance.subscribeRepostReplies(
                                          widget.reel.id,
                                          actor.uid,
                                        ),
                                        builder: (_, snap) {
                                          final remote = snap.data ?? const <ReelRepostReply>[];
                                          final combined = [...remote, ...extraReplies]
                                              .where((r) => !_deletedReplyIds.contains(r.id))
                                              .toList();
                                          if (combined.isEmpty) return const SizedBox.shrink();
                                          final sliced = filterVisibleRepostReplies(
                                            replies: combined,
                                            expanded: expanded,
                                          );
                                          return Padding(
                                            padding: const EdgeInsets.only(left: 48, top: 8),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                for (final rep in sliced.visible)
                                                  Builder(
                                                    builder: (_) {
                                                      final liveRepAuthor = liveMap[rep.authorId];
                                                      final repName = liveRepAuthor?.name ?? rep.authorName;
                                                      final repAvatar = liveRepAuthor?.avatar ?? rep.authorAvatar;
                                                      final repText = _editedReplyText[rep.id] ?? rep.text;
                                                      final isOwnReply = rep.authorId == widget.currentUser.uid;
                                                      return Padding(
                                                        padding: const EdgeInsets.only(bottom: 7),
                                                        child: Row(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            EnnvoAvatar(
                                                              imageUrl: repAvatar,
                                                              fallbackName: repName,
                                                              radius: 12,
                                                            ),
                                                            const SizedBox(width: 7),
                                                            Expanded(
                                                              child: Text.rich(
                                                                TextSpan(
                                                                  children: [
                                                                    TextSpan(
                                                                      text: '$repName ',
                                                                      style: TextStyle(
                                                                        fontWeight: FontWeight.w600,
                                                                        fontSize: 12.5,
                                                                        color: fg,
                                                                      ),
                                                                    ),
                                                                    TextSpan(
                                                                      text: repText,
                                                                      style: TextStyle(
                                                                        fontSize: 12.5,
                                                                        color: fg.withValues(alpha: 0.9),
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                            ),
                                                            if (isOwnReply) ...[
                                                              GestureDetector(
                                                                onTap: () {
                                                                  setState(() {
                                                                    _replyingRepostUid = actor.uid;
                                                                    _editingReplyRepostUid = actor.uid;
                                                                    _editingReplyId = rep.id;
                                                                    _replyCtrl.text = repText;
                                                                  });
                                                                },
                                                                child: Padding(
                                                                  padding: const EdgeInsets.symmetric(horizontal: 5),
                                                                  child: Icon(
                                                                    Icons.edit_outlined,
                                                                    size: 14.5,
                                                                    color: muted,
                                                                  ),
                                                                ),
                                                              ),
                                                              GestureDetector(
                                                                onTap: () => _deleteReply(actor.uid, rep),
                                                                child: const Padding(
                                                                  padding: EdgeInsets.only(left: 2),
                                                                  child: Icon(
                                                                    Icons.delete_outline_rounded,
                                                                    size: 15,
                                                                    color: EnnvoColors.danger,
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                if (sliced.hiddenCount > 0 || expanded)
                                                  GestureDetector(
                                                    onTap: () {
                                                      setState(() {
                                                        if (expanded) {
                                                          _expandedReplyRepostUids.remove(actor.uid);
                                                        } else {
                                                          _expandedReplyRepostUids.add(actor.uid);
                                                        }
                                                      });
                                                    },
                                                    behavior: HitTestBehavior.opaque,
                                                    child: Padding(
                                                      padding: const EdgeInsets.symmetric(vertical: 2),
                                                      child: Row(
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          Container(
                                                            width: 18,
                                                            height: 1.2,
                                                            color: muted.withValues(alpha: 0.4),
                                                          ),
                                                          const SizedBox(width: 6),
                                                          Text(
                                                            expanded
                                                                ? 'Hide replies'
                                                                : 'See reply (${sliced.hiddenCount})',
                                                            style: TextStyle(
                                                              fontSize: 11.8,
                                                              fontWeight: FontWeight.w500,
                                                              color: muted,
                                                            ),
                                                          ),
                                                          const SizedBox(width: 3),
                                                          Icon(
                                                            expanded
                                                                ? Icons.keyboard_arrow_up_rounded
                                                                : Icons.keyboard_arrow_down_rounded,
                                                            size: 15,
                                                            color: muted,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                      if (isReplying)
                                        Padding(
                                          padding: const EdgeInsets.only(left: 48, top: 8),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: TextField(
                                                  controller: _replyCtrl,
                                                  autofocus: true,
                                                  style: TextStyle(color: fg, fontSize: 13),
                                                  decoration: InputDecoration(
                                                    hintText: _editingReplyId != null
                                                        ? 'Edit your reply...'
                                                        : 'Reply to ${actorName.split(' ').first}...',
                                                    hintStyle: TextStyle(color: muted, fontSize: 12.5),
                                                    isDense: true,
                                                    filled: true,
                                                    fillColor: isDark
                                                        ? Colors.white.withValues(alpha: 0.08)
                                                        : const Color(0xFFF1F5F9),
                                                    contentPadding: const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 9,
                                                    ),
                                                    border: OutlineInputBorder(
                                                      borderRadius: BorderRadius.circular(999),
                                                      borderSide: BorderSide.none,
                                                    ),
                                                  ),
                                                  onSubmitted: (_) => _sendRepostReply(actor),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              IconButton(
                                                onPressed: () => _sendRepostReply(actor),
                                                icon: const EnnvoSendIcon(size: 18, color: EnnvoColors.primaryBlue),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  );
                                },
                              ),
                        _likes.isEmpty
                            ? Center(child: Text('No friend likes yet', style: TextStyle(color: muted)))
                            : ListView.builder(
                                itemCount: _likes.length,
                                itemBuilder: (_, idx) {
                                  final a = _likes[idx];
                                  final liveActor = liveMap[a.uid];
                                  final actorName = liveActor?.name ?? a.name;
                                  final actorAvatar = liveActor?.avatar ?? a.avatar;
                                  final heartedBack = _likedBackActorIds.contains(a.uid);
                                  return ListTile(
                                    leading: EnnvoAvatar(
                                      imageUrl: actorAvatar,
                                      fallbackName: actorName,
                                      radius: 19,
                                    ),
                                    title: Text(
                                      actorName,
                                      style: TextStyle(fontWeight: FontWeight.w500, color: fg),
                                    ),
                                    subtitle: Text(
                                      heartedBack ? 'Sent a like back' : 'Liked this reel',
                                      style: TextStyle(
                                        color: heartedBack ? EnnvoColors.primaryBlue : muted,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    trailing: GestureDetector(
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        setState(() {
                                          if (heartedBack) {
                                            _likedBackActorIds.remove(a.uid);
                                          } else {
                                            _likedBackActorIds.add(a.uid);
                                          }
                                        });
                                      },
                                      behavior: HitTestBehavior.opaque,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: heartedBack
                                              ? EnnvoColors.primaryBlue.withValues(alpha: 0.14)
                                              : (isDark
                                                  ? Colors.white.withValues(alpha: 0.06)
                                                  : const Color(0xFFF1F5F9)),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            EnnvoHeartIcon(
                                              size: 16,
                                              filled: true,
                                              color: heartedBack ? EnnvoColors.primaryBlue : muted,
                                              glow: heartedBack,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              heartedBack ? 'Liked' : 'Like',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: heartedBack ? EnnvoColors.primaryBlue : fg,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    onTap: () => widget.onOpenProfile(
                                      liveActor ??
                                          EnnvoUser(
                                            uid: a.uid,
                                            name: actorName,
                                            username: sanitizeUsername(actorName),
                                            email: '',
                                            avatar: actorAvatar,
                                          ),
                                    ),
                                  );
                                },
                              ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MarqueeSongLabel extends StatefulWidget {
  final String text;
  const _MarqueeSongLabel({required this.text});

  @override
  State<_MarqueeSongLabel> createState() => _MarqueeSongLabelState();
}

class _MarqueeSongLabelState extends State<_MarqueeSongLabel> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Colors.white, fontSize: 11.5);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout();

        final textW = painter.width;
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : textW;
        final shouldScroll = shouldScrollMarqueeText(textWidth: textW, maxWidth: maxW);

        if (!shouldScroll) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
        }

        final overflowPx = textW - maxW + 10.0;
        return ClipRect(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, child) {
              final t = Curves.easeInOutSine.transform(_ctrl.value);
              return Transform.translate(
                offset: Offset(-overflowPx * t, 0),
                child: child,
              );
            },
            child: Text(
              widget.text,
              maxLines: 1,
              softWrap: false,
              style: style,
            ),
          ),
        );
      },
    );
  }
}

class _EnnvoHollowRingPainter extends CustomPainter {
  final double strokeWidth;
  final List<Color> colors;

  const _EnnvoHollowRingPainter({
    required this.strokeWidth,
    required this.colors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final shader = SweepGradient(
      colors: colors,
      transform: const GradientRotation(-math.pi / 2),
    ).createShader(rect);
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 2.2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0)
      ..shader = shader;
    canvas.drawCircle(center, radius, glowPaint);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = shader;
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _EnnvoHollowRingPainter oldDelegate) =>
      oldDelegate.strokeWidth != strokeWidth || oldDelegate.colors != colors;
}
