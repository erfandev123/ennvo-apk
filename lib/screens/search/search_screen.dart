import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../services/search_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_skeletons.dart';
import '../../widgets/feed_post_card.dart';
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
  StreamSubscription<Set<String>>? _followingSub;
  List<EnnvoUser> _users = [];
  List<ReelPost> _posts = [];
  Set<String> _followingIds = {};
  String _selectedTab = 'All';
  double? _radiusKm;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery != null && widget.initialQuery!.trim().isNotEmpty) {
      _queryCtrl.text = widget.initialQuery!.trim();
    }
    if (widget.initialTab != null && _tabs.contains(widget.initialTab)) {
      _selectedTab = widget.initialTab!;
    }
    final warmUsers = SearchService.instance.cachedUsers;
    if (warmUsers.isNotEmpty) {
      _users = warmUsers;
    }
    _load();
  }

  Future<void> _load() async {
    List<EnnvoUser> fetchedUsers = _users;
    List<ReelPost> fetchedPosts = const [];
    try {
      final results = await Future.wait([
        SearchService.instance.fetchUsersDirectory(),
        SearchService.instance.fetchDiscoverPosts(),
      ]).timeout(const Duration(seconds: 5));
      fetchedUsers = results[0] as List<EnnvoUser>;
      fetchedPosts = results[1] as List<ReelPost>;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      if (fetchedUsers.isNotEmpty) _users = fetchedUsers;
      _posts = fetchedPosts.isNotEmpty
          ? fetchedPosts
          : [...FeedService.fallbackFeedPosts, ...ReelsService.fallbackShowcaseReels];
      _loading = false;
    });

    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (mounted) setState(() => _followingIds = ids);
    });
  }

  @override
  void dispose() {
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
    final filteredUsers = filterUsersByQuery(_users, query, excludeUid: widget.currentUser.uid);
    final myLat = widget.currentUser.locationLat ?? 23.8103;
    final myLng = widget.currentUser.locationLng ?? 90.4125;
    final nearbyMatches = rankNearbyUsers(
      users: _users,
      currentUid: widget.currentUser.uid,
      myLat: myLat,
      myLng: myLng,
      maxRadiusKm: _radiusKm,
      query: query,
    );
    final filteredPosts = rankSearchDiscoveryResults(_posts, query);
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
                        padding: const EdgeInsets.only(top: 6, bottom: 96),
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
                                  'Reels & Videos',
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg),
                                ),
                              ),
                              for (var idx = 0; idx < (_selectedTab == 'All' ? onlyReels.take(4).length : onlyReels.length); idx++)
                                _YouTubeReelDiscoveryCard(
                                  reel: onlyReels[idx],
                                  onTap: () => _openReelViewer(onlyReels, idx),
                                  onAuthorTap: () => widget.onOpenProfile(
                                    EnnvoUser(
                                      uid: onlyReels[idx].authorId,
                                      name: onlyReels[idx].authorName,
                                      username: onlyReels[idx].authorUsername,
                                      email: '',
                                      avatar: onlyReels[idx].authorAvatar,
                                      isVerified: onlyReels[idx].authorVerified,
                                      isCeo: onlyReels[idx].authorCeo,
                                      isCreator: onlyReels[idx].authorCreator,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 10),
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
                                  child: FeedPostCard(
                                    key: ValueKey('search_${p.id}'),
                                    post: p,
                                    currentUser: widget.currentUser,
                                    isFollowingAuthor: _followingIds.contains(p.authorId),
                                    onOpenProfile: widget.onOpenProfile,
                                  ),
                                ),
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

  void _openPostDetailModal(ReelPost post) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? const [Color(0xFF0E1A30), EnnvoColors.darkCanvas]
                : const [Color(0xFFEFF6FF), Colors.white],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white24 : Colors.black26),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: FeedPostCard(
                    post: post,
                    currentUser: widget.currentUser,
                    isFollowingAuthor: _followingIds.contains(post.authorId),
                    onOpenProfile: (u) {
                      Navigator.of(ctx).pop();
                      widget.onOpenProfile(u);
                    },
                    onHashtagTap: (tag) {
                      Navigator.of(ctx).pop();
                      _queryCtrl.text = tag.replaceFirst('#', '');
                      setState(() => _selectedTab = 'All');
                    },
                  ),
                ),
              ),
            ],
          ),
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

class _YouTubeReelDiscoveryCard extends StatelessWidget {
  final ReelPost reel;
  final VoidCallback onTap;
  final VoidCallback onAuthorTap;

  const _YouTubeReelDiscoveryCard({
    required this.reel,
    required this.onTap,
    required this.onAuthorTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final thumb = reel.thumbnailUrl?.trim() ?? '';
    final cat = (reel.category ?? '').trim();

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumb.isNotEmpty)
                      EnnvoMediaImage(
                        source: thumb,
                        fit: BoxFit.cover,
                        memCacheWidth: 720,
                        errorWidget: (_) => const ColoredBox(color: Color(0xFF0F172A)),
                      )
                    else
                      const ColoredBox(color: Color(0xFF0F172A)),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.42)],
                        ),
                      ),
                    ),
                    Center(
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.46),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                        ),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: EnnvoColors.primaryBlue.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_arrow_rounded, size: 13, color: Colors.white),
                            SizedBox(width: 3),
                            Text('Reel', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${formatCompactCount(reel.viewsCount)} views',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: onAuthorTap,
                  child: EnnvoAvatar(
                    imageUrl: reel.authorAvatar,
                    fallbackName: reel.authorName,
                    radius: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reel.text.trim().isNotEmpty ? reel.text.trim() : '${reel.authorName} · ${reel.songTitle}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.2, fontWeight: FontWeight.w600, color: fg, height: 1.25),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '${reel.authorName} · @${reel.authorUsername}${cat.isNotEmpty ? ' · $cat' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ),
                          EnnvoUserBadges(
                            isVerified: reel.authorVerified,
                            isCeo: reel.authorCeo,
                            isCreator: reel.authorCreator,
                            size: 12.5,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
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
