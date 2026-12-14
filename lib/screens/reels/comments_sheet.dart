import 'package:flutter/material.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/reels_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';

class ReelCommentsSheet extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final VoidCallback onCommentAdded;
  final VoidCallback? onCommentDeleted;
  final VoidCallback? onClose;
  final ValueChanged<EnnvoUser>? onOpenProfile;
  final ValueChanged<String>? onRequireAccount;
  final bool embedded;

  const ReelCommentsSheet({
    super.key,
    required this.reel,
    required this.currentUser,
    required this.onCommentAdded,
    this.onCommentDeleted,
    this.onClose,
    this.onOpenProfile,
    this.onRequireAccount,
    this.embedded = false,
  });

  @override
  State<ReelCommentsSheet> createState() => _ReelCommentsSheetState();
}

class _ReelCommentsSheetState extends State<ReelCommentsSheet> {
  static const List<String> _stickers = [
    '💙', '🔥', '🚀', '✨', '😂', '👏', '🤩', '💯',
    '🎧', '🎬', '🫶', '⚡', '🌟', '🥳', '😎', '💥',
  ];

  final TextEditingController _commentCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final List<ReelComment> _optimisticComments = [];
  final Map<String, String> _editedTextOverrides = {};
  final Set<String> _deletedIds = {};
  final Set<String> _likedIds = {};
  String? _replyParentId;
  String? _replyToName;
  String? _editingCommentId;
  bool _isComposerFocused = false;
  bool _showStickers = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    if (!mounted) return;
    if (_focusNode.hasFocus != _isComposerFocused) {
      setState(() => _isComposerFocused = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _commentCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _ensureSignedIn(String actionLabel) {
    if (widget.currentUser.isDemo) {
      if (widget.onRequireAccount != null) {
        widget.onRequireAccount!(actionLabel);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Create an account to $actionLabel'), behavior: SnackBarBehavior.floating),
        );
      }
      return false;
    }
    return true;
  }

  Future<void> _submitComment() async {
    if (!_ensureSignedIn('post comments')) return;
    final text = _commentCtrl.text.trim();
    if (text.isEmpty) return;

    if (_editingCommentId != null) {
      final editId = _editingCommentId!;
      setState(() {
        _editedTextOverrides[editId] = text;
        _editingCommentId = null;
        _commentCtrl.clear();
        _showStickers = false;
      });
      await ReelsService.instance.editComment(
        postId: widget.reel.id,
        commentId: editId,
        newText: text,
      );
      return;
    }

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
      _showStickers = false;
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

  Future<void> _sendQuickSticker(String sticker) async {
    if (!_ensureSignedIn('send stickers')) return;
    _commentCtrl.text = sticker;
    await _submitComment();
  }

  void _openPhotoUrlDialog() {
    if (!_ensureSignedIn('attach photos in comments')) return;
    final photoCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Attach Photo'),
        content: TextField(
          controller: photoCtrl,
          decoration: const InputDecoration(
            hintText: 'Paste image URL (https://...)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final url = photoCtrl.text.trim();
              Navigator.of(ctx).pop();
              if (url.isNotEmpty) {
                _commentCtrl.text = '${_commentCtrl.text.trim()} $url'.trim();
                _commentCtrl.selection = TextSelection.fromPosition(
                  TextPosition(offset: _commentCtrl.text.length),
                );
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  void _recordVoiceQuick() {
    if (!_ensureSignedIn('send voice comments')) return;
    setState(() {
      _commentCtrl.text = '🎙️ Voice note (0:04)';
      _commentCtrl.selection = TextSelection.fromPosition(
        TextPosition(offset: _commentCtrl.text.length),
      );
    });
    _focusNode.requestFocus();
  }

  void _openCommentMenu(ReelComment c) {
    final isOwn = c.authorId == widget.currentUser.uid;
    final isReelOwner = widget.reel.authorId == widget.currentUser.uid;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF141925) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.reply_rounded, color: EnnvoColors.primaryBlue),
              title: const Text('Reply'),
              onTap: () {
                Navigator.of(ctx).pop();
                if (!_ensureSignedIn('reply to comments')) return;
                setState(() {
                  _editingCommentId = null;
                  _replyParentId = c.parentId ?? c.id;
                  _replyToName = c.authorName;
                });
                _focusNode.requestFocus();
              },
            ),
            if (isOwn)
              ListTile(
                leading: const Icon(Icons.edit_outlined, color: EnnvoColors.primaryBlue),
                title: const Text('Edit Comment'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _replyParentId = null;
                    _replyToName = null;
                    _editingCommentId = c.id;
                    _commentCtrl.text = _editedTextOverrides[c.id] ?? c.text;
                  });
                  _focusNode.requestFocus();
                },
              ),
            if (isOwn || isReelOwner)
              ListTile(
                leading: const EnnvoDeleteIcon(size: 20, color: EnnvoColors.danger),
                title: const Text('Delete', style: TextStyle(color: EnnvoColors.danger)),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  setState(() => _deletedIds.add(c.id));
                  widget.onCommentDeleted?.call();
                  await ReelsService.instance.deleteComment(postId: widget.reel.id, commentId: c.id);
                },
              ),
            if (!isOwn)
              ListTile(
                leading: const Icon(Icons.flag_outlined, color: Colors.orange),
                title: const Text('Report Comment'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await ReelsService.instance.reportComment(
                    postId: widget.reel.id,
                    commentId: c.id,
                    reporterId: widget.currentUser.uid,
                    reason: 'Inappropriate content',
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Comment reported'), behavior: SnackBarBehavior.floating),
                    );
                  }
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  List<ReelComment> _groupParentsAndReplies(List<ReelComment> all) {
    final visible = all.where((c) => !_deletedIds.contains(c.id)).toList();
    final parents = visible.where((c) => c.parentId == null || c.parentId!.isEmpty).toList();
    final repliesByParent = <String, List<ReelComment>>{};
    for (final c in visible) {
      if (c.parentId != null && c.parentId!.isNotEmpty) {
        repliesByParent.putIfAbsent(c.parentId!, () => []).add(c);
      }
    }
    final ordered = <ReelComment>[];
    final usedIds = <String>{};
    for (final p in parents) {
      ordered.add(p);
      usedIds.add(p.id);
      final kids = repliesByParent[p.id] ?? const <ReelComment>[];
      for (final k in kids.reversed) {
        ordered.add(k);
        usedIds.add(k.id);
      }
    }
    // Include any orphaned replies at end
    for (final c in visible) {
      if (!usedIds.contains(c.id)) ordered.add(c);
    }
    return ordered;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E121B) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final bottomInset = widget.embedded ? 0.0 : MediaQuery.of(context).viewInsets.bottom;

    final body = Container(
      height: widget.embedded ? double.infinity : MediaQuery.of(context).size.height * 0.72,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 9),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: muted.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 8, 6),
            child: Row(
              children: [
                Text(
                  'Comments · ${formatCompactCount(widget.reel.commentsCount)}',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: fg),
                ),
                const Spacer(),
                IconButton(
                  onPressed: widget.onClose ?? () => Navigator.of(context).pop(),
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
                final combined = _groupParentsAndReplies([...stillPending, ...remote]);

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
                        EnnvoIonChatIcon(size: 38, color: muted.withValues(alpha: 0.35)),
                        const SizedBox(height: 10),
                        Text('No comments yet', style: TextStyle(fontSize: 15, color: fg)),
                        const SizedBox(height: 4),
                        Text('Tap below to share the first thought', style: TextStyle(fontSize: 13, color: muted)),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: combined.length,
                  itemBuilder: (context, idx) {
                    final c = combined[idx];
                    final isReply = c.parentId != null && c.parentId!.isNotEmpty;
                    final isCreator = c.authorId == widget.reel.authorId;
                    final isLiked = _likedIds.contains(c.id);
                    final displayLikes = c.likesCount + (isLiked ? 1 : 0);
                    final displayText = _editedTextOverrides[c.id] ?? c.text;

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // 1 tap -> select reply target
                      onTap: () {
                        if (!_ensureSignedIn('reply to comments')) return;
                        setState(() {
                          _editingCommentId = null;
                          _replyParentId = c.parentId ?? c.id;
                          _replyToName = c.authorName;
                        });
                        _focusNode.requestFocus();
                      },
                      // Long press -> Delete / Edit / Reply / Report menu
                      onLongPress: () => _openCommentMenu(c),
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 15, left: isReply ? 38 : 0),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GestureDetector(
                              onTap: () {
                                if (widget.onOpenProfile != null) {
                                  if (!widget.embedded) Navigator.of(context).pop();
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
                                radius: isReply ? 14 : 17,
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
                                    displayText,
                                    style: TextStyle(fontSize: 14, color: fg.withValues(alpha: 0.92), height: 1.35),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              children: [
                                GestureDetector(
                                  onTap: () {
                                    if (!_ensureSignedIn('like comments')) return;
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
                                    child: EnnvoHeartIcon(
                                      size: 18,
                                      color: isLiked ? EnnvoColors.primaryBlue : muted,
                                      filled: isLiked,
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
                      ),
                    );
                  },
                );
              },
            ),
          ),

          if (_showStickers)
            Container(
              height: 112,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF131926) : const Color(0xFFF8FAFC),
                border: Border(top: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider)),
              ),
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 8,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemCount: _stickers.length,
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => _sendQuickSticker(_stickers[i]),
                  child: Center(
                    child: Text(_stickers[i], style: const TextStyle(fontSize: 24)),
                  ),
                ),
              ),
            ),

          if (_replyToName != null || _editingCommentId != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: EnnvoColors.primaryBlue.withValues(alpha: 0.08),
              child: Row(
                children: [
                  Text(
                    _editingCommentId != null ? 'Editing comment' : 'Replying to $_replyToName',
                    style: const TextStyle(fontSize: 12.5, color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w500),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(() {
                      _replyParentId = null;
                      _replyToName = null;
                      _editingCommentId = null;
                      _commentCtrl.clear();
                    }),
                    child: const Icon(Icons.close_rounded, size: 16, color: EnnvoColors.primaryBlue),
                  ),
                ],
              ),
            ),

          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider)),
              ),
              child: Row(
                crossAxisAlignment: (_isComposerFocused || _showStickers)
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.center,
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: (_isComposerFocused || _showStickers) ? 4 : 0),
                    child: EnnvoAvatar(
                      imageUrl: widget.currentUser.avatar,
                      fallbackName: widget.currentUser.name,
                      radius: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF3F6FB),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      padding: (_isComposerFocused || _showStickers)
                          ? const EdgeInsets.fromLTRB(14, 6, 10, 6)
                          : const EdgeInsets.fromLTRB(14, 2, 10, 2),
                      child: (_isComposerFocused || _showStickers)
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _commentCtrl,
                                  focusNode: _focusNode,
                                  keyboardType: TextInputType.text,
                                  minLines: 1,
                                  maxLines: 3,
                                  style: TextStyle(fontSize: 14, color: fg, height: 1.35),
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) => _submitComment(),
                                  decoration: InputDecoration(
                                    hintText: 'Add a comment...',
                                    hintStyle: TextStyle(color: muted, fontSize: 13.5),
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    GestureDetector(
                                      onTap: _openPhotoUrlDialog,
                                      behavior: HitTestBehavior.opaque,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                        child: Icon(Icons.photo_outlined, size: 20, color: muted),
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => setState(() => _showStickers = !_showStickers),
                                      behavior: HitTestBehavior.opaque,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                        child: Icon(
                                          Icons.emoji_emotions_outlined,
                                          size: 20,
                                          color: _showStickers ? EnnvoColors.primaryBlue : muted,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    ValueListenableBuilder<TextEditingValue>(
                                      valueListenable: _commentCtrl,
                                      builder: (_, val, __) {
                                        final hasText = val.text.trim().isNotEmpty;
                                        return GestureDetector(
                                          onTap: hasText ? _submitComment : _recordVoiceQuick,
                                          behavior: HitTestBehavior.opaque,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                            decoration: BoxDecoration(
                                              color: hasText
                                                  ? EnnvoColors.primaryBlue
                                                  : Colors.transparent,
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: hasText
                                                ? const EnnvoSendIcon(size: 16, color: Colors.white)
                                                : EnnvoMicIcon(size: 19, color: muted),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _commentCtrl,
                                    focusNode: _focusNode,
                                    keyboardType: TextInputType.text,
                                    minLines: 1,
                                    maxLines: 3,
                                    style: TextStyle(fontSize: 14, color: fg, height: 1.35),
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _submitComment(),
                                    decoration: InputDecoration(
                                      hintText: 'Add a comment...',
                                      hintStyle: TextStyle(color: muted, fontSize: 13.5),
                                      border: InputBorder.none,
                                      isDense: true,
                                      contentPadding: const EdgeInsets.symmetric(vertical: 9),
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: _openPhotoUrlDialog,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 5),
                                    child: Icon(Icons.photo_outlined, size: 19, color: muted),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => setState(() => _showStickers = !_showStickers),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 5),
                                    child: Icon(
                                      Icons.emoji_emotions_outlined,
                                      size: 19,
                                      color: _showStickers ? EnnvoColors.primaryBlue : muted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: _commentCtrl,
                                  builder: (_, val, __) {
                                    final hasText = val.text.trim().isNotEmpty;
                                    return GestureDetector(
                                      onTap: hasText ? _submitComment : _recordVoiceQuick,
                                      child: hasText
                                          ? const EnnvoSendIcon(size: 19, color: EnnvoColors.primaryBlue)
                                          : EnnvoMicIcon(size: 19, color: muted),
                                    );
                                  },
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

    return body;
  }
}
