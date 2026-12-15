import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/audio_playback_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/reels_service.dart';
import '../../services/sticker_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';

class ReelCommentsSheet extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final VoidCallback onCommentAdded;
  final VoidCallback? onCommentDeleted;
  final VoidCallback? onClose;
  final ValueChanged<EnnvoUser>? onOpenProfile;
  final ValueChanged<String>? onRequireAccount;
  final bool embedded;
  final bool autoFocusComposer;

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
    this.autoFocusComposer = false,
  });

  @override
  State<ReelCommentsSheet> createState() => _ReelCommentsSheetState();
}

class _CommentThread {
  final ReelComment parent;
  final List<ReelComment> replies;

  const _CommentThread({required this.parent, required this.replies});
}

class _ReelCommentsSheetState extends State<ReelCommentsSheet> with WidgetsBindingObserver {
  static const List<String> _bigEmojis = [
    '💙', '🔥', '😂', '😍', '🤩', '🙌', '👏', '🥳',
    '🚀', '✨', '💯', '🫶', '😭', '🤯', '😎', '💥',
  ];

  final ImagePicker _picker = ImagePicker();
  final AudioRecorder _audioRecorder = AudioRecorder();
  final TextEditingController _commentCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();

  final List<ReelComment> _optimisticComments = [];
  final Map<String, String> _editedTextOverrides = {};
  final Set<String> _deletedIds = {};
  final Set<String> _likedIds = {};
  final Set<String> _expandedReplyParents = {};

  List<EnnvoStickerItem> _stickers = EnnvoStickerService.builtInStickers;
  final List<EnnvoStickerItem> _gifs = EnnvoStickerService.builtInGifs;

  int _visibleParentCount = 15;
  int _totalParentCount = 0;
  bool _wasKeyboardVisible = false;

  String? _replyParentId;
  String? _replyToName;
  String? _editingCommentId;
  bool _isComposerFocused = false;
  bool _showRichDrawer = false;
  int _richTab = 0; // 0 = Stickers, 1 = GIFs, 2 = Big Emoji

