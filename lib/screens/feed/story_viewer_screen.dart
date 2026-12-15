import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../models/story_item.dart';
import '../../services/chat_service.dart';
import '../../theme/ennvo_theme.dart';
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
  late int _index;
  late AnimationController _progressCtrl;
  final TextEditingController _replyCtrl = TextEditingController();
  final FocusNode _replyFocus = FocusNode();
  final Set<String> _likedStoryIds = {};
  bool _sending = false;
  bool _showHeartBurst = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.stories.length - 1);
    _progressCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 6))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _nextStory();
        }
      });
    _progressCtrl.forward();
    _replyFocus.addListener(() {
      if (_replyFocus.hasFocus) {
        _progressCtrl.stop();
      } else if (mounted) {
        _progressCtrl.forward();
      }
    });
  }

  @override
  void dispose() {
    _progressCtrl.dispose();
    _replyCtrl.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  void _nextStory() {
    if (_index < widget.stories.length - 1) {
      setState(() => _index += 1);
      _progressCtrl.forward(from: 0);
    } else {
      Navigator.of(context).pop();
    }
  }

  void _prevStory() {
    if (_index > 0) {
      setState(() => _index -= 1);
      _progressCtrl.forward(from: 0);
    } else {
      _progressCtrl.forward(from: 0);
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
    final story = widget.stories[_index];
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
      final target = EnnvoUser(
        uid: story.authorId,
        name: story.authorName,
        username: sanitizeUsername(story.authorName),
        email: '',
        avatar: story.authorAvatar,
        isVerified: story.authorVerified,
      );
      final conv = await ChatService.instance.getOrCreateDirectConversation(
        currentUser: widget.currentUser,
        otherUser: target,
      );
      await ChatService.instance.sendMessage(
        conversationId: conv.id,
        sender: widget.currentUser,
        recipientId: target.uid,
        type: 'text',
        content: clean,
        storyReply: StoryReplyPayload(
          storyId: story.id,
          authorName: story.authorName,
          previewText: story.text,
          mediaUrl: story.mediaUrl,
        ),
      );
      if (!silentToast && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Reply sent to ${story.authorName}'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(milliseconds: 1400),
          ),
        );
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toggleLikeStory() {
    final story = widget.stories[_index];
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
      if (!widget.currentUser.isDemo && story.authorId != widget.currentUser.uid) {
        _sendReply('💙', silentToast: true);
      }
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
    await Share.share(
      'Check out ${story.authorName}\'s story on Ennvo: https://ennvo.vercel.app',
    );
    if (mounted) _progressCtrl.forward();
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.stories[_index];
    final topPad = MediaQuery.of(context).padding.top;
    final isOwnStory = story.authorId == widget.currentUser.uid;
    final isLiked = _likedStoryIds.contains(story.id);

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
                  borderRadius: BorderRadius.circular(28),
                  child: GestureDetector(
                    onLongPressStart: (_) => _progressCtrl.stop(),
                    onLongPressEnd: (_) => _progressCtrl.forward(),
                    onDoubleTap: _toggleLikeStory,
                    onVerticalDragEnd: (details) {
                      if ((details.primaryVelocity ?? 0) > 350) {
                        Navigator.of(context).pop();
                      }
                    },
                    onTapUp: (details) {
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
                        if (story.mediaUrl.isNotEmpty)
                          EnnvoMediaImage(
                            source: story.mediaUrl,
                            fit: BoxFit.cover,
                            memCacheWidth: 900,
                            errorWidget: (_) => ColoredBox(color: _parseBg(story.bgColor)),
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
                                fontSize: 24,
                                fontWeight: FontWeight.w500,
                                height: 1.35,
                              ),
                            ),
                          ),

                        // Soft top & bottom gradient scrim inside rounded card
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
                            bottom: 18,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.52),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(
                                  story.text,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white, fontSize: 14.5),
                                ),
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

                        // Top inside card: Progress bars + Author info + Music Note + Close X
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
                                    children: List.generate(widget.stories.length, (i) {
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
                                            if (story.authorVerified) ...[
                                              const SizedBox(width: 4),
                                              const EnnvoVerifiedBadge(size: 14),
                                            ],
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
                                  IconButton(
                                    onPressed: () => _openStoryAudioSheet(story),
                                    tooltip: 'Story Audio',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.music_note_rounded, color: Colors.white, size: 22),
                                  ),
                                  IconButton(
                                    onPressed: () => Navigator.of(context).pop(),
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
            ),

            // Bottom OUTSIDE bar: Message pill on LEFT + Heart & Share icons on RIGHT
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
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
                                readOnly: isOwnStory,
                                style: const TextStyle(color: Colors.white, fontSize: 14),
                                textInputAction: TextInputAction.send,
                                onSubmitted: _sendReply,
                                decoration: InputDecoration(
                                  hintText: isOwnStory ? 'Your story' : 'Message...',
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
                            if (!isOwnStory)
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
