import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../models/story_item.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_skeletons.dart';
import '../../widgets/feed_post_card.dart';
import '../create/post_maker_screen.dart';
import '../create/reel_story_studio_screen.dart';
import '../search/search_screen.dart';
import 'story_viewer_screen.dart';

class FeedScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final VoidCallback onOpenSearch;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final VoidCallback? onOpenSettings;
  final ValueChanged<String>? onRequireAccount;

  const FeedScreen({
    super.key,
    required this.currentUser,
    required this.onOpenSearch,
    required this.onOpenProfile,
    this.onOpenSettings,
    this.onRequireAccount,
  });

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  StreamSubscription<List<ReelPost>>? _postsSub;
  StreamSubscription<List<StoryItem>>? _storiesSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<ReelPost> _posts = [];
  List<StoryItem> _stories = [];
  Set<String> _followingIds = {};
  Set<String> _hiddenIds = {};
  int _visibleCount = 8;
  bool _loading = true;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _init();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 480) {
      final totalVisible = _posts.where((p) => !_hiddenIds.contains(p.id) && p.privacy != 'private').length;
      if (_visibleCount < totalVisible) {
        setState(() {
          _visibleCount = (_visibleCount + 8).clamp(8, totalVisible);
        });
      }
    }
  }

  Future<void> _init() async {
    final cachedFuture = FeedService.instance.loadCachedFeedPosts();
    final hiddenFuture = ReelsService.instance.getNotInterestedIds();
    final cached = await cachedFuture;
    final hidden = await hiddenFuture;
    if (mounted) {
      setState(() {
        _posts = cached.where((p) => p.type != 'reel').toList();
        _hiddenIds = hidden;
        _stories = FeedService.fallbackStories;
        _loading = false;
      });
    }

    _postsSub = FeedService.instance.subscribeFeedPosts().listen((items) {
      if (!mounted) return;
      setState(() => _posts = items.where((p) => p.type != 'reel').toList());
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

  Future<void> _handleRefresh() async {
    HapticFeedback.lightImpact();
    if (mounted) setState(() => _refreshing = true);
    try {
      final fresh = await FeedService.instance.refreshFeedPosts();
      if (mounted) {
        setState(() {
          _posts = fresh.where((p) => p.type != 'reel').toList();
          _visibleCount = 8;
          _refreshing = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final allVisible = _posts
        .where((p) => !_hiddenIds.contains(p.id) && p.privacy != 'private')
        .toList();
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
                    leadingWidth: 58,
                    leading: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: IconButton(
                        onPressed: widget.onOpenSearch,
                        tooltip: 'Search',
                        icon: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.1)
                                : Colors.white.withValues(alpha: 0.72),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: EnnvoSearchIcon(size: 23, color: fg, bold: true),
                        ),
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
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: IconButton(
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
                            child: Icon(Icons.add_rounded, color: fg, size: 21),
                          ),
                        ),
                      ),
                    ],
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
                          itemCount: _stories.length + 1,
                          separatorBuilder: (_, __) => const SizedBox(width: 11),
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

                  if (_loading || (_refreshing && visiblePosts.isEmpty))
                    const SliverToBoxAdapter(
                      child: EnnvoFeedSkeletonList(count: 3),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.only(top: 2, bottom: 96),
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
                              key: ValueKey(post.id),
                              post: post,
                              currentUser: widget.currentUser,
                              isFollowingAuthor: _followingIds.contains(post.authorId),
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
          borderRadius: BorderRadius.circular(32),
          child: Container(
            width: 100,
            height: 152,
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
                      radius: 28,
                      ringColor: EnnvoColors.primaryBlue.withValues(alpha: 0.28),
                      ringWidth: 2,
                    ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: EnnvoColors.primaryBlue,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark ? EnnvoColors.darkSurface : Colors.white,
                            width: 2.2,
                          ),
                        ),
                        child: const Icon(Icons.add_rounded, color: Colors.white, size: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Add Story',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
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
        return ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: SizedBox(
            width: 100,
            height: 152,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (story.mediaUrl.isNotEmpty)
                  EnnvoMediaImage(
                    source: story.mediaUrl,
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
                          Colors.black.withValues(alpha: 0.14),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.68),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 9,
                  left: 9,
                  child: EnnvoAvatar(
                    imageUrl: authorAvatar,
                    fallbackName: authorName,
                    radius: 13.5,
                    ringColor: EnnvoColors.primaryBlue,
                    ringWidth: 1.6,
                  ),
                ),
                Positioned(
                  left: 9,
                  right: 9,
                  bottom: 9,
                  child: Text(
                    authorName,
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
      },
    );
  }
}
