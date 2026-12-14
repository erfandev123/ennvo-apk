import 'package:flutter/material.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/reels_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';

class ReelCommentsSheet extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final VoidCallback onCommentAdded;
  final ValueChanged<EnnvoUser>? onOpenProfile;

  const ReelCommentsSheet({
    super.key,
    required this.reel,
    required this.currentUser,
    required this.onCommentAdded,
    this.onOpenProfile,
  });

  @override
  State<ReelCommentsSheet> createState() => _ReelCommentsSheetState();
}

class _ReelCommentsSheetState extends State<ReelCommentsSheet> {
  static const List<String> _quickEmojis = ['💙', '🔥', '😂', '👏', '😍', '🙌', '✨'];

  final TextEditingController _commentCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final List<ReelComment> _optimisticComments = [];
  final Set<String> _likedIds = {};
  String? _replyParentId;
  String? _replyToName;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _commentCtrl.addListener(() {
      final nonEmpty = _commentCtrl.text.trim().isNotEmpty;
      if (nonEmpty != _hasText) {
        setState(() => _hasText = nonEmpty);
      }
    });
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _submitComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty) return;

    final pending = ReelComment(
      id: 'local_${DateTime.now().millisecondsSinceEpoch}',
      authorId: widget.currentUser.uid,
      authorName: widget.currentUser.name,
      authorAvatar: widget.currentUser.avatar,
      text: text,
      parentId: _replyParentId,
      replyToName: _replyToName,
      createdAt: DateTime.now(),
      pending: true,
    );

    final pId = _replyParentId;
    final rName = _replyToName;

    setState(() {
      _optimisticComments.insert(0, pending);
      _commentCtrl.clear();
      _replyParentId = null;
      _replyToName = null;
    });

    widget.onCommentAdded();

    try {
      await ReelsService.instance.addComment(
        postId: widget.reel.id,
        user: widget.currentUser,
        text: text,
        parentId: pId,
        replyToName: rName,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E121B) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.74,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: muted.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 10, 8),
            child: Row(
              children: [
                Text(
                  'Comments · ${formatCompactCount(widget.reel.commentsCount)}',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: fg),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: muted, size: 21),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
          Expanded(
            child: StreamBuilder<List<ReelComment>>(
              stream: ReelsService.instance.subscribeComments(widget.reel.id),
              builder: (context, snapshot) {
                final remote = snapshot.data ?? const <ReelComment>[];
                final remoteTexts = remote.map((c) => '${c.authorId}:${c.text}').toSet();
                final stillPending = _optimisticComments
                    .where((o) => !remoteTexts.contains('${o.authorId}:${o.text}'))
                    .toList();
                final combined = [...stillPending, ...remote];

                if (snapshot.connectionState == ConnectionState.waiting && combined.isEmpty) {
                  return const Center(
                    child: CircularProgressIndicator(color: EnnvoColors.primaryBlue, strokeWidth: 2.2),
                  );
                }

                if (combined.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chat_bubble_outline_rounded, size: 42, color: muted.withValues(alpha: 0.35)),
                        const SizedBox(height: 10),
                        Text('No comments yet', style: TextStyle(fontSize: 15, color: fg)),
                        const SizedBox(height: 4),
                        Text('Be the first to share a thought', style: TextStyle(fontSize: 13, color: muted)),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: combined.length,
                  itemBuilder: (context, idx) {
                    final c = combined[idx];
                    final isCreator = c.authorId == widget.reel.authorId;
                    final isLiked = _likedIds.contains(c.id);
                    final displayLikes = c.likesCount + (isLiked ? 1 : 0);

                    return Padding(
                      padding: EdgeInsets.only(bottom: 16, left: c.parentId != null ? 36 : 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () {
                              if (widget.onOpenProfile != null) {
                                Navigator.of(context).pop();
                                widget.onOpenProfile!(
                                  EnnvoUser(
                                    uid: c.authorId,
                                    name: c.authorName,
                                    username: sanitizeUsername(c.authorName),
                                    email: '',
                                    avatar: c.authorAvatar,
                                  ),
                                );
                              }
                            },
                            child: EnnvoAvatar(
                              imageUrl: c.authorAvatar,
                              fallbackName: c.authorName,
                              radius: c.parentId != null ? 14 : 17,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        c.authorName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w500,
                                          color: fg,
                                        ),
                                      ),
                                    ),
                                    if (isCreator) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          'Creator',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: EnnvoColors.primaryBlue,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(width: 6),
                                    Text(
                                      c.pending ? 'Sending' : formatRelativeTime(c.createdAt),
                                      style: TextStyle(fontSize: 11.5, color: muted),
                                    ),
                                  ],
                                ),
                                if (c.replyToName != null && c.replyToName!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      'Replying to @${c.replyToName}',
                                      style: const TextStyle(fontSize: 11.5, color: EnnvoColors.primaryBlue),
                                    ),
                                  ),
                                const SizedBox(height: 3),
                                Text(
                                  c.text,
                                  style: TextStyle(fontSize: 14, color: fg.withValues(alpha: 0.92), height: 1.35),
                                ),
                                const SizedBox(height: 5),
                                GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _replyParentId = c.parentId ?? c.id;
                                      _replyToName = c.authorName;
                                    });
                                    _focusNode.requestFocus();
                                  },
                                  child: Text(
                                    'Reply',
                                    style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            children: [
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    if (isLiked) {
                                      _likedIds.remove(c.id);
                                    } else {
                                      _likedIds.add(c.id);
                                    }
                                  });
                                  ReelsService.instance.toggleCommentLike(
                                    postId: widget.reel.id,
                                    commentId: c.id,
                                    userId: widget.currentUser.uid,
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(
                                    isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                    size: 18,
                                    color: isLiked ? EnnvoColors.primaryBlue : muted,
                                  ),
                                ),
                              ),
                              if (displayLikes > 0)
                                Text(
                                  formatCompactCount(displayLikes),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isLiked ? EnnvoColors.primaryBlue : muted,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          // Quick Emoji Reaction Strip
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider)),
            ),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _quickEmojis.length,
              separatorBuilder: (_, __) => const SizedBox(width: 14),
              itemBuilder: (_, idx) => GestureDetector(
                onTap: () {
                  final emoji = _quickEmojis[idx];
                  _commentCtrl.text = '${_commentCtrl.text}$emoji';
                  _commentCtrl.selection = TextSelection.fromPosition(
                    TextPosition(offset: _commentCtrl.text.length),
                  );
                },
                child: Center(
                  child: Text(_quickEmojis[idx], style: const TextStyle(fontSize: 20)),
                ),
              ),
            ),
          ),
          if (_replyToName != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: EnnvoColors.primaryBlue.withValues(alpha: 0.08),
              child: Row(
                children: [
                  Text(
                    'Replying to $_replyToName',
                    style: const TextStyle(fontSize: 12.5, color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w500),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(() {
                      _replyParentId = null;
                      _replyToName = null;
                    }),
                    child: const Icon(Icons.close_rounded, size: 16, color: EnnvoColors.primaryBlue),
                  ),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              child: Row(
                children: [
                  EnnvoAvatar(
                    imageUrl: widget.currentUser.avatar,
                    fallbackName: widget.currentUser.name,
                    radius: 17,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.07) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.42)),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _commentCtrl,
                              focusNode: _focusNode,
                              style: TextStyle(fontSize: 14, color: fg),
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _submitComment(),
                              decoration: InputDecoration(
                                hintText: 'Add a comment...',
                                hintStyle: TextStyle(color: muted, fontSize: 14),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: _hasText ? _submitComment : null,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Icon(
                                _hasText ? Icons.send_rounded : Icons.mic_none_rounded,
                                size: 20,
                                color: _hasText ? EnnvoColors.primaryBlue : muted,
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
          ),
        ],
      ),
    );
  }
}
