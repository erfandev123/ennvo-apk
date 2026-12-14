import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../models/story_item.dart';
import '../../services/chat_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';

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
  bool _sending = false;
  String? _floatingEmoji;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.stories.length - 1);
    _progressCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 5))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _nextStory();
        }
      });
    _progressCtrl.forward();
    _replyFocus.addListener(() {
      if (_replyFocus.hasFocus) {
        _progressCtrl.stop();
      } else {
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

  Future<void> _sendReply(String text) async {
    final clean = text.trim();
    if (clean.isEmpty || _sending) return;
    final story = widget.stories[_index];
    if (story.authorId == widget.currentUser.uid) return;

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
      if (mounted) {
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

  void _triggerEmoji(String emoji) {
    setState(() => _floatingEmoji = emoji);
    Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _floatingEmoji = null);
    });
    _sendReply(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.stories[_index];
    final topPad = MediaQuery.of(context).padding.top;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onLongPressStart: (_) => _progressCtrl.stop(),
        onLongPressEnd: (_) => _progressCtrl.forward(),
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 350) {
            Navigator.of(context).pop();
          }
        },
        onTapUp: (details) {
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
              CachedNetworkImage(
                imageUrl: story.mediaUrl,
                fit: BoxFit.cover,
                memCacheWidth: 900,
                errorWidget: (_, __, ___) => ColoredBox(color: _parseBg(story.bgColor)),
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
                  style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w500, height: 1.35),
                ),
              ),

            // Top & bottom scrim
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.2, 0.72, 1.0],
                    colors: [
                      Colors.black.withValues(alpha: 0.55),
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.68),
                    ],
                  ),
                ),
              ),
            ),

            if (story.mediaUrl.isNotEmpty && story.text.trim().isNotEmpty)
              Positioned(
                left: 20,
                right: 20,
                bottom: 118 + bottomInset,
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
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    ),
                  ),
                ),
              ),

            if (_floatingEmoji != null)
              Center(
                child: Text(_floatingEmoji!, style: const TextStyle(fontSize: 74)),
              ),

            // Segmented Progress + Author Bar
            Positioned(
              top: topPad + 8,
              left: 12,
              right: 12,
              child: Column(
                children: [
                  AnimatedBuilder(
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
                            Text(
                              formatRelativeTime(story.createdAt),
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Story Quick Emoji + Reply Composer
            if (story.authorId != widget.currentUser.uid)
              Positioned(
                left: 12,
                right: 12,
                bottom: 12 + bottomInset,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: ['💙', '🔥', '😂', '👏', '😍']
                            .map((e) => GestureDetector(
                                  onTap: () => _triggerEmoji(e),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Text(e, style: const TextStyle(fontSize: 22)),
                                  ),
                                ))
                            .toList(),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _replyCtrl,
                              focusNode: _replyFocus,
                              style: const TextStyle(color: Colors.white, fontSize: 13.5),
                              textInputAction: TextInputAction.send,
                              onSubmitted: _sendReply,
                              decoration: InputDecoration(
                                hintText: 'Reply to ${story.authorName}...',
                                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13.5),
                                filled: true,
                                fillColor: Colors.black.withValues(alpha: 0.45),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(999),
                                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(999),
                                  borderSide: const BorderSide(color: EnnvoColors.primaryBlue),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () => _sendReply(_replyCtrl.text),
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: const BoxDecoration(
                                color: EnnvoColors.primaryBlue,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                            ),
                          ),
                        ],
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
