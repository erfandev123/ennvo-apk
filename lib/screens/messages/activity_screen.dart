import 'dart:async';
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
import '../../widgets/feed_post_card.dart';
import '../profile/profile_screen.dart';
import '../reels/comments_sheet.dart';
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
  StreamSubscription<List<EnnvoActivityNotification>>? _notifSub;
  StreamSubscription<Set<String>>? _followingSub;

  List<EnnvoActivityNotification> _notifications = const [];
  List<EnnvoUser> _directory = const [];
  Set<String> _followingIds = const {};
  Set<String> _followerIds = const {};
  bool _loading = true;
  int _mode = 0; // 0 = Activity, 1 = Follow

  @override
  void initState() {
    super.initState();
    ChatService.instance.markAllNotificationsRead(widget.currentUser.uid);
    _notifSub = ChatService.instance
        .subscribeNotifications(widget.currentUser.uid)
        .listen((items) {
      if (mounted) {
        setState(() {
          _notifications = items;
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

  Future<void> _loadDirectory() async {
    final cached = SearchService.instance.cachedUsers;
    if (cached.isNotEmpty && mounted) {
      setState(() {
        _directory = cached.where((u) => u.uid != widget.currentUser.uid).toList();
      });
    }
    final res = await Future.wait([
      SearchService.instance.fetchUsersDirectory(limitCount: 80),
      UserService.instance.fetchFollowerIds(widget.currentUser.uid),
    ]);
    final all = res[0] as List<EnnvoUser>;
    final followers = res[1] as Set<String>;
    UserService.instance.seedUsers(all);
    if (!mounted) return;
    setState(() {
      _directory = all.where((u) => u.uid != widget.currentUser.uid).toList();
      _followerIds = followers;
    });
  }

  @override
  void dispose() {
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

    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? EnnvoColors.darkCanvas : EnnvoColors.lightCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: DraggableScrollableSheet(
          initialChildSize: 0.86,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          expand: false,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.only(top: 10, bottom: 28),
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              FeedPostCard(
                post: post,
                currentUser: widget.currentUser,
                isFollowingAuthor: _followingIds.contains(post.authorId),
                followingIds: _followingIds,
                onOpenProfile: (u) {
                  Navigator.of(sheetCtx).pop();
                  _openUser(u);
                },
              ),
            ],
          ),
        ),
      ),
    );

    if (isCommentTarget) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => ReelCommentsSheet(
            reel: post,
            currentUser: widget.currentUser,
            onCommentAdded: () {},
            onOpenProfile: _openUser,
            highlightCommentId: highlightCid,
            highlightParentId: item.parentId,
          ),
        );
      });
    }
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
        final followItems = _notifications
            .where((n) => n.type.toLowerCase() == 'follow')
            .toList();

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
                else if (_mode == 0)
                  _notifications.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.notifications_none_rounded, size: 46, color: muted.withValues(alpha: 0.45)),
                              const SizedBox(height: 10),
                              Text('No activity alerts yet', style: TextStyle(color: muted, fontSize: 15)),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
                          itemCount: _notifications.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: divider),
                          itemBuilder: (_, idx) {
                            final item = _notifications[idx];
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
                                padding: const EdgeInsets.symmetric(vertical: 11),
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
                                    const SizedBox(width: 13),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          RichText(
                                            text: TextSpan(
                                              style: TextStyle(fontSize: 13.8, color: fg, height: 1.35),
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
                                            const SizedBox(height: 3),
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
                                          const SizedBox(height: 3),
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
                        )
                else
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
                      for (final rawUser in _directory)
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

                // Bottom Floating Toggle: Activity | Follow
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.of(context).padding.bottom + 18,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF141B2D).withValues(alpha: 0.94)
                        : Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: divider),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.12),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final tab in [(0, 'Activity'), (1, 'Follow')])
                        GestureDetector(
                          onTap: () => setState(() => _mode = tab.$1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                            decoration: BoxDecoration(
                              color: _mode == tab.$1 ? EnnvoColors.primaryBlue : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              tab.$2,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: _mode == tab.$1 ? Colors.white : muted,
                              ),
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
      ),
        );
      },
    );
  }
}
