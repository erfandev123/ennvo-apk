import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../services/audio_playback_service.dart';
import '../../services/chat_service.dart';
import '../../services/device_media_saver.dart';
import '../../services/in_app_notification_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/reels_service.dart';
import '../../services/sticker_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../../widgets/ennvo_skeletons.dart';
import '../../widgets/feed_post_full_screen.dart';
import '../reels/reels_screen.dart';

class ChatScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ChatConversation conversation;
  final ValueChanged<EnnvoUser>? onOpenProfile;
  final CallSession? initialIncomingCall;

  const ChatScreen({
    super.key,
    required this.currentUser,
    required this.conversation,
    this.onOpenProfile,
    this.initialIncomingCall,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _msgCtrl = TextEditingController();
  final TextEditingController _stickerSearchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final ImagePicker _picker = ImagePicker();
  final AudioRecorder _audioRecorder = AudioRecorder();

  final List<ChatMessage> _optimistic = [];
  List<ChatMessage> _cachedMessages = const [];
  List<ChatMessage> _latestMessages = const [];

  late ChatConversation _conv;
  EnnvoUser? _peerUser;
  StreamSubscription<ChatConversation?>? _convSub;

  List<EnnvoStickerItem> _allStickers = const [];
  List<EnnvoStickerItem> _savedStickers = const [];
  List<EnnvoStickerItem> _suggestedStickers = const [];

  ChatMessage? _replyTo;
  bool _showAttachMenu = false;
  bool _showStickerDrawer = false;
  String _stickerTab = 'live'; // 'live' | 'love' | 'fun' | 'reactions' | 'all' | 'saved'
  String _stickerQuery = '';

  bool _uploadingMedia = false;
  bool _isRecordingVoice = false;
  bool _holdRecordingActive = false;
  int _recordSec = 0;
  Timer? _recordTimer;
  Timer? _ampTimer;
  Timer? _typingTimer;
  bool _isTypingLocal = false;
  String _lastDeliveredSyncKey = '';
  String _lastSeenSyncKey = '';
  final List<double> _voiceLevels = List<double>.filled(20, 0.22);

  String get _peerId => _conv.otherParticipantId(widget.currentUser.uid);

  @override
  void initState() {
    super.initState();
    _conv = widget.conversation;
    InAppNotificationService.instance.setActiveConversation(_conv.id);
    ChatService.instance.markConversationRead(_conv.id, widget.currentUser.uid);
    _hydrateCachedMessages();
    _convSub = ChatService.instance.subscribeConversation(_conv.id).listen((updated) {
      if (mounted && updated != null) setState(() => _conv = updated);
    });
    _msgCtrl.addListener(_onTextChanged);
    _loadPeer();
    _loadStickers();
    if (widget.initialIncomingCall != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final call = widget.initialIncomingCall!;
        final peerName = call.callerName.isNotEmpty
            ? call.callerName
            : _conv.displayTitle(widget.currentUser.uid);
        final peerAvatar = call.callerAvatar.isNotEmpty
            ? call.callerAvatar
            : _conv.displayAvatar(widget.currentUser.uid);
        showDialog(
          context: context,
          barrierColor: Colors.black,
          builder: (_) => _CallingOverlay(
            peerName: peerName,
            peerAvatar: peerAvatar,
            isVideo: call.isVideo,
            initialCall: call,
          ),
        );
      });
    }
  }

  Future<void> _hydrateCachedMessages() async {
    final cached = await ChatService.instance.loadCachedMessages(_conv.id);
    if (!mounted || cached.isEmpty) return;
    setState(() {
      _cachedMessages = cached;
      if (_latestMessages.isEmpty) {
        _latestMessages = cached;
      }
    });
  }

  Future<void> _loadPeer() async {
    if (_conv.isGroup || _peerId.isEmpty) return;
    final fetched = await UserService.instance.fetchUser(_peerId);
    if (mounted && fetched != null) setState(() => _peerUser = fetched);
  }

  Future<void> _loadStickers() async {
    final res = await Future.wait([
      EnnvoStickerService.instance.fetchAllStickers(),
      EnnvoStickerService.instance.getSavedStickers(widget.currentUser.uid),
    ]);
    if (!mounted) return;
    setState(() {
      _allStickers = res[0];
      _savedStickers = res[1];
    });
  }

  void _onTextChanged() {
    final text = _msgCtrl.text;
    _handleTypingSignal(text);
    final catalog = _allStickers.isNotEmpty ? _allStickers : EnnvoStickerService.builtInStickers;
    final suggestions = text.trim().isEmpty
        ? const <EnnvoStickerItem>[]
        : matchStickersForInput(text, catalog, maxResults: 8);
    if (!mounted) return;
    if (suggestions.length != _suggestedStickers.length ||
        (suggestions.isNotEmpty && _suggestedStickers.isNotEmpty && suggestions.first.id != _suggestedStickers.first.id)) {
      setState(() => _suggestedStickers = suggestions);
    } else if (suggestions.isEmpty && _suggestedStickers.isNotEmpty) {
      setState(() => _suggestedStickers = const []);
    }
  }

  void _handleTypingSignal(String rawText) {
    final hasText = rawText.trim().isNotEmpty;
    if (!hasText) {
      _typingTimer?.cancel();
      if (_isTypingLocal) {
        _isTypingLocal = false;
        ChatService.instance.setTypingStatus(
          conversationId: _conv.id,
          userId: widget.currentUser.uid,
          isTyping: false,
        );
      }
      return;
    }
    if (!_isTypingLocal) {
      _isTypingLocal = true;
      ChatService.instance.setTypingStatus(
        conversationId: _conv.id,
        userId: widget.currentUser.uid,
        isTyping: true,
      );
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(milliseconds: 2400), () {
      if (_isTypingLocal) {
        _isTypingLocal = false;
        ChatService.instance.setTypingStatus(
          conversationId: _conv.id,
          userId: widget.currentUser.uid,
          isTyping: false,
        );
      }
    });
  }

  @override
  void dispose() {
    InAppNotificationService.instance.setActiveConversation(null);
    _typingTimer?.cancel();
    if (_isTypingLocal) {
      _isTypingLocal = false;
      ChatService.instance.setTypingStatus(
        conversationId: _conv.id,
        userId: widget.currentUser.uid,
        isTyping: false,
      );
    }
    _convSub?.cancel();
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    _audioRecorder.dispose();
    _msgCtrl.removeListener(_onTextChanged);
    _msgCtrl.dispose();
    _stickerSearchCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 90,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _senderLabel(String senderId) {
    if (senderId == widget.currentUser.uid) return widget.currentUser.name;
    return _conv.participantNames[senderId] ?? _peerUser?.name ?? 'Friend';
  }

  Future<void> _sendMessage({
    String type = 'text',
    String? overrideContent,
    String? mediaUrl,
    List<String> albumUrls = const [],
    String? fileName,
    int? fileSizeBytes,
    int? audioDurationSec,
    List<double> waveform = const [],
    String? stickerType,
  }) async {
    final content = (overrideContent ?? _msgCtrl.text).trim();
    if (content.isEmpty && mediaUrl == null && albumUrls.isEmpty) return;

    final replySnapshot = _replyTo;
    _typingTimer?.cancel();
    if (_isTypingLocal) {
      _isTypingLocal = false;
      ChatService.instance.setTypingStatus(
        conversationId: _conv.id,
        userId: widget.currentUser.uid,
        isTyping: false,
      );
    }
    if (overrideContent == null) {
      _msgCtrl.clear();
    }
    setState(() {
      _replyTo = null;
      _showAttachMenu = false;
      _suggestedStickers = const [];
    });

    final temp = ChatMessage(
      id: 'local_${DateTime.now().millisecondsSinceEpoch}',
      senderId: widget.currentUser.uid,
      type: type,
      content: content,
      mediaUrl: mediaUrl,
      albumUrls: albumUrls,
      fileName: fileName,
      fileSizeBytes: fileSizeBytes,
      audioDurationSec: audioDurationSec,
      waveform: waveform,
      stickerType: stickerType,
      replyToId: replySnapshot?.id,
      replyToText: replySnapshot != null
          ? (replySnapshot.content.isNotEmpty ? replySnapshot.content : '[${replySnapshot.type}]')
          : null,
      replyToSender: replySnapshot != null ? _senderLabel(replySnapshot.senderId) : null,
      replyToType: replySnapshot?.type,
      createdAt: DateTime.now(),
      status: 'sending',
    );
    setState(() => _optimistic.add(temp));
    _scrollToBottom();

    await ChatService.instance.sendMessage(
      conversationId: _conv.id,
      sender: widget.currentUser,
      recipientId: _conv.isGroup ? '' : _peerId,
      type: type,
      content: content,
      mediaUrl: mediaUrl,
      albumUrls: albumUrls,
      fileName: fileName,
      fileSizeBytes: fileSizeBytes,
      audioDurationSec: audioDurationSec,
      waveform: waveform,
      stickerType: stickerType,
      replyToId: replySnapshot?.id,
      replyToText: temp.replyToText,
      replyToSender: temp.replyToSender,
      replyToType: replySnapshot?.type,
    );
  }

  Future<void> _captureCameraPhoto() async {
    if (_uploadingMedia) return;
    try {
      final picked = await _picker.pickImage(source: ImageSource.camera, imageQuality: 100);
      if (picked == null || !mounted) return;
      setState(() => _uploadingMedia = true);
      final bytes = await picked.readAsBytes();
      final url = await EnnvoMediaUploadService.instance.uploadFileBytes(
        bytes: bytes,
        filename: picked.name.isNotEmpty ? picked.name : 'cam_${DateTime.now().millisecondsSinceEpoch}.jpg',
        pathPrefix: 'chats/media',
      );
      if (mounted) setState(() => _uploadingMedia = false);
      await _sendMessage(
        type: 'image',
        overrideContent: 'Photo',
        mediaUrl: url,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _uploadingMedia = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send camera photo'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  Future<void> _pickPhotosFromGallery() async {
    setState(() => _showAttachMenu = false);
    if (_uploadingMedia) return;
    try {
      final files = await _picker.pickMultiImage(imageQuality: 100);
      if (files.isEmpty || !mounted) return;
      setState(() => _uploadingMedia = true);
      final urls = <String>[];
      for (final f in files.take(8)) {
        final bytes = await f.readAsBytes();
        if (bytes.isEmpty) continue;
        final url = await EnnvoMediaUploadService.instance.uploadFileBytes(
          bytes: bytes,
          filename: f.name.isNotEmpty ? f.name : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg',
          pathPrefix: 'chats/media',
        );
        urls.add(url);
      }
      if (mounted) setState(() => _uploadingMedia = false);
      if (urls.length == 1) {
        await _sendMessage(type: 'image', overrideContent: 'Photo', mediaUrl: urls.first);
      } else if (urls.length > 1) {
        await _sendMessage(type: 'album', overrideContent: '${urls.length} photos', mediaUrl: urls.first, albumUrls: urls);
      }
    } catch (_) {
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  Future<void> _pickVideoFromGallery() async {
    setState(() => _showAttachMenu = false);
    if (_uploadingMedia) return;
    try {
      final video = await _picker.pickVideo(source: ImageSource.gallery);
      if (video == null || !mounted) return;
      setState(() => _uploadingMedia = true);
      final url = await EnnvoMediaUploadService.instance.uploadFilePath(
        filePath: video.path,
        filename: video.name.isNotEmpty ? video.name : 'video_${DateTime.now().millisecondsSinceEpoch}.mp4',
        pathPrefix: 'chats/videos',
      );
      if (mounted) setState(() => _uploadingMedia = false);
      await _sendMessage(type: 'video', overrideContent: 'Video', mediaUrl: url);
    } catch (_) {
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  Future<void> _pickDocumentOrFile() async {
    setState(() => _showAttachMenu = false);
    if (_uploadingMedia) return;
    try {
      final file = await FilePicker.pickFile();
      if (file == null || !mounted) return;
      final path = file.path;
      if (path == null || path.isEmpty) return;
      final fileSize = file.lengthSync() ?? await file.length();
      if (!mounted) return;
      setState(() => _uploadingMedia = true);
      final url = await EnnvoMediaUploadService.instance.uploadFilePath(
        filePath: path,
        filename: file.name,
        pathPrefix: 'chats/files',
      );
      if (mounted) setState(() => _uploadingMedia = false);
      await _sendMessage(
        type: 'file',
        overrideContent: file.name,
        mediaUrl: url,
        fileName: file.name,
        fileSizeBytes: fileSize,
      );
    } catch (_) {
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  Future<void> _startOrSendVoice() async {
    if (_isRecordingVoice) {
      await _stopAndSendVoice();
      return;
    }
    await _beginVoiceRecording(fromHold: false);
  }

  Future<void> _startVoiceHold() async {
    if (_isRecordingVoice) return;
    HapticFeedback.mediumImpact();
    await _beginVoiceRecording(fromHold: true);
  }

  Future<void> _finishVoiceHold() async {
    if (!_holdRecordingActive) return;
    _holdRecordingActive = false;
    if (_isRecordingVoice) {
      await _stopAndSendVoice();
    }
  }

  Future<void> _beginVoiceRecording({required bool fromHold}) async {
    try {
      final allowed = await _audioRecorder.hasPermission();
      if (!allowed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Microphone permission required for voice messages'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      final dir = await getTemporaryDirectory();
      final outPath = '${dir.path}/ennvo_chat_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _audioRecorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: outPath);
      if (!mounted) return;
      setState(() {
        _isRecordingVoice = true;
        _holdRecordingActive = fromHold;
        _recordSec = 0;
        _showAttachMenu = false;
        _showStickerDrawer = false;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordSec += 1);
        if (_recordSec >= 120) {
          _stopAndSendVoice();
        }
      });
      _ampTimer?.cancel();
      _ampTimer = Timer.periodic(const Duration(milliseconds: 90), (_) async {
        if (!mounted || !_isRecordingVoice) return;
        try {
          final amp = await _audioRecorder.getAmplitude();
          final norm = ((amp.current + 52.0) / 52.0).clamp(0.16, 1.0);
          if (!mounted) return;
          setState(() {
            _voiceLevels.removeAt(0);
            _voiceLevels.add(norm);
          });
        } catch (_) {}
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _isRecordingVoice = false;
          _holdRecordingActive = false;
        });
      }
    }
  }

  Future<void> _cancelVoice() async {
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    _holdRecordingActive = false;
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
    _ampTimer?.cancel();
    _holdRecordingActive = false;
    final dur = _recordSec < 1 ? 1 : _recordSec;
    final capturedWaveform = _voiceLevels
        .map((v) => double.parse(v.clamp(0.12, 1.0).toStringAsFixed(2)))
        .toList();
    setState(() {
      _isRecordingVoice = false;
      _uploadingMedia = true;
      _voiceLevels.fillRange(0, _voiceLevels.length, 0.22);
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
        pathPrefix: 'chats/voice',
        mimeTypeHint: 'audio/mp4',
      );
      if (mounted) setState(() => _uploadingMedia = false);
      await _sendMessage(
        type: 'voice',
        overrideContent: 'Voice message (${dur}s)',
        mediaUrl: url,
        audioDurationSec: dur,
        waveform: capturedWaveform,
      );
    } catch (_) {
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  Future<void> _sendSticker(EnnvoStickerItem sticker) async {
    setState(() => _showStickerDrawer = false);
    await _sendMessage(
      type: sticker.type == 'gif' ? 'gif' : 'sticker',
      overrideContent: sticker.title,
      mediaUrl: sticker.url,
      stickerType: sticker.id,
    );
  }

  void _showBubbleMenu(ChatMessage msg, bool isMe) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final myReaction = msg.reactions[widget.currentUser.uid];
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: ['💙', '😂', '😮', '🔥', '👏', '❤️'].map((e) {
                  final active = myReaction == e;
                  return GestureDetector(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      ChatService.instance.reactToMessage(
                        conversationId: _conv.id,
                        messageId: msg.id,
                        userId: widget.currentUser.uid,
                        emoji: e,
                      );
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active
                            ? EnnvoColors.primaryBlue.withValues(alpha: 0.22)
                            : (isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9)),
                        shape: BoxShape.circle,
                        border: active
                            ? Border.all(color: EnnvoColors.primaryBlue, width: 1.8)
                            : null,
                      ),
                      child: Text(e, style: const TextStyle(fontSize: 22)),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const Icon(Icons.reply_rounded, color: EnnvoColors.primaryBlue),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() => _replyTo = msg);
                  _focusNode.requestFocus();
                },
              ),
              if (msg.content.trim().isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.copy_rounded, color: EnnvoColors.primaryBlue),
                  title: const Text('Copy text'),
                  onTap: () async {
                    final nav = Navigator.of(ctx);
                    await Clipboard.setData(ClipboardData(text: msg.content));
                    if (mounted) nav.pop();
                  },
                ),
              if (isMe &&
                  msg.type == 'text' &&
                  !msg.id.startsWith('local_') &&
                  !_conv.id.startsWith('demo-'))
                ListTile(
                  leading: const Icon(Icons.edit_outlined, color: EnnvoColors.primaryBlue),
                  title: const Text('Edit message'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openEditMessageDialog(msg);
                  },
                ),
              if (!msg.id.startsWith('local_') && !_conv.id.startsWith('demo-'))
                ListTile(
                  leading: const Icon(Icons.visibility_off_outlined, color: EnnvoColors.danger),
                  title: const Text('Delete for me', style: TextStyle(color: EnnvoColors.danger)),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await ChatService.instance.deleteMessageForMe(
                      conversationId: _conv.id,
                      messageId: msg.id,
                      myUid: widget.currentUser.uid,
                    );
                  },
                ),
              if (isMe && !msg.id.startsWith('local_') && !_conv.id.startsWith('demo-'))
                ListTile(
                  leading: const EnnvoDeleteIcon(size: 20, color: EnnvoColors.danger),
                  title: const Text('Unsend for everyone', style: TextStyle(color: EnnvoColors.danger)),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await ChatService.instance.deleteMessage(
                      conversationId: _conv.id,
                      messageId: msg.id,
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openEditMessageDialog(ChatMessage msg) async {
    final ctrl = TextEditingController(text: msg.content);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Message'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Update message...'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (updated != null && updated.isNotEmpty && updated != msg.content) {
      await ChatService.instance.editMessage(
        conversationId: _conv.id,
        messageId: msg.id,
        newText: updated,
      );
    }
  }

  void _startCall({required bool isVideo}) {
    final peerName = _peerUser?.name ?? _conv.displayTitle(widget.currentUser.uid);
    final peerAvatar = _peerUser?.avatar ?? _conv.displayAvatar(widget.currentUser.uid);
    final callFuture = ChatService.instance.startCallSession(
      caller: widget.currentUser,
      calleeId: _peerId,
      conversationId: _conv.id,
      isVideo: isVideo,
    );
    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _CallingOverlay(
        peerName: peerName,
        peerAvatar: peerAvatar,
        isVideo: isVideo,
        outgoingCallFuture: callFuture,
      ),
    );
  }

  void _openChatDetailsMenu() {
    final peerName = _peerUser?.name ?? _conv.displayTitle(widget.currentUser.uid);
    final peerAvatar = _peerUser?.avatar ?? _conv.displayAvatar(widget.currentUser.uid);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (pageCtx) => _ChatDetailsPage(
          currentUser: widget.currentUser,
          conversation: _conv,
          peerId: _peerId,
          peerName: peerName,
          peerAvatar: peerAvatar,
          messages: _latestMessages,
          onConversationDeleted: () {
            Navigator.of(pageCtx).pop();
            if (mounted) Navigator.of(context).pop();
          },
          onOpenPeerProfile: () {
            Navigator.of(pageCtx).pop();
            if (widget.onOpenProfile != null && _peerId.isNotEmpty) {
              widget.onOpenProfile!(
                _peerUser ??
                    EnnvoUser(
                      uid: _peerId,
                      name: peerName,
                      username: sanitizeUsername(peerName),
                      email: '',
                      avatar: peerAvatar,
                    ),
              );
            }
          },
        ),
      ),
    );
  }

  Future<void> _openSharedPostOrReel(ChatMessage m) async {
    final pid = m.postId ?? '';
    if (pid.isEmpty) return;
    final post = await ReelsService.instance.fetchPostById(pid);
    if (!mounted || post == null) return;
    if (post.type == 'reel' || m.type == 'reel') {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReelsScreen(
            currentUser: widget.currentUser,
            initialReels: [post],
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
          post: post,
          currentUser: widget.currentUser,
          onOpenProfile: widget.onOpenProfile ?? (_) {},
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseBg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F9FF);
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final hasCustomTheme = (_conv.themeValue ?? '').isNotEmpty;

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final livePeer = (!_conv.isGroup && _peerId.isNotEmpty)
            ? (liveMap[_peerId] ?? _peerUser)
            : _peerUser;
        final peerName = livePeer?.name ?? _conv.displayTitle(widget.currentUser.uid);
        final peerAvatar = livePeer?.avatar ?? _conv.displayAvatar(widget.currentUser.uid);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: ennvoSystemOverlayStyle(isDarkSurface: isDark || hasCustomTheme),
          child: Scaffold(
            backgroundColor: baseBg,
        appBar: AppBar(
          backgroundColor: isDark
              ? EnnvoColors.darkSurface.withValues(alpha: 0.92)
              : Colors.white.withValues(alpha: 0.94),
          elevation: 0,
          titleSpacing: 0,
          title: GestureDetector(
            onTap: () {
              if (!_conv.isGroup && widget.onOpenProfile != null && _peerId.isNotEmpty) {
                widget.onOpenProfile!(
                  livePeer ??
                      EnnvoUser(
                        uid: _peerId,
                        name: peerName,
                        username: sanitizeUsername(peerName),
                        email: '',
                        avatar: peerAvatar,
                      ),
                );
              } else {
                _openChatDetailsMenu();
              }
            },
            child: Row(
              children: [
                EnnvoAvatar(
                  imageUrl: peerAvatar,
                  fallbackName: peerName,
                  radius: 19,
                  showOnlineDot: !_conv.isGroup && (livePeer?.isOnline ?? true),
                  isOnline: livePeer?.isOnline ?? true,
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
                              peerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: fg),
                            ),
                          ),
                          if (livePeer != null) ...[
                            const SizedBox(width: 4),
                            EnnvoUserBadges(
                              isVerified: livePeer.isVerified,
                              isCeo: livePeer.isCeo,
                              isCreator: livePeer.isCreator,
                              size: 14,
                            ),
                          ],
                        ],
                      ),
                      Text(
                        _conv.isPeerTyping(widget.currentUser.uid)
                            ? 'Typing...'
                            : (_conv.isGroup
                                ? '${_conv.participantIds.length} members'
                                : ((livePeer?.isOnline ?? false) ? 'Active now' : 'Ennvo Chat')),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: _conv.isPeerTyping(widget.currentUser.uid)
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: _conv.isPeerTyping(widget.currentUser.uid)
                              ? EnnvoColors.primaryBlue
                              : ((!_conv.isGroup && (livePeer?.isOnline ?? false))
                                  ? EnnvoColors.success
                                  : muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => _startCall(isVideo: false),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: EnnvoColors.primaryBlue.withValues(alpha: isDark ? 0.20 : 0.11),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(Icons.call_rounded, color: EnnvoColors.primaryBlue, size: 19),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: GestureDetector(
                onTap: () => _startCall(isVideo: true),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: EnnvoColors.primaryBlue.withValues(alpha: isDark ? 0.20 : 0.11),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(Icons.videocam_rounded, color: EnnvoColors.primaryBlue, size: 20),
                ),
              ),
            ),
            IconButton(
              onPressed: _openChatDetailsMenu,
              icon: Icon(Icons.more_vert_rounded, color: fg, size: 22),
            ),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Dynamic Chat Theme / Wallpaper Backdrop
            if (hasCustomTheme) _buildThemeBackdrop(isDark: isDark),

            Column(
              children: [
                Expanded(
                  child: StreamBuilder<List<ChatMessage>>(
                    stream: ChatService.instance.subscribeMessages(_conv.id),
                    builder: (context, snapshot) {
                      final remote = (snapshot.hasData && snapshot.data!.isNotEmpty)
                          ? snapshot.data!
                          : (snapshot.connectionState == ConnectionState.waiting
                              ? _cachedMessages
                              : (snapshot.data ?? const <ChatMessage>[]));
                      final remoteKeys = remote.map((m) => '${m.senderId}:${m.type}:${m.content}').toSet();
                      final pending = _optimistic
                          .where((o) => !remoteKeys.contains('${o.senderId}:${o.type}:${o.content}'))
                          .toList();
                      final messages = [...remote, ...pending]
                          .where((m) => !m.deletedFor.contains(widget.currentUser.uid))
                          .toList();
                      _latestMessages = messages;

                      if (snapshot.hasData && snapshot.data!.isNotEmpty) {
                        final liveRemote = snapshot.data!;
                        final incomingUndelivered = liveRemote
                            .where((m) =>
                                m.senderId != widget.currentUser.uid &&
                                !m.id.startsWith('local_') &&
                                !m.deliveredTo.contains(widget.currentUser.uid))
                            .toList();
                        final incomingUnseen = liveRemote
                            .where((m) =>
                                m.senderId != widget.currentUser.uid &&
                                !m.id.startsWith('local_') &&
                                !m.seenBy.contains(widget.currentUser.uid))
                            .toList();
                        if (incomingUndelivered.isNotEmpty) {
                          final key = '${incomingUndelivered.length}:${incomingUndelivered.last.id}';
                          if (key != _lastDeliveredSyncKey) {
                            _lastDeliveredSyncKey = key;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              ChatService.instance.markMessagesDelivered(
                                conversationId: _conv.id,
                                myUid: widget.currentUser.uid,
                                messages: liveRemote,
                              );
                            });
                          }
                        }
                        if (incomingUnseen.isNotEmpty) {
                          final key = '${incomingUnseen.length}:${incomingUnseen.last.id}';
                          if (key != _lastSeenSyncKey) {
                            _lastSeenSyncKey = key;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              ChatService.instance.markMessagesSeen(
                                conversationId: _conv.id,
                                myUid: widget.currentUser.uid,
                                messages: liveRemote,
                              );
                            });
                          }
                        }
                      }

                      final peerTyping = _conv.isPeerTyping(widget.currentUser.uid);

                      if (snapshot.connectionState == ConnectionState.waiting &&
                          messages.isEmpty &&
                          !peerTyping) {
                        return const EnnvoConversationSkeletonList(count: 6);
                      }

                      if (messages.isEmpty && !peerTyping) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EnnvoAvatar(imageUrl: peerAvatar, fallbackName: peerName, radius: 36),
                              const SizedBox(height: 12),
                              Text(peerName, style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: fg)),
                              const SizedBox(height: 4),
                              Text('Say hi on Ennvo', style: TextStyle(fontSize: 13, color: muted)),
                            ],
                          ),
                        );
                      }

                      final groupLayout = computeChatGroupLayout(messages);

                      return ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                        itemCount: messages.length + (peerTyping ? 1 : 0),
                        itemBuilder: (_, idx) {
                          if (peerTyping && idx == messages.length) {
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: _TypingIndicatorBubble(isDark: isDark),
                            );
                          }
                          final m = messages[idx];
                          final isMe = m.senderId == widget.currentUser.uid;
                          final groupInfo = groupLayout[idx];
                          final isFirst = groupInfo.isFirstInGroup;
                          final isLast = groupInfo.isLastInGroup;
                          final isSticker = m.type == 'sticker' || m.type == 'gif';
                          final isBorderlessMedia = isSticker ||
                              (m.type == 'image' && (m.content == 'Photo' || m.content.trim().isEmpty)) ||
                              (m.type == 'album' && m.content.endsWith('photos')) ||
                              (m.type == 'video' && m.content == 'Video') ||
                              (m.postId != null && m.postId!.isNotEmpty);
                          final bubbleColor = isBorderlessMedia
                              ? Colors.transparent
                              : (isMe
                                  ? EnnvoColors.primaryBlue
                                  : (isDark
                                      ? EnnvoColors.darkCard.withValues(alpha: 0.94)
                                      : Colors.white.withValues(alpha: 0.96)));
                          final textColor = isBorderlessMedia ? fg : (isMe ? Colors.white : fg);
                          final receiptLabel = isMe
                              ? formatChatReceiptStatus(m, peerId: _peerId)
                              : '';
                          final showMetaRow = isLast || m.status == 'failed' || m.reactions.isNotEmpty;
                          final showTimestampText = isLast || m.status == 'failed';
                          final metaText = m.status == 'sending'
                              ? 'Sending'
                              : '${formatRelativeTime(m.createdAt)}${m.editedAt != null ? ' · edited' : ''}${receiptLabel.isNotEmpty ? ' · $receiptLabel' : ''}';

                          final bubbleRadius = BorderRadius.only(
                            topLeft: Radius.circular(isMe ? 20 : (isFirst ? 20 : 6)),
                            topRight: Radius.circular(isMe ? (isFirst ? 20 : 6) : 20),
                            bottomLeft: Radius.circular(isMe ? 20 : (isLast ? (isFirst ? 8 : 20) : 6)),
                            bottomRight: Radius.circular(isMe ? (isLast ? (isFirst ? 8 : 20) : 6) : 20),
                          );

                          return _SwipeToReplyBubble(
                            key: ValueKey('msg_${m.id}'),
                            isMe: isMe,
                            onReplyTriggered: () {
                              setState(() => _replyTo = m);
                              _focusNode.requestFocus();
                            },
                            child: Align(
                              alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                              child: GestureDetector(
                                onLongPress: () => _showBubbleMenu(m, isMe),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                                  child: Padding(
                                    padding: EdgeInsets.only(bottom: isLast ? 10 : 2.5),
                                    child: Column(
                                      crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                      children: [
                                        if (m.replyToText != null && m.replyToText!.isNotEmpty)
                                          Container(
                                            margin: const EdgeInsets.only(bottom: 4),
                                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? Colors.white.withValues(alpha: 0.08)
                                                  : const Color(0xFFEAF1FF),
                                              borderRadius: BorderRadius.circular(14),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  width: 2.5,
                                                  height: 22,
                                                  decoration: BoxDecoration(
                                                    color: EnnvoColors.primaryBlue,
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Flexible(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      if ((m.replyToSender ?? '').isNotEmpty)
                                                        Text(
                                                          m.replyToSender!,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(
                                                            fontSize: 10.5,
                                                            fontWeight: FontWeight.w700,
                                                            color: EnnvoColors.primaryBlue,
                                                          ),
                                                        ),
                                                      Text(
                                                        m.replyToText!,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          color: fg.withValues(alpha: 0.76),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        Container(
                                          padding: isBorderlessMedia
                                              ? EdgeInsets.zero
                                              : const EdgeInsets.symmetric(horizontal: 14, vertical: 9.5),
                                          decoration: isBorderlessMedia
                                              ? null
                                              : BoxDecoration(
                                                  color: bubbleColor,
                                                  borderRadius: bubbleRadius,
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: Colors.black.withValues(alpha: isDark ? 0.14 : 0.04),
                                                      blurRadius: 8,
                                                      offset: const Offset(0, 2),
                                                    ),
                                                  ],
                                                ),
                                          child: _ChatMediaBubbleBody(
                                            message: m,
                                            isMe: isMe,
                                            isDark: isDark,
                                            textColor: textColor,
                                            muted: muted,
                                            senderName: (_conv.isGroup && !isMe && isFirst)
                                                ? _senderLabel(m.senderId)
                                                : null,
                                            onTapSharedPost: () => _openSharedPostOrReel(m),
                                            onSaveSticker: () async {
                                              if ((m.mediaUrl ?? '').isEmpty) return;
                                              final item = EnnvoStickerItem(
                                                id: m.stickerType ?? m.id,
                                                title: m.content.isNotEmpty ? m.content : 'Sticker',
                                                url: m.mediaUrl!,
                                                type: m.type,
                                              );
                                              final saved = await EnnvoStickerService.instance.toggleSaveSticker(
                                                widget.currentUser.uid,
                                                item,
                                              );
                                              _loadStickers();
                                              if (mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(
                                                    content: Text(saved ? 'Sticker saved' : 'Sticker removed from saved'),
                                                    behavior: SnackBarBehavior.floating,
                                                    duration: const Duration(milliseconds: 1100),
                                                  ),
                                                );
                                              }
                                            },
                                          ),
                                        ),
                                        if (showMetaRow) ...[
                                          const SizedBox(height: 3),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 4),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (!isMe && m.reactions.isNotEmpty) ...[
                                                  Container(
                                                    margin: EdgeInsets.only(right: showTimestampText ? 6 : 0),
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? Colors.white.withValues(alpha: 0.12)
                                                          : Colors.white,
                                                      borderRadius: BorderRadius.circular(999),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: Colors.black.withValues(alpha: 0.06),
                                                          blurRadius: 4,
                                                        ),
                                                      ],
                                                    ),
                                                    child: Text(
                                                      m.reactions.values.take(4).join(' '),
                                                      style: const TextStyle(fontSize: 11.5),
                                                    ),
                                                  ),
                                                ],
                                                if (showTimestampText)
                                                  Text(
                                                    metaText,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color: m.status == 'failed'
                                                          ? EnnvoColors.danger
                                                          : (receiptLabel == 'Seen'
                                                              ? EnnvoColors.primaryBlue
                                                              : muted),
                                                      fontWeight: receiptLabel == 'Seen'
                                                          ? FontWeight.w600
                                                          : FontWeight.w400,
                                                    ),
                                                  ),
                                                if (isMe && m.reactions.isNotEmpty) ...[
                                                  if (showTimestampText) const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? Colors.white.withValues(alpha: 0.12)
                                                          : Colors.white,
                                                      borderRadius: BorderRadius.circular(999),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: Colors.black.withValues(alpha: 0.06),
                                                          blurRadius: 4,
                                                        ),
                                                      ],
                                                    ),
                                                    child: Text(
                                                      m.reactions.values.take(4).join(' '),
                                                      style: const TextStyle(fontSize: 11.5),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),

                // Reply Preview Banner above input
                if (_replyTo != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.black.withValues(alpha: 0.52) : Colors.white.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        Container(width: 3, height: 28, color: EnnvoColors.primaryBlue),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Replying to ${_senderLabel(_replyTo!.senderId)}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: EnnvoColors.primaryBlue,
                                ),
                              ),
                              Text(
                                _replyTo!.content.isNotEmpty ? _replyTo!.content : '[${_replyTo!.type}]',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, color: fg),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _replyTo = null),
                          icon: Icon(Icons.close_rounded, size: 18, color: muted),
                        ),
                      ],
                    ),
                  ),

                // Inline Live Sticker Suggestion Strip when typing matching title/keyword
                if (_suggestedStickers.isNotEmpty && !_showStickerDrawer)
                  SizedBox(
                    height: 68,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                      scrollDirection: Axis.horizontal,
                      itemCount: _suggestedStickers.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, idx) {
                        final stk = _suggestedStickers[idx];
                        return GestureDetector(
                          onTap: () => _sendSticker(stk),
                          child: Container(
                            width: 58,
                            height: 58,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.black.withValues(alpha: 0.56)
                                  : Colors.white.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.35)),
                            ),
                            child: EnnvoMediaImage(
                              source: stk.url,
                              fit: BoxFit.contain,
                              errorWidget: (_) => Center(
                                child: Text(stk.fallbackEmoji ?? '✨', style: const TextStyle(fontSize: 26)),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                // Uploading Progress Strip
                if (_uploadingMedia)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 4),
                    child: LinearProgressIndicator(
                      color: EnnvoColors.primaryBlue,
                      minHeight: 2.5,
                    ),
                  ),

                // CLEAN BORDERLESS COMPOSER (Camera left circle; File, Sticker, Voice/Send inside rounded pill)
                SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                        child: _isRecordingVoice
                            ? Row(
                                children: [
                                  GestureDetector(
                                    onTap: _cancelVoice,
                                    child: Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        color: EnnvoColors.danger.withValues(alpha: 0.16),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Container(
                                      height: 44,
                                      padding: const EdgeInsets.symmetric(horizontal: 14),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? Colors.white.withValues(alpha: 0.10)
                                            : Colors.white.withValues(alpha: 0.94),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: const BoxDecoration(
                                              color: EnnvoColors.danger,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '0:${_recordSec.toString().padLeft(2, '0')}',
                                            style: TextStyle(
                                              color: fg,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                              children: [
                                                for (final lvl in _voiceLevels)
                                                  AnimatedContainer(
                                                    duration: const Duration(milliseconds: 80),
                                                    width: 2.6,
                                                    height: 6 + (lvl * 20),
                                                    decoration: BoxDecoration(
                                                      color: EnnvoColors.primaryBlue,
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  GestureDetector(
                                    onTap: _stopAndSendVoice,
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: const BoxDecoration(
                                        color: EnnvoColors.primaryBlue,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: const EnnvoSendIcon(size: 19, color: Colors.white),
                                    ),
                                  ),
                                ],
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Soft Rounded Circular Camera Button on Left (40x40)
                                  GestureDetector(
                                    onTap: _captureCameraPhoto,
                                    child: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: EnnvoColors.primaryBlue,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.28),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 19),
                                    ),
                                  ),
                                  const SizedBox(width: 8),

                                  // Slim Borderless Pill Input with File & Sticker Inside
                                  Expanded(
                                    child: Container(
                                      constraints: const BoxConstraints(minHeight: 40),
                                      padding: const EdgeInsets.fromLTRB(14, 2, 6, 2),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? Colors.white.withValues(alpha: 0.11)
                                            : Colors.white.withValues(alpha: 0.96),
                                        borderRadius: BorderRadius.circular(24),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: isDark ? 0.14 : 0.05),
                                            blurRadius: 10,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.center,
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: _msgCtrl,
                                              focusNode: _focusNode,
                                              style: TextStyle(fontSize: 14.5, color: fg),
                                              maxLines: 4,
                                              minLines: 1,
                                              textInputAction: TextInputAction.send,
                                              onSubmitted: (_) => _sendMessage(),
                                              onTap: () {
                                                if (_showAttachMenu || _showStickerDrawer) {
                                                  setState(() {
                                                    _showAttachMenu = false;
                                                    _showStickerDrawer = false;
                                                  });
                                                }
                                              },
                                              decoration: InputDecoration(
                                                hintText: 'Message...',
                                                hintStyle: TextStyle(color: muted, fontSize: 14),
                                                filled: false,
                                                border: InputBorder.none,
                                                enabledBorder: InputBorder.none,
                                                focusedBorder: InputBorder.none,
                                                disabledBorder: InputBorder.none,
                                                errorBorder: InputBorder.none,
                                                focusedErrorBorder: InputBorder.none,
                                                isDense: true,
                                                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          GestureDetector(
                                            onTap: () {
                                              FocusScope.of(context).unfocus();
                                              setState(() {
                                                _showAttachMenu = !_showAttachMenu;
                                                _showStickerDrawer = false;
                                              });
                                            },
                                            child: Container(
                                              width: 30,
                                              height: 30,
                                              decoration: BoxDecoration(
                                                color: _showAttachMenu
                                                    ? EnnvoColors.primaryBlue.withValues(alpha: 0.18)
                                                    : (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                _showAttachMenu ? Icons.close_rounded : Icons.attach_file_rounded,
                                                color: _showAttachMenu ? EnnvoColors.primaryBlue : muted,
                                                size: 16,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          GestureDetector(
                                            onTap: () {
                                              FocusScope.of(context).unfocus();
                                              setState(() {
                                                _showStickerDrawer = !_showStickerDrawer;
                                                _showAttachMenu = false;
                                              });
                                            },
                                            child: Container(
                                              width: 30,
                                              height: 30,
                                              decoration: BoxDecoration(
                                                color: _showStickerDrawer
                                                    ? EnnvoColors.primaryBlue.withValues(alpha: 0.18)
                                                    : (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                Icons.emoji_emotions_outlined,
                                                color: _showStickerDrawer ? EnnvoColors.primaryBlue : muted,
                                                size: 17,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),

                                  // Matching 40x40 Voice / Send Circle Button on Right
                                  ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: _msgCtrl,
                                    builder: (_, val, __) {
                                      final hasText = val.text.trim().isNotEmpty;
                                      return GestureDetector(
                                        onTap: hasText ? _sendMessage : _startOrSendVoice,
                                        onLongPressStart: hasText ? null : (_) => _startVoiceHold(),
                                        onLongPressEnd: hasText ? null : (_) => _finishVoiceHold(),
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 160),
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: EnnvoColors.primaryBlue,
                                            shape: BoxShape.circle,
                                            boxShadow: [
                                              BoxShadow(
                                                color: EnnvoColors.primaryBlue.withValues(alpha: 0.28),
                                                blurRadius: 10,
                                                offset: const Offset(0, 3),
                                              ),
                                            ],
                                          ),
                                          alignment: Alignment.center,
                                          child: hasText
                                              ? const EnnvoSendIcon(size: 17, color: Colors.white)
                                              : const Icon(Icons.mic_rounded, color: Colors.white, size: 19),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                      ),

                      // Smooth Flush Attachment Menu BELOW Input Bar
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: _showAttachMenu
                            ? Container(
                                width: double.infinity,
                                padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                                decoration: BoxDecoration(
                                  color: isDark ? EnnvoColors.darkSurface : Colors.white,
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                                  children: [
                                    _AttachTile(
                                      icon: Icons.photo_library_rounded,
                                      color: EnnvoColors.primaryBlue,
                                      label: 'Photo',
                                      fg: fg,
                                      onTap: _pickPhotosFromGallery,
                                    ),
                                    _AttachTile(
                                      icon: Icons.video_library_rounded,
                                      color: const Color(0xFF8B5CF6),
                                      label: 'Video',
                                      fg: fg,
                                      onTap: _pickVideoFromGallery,
                                    ),
                                    _AttachTile(
                                      icon: Icons.folder_open_rounded,
                                      color: const Color(0xFF10B981),
                                      label: 'File',
                                      fg: fg,
                                      onTap: _pickDocumentOrFile,
                                    ),
                                    _AttachTile(
                                      icon: Icons.description_rounded,
                                      color: const Color(0xFFF59E0B),
                                      label: 'Document',
                                      fg: fg,
                                      onTap: _pickDocumentOrFile,
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),

                      // Smooth Flush Live Stickers Drawer BELOW Input Bar
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: _showStickerDrawer
                            ? _buildStickerDrawer(isDark: isDark, fg: fg, muted: muted)
                            : const SizedBox.shrink(),
                      ),
                    ],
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
  }

  Widget _buildThemeBackdrop({required bool isDark}) {
    final val = _conv.themeValue ?? '';
    final brightness = _conv.themeBrightness.clamp(0.35, 1.3);
    final blur = _conv.themeBlur.clamp(0.0, 20.0);

    Widget layer;
    if (_conv.themeType == 'solid') {
      final parsed = int.tryParse(val.replaceFirst('#', ''), radix: 16);
      final color = parsed != null ? Color(0xFF000000 | parsed) : const Color(0xFF0B1F4D);
      layer = Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color, isDark ? Colors.black : Colors.white.withValues(alpha: 0.7)],
          ),
        ),
      );
    } else {
      layer = EnnvoMediaImage(source: val, fit: BoxFit.cover);
    }

    if (blur > 0.2) {
      layer = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: layer,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        layer,
        Container(
          color: Colors.black.withValues(alpha: (1.15 - brightness).clamp(0.05, 0.72)),
        ),
      ],
    );
  }

  Widget _buildStickerDrawer({required bool isDark, required Color fg, required Color muted}) {
    final sourceList = _allStickers.isNotEmpty ? _allStickers : EnnvoStickerService.builtInStickers;
    final sq = _stickerQuery.trim().toLowerCase();
    final tabFiltered = _stickerTab == 'saved'
        ? _savedStickers
        : sourceList.where((s) => _stickerTab == 'all' || s.category == _stickerTab).toList();
    final visible = sq.isEmpty
        ? tabFiltered
        : tabFiltered
            .where((s) =>
                s.title.toLowerCase().contains(sq) ||
                s.category.toLowerCase().contains(sq) ||
                s.keywords.any((k) => k.toLowerCase().contains(sq)))
            .toList();

    return Container(
      height: 268,
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? EnnvoColors.darkSurface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: TextField(
              controller: _stickerSearchCtrl,
              onChanged: (v) => setState(() => _stickerQuery = v),
              style: TextStyle(fontSize: 13.5, color: fg),
              decoration: InputDecoration(
                hintText: 'Search stickers & GIFs...',
                hintStyle: TextStyle(color: muted, fontSize: 13),
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: muted),
                filled: true,
                fillColor: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              children: [
                for (final cat in [
                  ('live', 'Live'),
                  ('love', 'Love'),
                  ('fun', 'Fun'),
                  ('reactions', 'React'),
                  ('all', 'All'),
                  ('saved', 'Saved (${_savedStickers.length})'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => setState(() => _stickerTab = cat.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: _stickerTab == cat.$1
                              ? EnnvoColors.primaryBlue
                              : (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Center(
                          child: Text(
                            cat.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _stickerTab == cat.$1 ? Colors.white : fg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Text(
                      _stickerTab == 'saved'
                          ? 'Long-press any sticker to save it here'
                          : 'No stickers found',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 5,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    itemCount: visible.length,
                    itemBuilder: (_, idx) {
                      final stk = visible[idx];
                      return GestureDetector(
                        onTap: () => _sendSticker(stk),
                        onLongPress: () async {
                          final saved = await EnnvoStickerService.instance.toggleSaveSticker(
                            widget.currentUser.uid,
                            stk,
                          );
                          _loadStickers();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(saved ? 'Saved sticker' : 'Removed saved sticker'),
                                behavior: SnackBarBehavior.floating,
                                duration: const Duration(milliseconds: 900),
                              ),
                            );
                          }
                        },
                        child: EnnvoMediaImage(
                          source: stk.url,
                          fit: BoxFit.contain,
                          errorWidget: (_) => Center(
                            child: Text(stk.fallbackEmoji ?? '✨', style: const TextStyle(fontSize: 28)),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SwipeToReplyBubble extends StatefulWidget {
  final Widget child;
  final bool isMe;
  final VoidCallback onReplyTriggered;

  const _SwipeToReplyBubble({
    super.key,
    required this.child,
    required this.isMe,
    required this.onReplyTriggered,
  });

  @override
  State<_SwipeToReplyBubble> createState() => _SwipeToReplyBubbleState();
}

class _SwipeToReplyBubbleState extends State<_SwipeToReplyBubble> {
  double _dx = 0.0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: (d) {
        if (d.delta.dx > 0 || _dx > 0) {
          setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, 58.0));
        }
      },
      onHorizontalDragEnd: (_) {
        if (_dx >= 42.0) {
          widget.onReplyTriggered();
        }
        setState(() => _dx = 0.0);
      },
      onHorizontalDragCancel: () => setState(() => _dx = 0.0),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 8)
            Opacity(
              opacity: (_dx / 50).clamp(0.0, 1.0),
              child: const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(Icons.reply_rounded, color: EnnvoColors.primaryBlue, size: 22),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dx == 0 ? 180 : 0),
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _ChatMediaBubbleBody extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final bool isDark;
  final Color textColor;
  final Color muted;
  final String? senderName;
  final VoidCallback onTapSharedPost;
  final VoidCallback onSaveSticker;

  const _ChatMediaBubbleBody({
    required this.message,
    required this.isMe,
    required this.isDark,
    required this.textColor,
    required this.muted,
    this.senderName,
    required this.onTapSharedPost,
    required this.onSaveSticker,
  });

  Future<void> _downloadMedia(BuildContext context, String source, {required bool isVideo, String? prefix}) async {
    final res = await DeviceMediaSaver.saveMediaToDevice(
      source: source,
      isVideo: isVideo,
      filenamePrefix: prefix,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  void _openImageLightbox(BuildContext context, String url) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.95),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.of(ctx).pop(),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  child: EnnvoMediaImage(source: url, fit: BoxFit.contain),
                ),
              ),
              Positioned(
                top: MediaQuery.of(ctx).padding.top + 12,
                right: 16,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: () => _downloadMedia(ctx, url, isVideo: false, prefix: 'ennvo_chat_photo'),
                      icon: const Icon(Icons.download_rounded, color: Colors.white, size: 26),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openVideoModal(BuildContext context, String url) {
    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _ChatVideoPlayerDialog(videoUrl: url),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = message;
    if (m.type == 'sticker' || m.type == 'gif') {
      return GestureDetector(
        onTap: onSaveSticker,
        child: SizedBox(
          width: 132,
          height: 132,
          child: EnnvoMediaImage(
            source: m.mediaUrl ?? '',
            fit: BoxFit.contain,
            errorWidget: (_) => const Center(child: Text('✨', style: TextStyle(fontSize: 56))),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (senderName != null) ...[
          Text(
            senderName!,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: EnnvoColors.skyAccent,
            ),
          ),
          const SizedBox(height: 3),
        ],

        if (m.storyReply != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isMe ? Colors.white.withValues(alpha: 0.16) : (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.auto_stories_rounded, size: 14, color: EnnvoColors.skyAccent),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Story reply: ${m.storyReply!.previewText}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: textColor.withValues(alpha: 0.88)),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Shared Reel / Post interactive card
        if (m.postId != null && m.postId!.isNotEmpty) ...[
          GestureDetector(
            onTap: onTapSharedPost,
            child: Container(
              width: 224,
              margin: const EdgeInsets.only(bottom: 4),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((m.mediaUrl ?? '').isNotEmpty)
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 224,
                          height: 162,
                          child: EnnvoMediaImage(
                            source: m.mediaUrl!,
                            fit: BoxFit.cover,
                            memCacheWidth: 500,
                          ),
                        ),
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.56),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              m.type == 'reel' ? 'Reel' : 'Post',
                              style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                        if (m.type == 'reel')
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                          ),
                      ],
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.postAuthorName ?? (m.type == 'reel' ? 'Ennvo Reel' : 'Ennvo Post'),
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: textColor),
                        ),
                        if ((m.postPreviewText ?? '').isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            m.postPreviewText!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.82)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else if (m.type == 'album' && m.albumUrls.isNotEmpty) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 236),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: m.albumUrls.length == 2 ? 2 : 2,
                  crossAxisSpacing: 3,
                  mainAxisSpacing: 3,
                  childAspectRatio: m.albumUrls.length == 2 ? 0.85 : 1.0,
                ),
                itemCount: m.albumUrls.length > 4 ? 4 : m.albumUrls.length,
                itemBuilder: (ctx, idx) {
                  final url = m.albumUrls[idx];
                  final extra = idx == 3 && m.albumUrls.length > 4 ? m.albumUrls.length - 4 : 0;
                  return GestureDetector(
                    onTap: () => _openImageLightbox(ctx, url),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        EnnvoMediaImage(source: url, fit: BoxFit.cover, memCacheWidth: 420),
                        if (extra > 0)
                          Container(
                            color: Colors.black.withValues(alpha: 0.52),
                            alignment: Alignment.center,
                            child: Text(
                              '+$extra',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        else
                          Positioned(
                            right: 5,
                            bottom: 5,
                            child: GestureDetector(
                              onTap: () => _downloadMedia(ctx, url, isVideo: false, prefix: 'ennvo_chat_photo'),
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.56),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.download_rounded, color: Colors.white, size: 13),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          if (m.content.isNotEmpty && !m.content.endsWith('photos')) const SizedBox(height: 6),
        ] else if (m.type == 'image' && (m.mediaUrl ?? '').isNotEmpty) ...[
          GestureDetector(
            onTap: () => _openImageLightbox(context, m.mediaUrl!),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 230, maxHeight: 280),
                    child: EnnvoMediaImage(
                      source: m.mediaUrl!,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                Positioned(
                  right: 7,
                  bottom: 7,
                  child: GestureDetector(
                    onTap: () => _downloadMedia(context, m.mediaUrl!, isVideo: false, prefix: 'ennvo_chat_photo'),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.58),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.download_rounded, color: Colors.white, size: 15),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (m.content != 'Photo' && m.content.isNotEmpty) const SizedBox(height: 6),
        ] else if (m.type == 'video' && (m.mediaUrl ?? '').isNotEmpty) ...[
          GestureDetector(
            onTap: () => _openVideoModal(context, m.mediaUrl!),
            child: Container(
              width: 215,
              height: 140,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Stack(
                children: [
                  const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 46),
                        SizedBox(height: 4),
                        Text('Tap to play video', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: GestureDetector(
                      onTap: () => _downloadMedia(context, m.mediaUrl!, isVideo: true, prefix: 'ennvo_chat_video'),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.download_rounded, color: Colors.white, size: 15),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
        ] else if ((m.type == 'voice' || m.type == 'audio') && (m.mediaUrl ?? '').isNotEmpty) ...[
          ValueListenableBuilder<String?>(
            valueListenable: EnnvoAudioPlaybackService.instance.activeUrl,
            builder: (_, activeUrl, __) => ValueListenableBuilder<bool>(
              valueListenable: EnnvoAudioPlaybackService.instance.isPlaying,
              builder: (_, playing, __) {
                final active = playing && activeUrl == m.mediaUrl;
                return GestureDetector(
                  onTap: () => EnnvoAudioPlaybackService.instance.playUrl(m.mediaUrl!),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        active ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
                        color: isMe ? Colors.white : EnnvoColors.primaryBlue,
                        size: 32,
                      ),
                      const SizedBox(width: 8),
                      _VoiceEqualizerBars(
                        active: active,
                        color: isMe ? Colors.white : EnnvoColors.primaryBlue,
                        waveform: m.waveform,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '0:${(m.audioDurationSec ?? 1).toString().padLeft(2, '0')}',
                        style: TextStyle(color: textColor, fontWeight: FontWeight.w600, fontSize: 12.5),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ] else if (m.type == 'file') ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.insert_drive_file_rounded, color: isMe ? Colors.white : EnnvoColors.primaryBlue, size: 24),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  m.fileName ?? m.content,
                  style: TextStyle(color: textColor, fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
              ),
              if ((m.mediaUrl ?? '').isNotEmpty) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => _downloadMedia(
                    context,
                    m.mediaUrl!,
                    isVideo: false,
                    prefix: (m.fileName ?? 'ennvo_file').replaceAll(RegExp(r'\s+'), '_'),
                  ),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isMe ? Colors.white.withValues(alpha: 0.22) : EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.download_rounded,
                      color: isMe ? Colors.white : EnnvoColors.primaryBlue,
                      size: 16,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],

        if (m.postId == null &&
            m.type != 'voice' &&
            m.type != 'audio' &&
            m.type != 'file' &&
            m.type != 'video' &&
            !(m.type == 'image' && (m.content == 'Photo' || m.content.trim().isEmpty)) &&
            !(m.type == 'album' && m.content.endsWith('photos')) &&
            m.content.trim().isNotEmpty)
          Text(
            m.content,
            style: TextStyle(fontSize: 14.5, color: textColor, height: 1.35),
          ),
      ],
    );
  }
}

class _VoiceEqualizerBars extends StatefulWidget {
  final bool active;
  final Color color;
  final List<double> waveform;
  const _VoiceEqualizerBars({
    required this.active,
    required this.color,
    this.waveform = const [],
  });

  @override
  State<_VoiceEqualizerBars> createState() => _VoiceEqualizerBarsState();
}

class _VoiceEqualizerBarsState extends State<_VoiceEqualizerBars> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    if (widget.active) _ctrl.repeat();
  }

  @override
  void didUpdateWidget(covariant _VoiceEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_ctrl.isAnimating) {
      _ctrl.repeat();
    } else if (!widget.active && _ctrl.isAnimating) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const fallbackBars = [0.35, 0.72, 0.48, 0.92, 0.58, 0.80, 0.42, 0.76, 0.55, 0.88, 0.40, 0.64, 0.78, 0.45, 0.68, 0.52];
    final bars = widget.waveform.isNotEmpty
        ? widget.waveform.take(20).toList()
        : fallbackBars;

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < bars.length; i++)
            Container(
              width: 2.5,
              height: widget.active
                  ? (5.0 +
                      bars[i].clamp(0.12, 1.0) *
                          (8.0 + 10.0 * ((math.sin((_ctrl.value * math.pi * 2) + i * 0.65) + 1) * 0.5)))
                  : (5.0 + bars[i].clamp(0.12, 1.0) * 16.0),
              margin: const EdgeInsets.symmetric(horizontal: 1.3),
              decoration: BoxDecoration(
                color: widget.color.withValues(alpha: widget.active ? 0.96 : 0.74),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

class _AttachTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final Color fg;
  final VoidCallback onTap;

  const _AttachTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.fg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 11.5, color: fg, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _ChatVideoPlayerDialog extends StatefulWidget {
  final String videoUrl;
  const _ChatVideoPlayerDialog({required this.videoUrl});

  @override
  State<_ChatVideoPlayerDialog> createState() => _ChatVideoPlayerDialogState();
}

class _ChatVideoPlayerDialogState extends State<_ChatVideoPlayerDialog> {
  late final VideoPlayerController _ctrl;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _ctrl = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl))
      ..initialize().then((_) {
        if (!mounted) return;
        _ctrl.setLooping(true);
        _ctrl.play();
        setState(() => _ready = true);
      });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: _ready
                  ? AspectRatio(aspectRatio: _ctrl.value.aspectRatio, child: VideoPlayer(_ctrl))
                  : const CircularProgressIndicator(color: Colors.white),
            ),
            Positioned(
              top: 12,
              right: 14,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallingOverlay extends StatefulWidget {
  final String peerName;
  final String peerAvatar;
  final bool isVideo;
  final CallSession? initialCall;
  final Future<CallSession>? outgoingCallFuture;

  const _CallingOverlay({
    required this.peerName,
    required this.peerAvatar,
    required this.isVideo,
    this.initialCall,
    this.outgoingCallFuture,
  });

  @override
  State<_CallingOverlay> createState() => _CallingOverlayState();
}

class _CallingOverlayState extends State<_CallingOverlay> {
  bool _muted = false;
  bool _speaker = false;
  CallSession? _activeCall;
  StreamSubscription<CallSession?>? _callSub;
  Timer? _elapsedTimer;
  int _connectedSec = 0;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCall != null) {
      _bindCallSession(widget.initialCall!);
    } else if (widget.outgoingCallFuture != null) {
      widget.outgoingCallFuture!.then((session) {
        if (!mounted || _closed) return;
        _bindCallSession(session);
      }).catchError((_) {});
    }
  }

  void _bindCallSession(CallSession session) {
    setState(() => _activeCall = session);
    if (session.status == 'connected') {
      _startCallTimer();
    }
    _callSub?.cancel();
    _callSub = ChatService.instance.subscribeCallSession(session.id).listen((updated) {
      if (!mounted || updated == null || _closed) return;
      setState(() => _activeCall = updated);
      if (updated.status == 'connected' && _elapsedTimer == null) {
        _startCallTimer();
      } else if ((updated.status == 'ended' || updated.status == 'declined') && !_closed) {
        _closed = true;
        Navigator.of(context).maybePop();
      }
    });
  }

  void _startCallTimer() {
    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _connectedSec += 1);
    });
  }

  Future<void> _hangUp() async {
    _closed = true;
    final call = _activeCall;
    if (call != null) {
      await ChatService.instance.updateCallStatus(
        callId: call.id,
        calleeId: call.calleeId,
        status: 'ended',
      );
    }
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _callSub?.cancel();
    _elapsedTimer?.cancel();
    super.dispose();
  }

  String _formatCallStatus() {
    final status = _activeCall?.status ?? 'ringing';
    if (status == 'connected') {
      final mins = (_connectedSec ~/ 60).toString().padLeft(2, '0');
      final secs = (_connectedSec % 60).toString().padLeft(2, '0');
      return '${widget.isVideo ? 'Video call' : 'Connected'} · $mins:$secs';
    }
    if (status == 'declined') return 'Declined';
    if (status == 'ended') return 'Call ended';
    return widget.isVideo ? 'Video calling...' : 'Calling...';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0A1936), Color(0xFF060B16), Colors.black],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 52),
              EnnvoAvatar(imageUrl: widget.peerAvatar, fallbackName: widget.peerName, radius: 56),
              const SizedBox(height: 18),
              Text(
                widget.peerName,
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                _formatCallStatus(),
                style: const TextStyle(color: Colors.white70, fontSize: 14.5),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallBtn(
                    icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    label: _muted ? 'Unmute' : 'Mute',
                    active: _muted,
                    onTap: () => setState(() => _muted = !_muted),
                  ),
                  _CallBtn(
                    icon: Icons.call_end_rounded,
                    label: 'End',
                    isDanger: true,
                    onTap: _hangUp,
                  ),
                  _CallBtn(
                    icon: _speaker ? Icons.volume_up_rounded : Icons.volume_down_rounded,
                    label: 'Speaker',
                    active: _speaker,
                    onTap: () => setState(() => _speaker = !_speaker),
                  ),
                ],
              ),
              const SizedBox(height: 46),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool isDanger;
  final VoidCallback onTap;

  const _CallBtn({
    required this.icon,
    required this.label,
    this.active = false,
    this.isDanger = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: isDanger
                  ? EnnvoColors.danger
                  : (active ? EnnvoColors.primaryBlue : Colors.white.withValues(alpha: 0.14)),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 26),
          ),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }
}

class _ChatDetailsPage extends StatefulWidget {
  final EnnvoUser currentUser;
  final ChatConversation conversation;
  final String peerId;
  final String peerName;
  final String peerAvatar;
  final List<ChatMessage> messages;
  final VoidCallback onConversationDeleted;
  final VoidCallback onOpenPeerProfile;

  const _ChatDetailsPage({
    required this.currentUser,
    required this.conversation,
    required this.peerId,
    required this.peerName,
    required this.peerAvatar,
    required this.messages,
    required this.onConversationDeleted,
    required this.onOpenPeerProfile,
  });

  @override
  State<_ChatDetailsPage> createState() => _ChatDetailsPageState();
}

class _ChatDetailsPageState extends State<_ChatDetailsPage> {
  late ChatConversation _conv;
  late bool _muted;

  @override
  void initState() {
    super.initState();
    _conv = widget.conversation;
    _muted = _conv.isMutedFor(widget.currentUser.uid);
  }

  void _openAllMediaPage() {
    final media = widget.messages
        .where((m) => (m.type == 'image' || m.type == 'album' || m.type == 'video') && (m.mediaUrl ?? '').isNotEmpty)
        .toList();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Scaffold(
            backgroundColor: isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F9FF),
            appBar: AppBar(
              title: Text('Shared Media (${media.length})'),
              backgroundColor: Colors.transparent,
              elevation: 0,
            ),
            body: media.isEmpty
                ? const Center(child: Text('No shared photos or videos yet'))
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 6,
                      mainAxisSpacing: 6,
                    ),
                    itemCount: media.length,
                    itemBuilder: (_, idx) => ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: EnnvoMediaImage(
                        source: media[idx].mediaUrl!,
                        fit: BoxFit.cover,
                        memCacheWidth: 320,
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  Future<void> _openThemePage() async {
    final updated = await Navigator.of(context).push<ChatConversation>(
      MaterialPageRoute(
        builder: (_) => _ChatThemePage(conversation: _conv),
      ),
    );
    if (mounted && updated != null) {
      setState(() => _conv = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final cardBg = isDark ? EnnvoColors.darkSurface : Colors.white;

    return Scaffold(
      backgroundColor: isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F9FF),
      appBar: AppBar(
        title: const Text('Chat Details'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Center(
            child: EnnvoAvatar(
              imageUrl: widget.peerAvatar,
              fallbackName: widget.peerName,
              radius: 44,
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(widget.peerName, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: fg)),
          ),
          if (_conv.isGroup) ...[
            const SizedBox(height: 4),
            Center(
              child: Text('${_conv.participantIds.length} members', style: TextStyle(fontSize: 13, color: muted)),
            ),
          ],
          const SizedBox(height: 20),

          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                if (!_conv.isGroup)
                  ListTile(
                    leading: const Icon(Icons.person_outline_rounded, color: EnnvoColors.primaryBlue),
                    title: Text('View Profile', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: widget.onOpenPeerProfile,
                  ),
                ListTile(
                  leading: const Icon(Icons.palette_outlined, color: EnnvoColors.primaryBlue),
                  title: Text('Chat Theme & Wallpaper', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                  subtitle: Text(
                    (_conv.themeValue ?? '').isNotEmpty ? 'Custom wallpaper active' : 'Default theme',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  trailing: Icon(Icons.chevron_right_rounded, color: muted),
                  onTap: _openThemePage,
                ),
                ListTile(
                  leading: const Icon(Icons.perm_media_outlined, color: EnnvoColors.primaryBlue),
                  title: Text('All Media & Files', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                  trailing: Icon(Icons.chevron_right_rounded, color: muted),
                  onTap: _openAllMediaPage,
                ),
                ListTile(
                  leading: const Icon(Icons.ios_share_rounded, color: EnnvoColors.primaryBlue),
                  title: Text('Share Profile', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                  onTap: () => SharePlus.instance.share(ShareParams(text: 'Connect with ${widget.peerName} on Ennvo!')),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_off_outlined, color: EnnvoColors.primaryBlue),
                  title: Text('Mute Notifications', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                  value: _muted,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) {
                    setState(() => _muted = v);
                    ChatService.instance.toggleMuteConversation(
                      conversationId: _conv.id,
                      myUid: widget.currentUser.uid,
                      mute: v,
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                if (!_conv.isGroup && widget.peerId.isNotEmpty) ...[
                  ListTile(
                    leading: const Icon(Icons.block_rounded, color: EnnvoColors.danger),
                    title: const Text('Block User', style: TextStyle(color: EnnvoColors.danger)),
                    onTap: () async {
                      await UserService.instance.blockUser(
                        myUid: widget.currentUser.uid,
                        targetUid: widget.peerId,
                      );
                      if (mounted) Navigator.of(context).pop();
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.flag_outlined, color: EnnvoColors.danger),
                    title: const Text('Report User', style: TextStyle(color: EnnvoColors.danger)),
                    onTap: () async {
                      await ChatService.instance.reportUser(
                        reporterUid: widget.currentUser.uid,
                        reportedUid: widget.peerId,
                        conversationId: _conv.id,
                        reason: 'Chat report',
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Report submitted'), behavior: SnackBarBehavior.floating),
                        );
                      }
                    },
                  ),
                ],
                ListTile(
                  leading: const Icon(Icons.delete_forever_outlined, color: EnnvoColors.danger),
                  title: const Text('Delete Chat', style: TextStyle(color: EnnvoColors.danger)),
                  onTap: () async {
                    await ChatService.instance.deleteConversation(_conv.id);
                    widget.onConversationDeleted();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatThemePage extends StatefulWidget {
  final ChatConversation conversation;
  const _ChatThemePage({required this.conversation});

  @override
  State<_ChatThemePage> createState() => _ChatThemePageState();
}

class _ChatThemePageState extends State<_ChatThemePage> {
  final ImagePicker _picker = ImagePicker();
  late String _themeId;
  late String _themeType;
  late String _themeValue;
  late double _blur;
  late double _brightness;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _themeId = widget.conversation.themeId ?? 'default';
    _themeType = widget.conversation.themeType ?? '';
    _themeValue = widget.conversation.themeValue ?? '';
    _blur = widget.conversation.themeBlur;
    _brightness = widget.conversation.themeBrightness;
  }

  Future<void> _applyTheme(String id, String type, String value) async {
    setState(() {
      _themeId = id;
      _themeType = type;
      _themeValue = value;
    });
    await ChatService.instance.updateConversationTheme(
      conversationId: widget.conversation.id,
      themeId: id,
      themeType: type,
      themeValue: value,
      blur: _blur,
      brightness: _brightness,
    );
  }

  Future<void> _pickWallpaper() async {
    final file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 95);
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final bytes = await file.readAsBytes();
      final url = await EnnvoMediaUploadService.instance.uploadFileBytes(
        bytes: bytes,
        filename: 'wallpaper_${DateTime.now().millisecondsSinceEpoch}.jpg',
        pathPrefix: 'chats/themes',
      );
      await _applyTheme('custom', 'image', url);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chat wallpaper updated'), behavior: SnackBarBehavior.floating),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Scaffold(
      backgroundColor: isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F9FF),
      appBar: AppBar(
        title: const Text('Chat Theme & Wallpaper'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
        children: [
          Text('Color Presets & Wallpaper', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 14,
            children: [
              for (final preset in [
                ('default', 'Default', ''),
                ('midnight', 'Midnight', '#0B1F4D'),
                ('emerald', 'Emerald', '#064E3B'),
                ('violet', 'Aurora', '#4C1D95'),
                ('crimson', 'Velvet', '#7F1D1D'),
              ])
                GestureDetector(
                  onTap: () => _applyTheme(preset.$1, preset.$3.isEmpty ? '' : 'solid', preset.$3),
                  child: Column(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: preset.$3.isEmpty
                              ? (isDark ? EnnvoColors.darkCard : const Color(0xFFE2E8F0))
                              : Color(0xFF000000 | int.parse(preset.$3.substring(1), radix: 16)),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _themeId == preset.$1
                                ? EnnvoColors.primaryBlue
                                : EnnvoColors.primaryBlue.withValues(alpha: 0.3),
                            width: _themeId == preset.$1 ? 2.6 : 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(preset.$2, style: TextStyle(fontSize: 12, color: muted)),
                    ],
                  ),
                ),
              GestureDetector(
                onTap: _uploading ? null : _pickWallpaper,
                child: Column(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                        border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.45)),
                      ),
                      child: _uploading
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wallpaper_rounded, color: EnnvoColors.primaryBlue, size: 22),
                    ),
                    const SizedBox(height: 6),
                    Text('4K Photo', style: TextStyle(fontSize: 12, color: muted)),
                  ],
                ),
              ),
            ],
          ),
          if (_themeValue.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text('Wallpaper Blur', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg)),
            Slider(
              value: _blur,
              min: 0,
              max: 16,
              activeColor: EnnvoColors.primaryBlue,
              onChanged: (v) => setState(() => _blur = v),
              onChangeEnd: (_) => _applyTheme(_themeId, _themeType, _themeValue),
            ),
            const SizedBox(height: 10),
            Text('Wallpaper Brightness', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: fg)),
            Slider(
              value: _brightness,
              min: 0.4,
              max: 1.2,
              activeColor: EnnvoColors.primaryBlue,
              onChanged: (v) => setState(() => _brightness = v),
              onChangeEnd: (_) => _applyTheme(_themeId, _themeType, _themeValue),
            ),
          ],
        ],
      ),
    );
  }
}

class _TypingIndicatorBubble extends StatefulWidget {
  final bool isDark;
  const _TypingIndicatorBubble({required this.isDark});

  @override
  State<_TypingIndicatorBubble> createState() => _TypingIndicatorBubbleState();
}

class _TypingIndicatorBubbleState extends State<_TypingIndicatorBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: widget.isDark
            ? EnnvoColors.darkCard.withValues(alpha: 0.94)
            : Colors.white.withValues(alpha: 0.96),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(20),
          topRight: Radius.circular(20),
          bottomLeft: Radius.circular(6),
          bottomRight: Radius.circular(20),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: widget.isDark ? 0.14 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 6.5,
                height: 6.5,
                margin: EdgeInsets.only(right: i < 2 ? 5 : 0),
                decoration: BoxDecoration(
                  color: EnnvoColors.primaryBlue.withValues(
                    alpha: (0.32 +
                            0.65 *
                                (0.5 +
                                    0.5 *
                                        math.sin((_ctrl.value * math.pi * 2) - i * 0.9)))
                        .clamp(0.25, 1.0),
                  ),
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
