import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../main.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../models/story_item.dart';
import '../../models/photo_lab_item.dart';
import '../../services/admin_config_service.dart';
import '../../services/app_prefs_service.dart';
import '../../services/photo_lab_service.dart';
import '../../services/audio_playback_service.dart';
import '../../services/feed_service.dart';
import '../../services/offline_media_cache_service.dart';
import '../../services/reels_service.dart';
import '../../services/upload_progress_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_skeletons.dart';
import '../../widgets/feed_post_card.dart';
import '../create/post_maker_screen.dart';
import '../create/reel_story_studio_screen.dart';
import '../music/song_lab_screen.dart';
import '../photo_lab/photo_lab_screen.dart';
import '../search/search_screen.dart';
import 'story_viewer_screen.dart';

class FeedScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final bool isScreenVisible;
  final VoidCallback onOpenSearch;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final VoidCallback? onOpenSettings;
  final ValueChanged<String>? onRequireAccount;

  const FeedScreen({
    super.key,
    required this.currentUser,
    this.isScreenVisible = true,
    required this.onOpenSearch,
    required this.onOpenProfile,
    this.onOpenSettings,
    this.onRequireAccount,
  });

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> with RouteAware {
  final ScrollController _scrollCtrl = ScrollController();
  final Map<String, GlobalKey> _cardKeys = <String, GlobalKey>{};
  StreamSubscription<List<ReelPost>>? _postsSub;
  static const List<String> _endlessTopics = <String>[
    'aesthetic', 'anime', 'wallpaper', 'dreamy', 'sunset', 'city night',
    'nature', 'cute', 'minimal', 'vintage', 'music', 'coffee', 'sky',
    'neon', 'art', 'edit',
  ];
  List<PhotoLabItem> _aestheticPicks = const [];
  String _plCursor = '1';
  int _plTopicIdx = 0;
  bool _loadingMorePl = false;
  int _totalFeedRenderCount = 8;
  StreamSubscription<List<StoryItem>>? _storiesSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<ReelPost> _posts = [];
  List<StoryItem> _stories = [];
  Set<String> _followingIds = {};
  Set<String> _hiddenIds = {};
  int _visibleCount = 8;
  bool _loading = true;
  bool _refreshing = false;
  bool _routeVisible = true;
  String? _focusedPostId;
  Timer? _focusDebounce;
  List<ReelPost> _rankedPostsCache = const [];
  int _rankedCacheSig = -1;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAestheticPicks());
    _scrollCtrl.addListener(_onScroll);
    _init();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      ennvoRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    _focusDebounce?.cancel();
    EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('feed_');
    if (mounted && _focusedPostId != null) {
      setState(() => _focusedPostId = null);
    }
  }

  @override
  void didPopNext() {
    _routeVisible = true;
    _scheduleFocusEvaluation();
  }

  @override
  void didUpdateWidget(covariant FeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentUser.uid != widget.currentUser.uid) {
      _postsSub?.cancel();
      _storiesSub?.cancel();
      _followingSub?.cancel();
      _focusDebounce?.cancel();
      EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('feed_');
      setState(() {
        _posts = [];
        _stories = [];
        _followingIds = {};
        _focusedPostId = null;
        _rankedPostsCache = const [];
        _rankedCacheSig = -1;
        _visibleCount = 8;
        _loading = true;
      });
      _init();
      return;
    }
    if (oldWidget.isScreenVisible != widget.isScreenVisible) {
      if (!widget.isScreenVisible) {
        _focusDebounce?.cancel();
        EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('feed_');
        if (mounted) setState(() => _focusedPostId = null);
      } else {
        _scheduleFocusEvaluation();
      }
    }
  }

  GlobalKey _keyForPost(String postId) =>
      _cardKeys.putIfAbsent(postId, () => GlobalKey());

  Future<void> _fetchMoreEndlessPicks() async {
    if (_loadingMorePl) return;
    _loadingMorePl = true;
    try {
      final topic = _endlessTopics[_plTopicIdx % _endlessTopics.length];
      final useHome = _plTopicIdx == 0;
      final res = useHome
          ? await PhotoLabService.instance.fetchHome(cursor: _plCursor, limit: 18, media: 'all')
          : await PhotoLabService.instance.search(query: topic, cursor: _plCursor, limit: 18, media: 'all');
      if (!mounted) return;
      final existing = _aestheticPicks.map((e) => e.id).toSet();
      final fresh = res.items.where((e) => e.imageUrl.trim().isNotEmpty && existing.add(e.id)).toList();
      setState(() {
        if (fresh.isNotEmpty) {
          _aestheticPicks = [..._aestheticPicks, ...fresh];
          _visibleCount += 10;
        }
        if (res.nextCursor != null && res.nextCursor!.isNotEmpty && fresh.length >= 4) {
          _plCursor = res.nextCursor!;
        } else {
          // Rotate to next discovery topic so endless feed never stalls
          _plTopicIdx += 1;
          _plCursor = '';
        }
        _loadingMorePl = false;
      });
    } catch (_) {
      _plTopicIdx += 1;
      _plCursor = '';
      _loadingMorePl = false;
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 680) {
      if (_visibleCount < _totalFeedRenderCount) {
        setState(() {
          _visibleCount = (_visibleCount + 10).clamp(10, _totalFeedRenderCount);
        });
      }
      if (_visibleCount >= _totalFeedRenderCount - 6) {
        unawaited(_fetchMoreEndlessPicks());
      }
    }
    _scheduleFocusEvaluation();
  }

  int _lastFocusEvalMs = 0;

  void _scheduleFocusEvaluation() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastFocusEvalMs >= 75) {
      _lastFocusEvalMs = nowMs;
      _focusDebounce?.cancel();
      _evaluateFrontPost();
      return;
    }
    _focusDebounce?.cancel();
    _focusDebounce = Timer(const Duration(milliseconds: 75), () {
      _lastFocusEvalMs = DateTime.now().millisecondsSinceEpoch;
      _evaluateFrontPost();
    });
  }

  void _evaluateFrontPost() {
    if (!mounted || !widget.isScreenVisible || !_routeVisible) return;
    final screenH = MediaQuery.of(context).size.height;
    final targetY = screenH * 0.44;
    String? bestId;
    var bestDist = double.infinity;

    for (final entry in _cardKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      final offset = ro.localToGlobal(Offset.zero);
      final top = offset.dy;
      final bottom = top + ro.size.height;
      // Ignore posts that have scrolled past the top header or haven't entered meaningfully from bottom
      if (bottom < 120 || top > screenH - 110) continue;
      final visibleH = (bottom < screenH - 80 ? bottom : screenH - 80) - (top > 90 ? top : 90);
      if (visibleH < 90) continue;
      final centerY = (top + bottom) * 0.5;
      final dist = (centerY - targetY).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestId = entry.key;
      }
    }

    if (bestId != _focusedPostId && mounted) {
      if (bestId == null) {
        EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('feed_');
      }
      setState(() => _focusedPostId = bestId);
    }
  }

  void _precacheStories(List<StoryItem> items) {
    if (!mounted || items.isEmpty) return;
    final videoUrls = <String>[];
    for (final s in items.take(8)) {
      final thumb = (s.thumbnailUrl ?? '').trim();
      final preview = s.isVideo ? thumb : (s.mediaUrl.isNotEmpty ? s.mediaUrl : thumb);
      if (preview.startsWith('http')) {
        unawaited(precacheImage(CachedNetworkImageProvider(preview), context));
      }
      if (s.isVideo && s.mediaUrl.startsWith('http')) {
        videoUrls.add(s.mediaUrl);
      }
    }
    if (videoUrls.isNotEmpty) {
      OfflineMediaCacheService.instance.precacheBatch(videoUrls, maxCount: 2);
    }
  }

  Future<void> _init() async {
    final results = await Future.wait([
      FeedService.instance.loadCachedFeedPosts(),
      FeedService.instance.loadCachedStories(),
      ReelsService.instance.getNotInterestedIds(),
    ]);
    final cached = results[0] as List<ReelPost>;
    final cachedStories = results[1] as List<StoryItem>;
    final hidden = results[2] as Set<String>;
    if (mounted) {
      setState(() {
        _posts = cached.where((p) => p.type != 'reel').toList();
        _hiddenIds = hidden;
        _stories = cachedStories;
        _loading = false;
      });
      _precacheStories(_stories);
      WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateFrontPost());
    }

    _postsSub = FeedService.instance.subscribeFeedPosts().listen((items) {
      if (!mounted) return;
      setState(() => _posts = items.where((p) => p.type != 'reel').toList());
      WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateFrontPost());
    }, onError: (_) {});

    _storiesSub = FeedService.instance.subscribeStories().listen((items) {
      if (!mounted) return;
      setState(() {
        final existingPl = _stories.where((s) => s.id.startsWith('pl_story_')).toList();
        final seen = items.map((s) => s.id).toSet();
        _stories = [...items, ...existingPl.where((s) => seen.add(s.id))];
      });
      _precacheStories(items);
    }, onError: (_) {});

    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (!mounted) return;
      setState(() => _followingIds = ids);
    }, onError: (_) {});
  }

  Future<void> _handleRefresh() async {
    HapticFeedback.lightImpact();
    if (mounted) setState(() => _refreshing = true);
    try {
      final nextTopic = _endlessTopics[(_plTopicIdx + 1) % _endlessTopics.length];
      _plTopicIdx += 1;
      final results = await Future.wait<dynamic>([
        FeedService.instance.refreshFeedPosts(),
        PhotoLabService.instance.search(query: nextTopic, limit: 18, media: 'all'),
      ]);
      final fresh = results[0] as List<ReelPost>;
      final picksRes = results[1] as PhotoLabPageResult;
      if (mounted) {
        setState(() {
          final shuffledPosts = List<ReelPost>.from(fresh.where((p) => p.type != 'reel'))..shuffle();
          final shuffledPicks = List<PhotoLabItem>.from(picksRes.items)..shuffle();
          final existingStoryIds = _stories.map((s) => s.id).toSet();
          final newStoryAdditions = shuffledPicks
              .where((p) => p.imageUrl.isNotEmpty && existingStoryIds.add('pl_story_${p.id}'))
              .take(2)
              .map((p) => StoryItem(
                    id: 'pl_story_${p.id}',
                    authorId: 'ennvo_aesthetic',
                    authorName: p.title.isNotEmpty ? p.title.split(' ').take(2).join(' ') : 'Aesthetic',
                    authorAvatar: p.imageUrl,
                    mediaUrl: p.isVideo && p.videoUrl.isNotEmpty ? p.videoUrl : p.imageUrl,
                    mediaType: p.isVideo ? 'video' : 'image',
                    thumbnailUrl: p.imageUrl,
                    text: p.title,
                  ))
              .toList();
          final seenExistingIds = _posts.map((e) => e.id).toSet();
          final brandNewPosts = shuffledPosts.where((p) => seenExistingIds.add(p.id)).toList();
          _posts = [...brandNewPosts, ..._posts];
          _stories = [...newStoryAdditions, ..._stories];
          if (shuffledPicks.isNotEmpty) {
            final seenP = _aestheticPicks.map((e) => e.id).toSet();
            _aestheticPicks = [...shuffledPicks.where((p) => seenP.add(p.id)), ..._aestheticPicks];
          }
          _plCursor = picksRes.nextCursor ?? '1';
          _visibleCount = _visibleCount < 12 ? 12 : _visibleCount + 4;
          _refreshing = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  void dispose() {
    ennvoRouteObserver.unsubscribe(this);
    _focusDebounce?.cancel();
    EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('feed_');
    _scrollCtrl.dispose();
    _postsSub?.cancel();
    _storiesSub?.cancel();
    _followingSub?.cancel();
    super.dispose();
  }

  void _openCreate(String mode) {
    if (widget.currentUser.isDemo) {
      widget.onRequireAccount?.call('create posts and stories');
      return;
    }
    if (mode == 'story') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReelStoryStudioScreen(
            currentUser: widget.currentUser,
            initialMode: 'Story',
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PostMakerScreen(currentUser: widget.currentUser),
      ),
    );
  }

  void _openHashtagSearch(String tag) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          currentUser: widget.currentUser,
          onOpenProfile: widget.onOpenProfile,
          initialQuery: tag,
          initialTab: 'Posts',
        ),
      ),
    );
  }

  Future<void> _loadAestheticPicks() async {
    try {
      final cached = await PhotoLabService.instance.loadCachedHome();
      if (mounted && cached.isNotEmpty) {
        setState(() => _aestheticPicks = cached.take(10).toList());
      }
      final res = await PhotoLabService.instance.fetchHome(limit: 16, media: 'all', refresh: true);
      if (mounted && res.items.isNotEmpty) {
        setState(() => _aestheticPicks = res.items.take(12).toList());
      }
    } catch (_) {}
  }

  List<StoryItem> _buildFallbackStories(AdminAppConfig cfg) {
    final curated = cfg.curatedStories;
    if (curated.isNotEmpty) {
      return curated
          .take(8)
          .map((c) => StoryItem(
                id: 'curated_story_${c.id}',
                authorId: 'ennvo_curated',
                authorName: c.authorName,
                authorAvatar: c.imageUrl,
                mediaUrl: c.isVideo && c.videoUrl.isNotEmpty ? c.videoUrl : c.imageUrl,
                mediaType: c.isVideo ? 'video' : 'image',
                thumbnailUrl: c.imageUrl,
                text: c.title,
              ))
          .toList();
    }
    return _aestheticPicks
        .where((p) => p.imageUrl.isNotEmpty)
        .take(6)
        .map((p) => StoryItem(
              id: 'pl_story_${p.id}',
              authorId: 'ennvo_aesthetic',
              authorName: p.title.isNotEmpty ? p.title.split(' ').take(2).join(' ') : 'Aesthetic',
              authorAvatar: p.imageUrl,
              mediaUrl: p.isVideo && p.videoUrl.isNotEmpty ? p.videoUrl : p.imageUrl,
              mediaType: p.isVideo ? 'video' : 'image',
              thumbnailUrl: p.imageUrl,
              text: p.title,
            ))
        .toList();
  }

  List<ReelPost> _buildFallbackFeedPosts(AdminAppConfig cfg) {
    final out = <ReelPost>[];
    final curated = cfg.curatedFeedPosts;
    if (curated.isNotEmpty) {
      out.addAll(curated
          .take(8)
          .map((c) => ReelPost(
                id: 'curated_post_${c.id}',
                authorId: 'ennvo_curated',
                authorName: c.authorName,
                authorUsername: 'ennvo.picks',
                authorAvatar: c.imageUrl,
                authorVerified: true,
                text: c.title,
                media: <String>[c.isVideo && c.videoUrl.isNotEmpty ? c.videoUrl : c.imageUrl],
                thumbnailUrl: c.imageUrl,
                type: c.isVideo ? 'video' : 'photo',
                category: c.category,
                privacy: 'public',
                createdAt: DateTime.now(),
              )));
    }
    final seenFallback = out.map((e) => e.id).toSet();
    out.addAll(_aestheticPicks
        .where((p) => p.imageUrl.isNotEmpty)
        .map((p) => ReelPost(
              id: 'pl_post_${p.id}',
              authorId: 'ennvo_aesthetic',
              authorName: 'Ennvo Aesthetic',
              authorUsername: 'ennvo.aesthetic',
              authorAvatar: p.imageUrl,
              authorVerified: true,
              text: p.title.isNotEmpty ? p.title : 'Aesthetic pick from Photo Lab',
              media: <String>[p.isVideo && p.videoUrl.isNotEmpty ? p.videoUrl : p.imageUrl],
              thumbnailUrl: p.imageUrl,
              type: p.isVideo ? 'video' : 'photo',
              category: p.category,
              privacy: 'public',
              createdAt: DateTime.now(),
            ))
        .where((e) => seenFallback.add(e.id)));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final liveUsers = UserService.instance.liveUsers.value;
    final visibleStories = _stories.where((s) {
      if (widget.currentUser.blockedUserIds.contains(s.authorId)) return false;
      final author = liveUsers[s.authorId];
      if (author != null) {
        if (author.isDeactivated) return false;
        if (author.blockedUserIds.contains(widget.currentUser.uid)) return false;
      }
      return true;
    }).toList();
    final sensitiveFilter = AppPrefsService.instance.sensitiveFilter;
    final rankSig = Object.hash(
      identityHashCode(_posts),
      _posts.length,
      _followingIds.length,
      _hiddenIds.length,
      identityHashCode(liveUsers),
      liveUsers.length,
      widget.currentUser.uid,
      widget.currentUser.blockedUserIds.length,
      sensitiveFilter,
    );
    if (_rankedCacheSig != rankSig) {
      final unhidden = _posts
          .where((p) => !_hiddenIds.contains(p.id) && p.privacy != 'private')
          .toList();
      _rankedPostsCache = rankFeedPosts(
        posts: unhidden,
        viewer: widget.currentUser,
        followingIds: _followingIds,
        liveUsers: liveUsers,
        filterSensitive: sensitiveFilter,
      );
      _rankedCacheSig = rankSig;
    }
    final adminCfg = AdminConfigService.instance.config.value;
    if (visibleStories.length < 3) {
      final existingStoryIds = visibleStories.map((s) => s.id).toSet();
      for (final fs in _buildFallbackStories(adminCfg)) {
        if (existingStoryIds.add(fs.id)) visibleStories.add(fs);
      }
    }
    final baseVisible = _rankedPostsCache;
    final fallbackPosts = _buildFallbackFeedPosts(adminCfg);
    final allVisible = <ReelPost>[];
    final seenIds = <String>{};
    var pickIdx = 0;
    for (var i = 0; i < baseVisible.length; i++) {
      final post = baseVisible[i];
      if (seenIds.add(post.id)) allVisible.add(post);
      if ((i + 1) % 3 == 0 && pickIdx < fallbackPosts.length) {
        final pick = fallbackPosts[pickIdx++];
        if (seenIds.add(pick.id)) allVisible.add(pick);
      }
    }
    while (pickIdx < fallbackPosts.length) {
      final pick = fallbackPosts[pickIdx++];
      if (seenIds.add(pick.id)) allVisible.add(pick);
    }
    _totalFeedRenderCount = allVisible.length;
    if (_visibleCount < 10 && allVisible.length >= 10) {
      _visibleCount = 10;
    }
    final visiblePosts = allVisible.take(_visibleCount).toList();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.34, 0.8],
              colors: isDark
                  ? const [Color(0xFF0E2347), Color(0xFF0A101C), EnnvoColors.darkCanvas]
                  : const [Color(0xFFDCEEFF), Color(0xFFF3F8FF), Colors.white],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: EnnvoColors.primaryBlue,
              onRefresh: _handleRefresh,
              child: CustomScrollView(
                controller: _scrollCtrl,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                slivers: [
                  SliverAppBar(
                    floating: true,
                    snap: true,
                    centerTitle: true,
                    backgroundColor: Colors.transparent,
                    surfaceTintColor: Colors.transparent,
                    elevation: 0,
                    leadingWidth: 102,
                    leading: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 42, height: 42),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => SongLabScreen(
                                    currentUser: widget.currentUser,
                                    onOpenProfile: widget.onOpenProfile,
                                    onRequireAccount: () =>
                                        widget.onRequireAccount?.call('upload songs and create reels'),
                                  ),
                                ),
                              );
                            },
                            tooltip: 'Song Lab',
                            icon: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : Colors.white.withValues(alpha: 0.72),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(Icons.music_note_rounded, color: fg, size: 20),
                            ),
                          ),
                          const SizedBox(width: 2),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(width: 42, height: 42),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => PhotoLabScreen(
                                    currentUser: widget.currentUser,
                                    onOpenProfile: widget.onOpenProfile,
                                  ),
                                ),
                              );
                            },
                            tooltip: 'Ennvo Photo Lab',
                            icon: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : Colors.white.withValues(alpha: 0.72),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(Icons.photo_library_rounded, color: fg, size: 18.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    title: Text(
                      'Ennvo',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        color: fg,
                      ),
                    ),
                    actions: [
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(width: 42, height: 42),
                        onPressed: widget.onOpenSearch,
                        tooltip: 'Search',
                        icon: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.1)
                                : Colors.white.withValues(alpha: 0.72),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: EnnvoSearchIcon(size: 20, color: fg, bold: true),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 42, height: 42),
                          onPressed: () => _openCreate('post'),
                          tooltip: 'Create Post',
                          icon: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.1)
                                  : Colors.white.withValues(alpha: 0.72),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Icon(Icons.add_rounded, color: fg, size: 21),
                          ),
                        ),
                      ),
                    ],
                  ),

                  SliverToBoxAdapter(
                    child: ValueListenableBuilder<List<EnnvoPendingUpload>>(
                      valueListenable: UploadProgressService.instance.uploads,
                      builder: (context, items, _) {
                        if (items.isEmpty) return const SizedBox.shrink();
                        final active = items.first;
                        final done = active.status == EnnvoUploadStatus.success;
                        final failed = active.status == EnnvoUploadStatus.failed;
                        final cardBg = isDark ? const Color(0xFF141B29) : Colors.white;
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: failed
                                    ? EnnvoColors.danger.withValues(alpha: 0.45)
                                    : (done
                                        ? EnnvoColors.success.withValues(alpha: 0.45)
                                        : EnnvoColors.primaryBlue.withValues(alpha: 0.3)),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      failed
                                          ? Icons.error_outline_rounded
                                          : (done ? Icons.check_circle_rounded : Icons.cloud_upload_outlined),
                                      size: 17,
                                      color: failed
                                          ? EnnvoColors.danger
                                          : (done ? EnnvoColors.success : EnnvoColors.primaryBlue),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        active.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: fg,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (failed) ...[
                                      if (active.onRetry != null)
                                        GestureDetector(
                                          onTap: () => UploadProgressService.instance.retry(active.id),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: EnnvoColors.danger.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: const Text(
                                              'Retry',
                                              style: TextStyle(
                                                color: EnnvoColors.danger,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      const SizedBox(width: 4),
                                      GestureDetector(
                                        onTap: () => UploadProgressService.instance.remove(active.id),
                                        child: Icon(Icons.close_rounded, size: 17, color: muted),
                                      ),
                                    ] else
                                      Text(
                                        done ? '100%' : '${(active.progress * 100).round()}%',
                                        style: TextStyle(
                                          color: done ? EnnvoColors.success : EnnvoColors.primaryBlue,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                  ],
                                ),
                                if (!done && !failed) ...[
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      value: active.progress,
                                      minHeight: 3.5,
                                      backgroundColor: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                      valueColor: const AlwaysStoppedAnimation<Color>(EnnvoColors.primaryBlue),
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

                  // Ultra-clean rounded Stories strip
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 12),
                      child: SizedBox(
                        height: 152,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          scrollDirection: Axis.horizontal,
                          itemCount: visibleStories.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 11),
                          itemBuilder: (context, idx) {
                            if (idx == 0) {
                              return GestureDetector(
                                onTap: () => _openCreate('story'),
                                child: _AddStoryCard(currentUser: widget.currentUser, isDark: isDark),
                              );
                            }
                            final story = visibleStories[idx - 1];
                            return GestureDetector(
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => StoryViewerScreen(
                                      stories: visibleStories,
                                      initialIndex: idx - 1,
                                      currentUser: widget.currentUser,
                                    ),
                                  ),
                                );
                              },
                              child: _StorySquircleCard(story: story),
                            );
                          },
                        ),
                      ),
                    ),
                  ),

                  if (_loading || (_refreshing && visiblePosts.isEmpty))
                    const SliverToBoxAdapter(
                      child: EnnvoFeedSkeletonList(count: 3),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.only(top: 2, bottom: 108),
                      sliver: SliverList.builder(
                        itemCount: visiblePosts.length + (visiblePosts.length < allVisible.length ? 1 : 0),
                        itemBuilder: (context, idx) {
                          if (idx >= visiblePosts.length) {
                            return const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: EnnvoFeedSkeletonList(count: 1),
                            );
                          }
                          final post = visiblePosts[idx];
                          return RepaintBoundary(
                            child: FeedPostCard(
                              key: _keyForPost(post.id),
                              post: post,
                              currentUser: widget.currentUser,
                              isFollowingAuthor: _followingIds.contains(post.authorId),
                              isFocusedPost: widget.isScreenVisible && _routeVisible && _focusedPostId == post.id,
                              followingIds: _followingIds,
                              onOpenProfile: widget.onOpenProfile,
                              onOpenSettings: widget.onOpenSettings,
                              onRequireAccount: widget.onRequireAccount,
                              onHashtagTap: _openHashtagSearch,
                              onPrivacyChanged: (newPrivacy) {
                                setState(() {
                                  _posts = _posts
                                      .map((p) => p.id == post.id ? p.copyWith(privacy: newPrivacy) : p)
                                      .toList();
                                });
                              },
                              onDeleted: () {
                                setState(() => _posts = _posts.where((p) => p.id != post.id).toList());
                              },
                              onNotInterested: () {
                                ReelsService.instance.markNotInterested(post.id);
                                setState(() => _hiddenIds = {..._hiddenIds, post.id});
                              },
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
      ),
    );
  }
}

