import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/ennvo_user.dart';
import '../../services/chat_service.dart';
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
import '../../widgets/feed_post_full_screen.dart';
import '../profile/profile_screen.dart';
import '../reels/reels_screen.dart';

class ActivityScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ValueChanged<EnnvoUser>? onOpenProfile;

  const ActivityScreen({
    super.key,
    required this.currentUser,
    this.onOpenProfile,
  });

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final PageController _pageCtrl = PageController();
  StreamSubscription<List<EnnvoActivityNotification>>? _notifSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<EnnvoActivityNotification> _notifications = const [];
  List<EnnvoUser> _directory = const [];
  Set<String> _followingIds = const {};
  Set<String> _followerIds = const {};
  bool _loading = true;
  int _mode = 0; // 0 = Activity, 1 = Follow
  double _pageOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _pageCtrl.addListener(_onPageScroll);
    ChatService.instance.markAllNotificationsRead(widget.currentUser.uid);
    _notifSub = ChatService.instance
        .subscribeNotifications(widget.currentUser.uid)
        .listen((items) {
      final pure = items.where((n) => isPureActivityNotificationType(n.type)).toList();
      if (pure.isNotEmpty) {
        ChatService.instance.markActivityIdsCleared(pure.map((e) => e.id));
      }
      if (mounted) {
        setState(() {
          _notifications = pure;
          _loading = false;
        });
      }
    });
    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (mounted) setState(() => _followingIds = ids);
    });
    _loadDirectory();
  }

  void _onPageScroll() {
    if (!_pageCtrl.hasClients) return;
    final p = _pageCtrl.page;
    if (p != null && (p - _pageOffset).abs() > 0.002 && mounted) {
      setState(() => _pageOffset = p.clamp(0.0, 1.0));
    }
  }

  void _switchMode(int nextMode) {
    final target = nextMode.clamp(0, 1);
    if (target == _mode && (_pageOffset - target).abs() < 0.02) return;
    setState(() => _mode = target);
    if (_pageCtrl.hasClients) {
      _pageCtrl.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _loadDirectory() async {
    final isDemoViewer = widget.currentUser.isDemo;
    bool isVisibleUser(EnnvoUser u) {
      if (u.uid == widget.currentUser.uid || u.isDeactivated) return false;
      if (!isDemoViewer && (u.isDemo || u.uid.startsWith('demo-'))) return false;
      if (isUserBlockedBetween(widget.currentUser, u)) return false;
      return true;
    }

    final cached = SearchService.instance.cachedUsersForViewer(allowDemoFallback: isDemoViewer);
    if (cached.isNotEmpty && mounted) {
      setState(() {
        _directory = cached.where(isVisibleUser).toList();
      });
    }
    final res = await Future.wait([
      SearchService.instance.fetchUsersDirectory(limitCount: 80, allowDemoFallback: isDemoViewer),
      UserService.instance.fetchFollowerIds(widget.currentUser.uid),
    ]);
    final all = res[0] as List<EnnvoUser>;
    final followers = res[1] as Set<String>;
    UserService.instance.seedUsers(all);
    if (!mounted) return;
    setState(() {
      _directory = all.where(isVisibleUser).toList();
      _followerIds = followers;
    });
  }

  @override
  void dispose() {
    _pageCtrl.removeListener(_onPageScroll);
    _pageCtrl.dispose();
    _notifSub?.cancel();
    _followingSub?.cancel();
    super.dispose();
  }

  void _openUser(EnnvoUser u) {
    final resolved = UserService.instance.resolveLiveUser(u.uid, fallback: u) ?? u;
    if (widget.onOpenProfile != null) {
      widget.onOpenProfile!(resolved);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          currentUser: widget.currentUser,
          targetUser: resolved,
        ),
      ),
    );
  }

  Future<void> _openTargetPost(EnnvoActivityNotification item) async {
    final pid = item.postId ?? '';
    final actor = UserService.instance.resolveLiveUser(
          item.actorId,
          fallback: EnnvoUser(
            uid: item.actorId,
            name: item.actorName,
            username: sanitizeUsername(item.actorName),
            email: '',
            avatar: item.actorAvatar,
          ),
        ) ??
        EnnvoUser(
          uid: item.actorId,
          name: item.actorName,
          username: sanitizeUsername(item.actorName),
          email: '',
          avatar: item.actorAvatar,
        );

    if (pid.isEmpty) {
      _openUser(actor);
      return;
    }
    final post = await ReelsService.instance.fetchPostById(pid);
    if (!mounted) return;
    if (post == null) {
      _openUser(actor);
      return;
    }

    final t = item.type.toLowerCase();
    final tt = item.targetType.toLowerCase();
    final isCommentTarget = t.contains('comment') ||
        t.contains('reply') && !t.contains('repost') ||
        tt.contains('comment') ||
        (item.commentId != null && item.commentId!.isNotEmpty);
    final isRepostTarget = t.contains('repost') || tt.contains('repost');
    final highlightCid = (item.commentId != null && item.commentId!.isNotEmpty)
        ? item.commentId
        : (isCommentTarget && (item.targetId ?? '').isNotEmpty ? item.targetId : null);

    if (post.type == 'reel') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReelsScreen(
            currentUser: widget.currentUser,
            initialReels: [post],
            showBackButton: true,
            onOpenProfile: _openUser,
            openCommentsOnLaunch: isCommentTarget,
            highlightCommentId: highlightCid,
            highlightParentId: item.parentId,
            openRepostSheetOnLaunch: isRepostTarget,
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FeedPostFullScreenPage(
          post: post,
          currentUser: widget.currentUser,
          followingIds: _followingIds,
          onOpenProfile: _openUser,
          autoOpenComments: isCommentTarget,
          highlightCommentId: highlightCid,
          highlightParentId: item.parentId,
        ),
      ),
    );
  }

  void _toggleFollow(EnnvoUser target) {
    final prev = _followingIds.contains(target.uid);
    setState(() {
      final next = Set<String>.from(_followingIds);
      if (prev) {
        next.remove(target.uid);
      } else {
        next.add(target.uid);
      }
      _followingIds = next;
    });
    ReelsService.instance.toggleFollow(
      currentUser: widget.currentUser,
      targetUserId: target.uid,
      targetName: target.name,
      targetAvatar: target.avatar,
      currentlyFollowing: prev,
    );
  }

  ({IconData icon, Color color}) _badgeStyle(String type) {
    final t = type.toLowerCase();
    if (t.contains('like')) {
      return (icon: Icons.favorite_rounded, color: const Color(0xFFF43F5E));
    }
    if (t.contains('mention')) {
      return (icon: Icons.alternate_email_rounded, color: const Color(0xFF8B5CF6));
    }
    if (t.contains('repost')) {
      return (icon: Icons.repeat_rounded, color: const Color(0xFF10B981));
    }
    if (t.contains('save') || t.contains('favorite')) {
      return (icon: Icons.bookmark_rounded, color: EnnvoColors.goldBookmark);
    }
    if (t.contains('follow')) {
      return (icon: Icons.person_add_rounded, color: EnnvoColors.primaryBlue);
    }
    return (icon: Icons.chat_bubble_rounded, color: EnnvoColors.skyAccent);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final me = liveMap[widget.currentUser.uid] ?? widget.currentUser;
        final visibleNotifications = _notifications
            .where((n) =>
                isPureActivityNotificationType(n.type) &&
                !me.blockedUserIds.contains(n.actorId))
            .toList();
        final followItems = visibleNotifications
            .where((n) => n.type.toLowerCase() == 'follow')
            .toList();
        final visibleDirectory = _directory.where((raw) {
          final u = liveMap[raw.uid] ?? raw;
          if (u.isDeactivated) return false;
          if (!me.isDemo && (u.isDemo || u.uid.startsWith('demo-'))) return false;
          return !isUserBlockedBetween(me, u);
        }).toList();

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
          child: Scaffold(
            backgroundColor: bg,
            appBar: AppBar(
              backgroundColor: bg,
              elevation: 0,
              leading: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.arrow_back_rounded, color: fg),
              ),
              title: Text(
                _mode == 0 ? 'Activity' : 'Follow & Creators',
                style: TextStyle(fontSize: 18.5, fontWeight: FontWeight.w700, color: fg),
              ),
            ),
            body: Stack(
              children: [
                if (_loading)
                  const EnnvoConversationSkeletonList(count: 7)
                else
                  PageView(
                    controller: _pageCtrl,
                    onPageChanged: (idx) {
                      if (mounted) setState(() => _mode = idx);
                    },
                    children: [
                      visibleNotifications.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.notifications_none_rounded,
                                    size: 46,
                                    color: muted.withValues(alpha: 0.45),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'No activity alerts yet',
                                    style: TextStyle(color: muted, fontSize: 15),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
                              itemCount: visibleNotifications.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 1),
                              itemBuilder: (_, idx) {
                                final item = visibleNotifications[idx];
                                final liveActor = liveMap[item.actorId];
                                final actorName = liveActor?.name ?? item.actorName;
                                final actorAvatar = liveActor?.avatar ?? item.actorAvatar;
                                final badge = _badgeStyle(item.type);
                                final summary = formatActivityBody(
                                  type: item.type,
                                  targetType: item.targetType,
                                  content: item.content,
                                );
                                final showSnippet = item.content.trim().isNotEmpty &&
                                    item.content.trim().toLowerCase() != summary.toLowerCase() &&
                                    !item.content.trim().toLowerCase().startsWith('liked ') &&
                                    !item.content.trim().toLowerCase().startsWith('started ');

                                return InkWell(
                                  onTap: () => _openTargetPost(item),
                                  borderRadius: BorderRadius.circular(16),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8.5),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        GestureDetector(
                                          onTap: () => _openUser(
                                            liveActor ??
                                                EnnvoUser(
                                                  uid: item.actorId,
                                                  name: actorName,
                                                  username: sanitizeUsername(actorName),
                                                  email: '',
                                                  avatar: actorAvatar,
                                                ),
                                          ),
                                          child: Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              EnnvoAvatar(
                                                imageUrl: actorAvatar,
                                                fallbackName: actorName,
                                                radius: 23,
                                              ),
                                              Positioned(
                                                right: -3,
                                                bottom: -2,
                                                child: Container(
                                                  width: 20,
                                                  height: 20,
                                                  decoration: BoxDecoration(
                                                    color: badge.color,
                                                    shape: BoxShape.circle,
                                                    border: Border.all(color: bg, width: 2),
                                                  ),
                                                  child: Icon(badge.icon, color: Colors.white, size: 11),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              RichText(
                                                text: TextSpan(
                                                  style: TextStyle(fontSize: 13.8, color: fg, height: 1.32),
                                                  children: [
                                                    TextSpan(
                                                      text: actorName,
                                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                                    ),
                                                    TextSpan(text: ' $summary'),
                                                  ],
                                                ),
                                              ),
                                              if (showSnippet) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  '"${item.content.trim()}"',
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    color: muted,
                                                    fontStyle: FontStyle.italic,
                                                  ),
                                                ),
                                              ],
                                              const SizedBox(height: 2),
                                              Text(
                                                formatRelativeTime(item.createdAt),
                                                style: TextStyle(fontSize: 11.5, color: muted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        if (item.postMedia != null && item.postMedia!.isNotEmpty)
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(12),
                                            child: SizedBox(
                                              width: 46,
                                              height: 54,
                                              child: EnnvoMediaImage(
                                                source: item.postMedia!,
                                                fit: BoxFit.cover,
                                                memCacheWidth: 160,
                                              ),
                                            ),
                                          )
                                        else if (!item.isRead)
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFF43F5E),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                      ListView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
                        children: [
                          if (followItems.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                'Recent Followers',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg),
                              ),
                            ),
                            for (final item in followItems)
                              Builder(
                                builder: (_) {
                                  final liveActor = liveMap[item.actorId];
                                  final actorName = liveActor?.name ?? item.actorName;
                                  final actorAvatar = liveActor?.avatar ?? item.actorAvatar;
                                  final actorUser = liveActor ??
                                      EnnvoUser(
                                        uid: item.actorId,
                                        name: actorName,
                                        username: sanitizeUsername(actorName),
                                        email: '',
                                        avatar: actorAvatar,
                                      );
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    onTap: () => _openUser(actorUser),
                                    leading: EnnvoAvatar(
                                      imageUrl: actorAvatar,
                                      fallbackName: actorName,
                                      radius: 22,
                                    ),
                                    title: Text(actorName, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                                    subtitle: Text(
                                      'Started following you · ${formatRelativeTime(item.createdAt)}',
                                      style: TextStyle(fontSize: 12, color: muted),
                                    ),
                                    trailing: ElevatedButton(
                                      onPressed: () => _toggleFollow(actorUser),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: _followingIds.contains(item.actorId)
                                            ? (isDark ? Colors.white10 : const Color(0xFFF1F5F9))
                                            : EnnvoColors.primaryBlue,
                                        foregroundColor: _followingIds.contains(item.actorId) ? fg : Colors.white,
                                        elevation: 0,
                                        shape: const StadiumBorder(),
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                      ),
                                      child: Text(
                                        _followingIds.contains(item.actorId) ? 'Following' : 'Follow Back',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            const SizedBox(height: 14),
                          ],
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'Suggested Creators',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg),
                            ),
                          ),
                          for (final rawUser in visibleDirectory)
                            Builder(
                              builder: (_) {
                                final user = liveMap[rawUser.uid] ?? rawUser;
                                final isFollowing = _followingIds.contains(user.uid);
                                final followsMe = _followerIds.contains(user.uid);
                                final label = isFollowing
                                    ? 'Following'
                                    : (followsMe ? 'Follow Back' : 'Follow');
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(vertical: 2),
                                  leading: EnnvoAvatar(
                                    imageUrl: user.avatar,
                                    fallbackName: user.name,
                                    radius: 22,
                                    showOnlineDot: user.isOnline,
                                    isOnline: user.isOnline,
                                  ),
                                  title: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          user.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      EnnvoUserBadges(
                                        isVerified: user.isVerified,
                                        isCeo: user.isCeo,
                                        isCreator: user.isCreator,
                                        size: 14,
                                      ),
                                    ],
                                  ),
                                  subtitle: Text('@${user.username} · ${user.locationCity}', style: TextStyle(fontSize: 12, color: muted)),
                                  trailing: ElevatedButton(
                                    onPressed: () => _toggleFollow(user),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: isFollowing
                                          ? (isDark ? Colors.white10 : const Color(0xFFF1F5F9))
                                          : EnnvoColors.primaryBlue,
                                      foregroundColor: isFollowing ? fg : Colors.white,
                                      elevation: 0,
                                      shape: const StadiumBorder(),
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                    ),
                                    child: Text(
                                      label,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  onTap: () => _openUser(user),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ),

                // Draggable & Swipeable Frosted Glass Pill Toggle: Activity | Follow
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: MediaQuery.of(context).padding.bottom + 18,
                  child: Center(
                    child: GestureDetector(
                      onHorizontalDragUpdate: (details) {
                        final next = (_pageOffset + details.delta.dx / 112.0).clamp(0.0, 1.0);
                        setState(() => _pageOffset = next);
                        if (_pageCtrl.hasClients && _pageCtrl.position.hasPixels) {
                          final max = _pageCtrl.position.maxScrollExtent;
                          _pageCtrl.jumpTo((next * max).clamp(0.0, max));
                        }
                      },
                      onHorizontalDragEnd: (details) {
                        final velocity = details.primaryVelocity ?? 0.0;
                        final target = velocity > 160
                            ? 1
                            : (velocity < -160 ? 0 : (_pageOffset >= 0.5 ? 1 : 0));
                        _switchMode(target);
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                          child: Container(
                            width: 232,
                            height: 46,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF141B2D).withValues(alpha: 0.72)
                                  : Colors.white.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.14)
                                    : divider,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.11),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Align(
                                    alignment: Alignment(-1.0 + (_pageOffset.clamp(0.0, 1.0) * 2.0), 0.0),
                                    child: FractionallySizedBox(
                                      widthFactor: 0.5,
                                      heightFactor: 1.0,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: EnnvoColors.primaryBlue,
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Row(
                                  children: [
                                    for (final tab in [(0, 'Activity'), (1, 'Follow')])
                                      Expanded(
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _switchMode(tab.$1),
                                          child: Center(
                                            child: Text(
                                              tab.$2,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: (_pageOffset - tab.$1).abs() < 0.5
                                                    ? Colors.white
                                                    : muted,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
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