  bool _uploadingMedia = false;
  bool _isRecordingVoice = false;
  int _recordSec = 0;
  Timer? _recordTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusNode.addListener(_handleFocusChange);
    _scrollCtrl.addListener(_handleScroll);
    _loadStickers();
    if (widget.autoFocusComposer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  Future<void> _loadStickers() async {
    final all = await EnnvoStickerService.instance.fetchAllStickers();
    if (mounted && all.isNotEmpty) {
      setState(() => _stickers = all.where((s) => s.type != 'gif').toList());
    }
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    if (_wasKeyboardVisible && inset < 20 && _focusNode.hasFocus && !_showRichDrawer) {
      _focusNode.unfocus();
    }
    _wasKeyboardVisible = inset > 50;
  }

  void _handleScroll() {
    if (!_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.extentAfter < 220 && _visibleParentCount < _totalParentCount) {
      setState(() => _visibleParentCount += 15);
    }
  }

  void _handleFocusChange() {
    if (!mounted) return;
    if (_focusNode.hasFocus != _isComposerFocused) {
      setState(() => _isComposerFocused = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordTimer?.cancel();
    _audioRecorder.dispose();
    _scrollCtrl.removeListener(_handleScroll);
    _scrollCtrl.dispose();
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

  Future<void> _submitComment({
    String mediaType = 'text',
    String? mediaUrl,
    String? stickerType,
    int? audioDurationSec,
    String? bigEmoji,
    String? overrideText,
  }) async {
    if (!_ensureSignedIn('post comments')) return;
    final text = (overrideText ?? _commentCtrl.text).trim();
    if (text.isEmpty && mediaUrl == null && bigEmoji == null) return;

    if (_editingCommentId != null && mediaType == 'text') {
      final editId = _editingCommentId!;
      setState(() {
        _editedTextOverrides[editId] = text;
        _editingCommentId = null;
        _commentCtrl.clear();
        _showRichDrawer = false;
      });
      _focusNode.unfocus();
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
      authorVerified: widget.currentUser.isVerified,
      authorCeo: widget.currentUser.isCeo,
      authorCreator: widget.currentUser.isCreator,
      text: text,
      mediaType: mediaType,
      mediaUrl: mediaUrl,
      stickerType: stickerType,
      audioDurationSec: audioDurationSec,
      bigEmoji: bigEmoji,
      parentId: _replyParentId,
      replyToName: _replyToName,
      createdAt: DateTime.now(),
      pending: true,
    );

    final pId = _replyParentId;
    final rName = _replyToName;

    setState(() {
      _optimisticComments.insert(0, pending);
      if (pId != null) _expandedReplyParents.add(pId);
      if (mediaType == 'text') _commentCtrl.clear();
      _replyParentId = null;
      _replyToName = null;
      _showRichDrawer = false;
    });
    if (mediaType == 'text') _focusNode.unfocus();

    widget.onCommentAdded();

    try {
      await ReelsService.instance.addComment(
        postId: widget.reel.id,
        user: widget.currentUser,
        text: text,
        mediaType: mediaType,
        mediaUrl: mediaUrl,
        stickerType: stickerType,
        audioDurationSec: audioDurationSec,
        bigEmoji: bigEmoji,
        parentId: pId,
        replyToName: rName,
      );
    } catch (_) {}
  }

  Future<void> _pickAndUploadCommentPhoto() async {
    if (!_ensureSignedIn('attach photos in comments') || _uploadingMedia) return;
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 95);
      if (picked == null || !mounted) return;
      setState(() => _uploadingMedia = true);
      final bytes = await picked.readAsBytes();
      final url = await EnnvoMediaUploadService.instance.uploadFileBytes(
        bytes: bytes,
        filename: picked.name.isNotEmpty ? picked.name : 'comment_photo.jpg',
        pathPrefix: 'comments',
      );
      if (mounted) setState(() => _uploadingMedia = false);
      await _submitComment(
        mediaType: 'image',
        mediaUrl: url,
        overrideText: _commentCtrl.text.trim(),
      );
      if (mounted) _commentCtrl.clear();
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingMedia = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo upload failed: ${e.toString().replaceFirst('Exception: ', '')}')),
        );
      }
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (!_ensureSignedIn('send voice comments')) return;
    if (_isRecordingVoice) {
      await _stopAndSendVoice();
      return;
    }

    try {
      final allowed = await _audioRecorder.hasPermission();
      if (!allowed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Microphone permission is required for voice notes')),
          );
        }
        return;
      }
      final dir = await getTemporaryDirectory();
      final outPath = '${dir.path}/ennvo_cvoice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _audioRecorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: outPath);
      if (!mounted) return;
      setState(() {
        _isRecordingVoice = true;
        _recordSec = 0;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordSec += 1);
        if (_recordSec >= 60) {
          _stopAndSendVoice();
        }
      });
    } catch (_) {
      if (mounted) setState(() => _isRecordingVoice = false);
    }
  }

  Future<void> _cancelVoiceRecording() async {
    _recordTimer?.cancel();
    try {
      final path = await _audioRecorder.stop();
      if (path != null) {
        final f = File(path);
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
    if (mounted) setState(() => _isRecordingVoice = false);
  }

  Future<void> _stopAndSendVoice() async {
    _recordTimer?.cancel();
    final dur = _recordSec < 1 ? 1 : _recordSec;
    setState(() {
      _isRecordingVoice = false;
      _uploadingMedia = true;
    });
    try {
      final path = await _audioRecorder.stop();
      if (path == null || path.isEmpty) {
        if (mounted) setState(() => _uploadingMedia = false);
        return;
      }
      final url = await EnnvoMediaUploadService.instance.uploadFilePath(
        filePath: path,
        filename: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
        pathPrefix: 'comments/voice',
        mimeTypeHint: 'audio/mp4',
      );
      if (mounted) setState(() => _uploadingMedia = false);
      await _submitComment(
        mediaType: 'audio',
        mediaUrl: url,
        audioDurationSec: dur,
        overrideText: '🎙️ Voice note (0:${dur.toString().padLeft(2, '0')})',
      );
    } catch (_) {
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  void _startReply(ReelComment target) {
    if (!_ensureSignedIn('reply to comments')) return;
    setState(() {
      _editingCommentId = null;
      _replyParentId = target.parentId != null && target.parentId!.isNotEmpty ? target.parentId : target.id;
      _replyToName = target.authorName;
    });
    _focusNode.requestFocus();
  }

  void _openCommentMenu(ReelComment c) {
    final isOwn = c.authorId == widget.currentUser.uid;
    final isReelOwner = widget.reel.authorId == widget.currentUser.uid;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final commentText = _editedTextOverrides[c.id] ?? c.text;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF141925) : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF3F6FB),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    EnnvoAvatar(imageUrl: c.authorAvatar, fallbackName: c.authorName, radius: 15),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.authorName, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg)),
                          const SizedBox(height: 2),
                          Text(
                            commentText.isNotEmpty ? commentText : c.mediaType.toUpperCase(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.reply_rounded, color: EnnvoColors.primaryBlue),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startReply(c);
                },
              ),
              if (commentText.isNotEmpty)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: Icon(Icons.copy_rounded, color: fg.withValues(alpha: 0.8), size: 20),
                  title: const Text('Copy Text'),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: commentText));
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Comment copied'), behavior: SnackBarBehavior.floating),
                      );
                    }
                  },
                ),
              if (isOwn && c.mediaType == 'text')
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const Icon(Icons.edit_outlined, color: EnnvoColors.primaryBlue),
                  title: const Text('Edit Comment'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _replyParentId = null;
                      _replyToName = null;
                      _editingCommentId = c.id;
                      _commentCtrl.text = commentText;
                    });
                    _focusNode.requestFocus();
                  },
                ),
              if (isOwn || isReelOwner)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  leading: const EnnvoDeleteIcon(size: 20, color: EnnvoColors.danger),
                  title: const Text('Delete Comment', style: TextStyle(color: EnnvoColors.danger)),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    setState(() => _deletedIds.add(c.id));
                    widget.onCommentDeleted?.call();
                    await ReelsService.instance.deleteComment(postId: widget.reel.id, commentId: c.id);
                  },
                ),
              if (!isOwn)
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
            ],
          ),
        ),
      ),
    );
  }

  List<_CommentThread> _buildThreads(List<ReelComment> all) {
    final visible = all.where((c) => !_deletedIds.contains(c.id)).toList();
    final parents = visible.where((c) => c.parentId == null || c.parentId!.isEmpty).toList();
    final repliesByParent = <String, List<ReelComment>>{};
    for (final c in visible) {
      if (c.parentId != null && c.parentId!.isNotEmpty) {
        repliesByParent.putIfAbsent(c.parentId!, () => []).add(c);
      }
    }
    return parents
        .map(
          (p) => _CommentThread(
            parent: p,
            replies: (repliesByParent[p.id] ?? const <ReelComment>[]).reversed.toList(),
          ),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E121B) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;
    final bottomInset = widget.embedded ? 0.0 : keyboardInset;
    final isExpandedToolbar = _isComposerFocused || keyboardInset > 40 || _showRichDrawer;

    return Container(
      height: widget.embedded ? double.infinity : MediaQuery.of(context).size.height * 0.76,
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
            padding: const EdgeInsets.fromLTRB(18, 6, 8, 4),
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
                final remoteKeys = remote.map((c) => '${c.authorId}:${c.mediaType}:${c.text}:${c.mediaUrl ?? c.bigEmoji ?? ''}').toSet();
                final stillPending = _optimisticComments
                    .where((o) => !remoteKeys.contains('${o.authorId}:${o.mediaType}:${o.text}:${o.mediaUrl ?? o.bigEmoji ?? ''}'))
                    .toList();
                final threads = _buildThreads([...stillPending, ...remote]);
                _totalParentCount = threads.length;
                final pagedThreads = threads.take(_visibleParentCount).toList();

                if (snapshot.connectionState == ConnectionState.waiting && pagedThreads.isEmpty) {
                  return const Center(
                    child: CircularProgressIndicator(color: EnnvoColors.primaryBlue, strokeWidth: 2.2),
                  );
                }

                if (pagedThreads.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EnnvoIonChatIcon(size: 38, color: muted.withValues(alpha: 0.35)),
                        const SizedBox(height: 10),
                        Text('No comments yet', style: TextStyle(fontSize: 15, color: fg)),
                        const SizedBox(height: 4),
                        Text('Share a comment, sticker, photo, or voice note', style: TextStyle(fontSize: 13, color: muted)),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: pagedThreads.length + (_visibleParentCount < threads.length ? 1 : 0),
                  itemBuilder: (context, idx) {
                    if (idx >= pagedThreads.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: EnnvoColors.primaryBlue),
                          ),
                        ),
                      );
                    }

                    final thread = pagedThreads[idx];
                    final p = thread.parent;
                    final expanded = _expandedReplyParents.contains(p.id);
                    final replySlice = filterVisibleCommentReplies(
                      replies: thread.replies,
                      creatorId: widget.reel.authorId,
                      expanded: expanded,
                    );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildCommentTile(p, fg: fg, muted: muted, isDark: isDark, isReply: false),
                        for (final r in replySlice.visible)
                          _buildCommentTile(r, fg: fg, muted: muted, isDark: isDark, isReply: true),
                        if (thread.replies.isNotEmpty && (replySlice.hiddenCount > 0 || expanded))
                          Padding(
                            padding: const EdgeInsets.only(left: 44, bottom: 14),
                            child: GestureDetector(
                              onTap: () {
                                setState(() {
                                  if (expanded) {
                                    _expandedReplyParents.remove(p.id);
                                  } else {
                                    _expandedReplyParents.add(p.id);
                                  }
                                });
                              },
                              behavior: HitTestBehavior.opaque,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(width: 22, height: 1.2, color: muted.withValues(alpha: 0.4)),
                                  const SizedBox(width: 8),
                                  Text(
                                    expanded ? 'Hide replies' : 'See reply (${replySlice.hiddenCount})',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: muted),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),

          if (_showRichDrawer)
            Container(
              height: 196,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF131926) : const Color(0xFFF8FAFC),
                border: Border(top: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider)),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    child: Row(
                      children: [
                        for (final tab in [(0, 'Stickers'), (1, 'GIFs'), (2, 'Big Emoji')])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () => setState(() => _richTab = tab.$1),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                decoration: BoxDecoration(
                                  color: _richTab == tab.$1
                                      ? EnnvoColors.primaryBlue
                                      : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05)),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  tab.$2,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _richTab == tab.$1 ? Colors.white : fg,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _richTab == 2
                        ? GridView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 6,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                            ),
                            itemCount: _bigEmojis.length,
                            itemBuilder: (_, i) => GestureDetector(
                              onTap: () => _submitComment(
                                mediaType: 'big_emoji',
                                bigEmoji: _bigEmojis[i],
                                overrideText: _bigEmojis[i],
                              ),
                              child: Center(
                                child: Text(_bigEmojis[i], style: const TextStyle(fontSize: 30)),
                              ),
                            ),
                          )
                        : GridView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 1.0,
                            ),
                            itemCount: _richTab == 1 ? _gifs.length : _stickers.length,
                            itemBuilder: (_, i) {
                              final item = _richTab == 1 ? _gifs[i] : _stickers[i];
                              return GestureDetector(
                                onTap: () => _submitComment(
                                  mediaType: _richTab == 1 ? 'gif' : 'sticker',
                                  mediaUrl: item.url,
                                  stickerType: item.type,
                                  overrideText: item.title,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: EnnvoMediaImage(
                                    source: item.url,
                                    fit: BoxFit.contain,
                                    errorWidget: (_) => Center(
                                      child: Text(item.fallbackEmoji ?? '✨', style: const TextStyle(fontSize: 28)),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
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

          if (_uploadingMedia)
            const LinearProgressIndicator(minHeight: 2.5, color: EnnvoColors.primaryBlue),

          // Invariant Single-Column Composer: guarantees TextField NEVER unmounts when focused!
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider)),
              ),
              child: _isRecordingVoice
                  ? Container(
                      height: 48,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: EnnvoColors.danger.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: _cancelVoiceRecording,
                            child: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger),
                          ),
                          const SizedBox(width: 10),
                          const Icon(Icons.graphic_eq_rounded, color: EnnvoColors.danger, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Recording 0:${_recordSec.toString().padLeft(2, '0')}',
                            style: const TextStyle(color: EnnvoColors.danger, fontWeight: FontWeight.w600),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: _stopAndSendVoice,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: EnnvoColors.primaryBlue,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const EnnvoSendIcon(size: 16, color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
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
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0),
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(14, 4, 10, 6),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        key: const ValueKey('comment_composer_field'),
                                        controller: _commentCtrl,
                                        focusNode: _focusNode,
                                        keyboardType: TextInputType.multiline,
                                        textCapitalization: TextCapitalization.sentences,
                                        minLines: 1,
                                        maxLines: 4,
                                        style: TextStyle(fontSize: 14, color: fg, height: 1.35),
                                        textInputAction: TextInputAction.send,
                                        onSubmitted: (_) => _submitComment(),
                                        decoration: InputDecoration(
                                          hintText: 'Add a comment...',
                                          hintStyle: TextStyle(color: muted, fontSize: 13.5),
                                          border: InputBorder.none,
                                          isDense: true,
                                          contentPadding: const EdgeInsets.symmetric(vertical: 8),
                                        ),
                                      ),
                                    ),
                                    if (!isExpandedToolbar) ...[
                                      GestureDetector(
                                        onTap: _pickAndUploadCommentPhoto,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 5),
                                          child: Icon(Icons.photo_outlined, size: 20, color: muted),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () => setState(() => _showRichDrawer = !_showRichDrawer),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 5),
                                          child: Icon(
                                            Icons.emoji_emotions_outlined,
                                            size: 20,
                                            color: _showRichDrawer ? EnnvoColors.primaryBlue : muted,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      ValueListenableBuilder<TextEditingValue>(
                                        valueListenable: _commentCtrl,
                                        builder: (_, val, __) {
                                          final hasText = val.text.trim().isNotEmpty;
                                          return GestureDetector(
                                            onTap: hasText ? _submitComment : _toggleVoiceRecording,
                                            child: hasText
                                                ? const EnnvoSendIcon(size: 19, color: EnnvoColors.primaryBlue)
                                                : EnnvoMicIcon(size: 19, color: muted),
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                                if (isExpandedToolbar) ...[
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      GestureDetector(
                                        onTap: _pickAndUploadCommentPhoto,
                                        behavior: HitTestBehavior.opaque,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                          child: Icon(Icons.photo_outlined, size: 20, color: muted),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () => setState(() => _showRichDrawer = !_showRichDrawer),
                                        behavior: HitTestBehavior.opaque,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                          child: Icon(
                                            Icons.emoji_emotions_outlined,
                                            size: 20,
                                            color: _showRichDrawer ? EnnvoColors.primaryBlue : muted,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      GestureDetector(
                                        onTap: () {
                                          setState(() {
                                            _showRichDrawer = true;
                                            _richTab = 1;
                                          });
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: muted.withValues(alpha: 0.45)),
                                          ),
                                          child: Text(
                                            'GIF',
                                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: muted),
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      ValueListenableBuilder<TextEditingValue>(
                                        valueListenable: _commentCtrl,
                                        builder: (_, val, __) {
                                          final hasText = val.text.trim().isNotEmpty;
                                          return GestureDetector(
                                            onTap: hasText ? _submitComment : _toggleVoiceRecording,
                                            behavior: HitTestBehavior.opaque,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: hasText ? EnnvoColors.primaryBlue : Colors.transparent,
                                                borderRadius: BorderRadius.circular(999),
                                              ),
                                              child: hasText
                                                  ? const EnnvoSendIcon(size: 17, color: Colors.white)
                                                  : EnnvoMicIcon(size: 19, color: muted),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ],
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

  Widget _buildCommentMediaContent(ReelComment c, Color fg, Color muted, bool isDark) {
    final audio = EnnvoAudioPlaybackService.instance;

    if (c.mediaType == 'big_emoji' && c.bigEmoji != null && c.bigEmoji!.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(c.bigEmoji!, style: const TextStyle(fontSize: 38)),
      );
    }

    if ((c.mediaType == 'sticker' || c.mediaType == 'gif') &&
        c.mediaUrl != null &&
        c.mediaUrl!.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: EnnvoMediaImage(
            source: c.mediaUrl!,
            width: 108,
            height: 108,
            fit: BoxFit.contain,
          ),
        ),
      );
    }

    if (c.mediaType == 'image' && c.mediaUrl != null && c.mediaUrl!.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 190, maxWidth: 220),
                child: EnnvoMediaImage(source: c.mediaUrl!, fit: BoxFit.contain),
              ),
            ),
            if (c.text.trim().isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(c.text, style: TextStyle(fontSize: 13.5, color: fg.withValues(alpha: 0.92))),
            ],
          ],
        ),
      );
    }

    if (c.mediaType == 'audio' && c.mediaUrl != null && c.mediaUrl!.isNotEmpty) {
      final sec = c.audioDurationSec ?? 4;
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ValueListenableBuilder<String?>(
          valueListenable: audio.activeUrl,
          builder: (_, activeUrl, __) {
            return ValueListenableBuilder<bool>(
              valueListenable: audio.isPlaying,
              builder: (_, isPlaying, __) {
                final playing = activeUrl == c.mediaUrl && isPlaying;
                return GestureDetector(
                  onTap: () => audio.playUrl(c.mediaUrl!),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5FA),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            color: EnnvoColors.primaryBlue,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.graphic_eq_rounded, size: 18, color: EnnvoColors.primaryBlue),
                        const SizedBox(width: 6),
                        Text(
                          '0:${sec.toString().padLeft(2, '0')}',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      );
    }

    final displayText = _editedTextOverrides[c.id] ?? c.text;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(
        displayText,
        style: TextStyle(fontSize: 14, color: fg.withValues(alpha: 0.92), height: 1.35),
      ),
    );
  }

  Widget _buildCommentTile(
    ReelComment c, {
    required Color fg,
    required Color muted,
    required bool isDark,
    required bool isReply,
  }) {
    final isCreator = c.authorId == widget.reel.authorId;
    final isLiked = _likedIds.contains(c.id);
    final displayLikes = c.likesCount + (isLiked ? 1 : 0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _startReply(c),
      onLongPress: () => _openCommentMenu(c),
      child: Padding(
        padding: EdgeInsets.only(bottom: 12, left: isReply ? 38 : 0),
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
                      isVerified: c.authorVerified,
                      isCeo: c.authorCeo,
                      isCreator: c.authorCreator,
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
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: fg),
                        ),
                      ),
                      EnnvoUserBadges(
                        isVerified: c.authorVerified,
                        isCeo: c.authorCeo,
                        isCreator: c.authorCreator,
                        size: 13,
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
                  _buildCommentMediaContent(c, fg, muted, isDark),
                  const SizedBox(height: 4),
                  GestureDetector(
                    onTap: () => _startReply(c),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        'Reply',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: muted),
                      ),
                    ),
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
                      glow: isLiked,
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
  }
}
