import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../models/story_item.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../create/create_screen.dart';
import '../reels/comments_sheet.dart';
import '../reels/share_sheet.dart';
import 'story_viewer_screen.dart';

class FeedScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final VoidCallback onOpenSearch;
  final ValueChanged<EnnvoUser> onOpenProfile;

  const FeedScreen({
    super.key,
    required this.currentUser,
    required this.onOpenSearch,
    required this.onOpenProfile,
  });

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  StreamSubscription<List<ReelPost>>? _postsSub;
  StreamSubscription<List<StoryItem>>? _storiesSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<ReelPost> _posts = [];
  List<StoryItem> _stories = [];
  Set<String> _followingIds = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final cached = await FeedService.instance.loadCachedFeedPosts();
    if (mounted) {
      setState(() {
        _posts = cached;
        _stories = FeedService.fallbackStories;
        _loading = false;
      });
    }

    _postsSub = FeedService.instance.subscribeFeedPosts().listen((items) {
      if (!mounted) return;
      setState(() => _posts = items);
    });

    _storiesSub = FeedService.instance.subscribeStories().listen((items) {
      if (!mounted) return;
      setState(() => _stories = items);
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
    _postsSub?.cancel();
    _storiesSub?.cancel();
    _followingSub?.cancel();
    super.dispose();
  }

  void _openCreate(String mode) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateContentSheet(currentUser: widget.currentUser, initialMode: mode),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : EnnvoColors.lightFeedBg;
    final headerBg = isDark ? EnnvoColors.darkNavBg : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: EnnvoColors.primaryBlue,
          onRefresh: () async {
            final fresh = await FeedService.instance.loadCachedFeedPosts();
            if (mounted) setState(() => _posts = fresh);
          },
          child: CustomScrollView(
            slivers: [
              // Sticky Web Ennvo Top App Header
              SliverAppBar(
                floating: true,
                snap: true,
                backgroundColor: headerBg,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                titleSpacing: 16,
                title: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.35)),
                      ),
                      child: ClipOval(
                        child: Image.asset(
                          'assets/images/ennvo_icon.png',
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const CircleAvatar(
                            backgroundColor: EnnvoColors.primaryBlue,
                            child: Text('E', style: TextStyle(color: Colors.white, fontSize: 14)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      'Ennvo',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.5,
                        color: fg,
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    onPressed: () => _openCreate('post'),
                    tooltip: 'Create Post',
                    icon: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.add_rounded, color: fg, size: 20),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: IconButton(
                      onPressed: widget.onOpenSearch,
                      tooltip: 'Search',
                      icon: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.search_rounded, color: fg, size: 19),
                      ),
                    ),
                  ),
                ],
              ),

              // Elongated Squircle Stories Strip (Web Home.tsx parity)
              SliverToBoxAdapter(
                child: Container(
                  color: headerBg,
                  padding: const EdgeInsets.only(top: 6, bottom: 14),
                  child: SizedBox(
                    height: 142,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      scrollDirection: Axis.horizontal,
                      itemCount: _stories.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, idx) {
                        if (idx == 0) {
                          return GestureDetector(
                            onTap: () => _openCreate('story'),
                            child: _AddStoryCard(currentUser: widget.currentUser, isDark: isDark),
                          );
                        }
                        final story = _stories[idx - 1];
                        return GestureDetector(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => StoryViewerScreen(
                                  stories: _stories,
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

              // Quick Create Composer Strip
              SliverToBoxAdapter(
                child: GestureDetector(
                  onTap: () => _openCreate('post'),
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: headerBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
                    ),
                    child: Row(
                      children: [
                        EnnvoAvatar(
                          imageUrl: widget.currentUser.avatar,
                          fallbackName: widget.currentUser.name,
                          radius: 18,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            "Share what's happening...",
                            style: TextStyle(color: muted, fontSize: 13.5),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                          decoration: BoxDecoration(
                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Post',
                            style: TextStyle(color: EnnvoColors.primaryBlue, fontSize: 12, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              if (_loading)
                const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator(color: EnnvoColors.primaryBlue)),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.only(top: 6, bottom: 90),
                  sliver: SliverList.builder(
                    itemCount: _posts.length,
                    itemBuilder: (context, idx) {
                      final post = _posts[idx];
                      return RepaintBoundary(
                        child: _FeedPostCard(
                          key: ValueKey(post.id),
                          post: post,
                          currentUser: widget.currentUser,
                          isFollowingAuthor: _followingIds.contains(post.authorId),
                          onOpenProfile: widget.onOpenProfile,
                          onDeleted: () {
                            setState(() => _posts = _posts.where((p) => p.id != post.id).toList());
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
    );
  }
}

class _AddStoryCard extends StatelessWidget {
  final EnnvoUser currentUser;
  final bool isDark;

  const _AddStoryCard({required this.currentUser, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 94,
      height: 142,
      decoration: BoxDecoration(
        color: isDark ? EnnvoColors.darkCard : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              children: [
                Expanded(
                  flex: 6,
                  child: CachedNetworkImage(
                    imageUrl: currentUser.avatar,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    memCacheWidth: 240,
                    errorWidget: (_, __, ___) => Container(color: EnnvoColors.softBlueWash),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Container(
                    color: isDark ? EnnvoColors.darkSurface : Colors.white,
                    alignment: Alignment.bottomCenter,
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Add Story',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: isDark ? Colors.white : EnnvoColors.lightTextPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: EnnvoColors.primaryBlue,
                    shape: BoxShape.circle,
                    border: Border.all(color: isDark ? EnnvoColors.darkSurface : Colors.white, width: 2.5),
                  ),
                  child: const Icon(Icons.add_rounded, color: Colors.white, size: 18),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StorySquircleCard extends StatelessWidget {
  final StoryItem story;
  const _StorySquircleCard({required this.story});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 94,
      height: 142,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.65), width: 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (story.mediaUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: story.mediaUrl,
                fit: BoxFit.cover,
                memCacheWidth: 260,
                errorWidget: (_, __, ___) => const ColoredBox(color: EnnvoColors.royalBlue),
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
                padding: const EdgeInsets.all(8),
                child: Text(
                  story.text,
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
                      Colors.black.withValues(alpha: 0.2),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.72),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: EnnvoAvatar(
                imageUrl: story.authorAvatar,
                fallbackName: story.authorName,
                radius: 14,
                ringColor: EnnvoColors.primaryBlue,
                ringWidth: 1.6,
              ),
            ),
            Positioned(
              left: 8,
              right: 8,
              bottom: 8,
              child: Text(
                story.authorName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedPostCard extends StatefulWidget {
  final ReelPost post;
  final EnnvoUser currentUser;
  final bool isFollowingAuthor;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final VoidCallback onDeleted;

  const _FeedPostCard({
    super.key,
    required this.post,
    required this.currentUser,
    required this.isFollowingAuthor,
    required this.onOpenProfile,
    required this.onDeleted,
  });

  @override
  State<_FeedPostCard> createState() => _FeedPostCardState();
}

class _FeedPostCardState extends State<_FeedPostCard> {
  bool _liked = false;
  bool _saved = false;
  bool _reposted = false;
  late bool _following;
  late int _likesCount;
  late int _commentsCount;
  late int _repostsCount;
  bool _showHeartBurst = false;

  @override
  void initState() {
    super.initState();
    _following = widget.isFollowingAuthor;
    _likesCount = widget.post.likesCount;
    _commentsCount = widget.post.commentsCount;
    _repostsCount = widget.post.repostsCount;
    _hydrateState();
  }

  Future<void> _hydrateState() async {
    final st = await ReelsService.instance.fetchReelUserState(
      reelId: widget.post.id,
      authorId: widget.post.authorId,
      userId: widget.currentUser.uid,
    );
    if (!mounted) return;
    setState(() {
      _liked = st.liked;
      _saved = st.saved;
      _reposted = st.reposted;
      _following = st.following || widget.isFollowingAuthor;
    });
  }

  void _toggleLike() {
    final wasLiked = _liked;
    final next = applyOptimisticToggle(currentActive: wasLiked, currentCount: _likesCount);
    setState(() {
      _liked = next.active;
      _likesCount = next.count;
    });
    ReelsService.instance.toggleLike(
      postId: widget.post.id,
      user: widget.currentUser,
      currentlyLiked: wasLiked,
    );
  }

  void _toggleSave() {
    final wasSaved = _saved;
    setState(() => _saved = !wasSaved);
    ReelsService.instance.toggleSave(
      postId: widget.post.id,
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
      postId: widget.post.id,
      user: widget.currentUser,
      currentlyReposted: wasReposted,
    );
  }

  void _toggleFollow() {
    final prev = _following;
    setState(() => _following = !prev);
    ReelsService.instance.toggleFollow(
      currentUser: widget.currentUser,
      targetUserId: widget.post.authorId,
      targetName: widget.post.authorName,
      targetAvatar: widget.post.authorAvatar,
      currentlyFollowing: prev,
    );
  }

  void _openProfile() {
    widget.onOpenProfile(
      EnnvoUser(
        uid: widget.post.authorId,
        name: widget.post.authorName,
        username: widget.post.authorUsername,
        email: '',
        avatar: widget.post.authorAvatar,
        isVerified: widget.post.authorVerified,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;
    final isOwn = widget.post.authorId == widget.currentUser.uid;
    final firstMedia = widget.post.media.isNotEmpty ? widget.post.media.first : '';
    final showPhoto = firstMedia.isNotEmpty && !isVideoUrl(firstMedia);
    final previewThumb = widget.post.thumbnailUrl ?? '';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              GestureDetector(
                onTap: _openProfile,
                child: EnnvoAvatar(
                  imageUrl: widget.post.authorAvatar,
                  fallbackName: widget.post.authorName,
                  radius: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: _openProfile,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.post.authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: fg),
                            ),
                          ),
                          if (widget.post.authorVerified) ...[
                            const SizedBox(width: 4),
                            const EnnvoVerifiedBadge(size: 15),
                          ],
                        ],
                      ),
                      Text(
                        '@${widget.post.authorUsername} · ${formatRelativeTime(widget.post.createdAt)}',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ),
              ),
              if (!isOwn && !_following)
                GestureDetector(
                  onTap: _toggleFollow,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Follow',
                      style: TextStyle(color: EnnvoColors.primaryBlue, fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ),
                ),
              if (isOwn)
                IconButton(
                  onPressed: () async {
                    await FeedService.instance.deletePost(postId: widget.post.id, user: widget.currentUser);
                    widget.onDeleted();
                  },
                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: muted),
                ),
            ],
          ),

          if (widget.post.text.trim().isNotEmpty) ...[
            const SizedBox(height: 11),
            Text(
              widget.post.text,
              style: TextStyle(fontSize: 14.5, color: fg, height: 1.42),
            ),
          ],

          if (showPhoto || previewThumb.isNotEmpty) ...[
            const SizedBox(height: 11),
            GestureDetector(
              onDoubleTap: () {
                setState(() => _showHeartBurst = true);
                Future.delayed(const Duration(milliseconds: 600), () {
                  if (mounted) setState(() => _showHeartBurst = false);
                });
                if (!_liked) _toggleLike();
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CachedNetworkImage(
                      imageUrl: showPhoto ? firstMedia : previewThumb,
                      width: double.infinity,
                      height: 240,
                      fit: BoxFit.cover,
                      memCacheWidth: 800,
                      errorWidget: (_, __, ___) => Container(
                        height: 180,
                        color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                        alignment: Alignment.center,
                        child: Icon(Icons.image_outlined, color: muted),
                      ),
                    ),
                    if (!showPhoto && widget.post.type == 'reel')
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
                      ),
                    if (_showHeartBurst)
                      const Icon(Icons.favorite_rounded, size: 78, color: EnnvoColors.primaryBlue),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),
          Divider(height: 1, color: divider),
          const SizedBox(height: 8),

          // Actions row matching PostItem.tsx
          Row(
            children: [
              _PostActionBtn(
                iconWidget: Icon(
                  _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  size: 20,
                  color: _liked ? EnnvoColors.primaryBlue : muted,
                ),
                label: formatCompactCount(_likesCount),
                active: _liked,
                muted: muted,
                onTap: _toggleLike,
              ),
              const SizedBox(width: 18),
              _PostActionBtn(
                iconWidget: EnnvoIonChatIcon(size: 19, color: muted),
                label: formatCompactCount(_commentsCount),
                muted: muted,
                onTap: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => ReelCommentsSheet(
                      reel: widget.post.copyWith(commentsCount: _commentsCount),
                      currentUser: widget.currentUser,
                      onCommentAdded: () => setState(() => _commentsCount += 1),
                      onOpenProfile: widget.onOpenProfile,
                    ),
                  );
                },
              ),
              const SizedBox(width: 18),
              _PostActionBtn(
                iconWidget: Icon(
                  Icons.repeat_rounded,
                  size: 20,
                  color: _reposted ? EnnvoColors.primaryBlue : muted,
                ),
                label: formatCompactCount(_repostsCount),
                active: _reposted,
                muted: muted,
                onTap: _toggleRepost,
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _toggleSave,
                icon: Icon(
                  _saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  size: 20,
                  color: _saved ? EnnvoColors.primaryBlue : muted,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => ReelShareSheet(
                      reel: widget.post,
                      currentUser: widget.currentUser,
                      isReposted: _reposted,
                      isSaved: _saved,
                      onToggleRepost: _toggleRepost,
                      onToggleSave: _toggleSave,
                      onNotInterested: () {},
                      onDelete: isOwn
                          ? () async {
                              await FeedService.instance.deletePost(postId: widget.post.id, user: widget.currentUser);
                              widget.onDeleted();
                            }
                          : null,
                    ),
                  );
                },
                icon: EnnvoIonShareIcon(size: 19, color: muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostActionBtn extends StatelessWidget {
  final Widget iconWidget;
  final String label;
  final bool active;
  final Color muted;
  final VoidCallback onTap;

  const _PostActionBtn({
    required this.iconWidget,
    required this.label,
    this.active = false,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          children: [
            iconWidget,
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: active ? EnnvoColors.primaryBlue : muted,
                fontWeight: active ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