class _AddStoryCard extends StatelessWidget {
  final EnnvoUser currentUser;
  final bool isDark;

  const _AddStoryCard({required this.currentUser, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.9);
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final liveUser = liveMap[currentUser.uid] ?? currentUser;
        return ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Container(
            width: 96,
            height: 148,
            color: surface,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    EnnvoAvatar(
                      imageUrl: liveUser.avatar,
                      fallbackName: liveUser.name,
                      radius: 26,
                      ringColor: EnnvoColors.primaryBlue.withValues(alpha: 0.28),
                      ringWidth: 2,
                    ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: EnnvoColors.primaryBlue,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark ? EnnvoColors.darkSurface : Colors.white,
                            width: 2.0,
                          ),
                        ),
                        child: const Icon(Icons.add_rounded, color: Colors.white, size: 14),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Add Story',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StorySquircleCard extends StatelessWidget {
  final StoryItem story;
  const _StorySquircleCard({required this.story});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final liveAuthor = liveMap[story.authorId];
        final authorName = liveAuthor?.name ?? story.authorName;
        final authorAvatar = liveAuthor?.avatar ?? story.authorAvatar;
        final thumb = (story.thumbnailUrl ?? '').trim();
        final previewSource = story.isVideo ? thumb : (story.mediaUrl.isNotEmpty ? story.mediaUrl : thumb);
        return ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            width: 96,
            height: 148,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (previewSource.isNotEmpty)
                  EnnvoMediaImage(
                    source: previewSource,
                    fit: BoxFit.cover,
                    memCacheWidth: 480,
                    errorWidget: (_) => const ColoredBox(color: EnnvoColors.royalBlue),
                  )
                else
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [EnnvoColors.royalBlue, EnnvoColors.skyAccent],
                      ),
                    ),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      story.text.isNotEmpty ? story.text : (story.isVideo ? 'Video Story' : ''),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                    ),
                  ),
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.55, 1.0],
                        colors: [
                          Colors.black.withValues(alpha: 0.12),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.65),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: EnnvoAvatar(
                    imageUrl: authorAvatar,
                    fallbackName: authorName,
                    radius: 13,
                    ringColor: EnnvoColors.primaryBlue,
                    ringWidth: 1.8,
                  ),
                ),
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 7,
                  child: Text(
                    authorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
