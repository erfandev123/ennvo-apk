import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../screens/reels/comments_sheet.dart';
import '../screens/reels/reels_screen.dart';
import '../theme/ennvo_theme.dart';
import '../utils/ennvo_formatters.dart';
import 'ennvo_avatar.dart';
import 'ennvo_media_image.dart';
import 'feed_post_card.dart';

/// Full-screen post viewer opened from Search or Activity notifications.
/// Displays the focused post card, optionally auto-opens highlighted comments,
/// and surfaces related visual posts in a clean grid below.
class FeedPostFullScreenPage extends StatefulWidget {
  final ReelPost post;
  final EnnvoUser currentUser;
  final Set<String> followingIds;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final List<ReelPost> similarPosts;
  final bool autoOpenComments;
  final String? highlightCommentId;
  final String? highlightParentId;
  final ValueChanged<String>? onHashtagTap;

  const FeedPostFullScreenPage({
    super.key,
    required this.post,
    required this.currentUser,
    this.followingIds = const {},
    required this.onOpenProfile,
    this.similarPosts = const [],
    this.autoOpenComments = false,
    this.highlightCommentId,
    this.highlightParentId,
    this.onHashtagTap,
  });

  @override
  State<FeedPostFullScreenPage> createState() => _FeedPostFullScreenPageState();
}

class _FeedPostFullScreenPageState extends State<FeedPostFullScreenPage> {
  late ReelPost _post;
  bool _openedInitialComments = false;

  @override
  void initState() {
    super.initState();
    _post = widget.post;
    if (widget.autoOpenComments) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _openedInitialComments) return;
        _openedInitialComments = true;
        _openCommentsSheet();
      });
    }
  }

  void _openCommentsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReelCommentsSheet(
        reel: _post,
        currentUser: widget.currentUser,
        highlightCommentId: widget.highlightCommentId,
        highlightParentId: widget.highlightParentId,
        onCommentAdded: () {
          if (mounted) {
            setState(() => _post = _post.copyWith(commentsCount: _post.commentsCount + 1));
          }
        },
        onCommentDeleted: () {
          if (mounted && _post.commentsCount > 0) {
            setState(() => _post = _post.copyWith(commentsCount: _post.commentsCount - 1));
          }
        },
        onOpenProfile: widget.onOpenProfile,
      ),
    );
  }

  void _openSimilarItem(ReelPost item) {
    if (item.type == 'reel' && item.videoUrl.isNotEmpty) {
      final reelsCatalog = widget.similarPosts
          .where((p) => p.type == 'reel' && p.videoUrl.isNotEmpty)
          .toList();
      final list = reelsCatalog.any((r) => r.id == item.id) ? reelsCatalog : [item];
      final targetIdx = list.indexWhere((r) => r.id == item.id);
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReelsScreen(
            currentUser: widget.currentUser,
            isScreenVisible: true,
            initialReels: list,
            initialIndex: targetIdx >= 0 ? targetIdx : 0,
            showBackButton: true,
            onOpenProfile: widget.onOpenProfile,
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FeedPostFullScreenPage(
          post: item,
          currentUser: widget.currentUser,
          followingIds: widget.followingIds,
          onOpenProfile: widget.onOpenProfile,
          similarPosts: widget.similarPosts.where((p) => p.id != item.id).toList(),
          onHashtagTap: widget.onHashtagTap,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : EnnvoColors.lightCanvas;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final similar = widget.similarPosts.where((p) => p.id != _post.id).take(12).toList();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back_ios_new_rounded, color: fg, size: 20),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            'Post',
            style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          actions: [
            if (_post.allowComments)
              IconButton(
                tooltip: 'Comments',
                icon: Icon(Icons.mode_comment_outlined, color: fg, size: 20),
                onPressed: _openCommentsSheet,
              ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom + 24),
          children: [
            FeedPostCard(
              post: _post,
              currentUser: widget.currentUser,
              isFollowingAuthor: widget.followingIds.contains(_post.authorId),
              isFocusedPost: true,
              followingIds: widget.followingIds,
              onOpenProfile: widget.onOpenProfile,
              onDeleted: () {
                if (mounted) Navigator.of(context).pop();
              },
              onHashtagTap: widget.onHashtagTap,
            ),
            if (similar.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                child: Row(
                  children: [
                    Text(
                      'More to explore',
                      style: TextStyle(
                        color: fg,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${similar.length}',
                      style: TextStyle(color: muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.78,
                ),
                itemCount: similar.length,
                itemBuilder: (_, idx) {
                  final item = similar[idx];
                  final thumb = item.thumbnailUrl?.isNotEmpty == true
                      ? item.thumbnailUrl!
                      : (item.media.isNotEmpty ? item.media.first : '');
                  final isVideo = item.type == 'reel' || isVideoUrl(thumb);
                  return GestureDetector(
                    onTap: () => _openSimilarItem(item),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDark ? EnnvoColors.darkSurface : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (thumb.isNotEmpty && !isVideoUrl(thumb))
                            EnnvoMediaImage(source: thumb, fit: BoxFit.cover)
                          else
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [Color(0xFF1E3A8A), Color(0xFF0A84FF)],
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                item.text.isNotEmpty ? item.text : item.authorName,
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(9, 20, 9, 8),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.72),
                                  ],
                                ),
                              ),
                              child: Row(
                                children: [
                                  EnnvoAvatar(
                                    imageUrl: item.authorAvatar,
                                    fallbackName: item.authorName,
                                    radius: 10,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      item.authorName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (isVideo)
                                    const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 16),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
