import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/app_prefs_service.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../services/search_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_skeletons.dart';
import '../../widgets/feed_post_card.dart';
import '../../widgets/feed_post_full_screen.dart';
import '../../models/photo_lab_item.dart';
import '../../models/song_track.dart';
import '../../services/audio_playback_service.dart';
import '../../services/photo_lab_service.dart';
import '../../services/song_lab_service.dart';
import '../music/song_lab_screen.dart';
import '../photo_lab/photo_lab_screen.dart';
import '../reels/reels_screen.dart';

class SearchScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final String? initialQuery;
  final String? initialTab;

  const SearchScreen({
    super.key,
    required this.currentUser,
    required this.onOpenProfile,
    this.initialQuery,
    this.initialTab,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const List<String> _tabs = ['All', 'People', 'Nearby', 'Reels', 'Posts'];
  static const List<String> _trendingTags = ['#ennvo', '#dhaka', '#music', '#tech', '#travel', '#vibes'];
  static const List<({String label, double? km})> _radii = [
    (label: 'All', km: null),
    (label: '5 km', km: 5.0),
    (label: '25 km', km: 25.0),
    (label: '100 km', km: 100.0),
  ];

  final TextEditingController _queryCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final Map<String, GlobalKey> _focusKeys = {};
  StreamSubscription<Set<String>>? _followingSub;
  List<EnnvoUser> _users = [];
  List<ReelPost> _posts = [];
  Set<String> _followingIds = {};
  String _selectedTab = 'All';
  double? _radiusKm;
  bool _loading = true;
  List<EnnvoSongTrack> _cachedSongs = const [];
  static const List<String> _discoverTopics = <String>[
    'aesthetic', 'anime', 'wallpaper', 'dreamy', 'sunset', 'city night',
    'nature', 'cute', 'minimal', 'vintage', 'music', 'art', 'neon', 'sky',
  ];
  List<PhotoLabItem> _cachedPhotos = const [];
  String _plCursor = '';
  int _plTopicIdx = 0;
  bool _loadingMoreDiscover = false;
  String? _focusedDiscoveryId;
  Timer? _focusEvalTimer;

  @override
  void initState() {
    super.initState();
    SongLabService.instance.loadCachedSongs().then((s) { if (mounted) setState(() => _cachedSongs = s); });
    PhotoLabService.instance.loadCachedHome().then((p) {
      if (!mounted) return;
      setState(() => _cachedPhotos = p);
      if (p.length < 10) unawaited(_loadMoreDiscoverPhotos());
    });
    if (widget.initialQuery != null && widget.initialQuery!.trim().isNotEmpty) {
      _queryCtrl.text = widget.initialQuery!.trim();
    }
    if (widget.initialTab != null && _tabs.contains(widget.initialTab)) {
      _selectedTab = widget.initialTab!;
    }
    final warmUsers = SearchService.instance.cachedUsersForViewer(
      allowDemoFallback: widget.currentUser.isDemo,
    );
    if (warmUsers.isNotEmpty) {
      _users = warmUsers;
    }
    _scrollCtrl.addListener(_onDiscoverScroll);
    _load();
  }

  void _onDiscoverScroll() {
    _scheduleFocusEval();
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 640 && !_loadingMoreDiscover) {
      unawaited(_loadMoreDiscoverPhotos());
    }
  }

  Future<void> _loadMoreDiscoverPhotos() async {
    if (_loadingMoreDiscover) return;
    _loadingMoreDiscover = true;
    try {
      final q = _queryCtrl.text.trim();
      final topic = q.isNotEmpty
          ? q
          : _discoverTopics[_plTopicIdx % _discoverTopics.length];
      final res = await PhotoLabService.instance.search(
        query: topic,
        cursor: _plCursor,
        limit: 18,
        media: 'all',
      );
      if (!mounted) return;
      final seen = _cachedPhotos.map((e) => e.id).toSet();
      final fresh = res.items.where((e) => e.imageUrl.trim().isNotEmpty && seen.add(e.id)).toList();
      setState(() {
        if (fresh.isNotEmpty) {
          _cachedPhotos = [..._cachedPhotos, ...fresh];
        }
        if (res.nextCursor != null && res.nextCursor!.isNotEmpty && fresh.length >= 4) {
          _plCursor = res.nextCursor!;
        } else {
          _plTopicIdx += 1;
          _plCursor = '';
        }
        _loadingMoreDiscover = false;
      });
    } catch (_) {
      _plTopicIdx += 1;
      _plCursor = '';
      _loadingMoreDiscover = false;
    }
  }

  void _scheduleFocusEval() {
    _focusEvalTimer?.cancel();
    _focusEvalTimer = Timer(const Duration(milliseconds: 90), _evaluateFocusedItem);
  }

  void _evaluateFocusedItem() {
    if (!mounted) return;
    final viewH = MediaQuery.sizeOf(context).height;
    final centerY = viewH * 0.44;
    String? bestId;
    double bestDist = double.infinity;

    for (final entry in _focusKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null) continue;
      final ro = ctx.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize || !ro.attached) continue;
      final pos = ro.localToGlobal(Offset.zero);
      final h = ro.size.height;
      if (pos.dy + h < 70 || pos.dy > viewH - 40) continue;
      final dist = ((pos.dy + h * 0.5) - centerY).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestId = entry.key;
      }
    }

    if (bestId != null && bestId != _focusedDiscoveryId) {
      setState(() => _focusedDiscoveryId = bestId);
    }
  }

  GlobalKey _keyForDiscovery(String id) {
    return _focusKeys.putIfAbsent(id, () => GlobalKey());
  }

  Future<void> _load() async {
    final cachedResults = await Future.wait([
      SearchService.instance.loadCachedUsersDirectory(
        allowDemoFallback: widget.currentUser.isDemo,
      ),
      SearchService.instance.loadCachedDiscoverPosts(),
    ]);
    final cachedUsers = cachedResults[0] as List<EnnvoUser>;
    final cachedPosts = cachedResults[1] as List<ReelPost>;
    if (mounted && (cachedUsers.isNotEmpty || cachedPosts.isNotEmpty)) {
      setState(() {
        if (cachedUsers.isNotEmpty) _users = cachedUsers;
        if (cachedPosts.isNotEmpty) _posts = cachedPosts;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateFocusedItem());
    }

    List<EnnvoUser> fetchedUsers = _users;
    List<ReelPost> fetchedPosts = const [];
    try {
      final results = await Future.wait([
        SearchService.instance.fetchUsersDirectory(
          allowDemoFallback: widget.currentUser.isDemo,
        ),
        SearchService.instance.fetchDiscoverPosts(),
      ]).timeout(const Duration(seconds: 5));
      fetchedUsers = results[0] as List<EnnvoUser>;
      fetchedPosts = results[1] as List<ReelPost>;
    } catch (_) {}
    if (!mounted) return;
    final resolvedPosts = fetchedPosts.isNotEmpty
        ? fetchedPosts
        : (_posts.isNotEmpty
            ? _posts
            : [...FeedService.fallbackFeedPosts, ...ReelsService.fallbackShowcaseReels]);
    setState(() {
      if (fetchedUsers.isNotEmpty) _users = fetchedUsers;
      _posts = resolvedPosts;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _evaluateFocusedItem());

    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (mounted) setState(() => _followingIds = ids);
    });
  }

  @override
  void dispose() {
    _focusEvalTimer?.cancel();
    _scrollCtrl.removeListener(_onDiscoverScroll);
    _scrollCtrl.dispose();
    _followingSub?.cancel();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _toggleFollow(EnnvoUser target) {
    final prev = _followingIds.contains(target.uid);
    setState(() {
      if (prev) {
        _followingIds = {..._followingIds}..remove(target.uid);
      } else {
        _followingIds = {..._followingIds, target.uid};
      }
    });
    ReelsService.instance.toggleFollow(
      currentUser: widget.currentUser,
      targetUserId: target.uid,
      targetName: target.name,
      targetAvatar: target.avatar,
      currentlyFollowing: prev,
    );
  }

  void _openReelViewer(List<ReelPost> reels, int index) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReelsScreen(
          currentUser: widget.currentUser,
          initialReels: reels,
          initialIndex: index,
          showBackButton: true,
          onOpenProfile: widget.onOpenProfile,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final canPop = Navigator.of(context).canPop();

    final query = _queryCtrl.text;
    final liveMap = UserService.instance.liveUsers.value;
    final allowedUsers = _users.where((u) {
      if (u.isDeactivated) return false;
      if (isUserBlockedBetween(widget.currentUser, u)) return false;
      return true;
    }).toList();
    final filteredUsers = filterUsersByQuery(allowedUsers, query, excludeUid: widget.currentUser.uid);
    final myLat = widget.currentUser.locationLat ?? 23.8103;
    final myLng = widget.currentUser.locationLng ?? 90.4125;
    final nearbyMatches = rankNearbyUsers(
      users: allowedUsers,
      currentUid: widget.currentUser.uid,
      myLat: myLat,
      myLng: myLng,
      maxRadiusKm: _radiusKm,
      query: query,
    );
    final allowedPosts = rankFeedPosts(
      posts: _posts,
      viewer: widget.currentUser,
      followingIds: _followingIds,
      liveUsers: liveMap,
      filterSensitive: AppPrefsService.instance.sensitiveFilter,
    );
    final filteredPosts = rankSearchDiscoveryResults(allowedPosts, query);
    final onlyReels = filteredPosts.where((p) => p.type == 'reel').toList();
    final onlyFeed = filteredPosts.where((p) => p.type != 'reel').toList();
    final photoPins = onlyFeed.where((p) => p.media.isNotEmpty && !isVideoUrl(p.media.first)).toList();
    final textOrVideoFeed = onlyFeed.where((p) => p.media.isEmpty || isVideoUrl(p.media.first)).toList();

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
          child: Column(
            children: [
              // Slim Search Bar cleanly on the sky-blue backdrop
              Padding(
                padding: EdgeInsets.fromLTRB(canPop ? 4 : 16, 10, 16, 8),
                child: Row(
                  children: [
                    if (canPop)
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.arrow_back_rounded, color: fg, size: 22),
                      ),
                    Expanded(
                      child: SizedBox(
                        height: 38,
                        child: TextField(
                          controller: _queryCtrl,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(fontSize: 13.5, color: fg),
                          decoration: InputDecoration(
                            hintText: 'Search friends, nearby, posts, reels...',
                            hintStyle: TextStyle(color: muted, fontSize: 13),
                            prefixIcon: Padding(
                              padding: const EdgeInsets.only(left: 12, right: 8),
                              child: EnnvoSearchIcon(size: 16, color: muted),
                            ),
                            prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                            suffixIcon: query.isNotEmpty
                                ? IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    onPressed: () {
                                      _queryCtrl.clear();
                                      setState(() {});
                                    },
                                    icon: Icon(Icons.close_rounded, size: 17, color: muted),
                                  )
                                : null,
                            filled: true,
                            fillColor: isDark
                                ? Colors.white.withValues(alpha: 0.1)
                                : Colors.white.withValues(alpha: 0.84),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(999),
                              borderSide: BorderSide(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : Colors.white,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(999),
                              borderSide: BorderSide(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : Colors.white,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(999),
                              borderSide: BorderSide(
                                color: EnnvoColors.primaryBlue.withValues(alpha: 0.5),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Borderless minimal underline tabs (NO background boxes)
              SizedBox(
                height: 32,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: _tabs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 22),
                  itemBuilder: (_, idx) {
                    final tab = _tabs[idx];
                    final active = _selectedTab == tab;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedTab = tab),
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            tab,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: active ? EnnvoColors.primaryBlue : muted,
                              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Container(
                            height: 2,
                            width: 18,
                            decoration: BoxDecoration(
                              color: active ? EnnvoColors.primaryBlue : Colors.transparent,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 4),

              // Clean flat trending tags
              SizedBox(
                height: 24,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: _trendingTags.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, idx) {
                    final tag = _trendingTags[idx];
                    return GestureDetector(
                      onTap: () {
                        _queryCtrl.text = tag.replaceFirst('#', '');
                        setState(() {});
                      },
                      child: Text(
                        tag,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: EnnvoColors.primaryBlue,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    );
                  },
                ),
              ),

              if (_selectedTab == 'Nearby')
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 15, color: EnnvoColors.primaryBlue),
                      const SizedBox(width: 5),
                      Text(
                        widget.currentUser.locationCity,
                        style: TextStyle(fontSize: 12, color: fg, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 24,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _radii.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 14),
                            itemBuilder: (_, idx) {
                              final r = _radii[idx];
                              final active = _radiusKm == r.km;
                              return GestureDetector(
                                onTap: () => setState(() => _radiusKm = r.km),
                                child: Text(
                                  r.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: active ? EnnvoColors.primaryBlue : muted,
                                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                                    decoration: active ? TextDecoration.underline : TextDecoration.none,
                                    decorationColor: EnnvoColors.primaryBlue,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              Expanded(
                child: _loading
                    ? const EnnvoSearchSkeletonList()
                    : ListView(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.only(top: 6, bottom: 108),
                        children: [
                          if (_selectedTab == 'Nearby') ...[
                            if (nearbyMatches.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 48),
                                child: Center(
                                  child: Text('No nearby creators in this range', style: TextStyle(color: muted)),
                                ),
                              )
                            else
                              ...nearbyMatches.map(
                                (m) => _UserDiscoveryRow(
                                  user: m.user,
                                  subtitle: '${m.user.locationCity} · ${formatDistanceLabel(m.distanceKm)}',
                                  following: _followingIds.contains(m.user.uid),
                                  onTap: () => widget.onOpenProfile(m.user),
                                  onToggleFollow: () => _toggleFollow(m.user),
                                ),
                              ),
                          ] else ...[
                            if ((_selectedTab == 'All' || _selectedTab == 'People') && filteredUsers.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                                child: Row(
                                  children: [
                                    EnnvoMutualFollowingIcon(size: 16, color: muted),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Creators & Friends',
                                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: muted),
                                    ),
                                  ],
                                ),
                              ),
                              ...filteredUsers.take(_selectedTab == 'People' ? 40 : 5).map(
                                    (u) => _UserDiscoveryRow(
                                      user: u,
                                      subtitle: '@${u.username} · ${u.locationCity}',
                                      following: _followingIds.contains(u.uid),
                                      onTap: () => widget.onOpenProfile(u),
                                      onToggleFollow: () => _toggleFollow(u),
                                    ),
                                  ),
                              const SizedBox(height: 10),
                            ],

                            if ((_selectedTab == 'All' || _selectedTab == 'Reels') && onlyReels.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                                child: Text(
                                  'Reels & Short Videos',
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg),
                                ),
                              ),
                              Builder(
                                builder: (_) {
                                  final shownReels = _selectedTab == 'All'
                                      ? onlyReels.take(4).toList()
                                      : onlyReels;
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                    child: Column(
                                      children: [
                                        for (var r = 0; r < shownReels.length; r += 2)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 12),
                                            child: Row(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Container(
                                                    key: _keyForDiscovery('reel_${shownReels[r].id}'),
                                                    child: _VerticalReelDiscoveryCard(
                                                      reel: shownReels[r],
                                                      isFocused: _focusedDiscoveryId == 'reel_${shownReels[r].id}',
                                                      onTap: () => _openReelViewer(onlyReels, r),
                                                      onAuthorTap: () => widget.onOpenProfile(
                                                        EnnvoUser(
                                                          uid: shownReels[r].authorId,
                                                          name: shownReels[r].authorName,
                                                          username: shownReels[r].authorUsername,
                                                          email: '',
                                                          avatar: shownReels[r].authorAvatar,
                                                          isVerified: shownReels[r].authorVerified,
                                                          isCeo: shownReels[r].authorCeo,
                                                          isCreator: shownReels[r].authorCreator,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: (r + 1 < shownReels.length)
                                                      ? Container(
                                                          key: _keyForDiscovery('reel_${shownReels[r + 1].id}'),
                                                          child: _VerticalReelDiscoveryCard(
                                                            reel: shownReels[r + 1],
                                                            isFocused: _focusedDiscoveryId == 'reel_${shownReels[r + 1].id}',
                                                            onTap: () => _openReelViewer(onlyReels, r + 1),
                                                            onAuthorTap: () => widget.onOpenProfile(
                                                              EnnvoUser(
                                                                uid: shownReels[r + 1].authorId,
                                                                name: shownReels[r + 1].authorName,
                                                                username: shownReels[r + 1].authorUsername,
                                                                email: '',
                                                                avatar: shownReels[r + 1].authorAvatar,
                                                                isVerified: shownReels[r + 1].authorVerified,
                                                                isCeo: shownReels[r + 1].authorCeo,
                                                                isCreator: shownReels[r + 1].authorCreator,
                                                              ),
                                                            ),
                                                          ),
                                                        )
                                                      : const SizedBox.shrink(),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 6),
                            ],

                            if ((_selectedTab == 'All' || _selectedTab == 'Posts') && onlyFeed.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                                child: Text(
                                  photoPins.isNotEmpty ? 'Explore Visuals & Posts' : 'Posts',
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg),
                                ),
                              ),
                              if (photoPins.isNotEmpty) ...[
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          children: [
                                            for (var i = 0; i < photoPins.length; i += 2)
                                              _PinterestPostPinCard(
                                                post: photoPins[i],
                                                tall: i % 4 == 0,
                                                onTap: () => _openPostDetailModal(photoPins[i]),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          children: [
                                            for (var i = 1; i < photoPins.length; i += 2)
                                              _PinterestPostPinCard(
                                                post: photoPins[i],
                                                tall: i % 4 == 3,
                                                onTap: () => _openPostDetailModal(photoPins[i]),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              ...textOrVideoFeed.map(
                                (p) => RepaintBoundary(
                                  child: Container(
                                    key: _keyForDiscovery('feed_${p.id}'),
                                    child: FeedPostCard(
                                      key: ValueKey('search_${p.id}'),
                                      post: p,
                                      currentUser: widget.currentUser,
                                      isFollowingAuthor: _followingIds.contains(p.authorId),
                                      isFocusedPost: _focusedDiscoveryId == 'feed_${p.id}',
                                      onOpenProfile: widget.onOpenProfile,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            Builder(
                              builder: (_) {
                                final q = _queryCtrl.text.trim().toLowerCase();
                                if (q.isEmpty) return const SizedBox.shrink();
                                final songHits = _cachedSongs
                                    .where((s) =>
                                        s.title.toLowerCase().contains(q) ||
                                        s.artist.toLowerCase().contains(q) ||
                                        s.category.toLowerCase().contains(q))
                                    .take(5)
                                    .toList();
                                final photoHits = _cachedPhotos
                                    .where((p) =>
                                        p.title.toLowerCase().contains(q) ||
                                        p.category.toLowerCase().contains(q))
                                    .take(6)
                                    .toList();
                                if (songHits.isEmpty && photoHits.isEmpty) return const SizedBox.shrink();
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (songHits.isNotEmpty) ...[
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                                        child: Text('Songs from Song Lab', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg)),
                                      ),
                                      for (final s in songHits)
                                        ListTile(
                                          leading: ClipRRect(
                                            borderRadius: BorderRadius.circular(10),
                                            child: SizedBox(
                                              width: 44,
                                              height: 44,
                                              child: EnnvoMediaImage(source: s.coverUrl, fit: BoxFit.cover),
                                            ),
                                          ),
                                          title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w600)),
                                          subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 12)),
                                          trailing: IconButton(
                                            icon: const Icon(Icons.play_circle_fill_rounded, color: EnnvoColors.primaryBlue),
                                            onPressed: () => EnnvoAudioPlaybackService.instance.playUrl(s.previewUrl, ownerId: 'search_song_${s.id}'),
                                          ),
                                          onTap: () => Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => SongLabScreen(
                                                currentUser: widget.currentUser,
                                                initialSongId: s.id,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                    if (photoHits.isNotEmpty) ...[
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                                        child: Text('Photo Lab Picks', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg)),
                                      ),
                                      SizedBox(
                                        height: 124,
                                        child: ListView.separated(
                                          padding: const EdgeInsets.symmetric(horizontal: 14),
                                          scrollDirection: Axis.horizontal,
                                          itemCount: photoHits.length,
                                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                                          itemBuilder: (_, idx) {
                                            final p = photoHits[idx];
                                            return GestureDetector(
                                              onTap: () => Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) => PhotoLabScreen(currentUser: widget.currentUser),
                                                ),
                                              ),
                                              child: ClipRRect(
                                                borderRadius: BorderRadius.circular(14),
                                                child: SizedBox(
                                                  width: 96,
                                                  height: 124,
                                                  child: Stack(
                                                    fit: StackFit.expand,
                                                    children: [
                                                      EnnvoMediaImage(source: p.imageUrl, fit: BoxFit.cover),
                                                      if (p.isVideo)
                                                        const Align(
                                                          alignment: Alignment.topRight,
                                                          child: Padding(
                                                            padding: EdgeInsets.all(5),
                                                            child: Icon(Icons.play_circle_filled_rounded, color: Colors.white, size: 18),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                            if ((_selectedTab == 'All' || _selectedTab == 'Posts') && _cachedPhotos.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                                child: Text(
                                  'More from Photo Lab',
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14),
                                child: Builder(
                                  builder: (_) {
                                    final q = _queryCtrl.text.trim().toLowerCase();
                                    final items = q.isEmpty
                                        ? _cachedPhotos
                                        : _cachedPhotos
                                            .where((p) =>
                                                p.title.toLowerCase().contains(q) ||
                                                p.category.toLowerCase().contains(q))
                                            .toList();
                                    if (items.isEmpty) return const SizedBox.shrink();
                                    return Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            children: [
                                              for (var i = 0; i < items.length; i += 2)
                                                _buildSearchPhotoTile(items[i], tall: i % 4 == 0),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            children: [
                                              for (var i = 1; i < items.length; i += 2)
                                                _buildSearchPhotoTile(items[i], tall: i % 4 == 1),
                                            ],
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              if (_loadingMoreDiscover)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                                ),
                            ],
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildSearchPhotoTile(PhotoLabItem p, {required bool tall}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PhotoLabScreen(currentUser: widget.currentUser),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: tall ? 0.72 : 0.92,
            child: Stack(
              fit: StackFit.expand,
              children: [
                EnnvoMediaImage(source: p.imageUrl, fit: BoxFit.cover, memCacheWidth: 360),
                if (p.isVideo)
                  const Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.play_circle_filled_rounded, color: Colors.white, size: 20),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openPostDetailModal(ReelPost post) {
    final similarPosts = findSimilarDiscoveryPosts(post, _posts, limit: 12);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FeedPostFullScreenPage(
          post: post,
          currentUser: widget.currentUser,
          followingIds: _followingIds,
          onOpenProfile: widget.onOpenProfile,
          similarPosts: similarPosts,
          onHashtagTap: (tag) {
            _queryCtrl.text = tag.replaceFirst('#', '');
            setState(() => _selectedTab = 'All');
          },
        ),
      ),
    );
  }
}

class _UserDiscoveryRow extends StatelessWidget {
  final EnnvoUser user;
  final String subtitle;
  final bool following;
  final VoidCallback onTap;
  final VoidCallback onToggleFollow;

  const _UserDiscoveryRow({
    required this.user,
    required this.subtitle,
    required this.following,
    required this.onTap,
    required this.onToggleFollow,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    // Completely flat row directly on the Feed gradient (zero box, zero message icon)
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            EnnvoAvatar(
              imageUrl: user.avatar,
              fallbackName: user.name,
              radius: 22,
              showOnlineDot: true,
              isOnline: user.isOnline,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: fg),
                        ),
                      ),
                      EnnvoUserBadges(
                        isVerified: user.isVerified,
                        isCeo: user.isCeo,
                        isCreator: user.isCreator,
                        size: 14,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onToggleFollow,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                decoration: BoxDecoration(
                  color: following
                      ? (isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.06))
                      : EnnvoColors.primaryBlue,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  following ? 'Following' : 'Follow',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: following ? fg : Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerticalReelDiscoveryCard extends StatefulWidget {
  final ReelPost reel;
  final bool isFocused;
  final VoidCallback onTap;
  final VoidCallback onAuthorTap;

  const _VerticalReelDiscoveryCard({
    required this.reel,
    required this.isFocused,
    required this.onTap,
    required this.onAuthorTap,
  });

  @override
  State<_VerticalReelDiscoveryCard> createState() => _VerticalReelDiscoveryCardState();
}

class _VerticalReelDiscoveryCardState extends State<_VerticalReelDiscoveryCard> {
  VideoPlayerController? _ctrl;
  bool _ready = false;
  bool _muted = true;
  bool _manualPaused = false;

  @override
  void initState() {
    super.initState();
    if (widget.isFocused) {
      _initAndPlay();
    }
  }

  @override
  void didUpdateWidget(covariant _VerticalReelDiscoveryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isFocused && widget.isFocused) {
      _manualPaused = false;
      if (_ctrl == null) {
        _initAndPlay();
      } else if (_ready && !_ctrl!.value.isPlaying) {
        _ctrl!.play();
        if (mounted) setState(() {});
      }
    } else if (oldWidget.isFocused && !widget.isFocused) {
      if (_ready && _ctrl != null && _ctrl!.value.isPlaying) {
        _ctrl!.pause();
        if (mounted) setState(() {});
      }
    }
  }

  Future<void> _initAndPlay() async {
    final url = widget.reel.videoUrl.trim();
    if (url.isEmpty || _ctrl != null) return;
    final ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
    _ctrl = ctrl;
    try {
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(_muted ? 0 : 1);
      if (mounted) {
        setState(() => _ready = true);
        if (widget.isFocused && !_manualPaused) {
          await ctrl.play();
        }
      }
    } catch (_) {}
  }

  void _toggleManualPlay() {
    final ctrl = _ctrl;
    if (ctrl == null || !_ready) {
      widget.onTap();
      return;
    }
    setState(() {
      if (ctrl.value.isPlaying) {
        _manualPaused = true;
        ctrl.pause();
      } else {
        _manualPaused = false;
        ctrl.play();
      }
    });
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final reel = widget.reel;
    final thumb = reel.thumbnailUrl?.trim() ?? '';
    final isPlaying = _ready && _ctrl != null && _ctrl!.value.isPlaying;

    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: AspectRatio(
              aspectRatio: 9 / 14,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_ready && _ctrl != null && (widget.isFocused || isPlaying))
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: _ctrl!.value.size.width > 0 ? _ctrl!.value.size.width : 720,
                        height: _ctrl!.value.size.height > 0 ? _ctrl!.value.size.height : 1280,
                        child: VideoPlayer(_ctrl!),
                      ),
                    )
                  else if (thumb.isNotEmpty)
                    EnnvoMediaImage(
                      source: thumb,
                      fit: BoxFit.cover,
                      memCacheWidth: 480,
                      errorWidget: (_) => const ColoredBox(color: Color(0xFF0F172A)),
                    )
                  else
                    const ColoredBox(color: Color(0xFF0F172A)),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.5, 1.0],
                        colors: [
                          Colors.black.withValues(alpha: 0.14),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.58),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: GestureDetector(
                      onTap: _toggleManualPlay,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              size: 13,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              formatCompactCount(reel.viewsCount),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_ready && _ctrl != null)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: GestureDetector(
                        onTap: () {
                          setState(() => _muted = !_muted);
                          _ctrl?.setVolume(_muted ? 0 : 1);
                        },
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            color: Colors.white,
                            size: 15,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (reel.text.trim().isNotEmpty)
            Text(
              reel.text.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600, color: fg),
            ),
          const SizedBox(height: 3),
          GestureDetector(
            onTap: widget.onAuthorTap,
            child: Row(
              children: [
                EnnvoAvatar(
                  imageUrl: reel.authorAvatar,
                  fallbackName: reel.authorName,
                  radius: 9.5,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    reel.authorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ),
                EnnvoUserBadges(
                  isVerified: reel.authorVerified,
                  isCeo: reel.authorCeo,
                  isCreator: reel.authorCreator,
                  size: 11.5,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PinterestPostPinCard extends StatelessWidget {
  final ReelPost post;
  final bool tall;
  final VoidCallback onTap;

  const _PinterestPostPinCard({
    required this.post,
    required this.tall,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final aspect = post.mediaAspectRatio ?? (tall ? 0.74 : 0.96);

    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: AspectRatio(
                aspectRatio: aspect.clamp(0.65, 1.35),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    EnnvoMediaImage(
                      source: post.media.first,
                      fit: BoxFit.cover,
                      memCacheWidth: 480,
                    ),
                    if (post.media.length > 1)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.56),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '+${post.media.length - 1}',
                            style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (post.text.trim().isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                post.text.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w500, color: fg, height: 1.25),
              ),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                EnnvoAvatar(
                  imageUrl: post.authorAvatar,
                  fallbackName: post.authorName,
                  radius: 9.5,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    post.authorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ),
                Icon(Icons.favorite_rounded, size: 12, color: muted),
                const SizedBox(width: 2),
                Text(
                  formatCompactCount(post.likesCount),
                  style: TextStyle(fontSize: 10.5, color: muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
