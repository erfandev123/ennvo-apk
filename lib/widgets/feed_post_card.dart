import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../screens/reels/comments_sheet.dart';
import '../screens/reels/share_sheet.dart';
import '../services/feed_service.dart';
import '../services/reels_service.dart';
import '../theme/ennvo_theme.dart';
import '../utils/ennvo_formatters.dart';
import 'ennvo_avatar.dart';
import 'ennvo_icons.dart';

class FeedPostCard extends StatefulWidget {
  final ReelPost post;
  final EnnvoUser currentUser;
  final bool isFollowingAuthor;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final ValueChanged<String>? onRequireAccount;
  final VoidCallback? onDeleted;

  const FeedPostCard({
    super.key,
    required this.post,
    required this.currentUser,
    required this.isFollowingAuthor,
    required this.onOpenProfile,
    this.onRequireAccount,
    this.onDeleted,
  });

  @override
  State<FeedPostCard> createState() => _FeedPostCardState();
}

class _FeedPostCardState extends State<FeedPostCard> {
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

  bool _ensureSignedIn(String label) {
    if (widget.currentUser.isDemo) {
      if (widget.onRequireAccount != null) {
        widget.onRequireAccount!(label);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Create an account to $label'), behavior: SnackBarBehavior.floating),
        );
      }
      return false;
    }
    return true;
  }

  void _toggleLike() {
    if (!_ensureSignedIn('like posts')) return;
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
    if (!_ensureSignedIn('save posts')) return;
    final wasSaved = _saved;
    setState(() => _saved = !wasSaved);
    ReelsService.instance.toggleSave(
      postId: widget.post.id,
      user: widget.currentUser,
      currentlySaved: wasSaved,
    );
  }

  void _toggleRepost() {
    if (!_ensureSignedIn('repost posts')) return;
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
    if (!_ensureSignedIn('follow creators')) return;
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
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final isOwn = widget.post.authorId == widget.currentUser.uid;
    final firstMedia = widget.post.media.isNotEmpty ? widget.post.media.first : '';
    final showPhoto = firstMedia.isNotEmpty && !isVideoUrl(firstMedia);

    // Pure flat post directly on the Feed/Search canvas with zero box or bottom border
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: fg),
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
              if (isOwn && widget.onDeleted != null)
                IconButton(
                  onPressed: () async {
                    await FeedService.instance.deletePost(postId: widget.post.id, user: widget.currentUser);
                    widget.onDeleted?.call();
                  },
                  icon: EnnvoDeleteIcon(size: 19, color: muted),
                ),
            ],
          ),

          if (widget.post.text.trim().isNotEmpty) ...[
            const SizedBox(height: 11),
            Text(
              widget.post.text,
              style: TextStyle(fontSize: 14.5, color: fg, height: 1.44),
            ),
          ],

          if (showPhoto) ...[
            const SizedBox(height: 11),
            GestureDetector(
              onDoubleTap: () {
                if (!_ensureSignedIn('like posts')) return;
                setState(() => _showHeartBurst = true);
                Future.delayed(const Duration(milliseconds: 600), () {
                  if (mounted) setState(() => _showHeartBurst = false);
                });
                if (!_liked) _toggleLike();
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CachedNetworkImage(
                      imageUrl: firstMedia,
                      width: double.infinity,
                      height: 256,
                      fit: BoxFit.cover,
                      memCacheWidth: 800,
                      errorWidget: (_, __, ___) => Container(
                        height: 180,
                        color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                        alignment: Alignment.center,
                        child: Icon(Icons.image_outlined, color: muted),
                      ),
                    ),
                    if (_showHeartBurst)
                      const EnnvoHeartIcon(size: 74, color: EnnvoColors.primaryBlue, filled: true),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),

          Row(
            children: [
              _PostActionBtn(
                iconWidget: EnnvoHeartIcon(
                  size: 20,
                  color: _liked ? EnnvoColors.primaryBlue : muted,
                  filled: _liked,
                ),
                label: formatCompactCount(_likesCount),
                active: _liked,
                muted: muted,
                onTap: _toggleLike,
              ),
              const SizedBox(width: 20),
              _PostActionBtn(
                iconWidget: Icon(
                  Icons.repeat_rounded,
                  size: 21,
                  color: _reposted ? EnnvoColors.primaryBlue : muted,
                ),
                label: formatCompactCount(_repostsCount),
                active: _reposted,
                muted: muted,
                onTap: _toggleRepost,
              ),
              const SizedBox(width: 20),
              _PostActionBtn(
                iconWidget: EnnvoIonChatIcon(size: 20, color: muted),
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
                      onRequireAccount: widget.onRequireAccount,
                    ),
                  );
                },
              ),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  if (!_ensureSignedIn('share posts')) return;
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
                      onDelete: isOwn && widget.onDeleted != null
                          ? () async {
                              await FeedService.instance.deletePost(postId: widget.post.id, user: widget.currentUser);
                              widget.onDeleted?.call();
                            }
                          : null,
                    ),
                  );
                },
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: EnnvoIonShareIcon(size: 20, color: muted),
                ),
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
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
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
