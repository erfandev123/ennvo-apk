import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../models/ennvo_user.dart';
import '../models/reel_post.dart';
import '../screens/create/reel_story_studio_screen.dart';
import '../screens/reels/comments_sheet.dart';
import '../screens/reels/share_sheet.dart';
import '../services/app_prefs_service.dart';
import '../services/audio_playback_service.dart';
import '../services/device_media_saver.dart';
import '../services/drafts_and_songs_service.dart';
import '../services/feed_service.dart';
import '../services/offline_media_cache_service.dart';
import '../services/reels_service.dart';
import '../services/user_service.dart';
import '../theme/ennvo_theme.dart';
import '../utils/discovery_logic.dart';
import '../utils/ennvo_formatters.dart';
import 'ennvo_avatar.dart';
import 'ennvo_icons.dart';
import 'ennvo_media_image.dart';
import 'ennvo_pickers.dart';
import 'ennvo_rich_text.dart';

class FeedPostCard extends StatefulWidget {
  final ReelPost post;
  final EnnvoUser currentUser;
  final bool isFollowingAuthor;
  final bool isFocusedPost;
  final Set<String> followingIds;
  final ValueChanged<EnnvoUser> onOpenProfile;
  final VoidCallback? onOpenSettings;
  final ValueChanged<String>? onRequireAccount;
  final VoidCallback? onDeleted;
  final VoidCallback? onNotInterested;
  final ValueChanged<String>? onPrivacyChanged;
  final ValueChanged<String>? onHashtagTap;

