import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/chat_service.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../services/search_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../messages/chat_screen.dart';

class SearchScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ValueChanged<EnnvoUser> onOpenProfile;

  const SearchScreen({
    super.key,
    required this.currentUser,
    required this.onOpenProfile,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const List<String> _tabs = ['All', 'People', 'Nearby', 'Posts', 'Reels'];
  static const List<String> _trendingTags = ['#ennvo', '#dhaka', '#music', '#tech', '#travel', '#vibes'];
  static const List<({String label, double? km})> _radii = [
    (label: 'All', km: null),
    (label: '5 km', km: 5.0),
    (label: '25 km', km: 25.0),
    (label: '100 km', km: 100.0),
  ];

  final TextEditingController _queryCtrl = TextEditingController();
  List<EnnvoUser> _users = [];
  List<ReelPost> _posts = [];
  Set<String> _followingIds = {};
  String _selectedTab = 'All';
  double? _radiusKm;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final usersFuture = SearchService.instance.fetchUsersDirectory();
    final postsFuture = SearchService.instance.fetchDiscoverPosts();
    final fetchedUsers = await usersFuture;
    final fetchedPosts = await postsFuture;
    if (!mounted) return;
    setState(() {
      _users = fetchedUsers;
      _posts = fetchedPosts.isNotEmpty
          ? fetchedPosts
          : [...FeedService.fallbackFeedPosts, ...ReelsService.fallbackShowcaseReels];
      _loading = false;
    });

    ReelsService.instance.subscribeFollowingIds(widget.currentUser.uid).listen((ids) {
      if (mounted) setState(() => _followingIds = ids);
    });
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _startChat(EnnvoUser other) async {
    final conv = await ChatService.instance.getOrCreateDirectConversation(
      currentUser: widget.currentUser,
      otherUser: other,
    );
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUser: widget.currentUser,
          conversation: conv,
          onOpenProfile: widget.onOpenProfile,
        ),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : EnnvoColors.lightFeedBg;
    final surface = isDark ? EnnvoColors.darkSurface : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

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
    final filteredPosts = filterPostsByQuery(_posts, query);
    final onlyReels = filteredPosts.where((p) => p.type == 'reel').toList();
    final onlyFeed = filteredPosts.where((p) => p.type != 'reel').toList();

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 14),
          child: TextField(
            controller: _queryCtrl,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontSize: 14.5, color: fg),
            decoration: InputDecoration(
              hintText: 'Search people, nearby, posts, reels...',
              hintStyle: TextStyle(color: muted, fontSize: 13.5),
              prefixIcon: Icon(Icons.search_rounded, size: 20, color: muted),
              suffixIcon: query.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _queryCtrl.clear();
                        setState(() {});
                      },
                      icon: Icon(Icons.close_rounded, size: 18, color: muted),
                    )
                  : null,
              filled: true,
              fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Tabs + Trending hashtags
          Container(
            color: surface,
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            child: Column(
              children: [
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    scrollDirection: Axis.horizontal,
                    itemCount: _tabs.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final tab = _tabs[idx];
                      final active = _selectedTab == tab;
                      return GestureDetector(
                        onTap: () => setState(() => _selectedTab = tab),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: active
                                ? EnnvoColors.primaryBlue
                                : (isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            tab,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: active ? Colors.white : fg,
                              fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 26,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    scrollDirection: Axis.horizontal,
                    itemCount: _trendingTags.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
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
              ],
            ),
          ),

          if (_selectedTab == 'Nearby')
            Container(
              color: surface,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Row(
                children: [
                  const Icon(Icons.location_on_outlined, size: 15, color: EnnvoColors.primaryBlue),
                  const SizedBox(width: 5),
                  Text(
                    widget.currentUser.locationCity,
                    style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 28,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _radii.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, idx) {
                          final r = _radii[idx];
                          final active = _radiusKm == r.km;
                          return GestureDetector(
                            onTap: () => setState(() => _radiusKm = r.km),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: active
                                    ? EnnvoColors.primaryBlue.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: active ? EnnvoColors.primaryBlue : divider,
                                ),
                              ),
                              child: Text(
                                r.label,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: active ? EnnvoColors.primaryBlue : muted,
                                ),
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
                ? const Center(child: CircularProgressIndicator(color: EnnvoColors.primaryBlue))
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      if (_selectedTab == 'Nearby') ...[
                        if (nearbyMatches.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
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
                              onMessage: () => _startChat(m.user),
                            ),
                          ),
                      ] else ...[
                        if ((_selectedTab == 'All' || _selectedTab == 'People') && filteredUsers.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                            child: Text(
                              'Creators & Friends',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: muted),
                            ),
                          ),
                          ...filteredUsers.take(_selectedTab == 'People' ? 40 : 6).map(
                                (u) => _UserDiscoveryRow(
                                  user: u,
                                  subtitle: '@${u.username} · ${u.locationCity}',
                                  following: _followingIds.contains(u.uid),
                                  onTap: () => widget.onOpenProfile(u),
                                  onToggleFollow: () => _toggleFollow(u),
                                  onMessage: () => _startChat(u),
                                ),
                              ),
                          const SizedBox(height: 12),
                        ],
                        if ((_selectedTab == 'All' || _selectedTab == 'Reels') && onlyReels.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                            child: Text(
                              'Reels',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: muted),
                            ),
                          ),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 8,
                              mainAxisSpacing: 8,
                              childAspectRatio: 0.72,
                            ),
                            itemCount: onlyReels.length,
                            itemBuilder: (_, idx) {
                              final r = onlyReels[idx];
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (r.thumbnailUrl != null && r.thumbnailUrl!.isNotEmpty)
                                      CachedNetworkImage(
                                        imageUrl: r.thumbnailUrl!,
                                        fit: BoxFit.cover,
                                        memCacheWidth: 420,
                                        errorWidget: (_, __, ___) => const ColoredBox(color: Color(0xFF0F172A)),
                                      )
                                    else
                                      const ColoredBox(color: Color(0xFF0F172A)),
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.72)],
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 10,
                                      right: 10,
                                      bottom: 10,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            r.authorName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
                                          ),
                                          Text(
                                            r.text,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Positioned(
                                      top: 8,
                                      right: 8,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.45),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.play_arrow_rounded, size: 13, color: Colors.white),
                                            Text(
                                              formatCompactCount(r.viewsCount),
                                              style: const TextStyle(color: Colors.white, fontSize: 10.5),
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
                          const SizedBox(height: 14),
                        ],
                        if ((_selectedTab == 'All' || _selectedTab == 'Posts') && onlyFeed.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                            child: Text(
                              'Posts',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: muted),
                            ),
                          ),
                          ...onlyFeed.map(
                            (p) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: surface,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: divider),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  EnnvoAvatar(imageUrl: p.authorAvatar, fallbackName: p.authorName, radius: 18),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.authorName,
                                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: fg),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          p.text,
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 13, color: fg.withValues(alpha: 0.88)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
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
    );
  }
}

class _UserDiscoveryRow extends StatelessWidget {
  final EnnvoUser user;
  final String subtitle;
  final bool following;
  final VoidCallback onTap;
  final VoidCallback onToggleFollow;
  final VoidCallback onMessage;

  const _UserDiscoveryRow({
    required this.user,
    required this.subtitle,
    required this.following,
    required this.onTap,
    required this.onToggleFollow,
    required this.onMessage,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? EnnvoColors.darkSurface : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: divider),
        ),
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
                      if (user.isVerified) ...[
                        const SizedBox(width: 4),
                        const EnnvoVerifiedBadge(size: 14),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ),
            IconButton(
              onPressed: onMessage,
              icon: const Icon(Icons.send_rounded, size: 18, color: EnnvoColors.primaryBlue),
              tooltip: 'Message',
            ),
            GestureDetector(
              onTap: onToggleFollow,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: following ? (isDark ? Colors.white10 : const Color(0xFFF1F5F9)) : EnnvoColors.primaryBlue,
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
