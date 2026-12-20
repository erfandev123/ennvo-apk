import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../models/ennvo_user.dart';
import '../../models/story_item.dart';
import '../../services/audio_playback_service.dart';
import '../../services/drafts_and_songs_service.dart';
import '../../services/feed_service.dart';
import '../../services/offline_media_cache_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../create/reel_story_studio_screen.dart';

class StoryViewerScreen extends StatefulWidget {
  final List<StoryItem> stories;
  final int initialIndex;
  final EnnvoUser currentUser;

  const StoryViewerScreen({
    super.key,
    required this.stories,
    required this.initialIndex,
    required this.currentUser,
  });

  @override
  State<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends State<StoryViewerScreen> with SingleTickerProviderStateMixin {
  late List<StoryItem> _stories;
  late int _index;
  late AnimationController _progressCtrl;
  final TextEditingController _replyCtrl = TextEditingController();
  final FocusNode _replyFocus = FocusNode();
  final Set<String> _likedStoryIds = {};
  List<StoryViewEntry> _storyViews = const [];
  List<StoryCommentEntry> _storyComments = const [];
  StreamSubscription<List<StoryViewEntry>>? _viewsSub;
  StreamSubscription<List<StoryCommentEntry>>? _commentsSub;
  VideoPlayerController? _videoCtrl;
  bool _videoReady = false;
  bool _sending = false;
  bool _deleting = false;
  bool _showHeartBurst = false;
  bool _isClosing = false;

  void _closeViewer([dynamic result]) {
    if (_isClosing || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    _isClosing = true;
    _progressCtrl.stop();
    _videoCtrl?.pause();
    Navigator.of(context).pop(result);
  }

  @override
  void initState() {
    super.initState();
    _stories = List<StoryItem>.from(widget.stories);
    _index = widget.initialIndex.clamp(0, _stories.length - 1);
    _progressCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 6))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_isClosing) {
          _nextStory();
        }
      });
    _replyFocus.addListener(() {
      if (_replyFocus.hasFocus) {
        _progressCtrl.stop();
      } else if (mounted) {
        _progressCtrl.forward();
      }
    });
    _syncCurrentStoryMedia();
  }

  @override
  void dispose() {
    _viewsSub?.cancel();
    _commentsSub?.cancel();
    _videoCtrl?.dispose();
    EnnvoAudioPlaybackService.instance.stop();
    _progressCtrl.dispose();
    _replyCtrl.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  Future<void> _syncCurrentStoryMedia() async {
    if (!mounted || _stories.isEmpty) return;
    final story = _stories[_index];
    final isOwner = shouldShowStoryCommentsOnScreen(
      storyAuthorId: story.authorId,
      viewerUid: widget.currentUser.uid,
    );

    _viewsSub?.cancel();
    _commentsSub?.cancel();
    _viewsSub = null;
    _commentsSub = null;

    if (isOwner && !story.id.startsWith('demo-')) {
      _viewsSub = FeedService.instance.subscribeStoryViews(story.id).listen((views) {
        if (mounted && _stories.isNotEmpty && _stories[_index].id == story.id) {
          setState(() => _storyViews = views);
        }
      }, onError: (_) {});
      _commentsSub = FeedService.instance.subscribeStoryComments(story.id).listen((comments) {
        if (mounted && _stories.isNotEmpty && _stories[_index].id == story.id) {
          setState(() => _storyComments = comments);
        }
      }, onError: (_) {});
    } else {
      _storyViews = const [];
      _storyComments = const [];
      if (!widget.currentUser.isDemo && !story.id.startsWith('demo-')) {
        unawaited(
          FeedService.instance.recordStoryView(
            storyId: story.id,
            viewer: widget.currentUser,
          ),
        );
      }
    }

    final oldVideo = _videoCtrl;
    _videoCtrl = null;
    if (mounted) setState(() => _videoReady = false);
    if (oldVideo != null) {
      unawaited(oldVideo.dispose().catchError((_) {}));
    }
    if (EnnvoAudioPlaybackService.instance.activeUrl.value != null) {
      unawaited(EnnvoAudioPlaybackService.instance.stop());
    }

    _precacheUpcomingStories();

    if (story.isVideo && story.mediaUrl.isNotEmpty) {
      _progressCtrl.duration = const Duration(seconds: 12);
      final cachedFile = await OfflineMediaCacheService.instance.getCachedFile(story.mediaUrl);
      if (!mounted || _stories[_index].id != story.id) return;
      final ctrl = cachedFile != null
          ? VideoPlayerController.file(cachedFile)
          : VideoPlayerController.networkUrl(Uri.parse(story.mediaUrl));
      if (cachedFile == null && story.mediaUrl.startsWith('http')) {
        unawaited(OfflineMediaCacheService.instance.precacheVideo(story.mediaUrl));
      }
      _videoCtrl = ctrl;
      try {
        await ctrl.initialize();
        if (!mounted || _stories[_index].id != story.id) {
          unawaited(ctrl.dispose().catchError((_) {}));
          return;
        }
        final dur = ctrl.value.duration;
        if (dur.inSeconds >= 2 && dur.inSeconds <= 60) {
          _progressCtrl.duration = dur;
        }
        await ctrl.setLooping(true);
        await ctrl.play();
        if (mounted) setState(() => _videoReady = true);
      } catch (_) {}
    } else {
      _progressCtrl.duration = const Duration(seconds: 6);
    }

    final rawSongUrl = (story.songUrl ?? '').trim();
    if (rawSongUrl.isNotEmpty) {
      unawaited(
        EnnvoAudioPlaybackService.instance.playUrl(
          rawSongUrl,
          loop: true,
          toggleIfSame: false,
        ),
      );
    } else if ((story.songTitle ?? '').trim().isNotEmpty) {
      unawaited(() async {
        final resolved = await SavedSongsService.instance.resolvePlayableUrl(
          EnnvoSongItem(
            id: '${story.songTitle.hashCode}',
            title: story.songTitle!.trim(),
            artist: (story.songArtist ?? 'Artist').trim(),
          ),
        );
        if (!mounted || _stories[_index].id != story.id || resolved.isEmpty) return;
        await EnnvoAudioPlaybackService.instance.playUrl(
          resolved,
          loop: true,
          toggleIfSame: false,
        );
      }());
    }

    if (mounted) {
      _progressCtrl.forward(from: 0);
    }
  }

  void _precacheUpcomingStories() {
    if (!mounted) return;
    for (var offset = 1; offset <= 2; offset++) {
      final nextIdx = _index + offset;
      if (nextIdx >= _stories.length) break;
      final upcoming = _stories[nextIdx];
      if (upcoming.isVideo && upcoming.mediaUrl.startsWith('http')) {
        unawaited(OfflineMediaCacheService.instance.precacheVideo(upcoming.mediaUrl));
      } else if (!upcoming.isVideo && upcoming.mediaUrl.startsWith('http')) {
        unawaited(
          precacheImage(CachedNetworkImageProvider(upcoming.mediaUrl), context).catchError((_) {}),
        );
      }
      final thumb = (upcoming.thumbnailUrl ?? '').trim();
      if (thumb.startsWith('http')) {
        unawaited(
          precacheImage(CachedNetworkImageProvider(thumb), context).catchError((_) {}),
        );
      }
    }
  }

  void _nextStory() {
    if (_isClosing || !mounted) return;
    if (_index < _stories.length - 1) {
      setState(() => _index += 1);
      _syncCurrentStoryMedia();
    } else {
      _closeViewer();
    }
  }

  void _prevStory() {
    if (_isClosing || !mounted) return;
    if (_index > 0) {
      setState(() => _index -= 1);
      _syncCurrentStoryMedia();
    } else {
      _progressCtrl.forward(from: 0);
    }
  }

  Future<void> _confirmDeleteStory(StoryItem story) async {
    if (_deleting) return;
    _progressCtrl.stop();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Story?'),
        content: const Text('This story will be permanently removed for everyone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: EnnvoColors.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) {
      if (mounted) _progressCtrl.forward();
      return;
    }

    setState(() => _deleting = true);
    try {
      await FeedService.instance.deleteStory(storyId: story.id, user: widget.currentUser);
      if (!mounted) return;
      _stories.removeAt(_index);
      if (_stories.isEmpty) {
        _closeViewer(true);
        return;
      }
      if (_index >= _stories.length) {
        _index = _stories.length - 1;
      }
      setState(() => _deleting = false);
      await _syncCurrentStoryMedia();
    } catch (_) {
      if (mounted) {
        setState(() => _deleting = false);
        _progressCtrl.forward();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not delete story right now. Please try again.'),
            backgroundColor: EnnvoColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Color _parseBg(String hex) {
    final clean = hex.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return EnnvoColors.royalBlue;
  }

  Future<void> _sendReply(String text, {bool silentToast = false}) async {
    final clean = text.trim();
    if (clean.isEmpty || _sending) return;
    final story = _stories[_index];
    if (story.authorId == widget.currentUser.uid) {
      if (!silentToast && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This is your story'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(milliseconds: 1200),
          ),
        );
      }
      return;
    }

    if (widget.currentUser.isDemo) {
      if (!silentToast && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Create an account to reply to stories'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(milliseconds: 1500),
          ),
        );
      }
      return;
    }

    setState(() => _sending = true);
    _replyCtrl.clear();
    _replyFocus.unfocus();

    try {
      await FeedService.instance.addStoryComment(
        story: story,
        author: widget.currentUser,
        text: clean,
      );
      if (!silentToast && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Comment sent to ${story.authorName}'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(milliseconds: 1400),
          ),
        );
      }
    } catch (_) {
      if (!silentToast && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not send comment. Check connection.'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(milliseconds: 1400),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toggleLikeStory() {
    final story = _stories[_index];
    final wasLiked = _likedStoryIds.contains(story.id);
    setState(() {
      if (wasLiked) {
        _likedStoryIds.remove(story.id);
      } else {
        _likedStoryIds.add(story.id);
        _showHeartBurst = true;
      }
    });
    if (!wasLiked) {
      Timer(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _showHeartBurst = false);
      });
    }
    if (!widget.currentUser.isDemo && story.authorId != widget.currentUser.uid) {
      unawaited(
        FeedService.instance.toggleStoryLike(
          story: story,
          user: widget.currentUser,
          currentlyLiked: wasLiked,
        ),
      );
    }
  }

  Future<void> _openStoryViewersSheet(StoryItem story) async {
    _progressCtrl.stop();
    _videoCtrl?.pause();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.62),
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(true),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
                child: Row(
                  children: [
                    const Icon(Icons.visibility_rounded, color: EnnvoColors.skyAccent, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      '${_storyViews.isNotEmpty ? _storyViews.length : story.viewsCount} Viewers',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 21),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              if (_storyViews.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 42, horizontal: 20),
                  child: Text(
                    'No views yet. Share your story to reach friends!',
                    style: TextStyle(color: Colors.white60, fontSize: 13.5),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: _storyViews.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, indent: 68, color: Colors.white10),
                    itemBuilder: (_, i) {
                      final v = _storyViews[i];
                      return ListTile(
                        leading: EnnvoAvatar(
                          imageUrl: v.avatar,
                          fallbackName: v.name,
                          radius: 20,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                v.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (v.isVerified) const EnnvoUserBadges(isVerified: true, size: 14),
                          ],
                        ),
                        subtitle: v.username.isNotEmpty
                            ? Text(
                                '@${v.username}',
                                style: const TextStyle(color: Colors.white60, fontSize: 12),
                              )
                            : null,
                        trailing: Text(
                          formatRelativeTime(v.viewedAt),
                          style: const TextStyle(color: Colors.white54, fontSize: 11.5),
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
    if (mounted && !_isClosing) {
      _progressCtrl.forward();
      _videoCtrl?.play();
    }
  }

  Future<void> _openStoryAudioSheet(StoryItem story) async {
    _progressCtrl.stop();
    final title = (story.songTitle != null && story.songTitle!.trim().isNotEmpty)
        ? story.songTitle!.trim()
        : '${story.authorName} · Original Story Audio';
    final artist = (story.songArtist != null && story.songArtist!.trim().isNotEmpty)
        ? story.songArtist!.trim()
        : story.authorName;

    await showEnnvoSongActionSheet(
      context,
      currentUserId: widget.currentUser.uid,
      songTitle: title,
      songArtist: artist,
      songUrl: story.songUrl,
      coverUrl: story.authorAvatar,
      allowRemix: canRemixSong(
        allowRemix: story.allowRemix,
        ownerId: story.authorId,
        viewerId: widget.currentUser.uid,
      ),
      onUseSong: (song) {
        if (widget.currentUser.isDemo) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Create an account to use songs in Studio'),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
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
    if (mounted) _progressCtrl.forward();
  }

  Future<void> _shareStory(StoryItem story) async {
    _progressCtrl.stop();
    await SharePlus.instance.share(
      ShareParams(text: 'Check out ${story.authorName}\'s story on Ennvo: https://ennvo.vercel.app'),
    );
    if (mounted) _progressCtrl.forward();
  }

  @override
  Widget build(BuildContext context) {
    if (_stories.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black, body: SizedBox.shrink());
    }
    final story = _stories[_index];
    final topPad = MediaQuery.of(context).padding.top;
    final isOwnStory = story.authorId == widget.currentUser.uid;
    final isLiked = _likedStoryIds.contains(story.id);
    final hasSong = story.songUrl != null && story.songUrl!.trim().isNotEmpty;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: true),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Column(
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(6, topPad + 6, 6, 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onLongPressStart: (_) {
                          if (_isClosing) return;
                          _progressCtrl.stop();
                          _videoCtrl?.pause();
                        },
                        onLongPressEnd: (_) {
                          if (_isClosing || !mounted) return;
                          _progressCtrl.forward();
                          _videoCtrl?.play();
                        },
                        onDoubleTap: _toggleLikeStory,
                        onVerticalDragEnd: (details) {
                          if ((details.primaryVelocity ?? 0) > 350) {
                            _closeViewer();
                          }
                        },
                        onTapUp: (details) {
                          if (_isClosing) return;
                          if (_replyFocus.hasFocus) {
                            _replyFocus.unfocus();
                            return;
                          }
                          final width = MediaQuery.of(context).size.width;
                          if (details.localPosition.dx < width * 0.3) {
                            _prevStory();
                          } else {
                            _nextStory();
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            const ColoredBox(color: Colors.black),
                            if (story.isVideo && story.mediaUrl.isNotEmpty)
                              Center(
                                child: _videoReady && _videoCtrl != null
                                    ? AspectRatio(
                                        aspectRatio: _videoCtrl!.value.aspectRatio > 0
                                            ? _videoCtrl!.value.aspectRatio
                                            : 9 / 16,
                                        child: VideoPlayer(_videoCtrl!),
                                      )
                                    : Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if ((story.thumbnailUrl ?? '').trim().isNotEmpty)
                                            EnnvoMediaImage(
                                              source: story.thumbnailUrl!.trim(),
                                              fit: BoxFit.contain,
                                              width: double.infinity,
                                              height: double.infinity,
                                            ),
                                          const Center(
                                            child: CircularProgressIndicator(color: EnnvoColors.skyAccent),
                                          ),
                                        ],
                                      ),
                              )
                            else if (story.mediaUrl.isNotEmpty)
                              Center(
                                child: EnnvoMediaImage(
                                  source: story.mediaUrl,
                                  fit: BoxFit.contain,
                                  width: double.infinity,
                                  height: double.infinity,
                                  errorWidget: (_) => ColoredBox(color: _parseBg(story.bgColor)),
                                ),
                              )
                            else
                              Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [_parseBg(story.bgColor), EnnvoColors.darkRoyalBlue],
                                  ),
                                ),
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(horizontal: 28),
                                child: Text(
                                  story.text,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 25,
                                    fontWeight: FontWeight.w500,
                                    height: 1.35,
                                  ),
                                ),
                              ),

                            // Soft top & bottom scrim inside rounded card
                            IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: const [0.0, 0.22, 0.76, 1.0],
                                    colors: [
                                      Colors.black.withValues(alpha: 0.56),
                                      Colors.transparent,
                                      Colors.transparent,
                                      Colors.black.withValues(alpha: 0.52),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                            if (story.mediaUrl.isNotEmpty && story.text.trim().isNotEmpty)
                              Positioned(
                                left: 16,
                                right: 16,
                                bottom: (isOwnStory && _storyComments.isNotEmpty) ? 148 : 18,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.52),
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Text(
                                      story.text,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: Colors.white, fontSize: 14.5),
                                    ),
                                  ),
                                ),
                              ),

                            // Owner-ONLY live story comments overlay
                            if (shouldShowStoryCommentsOnScreen(
                                  storyAuthorId: story.authorId,
                                  viewerUid: widget.currentUser.uid,
                                ) &&
                                _storyComments.isNotEmpty)
                              Positioned(
                                left: 12,
                                right: 12,
                                bottom: 14,
                                child: IgnorePointer(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: _storyComments
                                        .skip(_storyComments.length > 3 ? _storyComments.length - 3 : 0)
                                        .map((c) => Container(
                                              margin: const EdgeInsets.only(top: 6),
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              constraints: const BoxConstraints(maxWidth: 280),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(alpha: 0.58),
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(
                                                  color: Colors.white.withValues(alpha: 0.16),
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment: CrossAxisAlignment.center,
                                                children: [
                                                  EnnvoAvatar(
                                                    imageUrl: c.authorAvatar,
                                                    fallbackName: c.authorName,
                                                    radius: 12,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Flexible(
                                                    child: RichText(
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                      text: TextSpan(
                                                        children: [
                                                          TextSpan(
                                                            text: '${c.authorName}  ',
                                                            style: const TextStyle(
                                                              color: EnnvoColors.skyAccent,
                                                              fontSize: 12,
                                                              fontWeight: FontWeight.w700,
                                                            ),
                                                          ),
                                                          TextSpan(
                                                            text: c.text,
                                                            style: const TextStyle(
                                                              color: Colors.white,
                                                              fontSize: 12.5,
                                                              fontWeight: FontWeight.w500,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ))
                                        .toList(),
                                  ),
                                ),
                              ),

                            if (_showHeartBurst)
                              const Center(
                                child: EnnvoHeartIcon(
                                  size: 86,
                                  color: EnnvoColors.primaryBlue,
                                  filled: true,
                                  glow: true,
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Top bar placed OUTSIDE story GestureDetector so hold/tap on X or actions never triggers story gestures or black screen!
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 8,
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: AnimatedBuilder(
                                animation: _progressCtrl,
                                builder: (_, __) => Row(
                                  children: List.generate(_stories.length, (i) {
                                    final val = i < _index ? 1.0 : (i == _index ? _progressCtrl.value : 0.0);
                                    return Expanded(
                                      child: Container(
                                        height: 2.8,
                                        margin: const EdgeInsets.symmetric(horizontal: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.28),
                                          borderRadius: BorderRadius.circular(2),
                                        ),
                                        child: FractionallySizedBox(
                                          alignment: Alignment.centerLeft,
                                          widthFactor: val,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(2),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                EnnvoAvatar(
                                  imageUrl: story.authorAvatar,
                                  fallbackName: story.authorName,
                                  radius: 17,
                                  ringColor: EnnvoColors.primaryBlue,
                                  ringWidth: 1.5,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              story.authorName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          EnnvoUserBadges(
                                            isVerified: story.authorVerified,
                                            isCeo: story.authorCeo,
                                            isCreator: story.authorCreator,
                                            size: 14,
                                          ),
                                        ],
                                      ),
                                      Row(
                                        children: [
                                          Text(
                                            formatRelativeTime(story.createdAt),
                                            style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11),
                                          ),
                                          if (story.songTitle != null && story.songTitle!.trim().isNotEmpty) ...[
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: GestureDetector(
                                                onTap: () => _openStoryAudioSheet(story),
                                                child: Text(
                                                  '♪ ${story.songTitle}',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: EnnvoColors.skyAccent,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (hasSong)
                                  ValueListenableBuilder<bool>(
                                    valueListenable: EnnvoAudioPlaybackService.instance.isMuted,
                                    builder: (_, muted, __) => IconButton(
                                      onPressed: EnnvoAudioPlaybackService.instance.toggleMute,
                                      tooltip: muted ? 'Unmute Song' : 'Mute Song',
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                IconButton(
                                  onPressed: () => _openStoryAudioSheet(story),
                                  tooltip: 'Story Audio',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.music_note_rounded, color: Colors.white, size: 21),
                                ),
                                if (isOwnStory)
                                  IconButton(
                                    onPressed: () => _confirmDeleteStory(story),
                                    tooltip: 'Delete Story',
                                    visualDensity: VisualDensity.compact,
                                    icon: const EnnvoDeleteIcon(size: 20, color: Color(0xFFFCA5A5)),
                                  ),
                                IconButton(
                                  onPressed: _closeViewer,
                                  tooltip: 'Close',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.close_rounded, color: Colors.white, size: 23),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom OUTSIDE bar: Message pill on LEFT + Heart & Share icons on RIGHT
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: isOwnStory
                          ? GestureDetector(
                              onTap: () => _openStoryViewersSheet(story),
                              behavior: HitTestBehavior.opaque,
                              child: Container(
                                height: 44,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                                ),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.visibility_rounded,
                                      color: EnnvoColors.skyAccent,
                                      size: 19,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${_storyViews.isNotEmpty ? _storyViews.length : story.viewsCount} ${(_storyViews.isNotEmpty ? _storyViews.length : story.viewsCount) == 1 ? 'view' : 'views'}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (_storyComments.isNotEmpty) ...[
                                      const SizedBox(width: 10),
                                      Container(
                                        width: 4,
                                        height: 4,
                                        decoration: const BoxDecoration(
                                          color: Colors.white54,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        '${_storyComments.length} ${_storyComments.length == 1 ? 'comment' : 'comments'}',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                    const Spacer(),
                                    const Icon(
                                      Icons.keyboard_arrow_up_rounded,
                                      color: Colors.white70,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : Container(
                              height: 44,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _replyCtrl,
                                      focusNode: _replyFocus,
                                      style: const TextStyle(color: Colors.white, fontSize: 14),
                                      textInputAction: TextInputAction.send,
                                      onSubmitted: _sendReply,
                                      decoration: InputDecoration(
                                        hintText: 'Comment on story...',
                                        hintStyle: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.72),
                                          fontSize: 14,
                                        ),
                                        border: InputBorder.none,
                                        isDense: true,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ),
                                  ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: _replyCtrl,
                                    builder: (_, val, __) {
                                      if (val.text.trim().isEmpty) return const SizedBox.shrink();
                                      return GestureDetector(
                                        onTap: () => _sendReply(_replyCtrl.text),
                                        child: const Padding(
                                          padding: EdgeInsets.only(left: 8),
                                          child: EnnvoSendIcon(size: 18, color: EnnvoColors.primaryBlue),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: _toggleLikeStory,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: EnnvoHeartIcon(
                            size: 25,
                            color: isLiked ? EnnvoColors.primaryBlue : Colors.white,
                            filled: isLiked,
                            glow: isLiked,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () => _shareStory(story),
                      behavior: HitTestBehavior.opaque,
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: EnnvoIonShareIcon(size: 24, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