  const FeedPostCard({
    super.key,
    required this.post,
    required this.currentUser,
    required this.isFollowingAuthor,
    this.isFocusedPost = false,
    this.followingIds = const {},
    required this.onOpenProfile,
    this.onOpenSettings,
    this.onRequireAccount,
    this.onDeleted,
    this.onNotInterested,
    this.onPrivacyChanged,
    this.onHashtagTap,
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
  late int _savesCount;
  late String _currentPrivacy;
  bool _showHeartBurst = false;
  double _likeScale = 1.0;

  ReelComment? _previewComment;
  VideoPlayerController? _feedVideoCtrl;
  bool _feedVideoReady = false;
  bool _feedVideoMuted = false;
  int _autoPlayToken = 0;

  String get _audioOwnerId => 'feed_${widget.post.id}';

  bool get _hasCustomSong =>
      (widget.post.songUrl != null && widget.post.songUrl!.trim().isNotEmpty) ||
      (widget.post.songTitle.trim().isNotEmpty &&
          !widget.post.songTitle.toLowerCase().startsWith('original audio'));

  @override
  void initState() {
    super.initState();
    _following = widget.isFollowingAuthor;
    _likesCount = widget.post.likesCount;
    _commentsCount = widget.post.commentsCount;
    _repostsCount = widget.post.repostsCount;
    _savesCount = widget.post.favoritesCount;
    _currentPrivacy = widget.post.privacy;
    _hydrateState();
    _initFeedVideoIfNeeded();
    if (widget.isFocusedPost) {
      _autoPlayFocusedSongIfAny();
    }
  }

  @override
  void didUpdateWidget(covariant FeedPostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id) {
      _following = widget.isFollowingAuthor;
      _likesCount = widget.post.likesCount;
      _commentsCount = widget.post.commentsCount;
      _repostsCount = widget.post.repostsCount;
      _savesCount = widget.post.favoritesCount;
      _currentPrivacy = widget.post.privacy;
      _hydrateState();
    } else {
      if (oldWidget.post.likesCount != widget.post.likesCount) {
        _likesCount = widget.post.likesCount;
      }
      if (oldWidget.post.commentsCount != widget.post.commentsCount) {
        _commentsCount = widget.post.commentsCount;
      }
      if (oldWidget.post.repostsCount != widget.post.repostsCount) {
        _repostsCount = widget.post.repostsCount;
      }
      if (oldWidget.post.favoritesCount != widget.post.favoritesCount) {
        _savesCount = widget.post.favoritesCount;
      }
      if (oldWidget.post.privacy != widget.post.privacy) {
        _currentPrivacy = widget.post.privacy;
      }
    }
    if (!oldWidget.isFocusedPost && widget.isFocusedPost) {
      if (AppPrefsService.instance.autoplayMedia) {
        _autoPlayFocusedSongIfAny();
        final ctrl = _feedVideoCtrl;
        if (_feedVideoReady && ctrl != null && !ctrl.value.isPlaying) {
          ctrl.play();
          if (mounted) setState(() {});
        }
      }
    } else if (oldWidget.isFocusedPost && !widget.isFocusedPost) {
      final ctrl = _feedVideoCtrl;
      if (_feedVideoReady && ctrl != null && ctrl.value.isPlaying) {
        ctrl.pause();
        if (mounted) setState(() {});
      }
      _pauseFocusedSongIfOwned();
    }
  }

  void _pauseFocusedSongIfOwned() {
    _autoPlayToken++;
    if (!_hasCustomSong) return;
    unawaited(EnnvoAudioPlaybackService.instance.stopIfOwned(_audioOwnerId));
  }

  Future<void> _autoPlayFocusedSongIfAny() async {
    if (!_hasCustomSong || !AppPrefsService.instance.autoplayMedia) return;
    final token = ++_autoPlayToken;
    final audio = EnnvoAudioPlaybackService.instance;
    if (audio.isMuted.value) return;
    final direct = (widget.post.songUrl ?? '').trim();
    var targetUrl = direct.isNotEmpty ? direct : (_resolvedSongUrl ?? '');
    if (targetUrl.isEmpty) {
      targetUrl = await SavedSongsService.instance.resolvePlayableUrl(
        EnnvoSongItem(
          id: '${widget.post.songTitle.hashCode}',
          title: widget.post.songTitle,
          artist: widget.post.songArtist,
        ),
      );
      if (targetUrl.isNotEmpty && mounted) {
        setState(() => _resolvedSongUrl = targetUrl);
      }
    }
    if (!mounted || token != _autoPlayToken || !widget.isFocusedPost || targetUrl.isEmpty) return;
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (!isCurrentRoute) return;
    if (audio.activeUrl.value != targetUrl || !audio.isPlaying.value) {
      await audio.playUrl(
        targetUrl,
        loop: true,
        toggleIfSame: false,
        ownerId: _audioOwnerId,
      );
    }
  }

  @override
  void dispose() {
    _autoPlayToken++;
    if (_hasCustomSong) {
      unawaited(EnnvoAudioPlaybackService.instance.stopIfOwned(_audioOwnerId));
    }
    _feedVideoCtrl?.dispose();
    super.dispose();
  }

  Future<void> _hydrateState() async {
    final results = await Future.wait([
      ReelsService.instance.fetchReelUserState(
        reelId: widget.post.id,
        authorId: widget.post.authorId,
        userId: widget.currentUser.uid,
      ),
      FeedService.instance.fetchPreviewComment(
        postId: widget.post.id,
        followingIds: widget.followingIds,
      ),
    ]);
    if (!mounted) return;
    final st = results[0] as ({bool liked, bool saved, bool reposted, bool following});
    final preview = results[1] as ReelComment?;
    setState(() {
      _liked = st.liked;
      _saved = st.saved;
      _reposted = st.reposted;
      _following = st.following || widget.isFollowingAuthor;
      _previewComment = preview;
    });
  }

  Future<void> _initFeedVideoIfNeeded() async {
    final videos = widget.post.media.where((m) => m.isNotEmpty && isVideoUrl(m)).toList();
    if (videos.isEmpty) return;
    final url = videos.first;
    final cachedFile = await OfflineMediaCacheService.instance.getCachedFile(url);
    if (!mounted) return;
    final ctrl = cachedFile != null
        ? VideoPlayerController.file(cachedFile)
        : VideoPlayerController.networkUrl(Uri.parse(url));
    if (cachedFile == null) {
      unawaited(OfflineMediaCacheService.instance.precacheVideo(url));
    }
    _feedVideoCtrl = ctrl;
    try {
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(0);
      _feedVideoMuted = true;
      if (widget.isFocusedPost && mounted && AppPrefsService.instance.autoplayMedia) {
        await ctrl.play();
      }
      if (mounted) setState(() => _feedVideoReady = true);
    } catch (_) {}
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
    HapticFeedback.selectionClick();
    final wasLiked = _liked;
    final next = applyOptimisticToggle(currentActive: wasLiked, currentCount: _likesCount);
    setState(() {
      _liked = next.active;
      _likesCount = next.count;
      _likeScale = 1.24;
    });
    Future.delayed(const Duration(milliseconds: 170), () {
      if (mounted) setState(() => _likeScale = 1.0);
    });
    unawaited(
      ReelsService.instance
          .toggleLike(
            postId: widget.post.id,
            user: widget.currentUser,
            currentlyLiked: wasLiked,
          )
          .catchError((_) {}),
    );
  }

  void _toggleSave() {
    if (!_ensureSignedIn('save posts')) return;
    HapticFeedback.selectionClick();
    final wasSaved = _saved;
    final next = applyOptimisticToggle(currentActive: wasSaved, currentCount: _savesCount);
    setState(() {
      _saved = next.active;
      _savesCount = next.count;
    });
    unawaited(
      ReelsService.instance
          .toggleSave(
            postId: widget.post.id,
            user: widget.currentUser,
            currentlySaved: wasSaved,
          )
          .catchError((_) {}),
    );
  }

  void _toggleRepost() {
    if (!_ensureSignedIn('repost posts')) return;
    if (!widget.post.allowReposts && !_reposted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Creator turned off reposts for this post'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    HapticFeedback.selectionClick();
    final wasReposted = _reposted;
    final next = applyOptimisticToggle(currentActive: wasReposted, currentCount: _repostsCount);
    setState(() {
      _reposted = next.active;
      _repostsCount = next.count;
    });
    unawaited(
      ReelsService.instance
          .toggleRepost(
            postId: widget.post.id,
            user: widget.currentUser,
            currentlyReposted: wasReposted,
          )
          .catchError((_) {}),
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
    final live = UserService.instance.resolveLiveUser(widget.post.authorId);
    widget.onOpenProfile(
      live ??
          EnnvoUser(
            uid: widget.post.authorId,
            name: widget.post.authorName,
            username: widget.post.authorUsername,
            email: '',
            avatar: widget.post.authorAvatar,
            isVerified: widget.post.authorVerified,
            isCeo: widget.post.authorCeo,
            isCreator: widget.post.authorCreator,
          ),
    );
  }

  Future<void> _openMentionHandle(String rawHandle) async {
    final user = await UserService.instance.fetchUserByUsername(rawHandle);
    if (!mounted) return;
    if (user != null) {
      widget.onOpenProfile(user);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Profile $rawHandle not found'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1200),
        ),
      );
    }
  }

  void _openComments({bool autoFocus = false}) {
    if (!widget.post.allowComments) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Comments are turned off for this post'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReelCommentsSheet(
        reel: widget.post.copyWith(commentsCount: _commentsCount),
        currentUser: widget.currentUser,
        autoFocusComposer: autoFocus,
        onCommentAdded: () {
          setState(() => _commentsCount += 1);
          _hydrateState();
        },
        onCommentDeleted: () {
          setState(() => _commentsCount = _commentsCount > 0 ? _commentsCount - 1 : 0);
        },
        onOpenProfile: widget.onOpenProfile,
        onRequireAccount: widget.onRequireAccount,
      ),
    );
  }

  List<Color> _resolveCardGradient(String rawHex) {
    final clean = rawHex.replaceAll('#', '').trim().toUpperCase();
    return switch (clean) {
      '7C3AED' => const [Color(0xFF7C3AED), Color(0xFFEC4899)],
      '0F172A' => const [Color(0xFF0F172A), Color(0xFF1E40AF)],
      '059669' => const [Color(0xFF059669), Color(0xFF0EA5E9)],
      'EA580C' => const [Color(0xFFEA580C), Color(0xFFF43F5E)],
      _ => const [Color(0xFF2563EB), Color(0xFF38BDF8)],
    };
  }

  void _openFullScreenGallery(List<String> photos, int initialIndex) {
    final controller = PageController(initialPage: initialIndex);
    var currentIdx = initialIndex;
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close image',
      barrierColor: Colors.black.withValues(alpha: 0.96),
      pageBuilder: (ctx, _, __) {
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: ennvoSystemOverlayStyle(isDarkSurface: true),
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: [
                PageView.builder(
                  controller: controller,
                  itemCount: photos.length,
                  onPageChanged: (i) => currentIdx = i,
                  itemBuilder: (_, idx) => Center(
                    child: InteractiveViewer(
                      minScale: 0.9,
                      maxScale: 4.5,
                      child: EnnvoMediaImage(
                        source: photos[idx],
                        fit: BoxFit.contain,
                        width: MediaQuery.of(ctx).size.width,
                        height: MediaQuery.of(ctx).size.height,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: MediaQuery.of(ctx).padding.top + 12,
                  left: 16,
                  right: 16,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(ctx).pop(),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                        ),
                      ),
                      PopupMenuButton<String>(
                        color: const Color(0xFF141925),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        onSelected: (choice) async {
                          final activePhoto = photos[currentIdx.clamp(0, photos.length - 1)];
                          if (choice == 'download') {
                            final res = await DeviceMediaSaver.saveMediaToDevice(
                              source: activePhoto,
                              isVideo: false,
                              filenamePrefix: 'Ennvo_Photo',
                            );
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(content: Text(res.message), behavior: SnackBarBehavior.floating),
                              );
                            }
                          } else if (choice == 'share') {
                            final postUrl = 'https://ennvo.vercel.app/posts/${widget.post.id}';
                            SharePlus.instance.share(
                              ShareParams(text: '${widget.post.authorName} on Ennvo: $postUrl'),
                            );
                          } else if (choice == 'copy') {
                            final postUrl = 'https://ennvo.vercel.app/posts/${widget.post.id}';
                            await Clipboard.setData(ClipboardData(text: postUrl));
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(content: Text('Link copied'), behavior: SnackBarBehavior.floating),
                              );
                            }
                          } else if (choice == 'profile') {
                            Navigator.of(ctx).pop();
                            _openProfile();
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'download',
                            child: Row(
                              children: [
                                Icon(Icons.download_rounded, color: Colors.white, size: 19),
                                SizedBox(width: 10),
                                Text('Save to Device', style: TextStyle(color: Colors.white)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'share',
                            child: Row(
                              children: [
                                Icon(Icons.share_rounded, color: Colors.white, size: 19),
                                SizedBox(width: 10),
                                Text('Share', style: TextStyle(color: Colors.white)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'copy',
                            child: Row(
                              children: [
                                Icon(Icons.link_rounded, color: Colors.white, size: 19),
                                SizedBox(width: 10),
                                Text('Copy Link', style: TextStyle(color: Colors.white)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'profile',
                            child: Row(
                              children: [
                                Icon(Icons.person_outline_rounded, color: Colors.white, size: 19),
                                SizedBox(width: 10),
                                Text('View Profile', style: TextStyle(color: Colors.white)),
                              ],
                            ),
                          ),
                        ],
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.more_horiz_rounded, color: Colors.white, size: 22),
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.post.text.trim().isNotEmpty)
                  Positioned(
                    left: 18,
                    right: 18,
                    bottom: MediaQuery.of(ctx).padding.bottom + 20,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        widget.post.text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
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

  void _openAnalyticsSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final views = widget.post.viewsCount > 0 ? widget.post.viewsCount : (_likesCount * 7 + 120);
    final engagements = _likesCount + _commentsCount + _repostsCount + _savesCount;
    final rate = views > 0 ? ((engagements / views) * 100).toStringAsFixed(1) : '0.0';

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF141925) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text('Post Analytics', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
              const SizedBox(height: 4),
              Text('Live engagement breakdown · $rate% rate', style: TextStyle(fontSize: 12.5, color: muted)),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _AnalyticTile(label: 'Views', value: formatCompactCount(views), fg: fg, muted: muted),
                  _AnalyticTile(label: 'Likes', value: formatCompactCount(_likesCount), fg: fg, muted: muted),
                  _AnalyticTile(label: 'Comments', value: formatCompactCount(_commentsCount), fg: fg, muted: muted),
                  _AnalyticTile(label: 'Saves', value: formatCompactCount(_savesCount), fg: fg, muted: muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openMoreMenu() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final isOwn = widget.post.authorId == widget.currentUser.uid;
    final postUrl = 'https://ennvo.vercel.app/posts/${widget.post.id}';

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF141925) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: EnnvoBookmarkIcon(
                  size: 21,
                  color: _saved ? EnnvoColors.goldBookmark : fg,
                  filled: _saved,
                  glow: _saved,
                ),
                title: Text(_saved ? 'Remove from Favorites' : 'Save to Favorites'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _toggleSave();
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.bar_chart_rounded, color: EnnvoColors.primaryBlue),
                title: const Text('Post Analytics'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openAnalyticsSheet();
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: EnnvoSvgIcon('closed_eye.svg', size: 20, color: fg),
                title: const Text('Not Interested'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  ReelsService.instance.markNotInterested(widget.post.id);
                  widget.onNotInterested?.call();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Post hidden from your feed'), behavior: SnackBarBehavior.floating),
                  );
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: EnnvoExportIcon(size: 20, color: fg),
                title: const Text('Copy Link'),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: postUrl));
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Link copied'), behavior: SnackBarBehavior.floating),
                    );
                  }
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: EnnvoIonShareIcon(size: 20, color: fg),
                title: const Text('Share Externally'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  SharePlus.instance.share(ShareParams(text: '${widget.post.authorName} on Ennvo: $postUrl'));
                },
              ),
              if (widget.onOpenSettings != null)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: EnnvoSettingsIcon(size: 20, color: fg),
                  title: const Text('Settings'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    widget.onOpenSettings!();
                  },
                ),
              if (!isOwn)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.flag_outlined, color: Colors.orange),
                  title: const Text('Report Post'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await ReelsService.instance.reportComment(
                      postId: widget.post.id,
                      commentId: '_post_',
                      reporterId: widget.currentUser.uid,
                      reason: 'Post reported',
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Post reported'), behavior: SnackBarBehavior.floating),
                      );
                    }
                  },
                ),
              if (isOwn) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Audience Privacy',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final opt in [
                            ('public', 'Public', Icons.public_rounded),
                            ('friends', 'Friends', Icons.group_outlined),
                            ('private', 'Private', Icons.lock_outline_rounded),
                          ])
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(right: opt.$1 == 'private' ? 0 : 8),
                                child: GestureDetector(
                                  onTap: () async {
                                    Navigator.of(ctx).pop();
                                    if (_currentPrivacy == opt.$1) return;
                                    setState(() => _currentPrivacy = opt.$1);
                                    await UserService.instance.updatePostPrivacy(
                                      postId: widget.post.id,
                                      privacy: opt.$1,
                                    );
                                    widget.onPrivacyChanged?.call(opt.$1);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Post set to ${opt.$2}'),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 9),
                                    decoration: BoxDecoration(
                                      color: _currentPrivacy == opt.$1
                                          ? EnnvoColors.primaryBlue
                                          : (isDark
                                              ? Colors.white.withValues(alpha: 0.08)
                                              : const Color(0xFFF1F5F9)),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          opt.$3,
                                          size: 14.5,
                                          color: _currentPrivacy == opt.$1 ? Colors.white : fg,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          opt.$2,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: _currentPrivacy == opt.$1 ? Colors.white : fg,
                                          ),
                                        ),
                                      ],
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
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const EnnvoDeleteIcon(size: 20, color: EnnvoColors.danger),
                  title: const Text('Delete Post', style: TextStyle(color: EnnvoColors.danger)),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await FeedService.instance.deletePost(postId: widget.post.id, user: widget.currentUser);
                    widget.onDeleted?.call();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _triggerDoubleTapLike() {
    if (!_ensureSignedIn('like posts')) return;
    setState(() => _showHeartBurst = true);
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _showHeartBurst = false);
    });
    if (!_liked) _toggleLike();
  }

  Widget _buildMultiPhotoBox(List<String> photos, int index, {double height = 166}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: () => _openFullScreenGallery(photos, index),
      onDoubleTap: _triggerDoubleTapLike,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          height: height,
          width: double.infinity,
          color: isDark ? const Color(0xFF0A0F1A) : const Color(0xFFF1F5F9),
          child: EnnvoMediaImage(
            source: photos[index],
            height: height,
            width: double.infinity,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoMedia(List<String> photos, bool isDark, Color muted) {
    if (photos.length == 1) {
      final rawRatio = widget.post.mediaAspectRatio;
      final effectiveRatio = (rawRatio != null && rawRatio > 0.35)
          ? rawRatio.clamp(0.62, 1.9)
          : 1.05;
      return GestureDetector(
        onTap: () => _openFullScreenGallery(photos, 0),
        onDoubleTap: _triggerDoubleTapLike,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Container(
            width: double.infinity,
            color: isDark ? const Color(0xFF0A0F1A) : const Color(0xFFF1F5F9),
            child: Stack(
              alignment: Alignment.center,
              children: [
                AspectRatio(
                  aspectRatio: effectiveRatio,
                  child: EnnvoMediaImage(
                    source: photos.first,
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                    errorWidget: (_) => Container(
                      alignment: Alignment.center,
                      child: Icon(Icons.image_outlined, color: muted),
                    ),
                  ),
                ),
                if (_hasCustomSong)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: _buildPhotoAudioToggle(),
                  ),
                if (_showHeartBurst)
                  const EnnvoHeartIcon(size: 74, color: EnnvoColors.primaryBlue, filled: true),
              ],
            ),
          ),
        ),
      );
    }

    // Separate small rounded collage boxes for multiple photos (tap any to open full gallery)
    return Stack(
      alignment: Alignment.center,
      children: [
        if (photos.length == 2)
          Row(
            children: [
              Expanded(child: _buildMultiPhotoBox(photos, 0, height: 210)),
              const SizedBox(width: 8),
              Expanded(child: _buildMultiPhotoBox(photos, 1, height: 210)),
            ],
          )
        else if (photos.length == 3)
          Row(
            children: [
              Expanded(flex: 5, child: _buildMultiPhotoBox(photos, 0, height: 256)),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: Column(
                  children: [
                    _buildMultiPhotoBox(photos, 1, height: 124),
                    const SizedBox(height: 8),
                    _buildMultiPhotoBox(photos, 2, height: 124),
                  ],
                ),
              ),
            ],
          )
        else
          Column(
            children: [
              Row(
                children: [
                  Expanded(child: _buildMultiPhotoBox(photos, 0, height: 152)),
                  const SizedBox(width: 8),
                  Expanded(child: _buildMultiPhotoBox(photos, 1, height: 152)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _buildMultiPhotoBox(photos, 2, height: 152)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Stack(
                      children: [
                        _buildMultiPhotoBox(photos, 3, height: 152),
                        if (photos.length > 4)
                          Positioned.fill(
                            child: GestureDetector(
                              onTap: () => _openFullScreenGallery(photos, 3),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.52),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '+${photos.length - 4}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        if (_hasCustomSong)
          Positioned(
            right: 12,
            bottom: 12,
            child: _buildPhotoAudioToggle(),
          ),
        if (_showHeartBurst)
          const EnnvoHeartIcon(size: 74, color: EnnvoColors.primaryBlue, filled: true),
      ],
    );
  }

  Widget _buildPhotoAudioToggle() {
    final audio = EnnvoAudioPlaybackService.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: audio.isMuted,
      builder: (_, isMuted, __) {
        return GestureDetector(
          onTap: () async {
            await audio.toggleMute();
            if (!audio.isMuted.value) {
              await _autoPlayFocusedSongIfAny();
            }
          },
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.58),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
        );
      },
    );
  }

  Widget _buildFeedVideoPlayer() {
    final ctrl = _feedVideoCtrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxHeight: 420, minHeight: 200),
        color: Colors.black,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_feedVideoReady && ctrl != null)
              GestureDetector(
                onTap: () {
                  setState(() {
                    if (ctrl.value.isPlaying) {
                      ctrl.pause();
                    } else {
                      ctrl.play();
                    }
                  });
                },
                onDoubleTap: _triggerDoubleTapLike,
                child: AspectRatio(
                  aspectRatio: ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : 16 / 9,
                  child: VideoPlayer(ctrl),
                ),
              )
            else
              const SizedBox(
                height: 220,
                child: Center(child: CircularProgressIndicator(color: EnnvoColors.skyAccent)),
              ),
            if (_feedVideoReady && ctrl != null && !ctrl.value.isPlaying)
              IgnorePointer(
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
                ),
              ),
            if (_feedVideoReady && ctrl != null)
              Positioned(
                right: 12,
                bottom: 12,
                child: GestureDetector(
                  onTap: () {
                    setState(() => _feedVideoMuted = !_feedVideoMuted);
                    ctrl.setVolume(_feedVideoMuted ? 0 : 1);
                  },
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _feedVideoMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              ),
            if (_showHeartBurst)
              const EnnvoHeartIcon(size: 74, color: EnnvoColors.primaryBlue, filled: true),
          ],
        ),
      ),
    );
  }

  String? _resolvedSongUrl;

  Future<void> _toggleSongPlayback() async {
    final audio = EnnvoAudioPlaybackService.instance;
    final direct = (widget.post.songUrl ?? '').trim();
    var targetUrl = direct.isNotEmpty ? direct : (_resolvedSongUrl ?? '');
    if (targetUrl.isEmpty) {
      targetUrl = await SavedSongsService.instance.resolvePlayableUrl(
        EnnvoSongItem(
          id: '${widget.post.songTitle.hashCode}',
          title: widget.post.songTitle,
          artist: widget.post.songArtist,
        ),
      );
      if (targetUrl.isNotEmpty && mounted) {
        setState(() => _resolvedSongUrl = targetUrl);
      }
    }
    if (targetUrl.isNotEmpty) {
      await audio.playUrl(targetUrl, loop: true, ownerId: _audioOwnerId);
    } else if (mounted) {
      showEnnvoSongActionSheet(
        context,
        currentUserId: widget.currentUser.uid,
        songTitle: widget.post.songTitle,
        songArtist: widget.post.songArtist,
        songUrl: widget.post.songUrl,
        coverUrl: widget.post.authorAvatar,
        allowRemix: canRemixSong(
          allowRemix: widget.post.allowRemix,
          ownerId: widget.post.authorId,
          viewerId: widget.currentUser.uid,
        ),
        onUseSong: (song) {
          if (!_ensureSignedIn('create with this song')) return;
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ReelStoryStudioScreen(
                currentUser: widget.currentUser,
                initialMode: 'Reel',
                initialSongTitle: song.title,
                initialSongArtist: song.artist,
                initialSongUrl: song.previewUrl,
              ),
            ),
          );
        },
      );
    }
  }

  Widget _buildSongRow(bool isDark) {
    final neutralColor = isDark ? Colors.white.withValues(alpha: 0.78) : const Color(0xFF475569);
    return GestureDetector(
      onTap: _toggleSongPlayback,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 14,
              color: neutralColor,
            ),
            const SizedBox(width: 3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 96),
              child: Text(
                widget.post.songTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: neutralColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _previewCommentLabel(ReelComment c) {
    if (c.mediaType == 'audio') return '🎙️ Voice comment';
    if (c.mediaType == 'image') return '📷 Photo comment';
    if (c.mediaType == 'gif') return 'GIF';
    if (c.mediaType == 'sticker') return 'Sticker';
    if (c.mediaType == 'big_emoji' && c.bigEmoji != null) return c.bigEmoji!;
    return c.text;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final isOwn = widget.post.authorId == widget.currentUser.uid;
    final photoMedia = widget.post.media.where((m) => m.isNotEmpty && !isVideoUrl(m)).toList();
    final videoMedia = widget.post.media.where((m) => m.isNotEmpty && isVideoUrl(m)).toList();
    final showPhoto = photoMedia.isNotEmpty;
    final showVideo = !showPhoto && videoMedia.isNotEmpty;
    final isBigTextCard = !showPhoto &&
        !showVideo &&
        widget.post.bgColor != null &&
        widget.post.bgColor!.trim().isNotEmpty &&
        widget.post.text.trim().isNotEmpty;
    final likeLabel = widget.post.hideLikeCount && !isOwn ? 'Like' : formatCompactCount(_likesCount);

    final borderDivider = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0);
    final resolvedBigAlign = switch (widget.post.bigTextAlign) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      _ => TextAlign.center,
    };

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final liveAuthor = liveMap[widget.post.authorId];
        final authorName = liveAuthor?.name ?? widget.post.authorName;
        final authorUsername = liveAuthor?.username ?? widget.post.authorUsername;
        final authorAvatar = liveAuthor?.avatar ?? widget.post.authorAvatar;
        final authorVerified = liveAuthor?.isVerified ?? widget.post.authorVerified;
        final authorCeo = liveAuthor?.isCeo ?? widget.post.authorCeo;
        final authorCreator = liveAuthor?.isCreator ?? widget.post.authorCreator;

        final livePreviewUser = _previewComment != null ? liveMap[_previewComment!.authorId] : null;
        final previewAuthorName = livePreviewUser?.name ?? _previewComment?.authorName ?? '';
        final previewAuthorAvatar = livePreviewUser?.avatar ?? _previewComment?.authorAvatar ?? '';
        final previewVerified = livePreviewUser?.isVerified ?? _previewComment?.authorVerified ?? false;
        final previewCeo = livePreviewUser?.isCeo ?? _previewComment?.authorCeo ?? false;
        final previewCreator = livePreviewUser?.isCreator ?? _previewComment?.authorCreator ?? false;

        final meLive = liveMap[widget.currentUser.uid] ?? widget.currentUser;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        onTap: _openProfile,
                        child: EnnvoAvatar(
                          imageUrl: authorAvatar,
                          fallbackName: authorName,
                          radius: 21,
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
                                      authorName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg),
                                    ),
                                  ),
                                  EnnvoUserBadges(
                                    isVerified: authorVerified,
                                    isCeo: authorCeo,
                                    isCreator: authorCreator,
                                    size: 15,
                                  ),
                                  if (widget.post.feeling != null && widget.post.feeling!.trim().isNotEmpty) ...[
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        widget.post.feeling!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: EnnvoColors.primaryBlue,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '@$authorUsername · ${formatRelativeTime(widget.post.createdAt)}'
                                      '${widget.post.location != null && widget.post.location!.isNotEmpty ? ' · ${widget.post.location}' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: muted),
                                    ),
                                  ),
                                  if (_currentPrivacy == 'private') ...[
                                    const SizedBox(width: 5),
                                    Icon(Icons.lock_outline_rounded, size: 11.5, color: muted),
                                  ] else if (_currentPrivacy == 'friends') ...[
                                    const SizedBox(width: 5),
                                    Icon(Icons.group_outlined, size: 12, color: muted),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_hasCustomSong) ...[
                        _buildSongRow(isDark),
                        const SizedBox(width: 4),
                      ],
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
                              style: TextStyle(
                                color: EnnvoColors.primaryBlue,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      IconButton(
                        onPressed: _openMoreMenu,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.more_horiz_rounded, size: 22, color: muted),
                      ),
                    ],
                  ),

                  if (isBigTextCard) ...[
                    const SizedBox(height: 12),
                    GestureDetector(
                      onDoubleTap: _triggerDoubleTapLike,
                      child: Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(minHeight: 248),
                        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 38),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: _resolveCardGradient(widget.post.bgColor!),
                          ),
                          borderRadius: BorderRadius.circular(32),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            EnnvoRichText(
                              text: widget.post.text,
                              textAlign: resolvedBigAlign,
                              accentColor: const Color(0xFFBAE6FD),
                              onHashtagTap: widget.onHashtagTap,
                              onMentionTap: _openMentionHandle,
                              style: TextStyle(
                                fontSize: (21 * widget.post.bigTextScale).clamp(16.0, 30.0),
                                fontWeight: widget.post.bigTextBold ? FontWeight.w700 : FontWeight.w600,
                                fontStyle: widget.post.bigTextItalic ? FontStyle.italic : FontStyle.normal,
                                color: Colors.white,
                                height: 1.38,
                              ),
                            ),
                            if (_showHeartBurst)
                              const EnnvoHeartIcon(size: 74, color: Colors.white, filled: true),
                          ],
                        ),
                      ),
                    ),
                  ] else if (widget.post.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 11),
                    EnnvoRichText(
                      text: widget.post.text,
                      accentColor: EnnvoColors.primaryBlue,
                      onHashtagTap: widget.onHashtagTap,
                      onMentionTap: _openMentionHandle,
                      style: TextStyle(fontSize: 14.8, color: fg, height: 1.46),
                    ),
                  ],

                  if (widget.post.mentions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final mention in widget.post.mentions)
                          GestureDetector(
                            onTap: () => _openMentionHandle(mention),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: EnnvoColors.primaryBlue.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                mention.startsWith('@') ? mention : '@$mention',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: EnnvoColors.primaryBlue,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],

                  if (showPhoto) ...[
                    const SizedBox(height: 12),
                    _buildPhotoMedia(photoMedia, isDark, muted),
                  ] else if (showVideo) ...[
                    const SizedBox(height: 12),
                    _buildFeedVideoPlayer(),
                  ],

                  const SizedBox(height: 13),

                  Row(
                    children: [
                      _PostActionBtn(
                        iconWidget: AnimatedScale(
                          scale: _likeScale,
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutBack,
                          child: EnnvoHeartIcon(
                            size: 21,
                            color: _liked ? EnnvoColors.primaryBlue : muted,
                            filled: _liked,
                            glow: _liked,
                          ),
                        ),
                        label: likeLabel,
                        active: _liked,
                        muted: muted,
                        onTap: _toggleLike,
                      ),
                      const SizedBox(width: 20),
                      _PostActionBtn(
                        iconWidget: EnnvoRepostIcon(
                          size: 21.5,
                          color: _reposted ? EnnvoColors.primaryBlue : muted,
                          active: _reposted,
                        ),
                        label: formatCompactCount(_repostsCount),
                        active: _reposted,
                        muted: muted,
                        onTap: _toggleRepost,
                      ),
                      const SizedBox(width: 20),
                      _PostActionBtn(
                        iconWidget: EnnvoIonChatIcon(
                          size: 25.5,
                          color: widget.post.allowComments ? muted : muted.withValues(alpha: 0.45),
                        ),
                        label: widget.post.allowComments ? formatCompactCount(_commentsCount) : 'Off',
                        muted: muted,
                        onTap: _openComments,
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
                              onNotInterested: () => widget.onNotInterested?.call(),
                              onOpenSettings: widget.onOpenSettings,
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
                          child: EnnvoIonShareIcon(size: 21, color: muted),
                        ),
                      ),
                    ],
                  ),

                  if (_previewComment != null && widget.post.allowComments) ...[
                    const SizedBox(height: 10),
                    GestureDetector(
                      onTap: _openComments,
                      behavior: HitTestBehavior.opaque,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          EnnvoAvatar(
                            imageUrl: previewAuthorAvatar,
                            fallbackName: previewAuthorName,
                            radius: 13.5,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      previewAuthorName,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: fg,
                                      ),
                                    ),
                                    EnnvoUserBadges(
                                      isVerified: previewVerified,
                                      isCeo: previewCeo,
                                      isCreator: previewCreator,
                                      size: 12.5,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _previewCommentLabel(_previewComment!),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12.5, color: muted, height: 1.3),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => _openComments(autoFocus: true),
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7.5),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          children: [
                            EnnvoAvatar(
                              imageUrl: meLive.avatar,
                              fallbackName: meLive.name,
                              radius: 11,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Write a comment...',
                                style: TextStyle(fontSize: 12.5, color: muted.withValues(alpha: 0.85)),
                              ),
                            ),
                            Icon(Icons.send_rounded, size: 15, color: EnnvoColors.primaryBlue.withValues(alpha: 0.72)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(height: 1, thickness: 0.7, color: borderDivider),
          ],
        );
      },
    );
  }
}

class _AnalyticTile extends StatelessWidget {
  final String label;
  final String value;
  final Color fg;
  final Color muted;

  const _AnalyticTile({required this.label, required this.value, required this.fg, required this.muted});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg)),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 12, color: muted)),
      ],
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
