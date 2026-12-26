import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../services/app_prefs_service.dart';
import '../../services/audio_playback_service.dart';
import '../../services/chat_service.dart';
import '../../services/device_media_saver.dart';
import '../../services/in_app_notification_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/reels_service.dart';
import '../../services/sticker_service.dart';
import '../../models/photo_lab_item.dart';
import '../../services/photo_lab_service.dart';
import '../../services/user_service.dart';
import '../music/song_lab_screen.dart';
import '../photo_lab/photo_lab_screen.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/chat_song_picker_sheet.dart';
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
  late Stream<List<ChatMessage>> _messagesStream;
  EnnvoUser? _peerUser;
  bool _followsPeer = false;
  bool _peerFollowsMe = false;
  StreamSubscription<ChatConversation?>? _convSub;

  List<EnnvoStickerItem> _allStickers = const [];
  List<EnnvoStickerItem> _savedStickers = const [];
  List<EnnvoStickerItem> _suggestedStickers = const [];

  ChatMessage? _replyTo;
  bool _showAttachMenu = false;
  String? _lastListenTrackUrl;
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
  Timer? _stickerDebounce;
  bool _isTypingLocal = false;
  int _lastTypingSentMs = 0;
  String _lastDeliveredSyncKey = '';
  String _lastSeenSyncKey = '';
  final List<double> _voiceLevels = List<double>.filled(24, 0.18);
  final List<double> _recordedWave = <double>[];

  String get _peerId {
    final direct = _conv.otherParticipantId(widget.currentUser.uid);
    if (direct.isNotEmpty) return direct;
    if (!_conv.isGroup && _conv.id.startsWith('direct_')) {
      final parts = _conv.id.substring('direct_'.length).split('_');
      for (final p in parts) {
        if (p.isNotEmpty && p != widget.currentUser.uid) return p;
      }
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    _conv = widget.conversation;
    final syncCached = ChatService.instance.getCachedMessagesSync(_conv.id);
    if (syncCached.isNotEmpty) {
      _cachedMessages = syncCached;
      _latestMessages = syncCached;
    }
    _messagesStream = ChatService.instance.subscribeMessages(_conv.id);
    InAppNotificationService.instance.setActiveConversation(_conv.id);
    if (_cachedMessages.isEmpty) {
      _hydrateCachedMessages();
    }
    _msgCtrl.addListener(_onTextChanged);
    // Defer non-critical reads/listeners until after the 155ms slide transition finishes so frame 0 stays silky smooth
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Timer(const Duration(milliseconds: 190), () {
        if (!mounted) return;
        ChatService.instance.markConversationRead(_conv.id, widget.currentUser.uid);
        _convSub = ChatService.instance.subscribeConversation(_conv.id).listen((updated) {
          if (mounted && updated != null) setState(() => _conv = updated);
        });
        _loadPeer();
        _loadStickers();
      });
    });
    final incoming = widget.initialIncomingCall;
    if (incoming != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _presentIncomingCallOverlay(incoming);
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
    final res = await Future.wait([
      UserService.instance.fetchUser(_peerId),
      ReelsService.instance.isFollowing(
        currentUserId: widget.currentUser.uid,
        targetUserId: _peerId,
      ),
      UserService.instance.isFollowedByUser(
        myUid: widget.currentUser.uid,
        targetUid: _peerId,
      ),
    ]);
    if (!mounted) return;
    final fetched = res[0] as EnnvoUser?;
    setState(() {
      if (fetched != null) _peerUser = fetched;
      _followsPeer = res[1] as bool;
      _peerFollowsMe = res[2] as bool;
    });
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
    _stickerDebounce?.cancel();
    _stickerDebounce = Timer(const Duration(milliseconds: 75), () {
      if (!mounted) return;
      final catalog = _allStickers.isNotEmpty ? _allStickers : EnnvoStickerService.builtInStickers;
      final suggestions = text.trim().isEmpty
          ? const <EnnvoStickerItem>[]
          : matchStickersForInput(text, catalog, maxResults: 8);
      if (suggestions.length != _suggestedStickers.length ||
          (suggestions.isNotEmpty && _suggestedStickers.isNotEmpty && suggestions.first.id != _suggestedStickers.first.id)) {
        setState(() => _suggestedStickers = suggestions);
      } else if (suggestions.isEmpty && _suggestedStickers.isNotEmpty) {
        setState(() => _suggestedStickers = const []);
      }
    });
  }

  void _handleTypingSignal(String rawText) {
    if (!AppPrefsService.instance.typingIndicators) {
      if (_isTypingLocal) {
        _isTypingLocal = false;
        _lastTypingSentMs = 0;
        ChatService.instance.setTypingStatus(
          conversationId: _conv.id,
          userId: widget.currentUser.uid,
          isTyping: false,
        );
      }
      return;
    }
    final hasText = rawText.trim().isNotEmpty;
    if (!hasText) {
      _typingTimer?.cancel();
      if (_isTypingLocal) {
        _isTypingLocal = false;
        _lastTypingSentMs = 0;
        ChatService.instance.setTypingStatus(
          conversationId: _conv.id,
          userId: widget.currentUser.uid,
          isTyping: false,
        );
      }
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!_isTypingLocal ||
        shouldRefreshTypingHeartbeat(lastSentMs: _lastTypingSentMs, nowMs: nowMs)) {
      _isTypingLocal = true;
      _lastTypingSentMs = nowMs;
      ChatService.instance.setTypingStatus(
        conversationId: _conv.id,
        userId: widget.currentUser.uid,
        isTyping: true,
      );
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(milliseconds: 1800), () {
      if (_isTypingLocal) {
        _isTypingLocal = false;
        _lastTypingSentMs = 0;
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
    _stickerDebounce?.cancel();
    if (_isTypingLocal) {
      _isTypingLocal = false;
      _lastTypingSentMs = 0;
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
          0.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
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
    String? stickerType,
    List<double> waveform = const [],
  }) async {
    final content = (overrideContent ?? _msgCtrl.text).trim();
    if (content.isEmpty && mediaUrl == null && albumUrls.isEmpty) return;

    final livePeer = _peerUser ?? (_peerId.isNotEmpty ? UserService.instance.liveUsers.value[_peerId] : null);
    final liveMe = UserService.instance.liveUsers.value[widget.currentUser.uid] ?? widget.currentUser;
    if (livePeer != null && isUserBlockedBetween(liveMe, livePeer)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('You cannot send messages to a blocked account.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    if (!_conv.isGroup && livePeer != null) {
      if (!canMessageWithPolicy(
        sender: liveMe,
        recipient: livePeer,
        recipientMessagePolicy: livePeer.whoCanMessage,
        senderFollowsRecipient: _followsPeer,
        recipientFollowsSender: _peerFollowsMe,
      )) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${livePeer.name} only accepts messages from friends right now.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
    }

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

    final tempId = 'msg_${DateTime.now().microsecondsSinceEpoch}_${widget.currentUser.uid.hashCode.abs().toRadixString(36)}';
    final temp = ChatMessage(
      id: tempId,
      clientMessageId: tempId,
      senderId: widget.currentUser.uid,
      type: type,
      content: content,
      mediaUrl: mediaUrl,
      albumUrls: albumUrls,
      fileName: fileName,
      fileSizeBytes: fileSizeBytes,
      audioDurationSec: audioDurationSec,
      stickerType: stickerType,
      waveform: waveform,
      replyToId: replySnapshot?.id,
      replyToText: replySnapshot != null
          ? (replySnapshot.content.isNotEmpty ? replySnapshot.content : '[${replySnapshot.type}]')
          : null,
      replyToSender: replySnapshot != null ? _senderLabel(replySnapshot.senderId) : null,
      replyToType: replySnapshot?.type,
      createdAt: DateTime.now(),
      status: 'sending',
    );
    _lastTypingSentMs = 0;
    setState(() => _optimistic.add(temp));
    _scrollToBottom();

    try {
      await ChatService.instance.sendMessage(
        conversationId: _conv.id,
        sender: widget.currentUser,
        recipientId: _conv.isGroup ? '' : _peerId,
        conversation: _conv,
        clientMessageId: temp.id,
        type: type,
        content: content,
        mediaUrl: mediaUrl,
        albumUrls: albumUrls,
        fileName: fileName,
        fileSizeBytes: fileSizeBytes,
        audioDurationSec: audioDurationSec,
        stickerType: stickerType,
        waveform: waveform,
        replyToId: replySnapshot?.id,
        replyToText: temp.replyToText,
        replyToSender: temp.replyToSender,
        replyToType: replySnapshot?.type,
      );
      if (mounted) {
        setState(() {
          final idx = _optimistic.indexWhere((o) => o.id == temp.id);
          if (idx >= 0) {
            _optimistic[idx] = ChatMessage(
              id: temp.id,
              clientMessageId: temp.clientMessageId,
              senderId: temp.senderId,
              type: temp.type,
              content: temp.content,
              mediaUrl: temp.mediaUrl,
              albumUrls: temp.albumUrls,
              fileName: temp.fileName,
              fileSizeBytes: temp.fileSizeBytes,
              audioDurationSec: temp.audioDurationSec,
              stickerType: temp.stickerType,
              waveform: temp.waveform,
              replyToId: temp.replyToId,
              replyToText: temp.replyToText,
              replyToSender: temp.replyToSender,
              replyToType: temp.replyToType,
              createdAt: temp.createdAt,
              status: 'sent',
            );
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final idx = _optimistic.indexWhere((o) => o.id == temp.id);
        if (idx >= 0) {
          _optimistic[idx] = ChatMessage(
            id: temp.id,
            clientMessageId: temp.clientMessageId,
            senderId: temp.senderId,
            type: temp.type,
            content: temp.content,
            mediaUrl: temp.mediaUrl,
            albumUrls: temp.albumUrls,
            fileName: temp.fileName,
            fileSizeBytes: temp.fileSizeBytes,
            audioDurationSec: temp.audioDurationSec,
            stickerType: temp.stickerType,
            replyToId: temp.replyToId,
            replyToText: temp.replyToText,
            replyToSender: temp.replyToSender,
            replyToType: temp.replyToType,
            createdAt: temp.createdAt,
            status: 'failed',
          );
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            formatFriendlyFirestoreError(
              e,
              fallback: 'Failed to send message. Check connection and try again.',
            ),
          ),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () {
              setState(() => _optimistic.removeWhere((o) => o.id == temp.id));
              _sendMessage(
                type: type,
                overrideContent: content,
                mediaUrl: mediaUrl,
                albumUrls: albumUrls,
                fileName: fileName,
                fileSizeBytes: fileSizeBytes,
                audioDurationSec: audioDurationSec,
                stickerType: stickerType,
                waveform: waveform,
              );
            },
          ),
        ),
      );
    }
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

  void _openChatSongPicker() {
    setState(() => _showAttachMenu = false);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChatSongPickerSheet(
        conversationId: _conv.id,
        currentUser: widget.currentUser,
      ),
    );
  }

  Widget _buildListenTogetherBanner({required bool isDark, required Color fg, required Color muted}) {
    if (widget.currentUser.isDemo || _conv.id.isEmpty) {
      return const SizedBox.shrink();
    }
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('conversations').doc(_conv.id).snapshots(),
      builder: (context, snap) {
        final data = snap.data?.data();
        final raw = data?['listenSession'];
        if (raw is! Map) return const SizedBox.shrink();
        final session = Map<String, dynamic>.from(raw);
        final audioUrl = (session['audioUrl'] ?? '').toString().trim();
        final title = (session['title'] ?? 'Song').toString();
        final artist = (session['artist'] ?? '').toString();
        final hostUid = (session['hostUid'] ?? '').toString();
        final hostName = (session['hostName'] ?? 'Friend').toString();
        final isPlaying = session['isPlaying'] == true;
        final acceptedRaw = session['acceptedBy'];
        final accepted = acceptedRaw is List
            ? acceptedRaw.map((e) => e.toString()).toSet()
            : <String>{};
        if (audioUrl.isEmpty || !isPlaying) return const SizedBox.shrink();

        final myUid = widget.currentUser.uid;
        final isHost = hostUid == myUid;
        final hasAccepted = isHost || accepted.contains(myUid);

        if (hasAccepted && !isHost && _lastListenTrackUrl != audioUrl) {
          _lastListenTrackUrl = audioUrl;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            EnnvoAudioPlaybackService.instance.playUrl(
              audioUrl,
              ownerId: 'listen_together_${session['songId'] ?? 'live'}',
              toggleIfSame: false,
            );
          });
        }

        return Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1B2E) : const Color(0xFFFDF2F8),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFEC4899).withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              const Icon(Icons.graphic_eq_rounded, color: Color(0xFFEC4899), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hasAccepted ? 'Listening together: $title' : '$hostName invited you to listen',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    if (artist.isNotEmpty)
                      Text(
                        hasAccepted ? artist : '$title • $artist',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: muted, fontSize: 11.2),
                      ),
                  ],
                ),
              ),
              if (!hasAccepted) ...[
                TextButton(
                  onPressed: () {
                    FirebaseFirestore.instance
                        .collection('conversations')
                        .doc(_conv.id)
                        .set({
                      'listenSession': {
                        ...session,
                        'status': 'active',
                        'acceptedBy': FieldValue.arrayUnion(<String>[myUid]),
                      },
                    }, SetOptions(merge: true)).catchError((_) {});
                    _lastListenTrackUrl = audioUrl;
                    EnnvoAudioPlaybackService.instance.playUrl(
                      audioUrl,
                      ownerId: 'listen_together_${session['songId'] ?? 'live'}',
                      toggleIfSame: false,
                    );
                  },
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFFEC4899),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Join', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                ),
              ],
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: () {
                  _lastListenTrackUrl = null;
                  EnnvoAudioPlaybackService.instance.stopIfOwnerPrefix('listen_together_');
                  FirebaseFirestore.instance
                      .collection('conversations')
                      .doc(_conv.id)
                      .set({
                    'listenSession': FieldValue.delete(),
                  }, SetOptions(merge: true)).catchError((_) {});
                },
                icon: Icon(Icons.close_rounded, color: muted, size: 18),
              ),
            ],
          ),
        );
      },
    );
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
      _recordedWave.clear();
      setState(() {
        _isRecordingVoice = true;
        _holdRecordingActive = fromHold;
        _recordSec = 0;
        _showAttachMenu = false;
        _showStickerDrawer = false;
        for (var i = 0; i < _voiceLevels.length; i++) {
          _voiceLevels[i] = 0.16;
        }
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
      _ampTimer = Timer.periodic(const Duration(milliseconds: 75), (_) async {
        if (!mounted || !_isRecordingVoice) return;
        try {
          final amp = await _audioRecorder.getAmplitude();
          final norm = ((amp.current + 52.0) / 52.0).clamp(0.12, 1.0);
          _recordedWave.add(double.parse(norm.toStringAsFixed(2)));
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

  List<double> _downsampleWaveform(List<double> raw, {int target = 24}) {
    if (raw.isEmpty) {
      return List<double>.generate(
        target,
        (i) => (0.28 + 0.52 * math.sin((i / (target - 1)) * math.pi).clamp(0.1, 1.0)),
      );
    }
    if (raw.length <= target) return List<double>.from(raw);
    final result = <double>[];
    final step = raw.length / target;
    for (var i = 0; i < target; i++) {
      final start = (i * step).floor();
      final end = math.min(raw.length, ((i + 1) * step).ceil());
      double peak = 0.14;
      for (var j = start; j < end; j++) {
        if (raw[j] > peak) peak = raw[j];
      }
      result.add(double.parse(peak.clamp(0.14, 1.0).toStringAsFixed(2)));
    }
    return result;
  }

  Future<void> _stopAndSendVoice() async {
    _recordTimer?.cancel();
    _ampTimer?.cancel();
    _holdRecordingActive = false;
    final dur = _recordSec < 1 ? 1 : _recordSec;
    final waveSnapshot = _downsampleWaveform(_recordedWave, target: 24);
    _recordedWave.clear();
    final tempId = 'voice_${DateTime.now().microsecondsSinceEpoch}_${widget.currentUser.uid.hashCode.abs().toRadixString(36)}';

    setState(() {
      _isRecordingVoice = false;
    });

    try {
      final path = await _audioRecorder.stop();
      if (path == null || path.isEmpty) return;

      // Immediately show optimistic voice bubble with real recorded waveform
      final temp = ChatMessage(
        id: tempId,
        clientMessageId: tempId,
        senderId: widget.currentUser.uid,
        type: 'voice',
        content: 'Voice message (${dur}s)',
        mediaUrl: path,
        audioDurationSec: dur,
        waveform: waveSnapshot,
        createdAt: DateTime.now(),
        status: 'sending',
      );
      if (mounted) {
        setState(() => _optimistic.add(temp));
        _scrollToBottom();
      }

      final url = await EnnvoMediaUploadService.instance.uploadFilePath(
        filePath: path,
        filename: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
        pathPrefix: 'chats/voice',
        mimeTypeHint: 'audio/mp4',
      );
      if (mounted) {
        setState(() => _optimistic.removeWhere((o) => o.id == tempId));
      }
      await _sendMessage(
        type: 'voice',
        overrideContent: 'Voice message (${dur}s)',
        mediaUrl: url,
        audioDurationSec: dur,
        waveform: waveSnapshot,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          final idx = _optimistic.indexWhere((o) => o.id == tempId);
          if (idx >= 0) {
            _optimistic[idx] = ChatMessage(
              id: tempId,
              clientMessageId: tempId,
              senderId: widget.currentUser.uid,
              type: 'voice',
              content: 'Voice message (${dur}s)',
              audioDurationSec: dur,
              waveform: waveSnapshot,
              createdAt: DateTime.now(),
              status: 'failed',
            );
          }
        });
      }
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
                  msg.status != 'sending' &&
                  msg.status != 'failed' &&
                  !_conv.id.startsWith('demo-'))
                ListTile(
                  leading: const Icon(Icons.edit_outlined, color: EnnvoColors.primaryBlue),
                  title: const Text('Edit message'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openEditMessageDialog(msg);
                  },
                ),
              if (msg.status != 'sending' && msg.status != 'failed' && !_conv.id.startsWith('demo-'))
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
              if (isMe && msg.status != 'sending' && msg.status != 'failed' && !_conv.id.startsWith('demo-'))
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

  void _presentIncomingCallOverlay(CallSession incoming) {
    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _CallingOverlay(
        peerName: incoming.callerName,
        peerAvatar: incoming.callerAvatar,
        isVideo: incoming.isVideo,
        callId: incoming.id,
        calleeId: incoming.calleeId,
        initiallyConnected: true,
      ),
    );
  }

  Future<void> _startCall({required bool isVideo}) async {
    if (_conv.isGroup || _peerId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Voice and video calls are available in 1:1 chats.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final liveMe = UserService.instance.liveUsers.value[widget.currentUser.uid] ?? widget.currentUser;
    final livePeer = _peerUser ?? UserService.instance.liveUsers.value[_peerId];
    if (livePeer != null && isUserBlockedBetween(liveMe, livePeer)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cannot call a blocked user.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final peerName = livePeer?.name ?? _conv.displayTitle(widget.currentUser.uid);
    final peerAvatar = livePeer?.avatar ?? _conv.displayAvatar(widget.currentUser.uid);

    String callId = '';
    try {
      final recipient = livePeer ??
          EnnvoUser(
            uid: _peerId,
            name: peerName,
            username: _peerId,
            email: '',
            avatar: peerAvatar,
          );
      callId = await ChatService.instance.startCallSession(
        caller: widget.currentUser,
        recipient: recipient,
        isVideo: isVideo,
        conversationId: _conv.id,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            formatFriendlyFirestoreError(
              e,
              fallback: 'Could not start call. Check connection and try again.',
            ),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!mounted) return;
    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _CallingOverlay(
        peerName: peerName,
        peerAvatar: peerAvatar,
        isVideo: isVideo,
        callId: callId,
        calleeId: _peerId,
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
    if (m.type == 'song' && (m.songId?.isNotEmpty ?? false)) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SongLabScreen(
            currentUser: widget.currentUser,
            onOpenProfile: widget.onOpenProfile,
            initialSongId: m.songId,
          ),
        ),
      );
      return;
    }
    if (m.type == 'photolab' && (m.photoLabId?.isNotEmpty ?? false)) {
      final target = PhotoLabItem(
        id: m.photoLabId!,
        title: (m.postPreviewText?.trim().isNotEmpty ?? false) ? m.postPreviewText! : m.content,
        imageUrl: m.mediaUrl ?? '',
        mediumUrl: m.mediaUrl ?? '',
        smallUrl: m.mediaUrl ?? '',
        thumbnailUrl: m.mediaUrl ?? '',
        authorName: m.postAuthorName ?? 'Ennvo Studio',
        category: m.photoLabQuery ?? 'Explore',
        isVideo: m.photoLabIsVideo,
        videoUrl: m.photoLabVideoUrl ?? '',
      );
      if (target.imageUrl.isNotEmpty) {
        Navigator.of(context).push(
          CupertinoPageRoute(
            builder: (_) => PhotoLabDetailScreen(
              item: target,
              currentUser: widget.currentUser,
              onOpenProfile: widget.onOpenProfile,
            ),
          ),
        );
        return;
      }
      final fetched = await PhotoLabService.instance.fetchById(m.photoLabId!);
      if (!mounted || fetched == null || fetched.imageUrl.isEmpty) return;
      Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => PhotoLabDetailScreen(
            item: fetched,
            currentUser: widget.currentUser,
            onOpenProfile: widget.onOpenProfile,
          ),
        ),
      );
      return;
    }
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
            IconButton(
              onPressed: () => _startCall(isVideo: false),
              tooltip: 'Voice call',
              style: IconButton.styleFrom(
                backgroundColor: EnnvoColors.primaryBlue.withValues(alpha: isDark ? 0.16 : 0.08),
                minimumSize: const Size(36, 36),
                maximumSize: const Size(36, 36),
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(Icons.call_outlined, color: EnnvoColors.primaryBlue, size: 19),
            ),
            const SizedBox(width: 4),
            IconButton(
              onPressed: () => _startCall(isVideo: true),
              tooltip: 'Video call',
              style: IconButton.styleFrom(
                backgroundColor: EnnvoColors.primaryBlue.withValues(alpha: isDark ? 0.16 : 0.08),
                minimumSize: const Size(36, 36),
                maximumSize: const Size(36, 36),
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(Icons.videocam_outlined, color: EnnvoColors.primaryBlue, size: 21),
            ),
            IconButton(
              onPressed: _openChatDetailsMenu,
              tooltip: 'Chat details',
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
                _buildListenTogetherBanner(isDark: isDark, fg: fg, muted: muted),
                Expanded(
                  child: StreamBuilder<List<ChatMessage>>(
                    stream: _messagesStream,
                    initialData: _cachedMessages.isNotEmpty ? _cachedMessages : null,
                    builder: (context, snapshot) {
                      final remote = (snapshot.hasData && snapshot.data!.isNotEmpty)
                          ? snapshot.data!
                          : (snapshot.connectionState == ConnectionState.waiting
                              ? _cachedMessages
                              : (snapshot.data ?? const <ChatMessage>[]));
                      final reconciled = reconcileOptimisticMessages(
                        remote: remote,
                        optimistic: _optimistic,
                      );
                      final messages = sortChatMessagesAscending(
                        reconciled
                            .where((m) => !m.deletedFor.contains(widget.currentUser.uid))
                            .toList(),
                      );
                      final prevCount = _latestMessages.length;
                      _latestMessages = messages;
                      if (messages.length > prevCount &&
                          _scrollCtrl.hasClients &&
                          _scrollCtrl.position.pixels < 180) {
                        _scrollToBottom();
                      }

                      if (snapshot.hasData && snapshot.data!.isNotEmpty) {
                        final liveRemote = snapshot.data!;
                        final incomingUnseen = liveRemote
                            .where((m) =>
                                m.senderId != widget.currentUser.uid &&
                                m.status != 'sending' &&
                                m.status != 'failed' &&
                                !m.seenBy.contains(widget.currentUser.uid))
                            .toList();
                        if (incomingUnseen.isNotEmpty && AppPrefsService.instance.readReceipts) {
                          final key = '${incomingUnseen.length}:${incomingUnseen.last.id}';
                          if (key != _lastSeenSyncKey) {
                            _lastSeenSyncKey = key;
                            _lastDeliveredSyncKey = key;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              ChatService.instance.markMessagesSeen(
                                conversationId: _conv.id,
                                myUid: widget.currentUser.uid,
                                messages: liveRemote,
                              );
                            });
                          }
                        } else if (!AppPrefsService.instance.readReceipts) {
                          final incomingUndelivered = liveRemote
                              .where((m) =>
                                  m.senderId != widget.currentUser.uid &&
                                  m.status != 'sending' &&
                                  m.status != 'failed' &&
                                  !m.deliveredTo.contains(widget.currentUser.uid))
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

                      final maxBubbleW = MediaQuery.sizeOf(context).width * 0.78;
                      return RepaintBoundary(
                        child: ListView.builder(
                          controller: _scrollCtrl,
                          reverse: true,
                          cacheExtent: 600,
                          addAutomaticKeepAlives: false,
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                          itemCount: messages.length + (peerTyping ? 1 : 0),
                          itemBuilder: (_, idx) {
                          if (peerTyping && idx == 0) {
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: _TypingIndicatorBubble(isDark: isDark),
                            );
                          }
                          final msgIdx = messages.length - 1 - (peerTyping ? idx - 1 : idx);
                          final m = messages[msgIdx];
                          final prev = msgIdx > 0 ? messages[msgIdx - 1] : null;
                          final next = msgIdx + 1 < messages.length ? messages[msgIdx + 1] : null;
                          final groupedWithPrev = areMessagesInSameGroup(prev, m);
                          final groupedWithNext = areMessagesInSameGroup(m, next);
                          final isFirstInGroup = !groupedWithPrev;
                          final isLastInGroup = !groupedWithNext;

                          final isMe = m.senderId == widget.currentUser.uid;
                          final isFramelessMedia = m.type == 'sticker' ||
                              m.type == 'gif' ||
                              m.type == 'image' ||
                              m.type == 'album' ||
                              m.type == 'video' ||
                              m.type == 'song' ||
                              m.type == 'photolab' ||
                              m.type == 'reel' ||
                              m.type == 'post' ||
                              (m.songId != null && m.songId!.isNotEmpty) ||
                              (m.photoLabId != null && m.photoLabId!.isNotEmpty) ||
                              (m.postId != null && m.postId!.isNotEmpty);
                          final bubbleColor = isFramelessMedia
                              ? Colors.transparent
                              : (isMe
                                  ? EnnvoColors.primaryBlue
                                  : (isDark
                                      ? EnnvoColors.darkCard.withValues(alpha: 0.94)
                                      : Colors.white.withValues(alpha: 0.96)));
                          final textColor = isMe ? Colors.white : fg;
                          final receiptLabel = isMe
                              ? formatChatReceiptStatus(m, peerId: _peerId)
                              : '';
                          final metaText = m.status == 'sending'
                              ? 'Sending'
                              : (m.status == 'failed'
                                  ? 'Failed'
                                  : '${formatRelativeTime(m.createdAt)}${m.editedAt != null ? ' · edited' : ''}${receiptLabel.isNotEmpty ? ' · $receiptLabel' : ''}');

                          final topOuter = 20.0;
                          final topInner = isFirstInGroup ? 20.0 : 7.0;
                          final bottomInner = isLastInGroup ? 6.0 : 7.0;
                          final bottomOuter = 20.0;

                          return RepaintBoundary(
                            key: ValueKey('msg_${m.id}'),
                            child: _SwipeToReplyBubble(
                              isMe: isMe,
                              onReplyTriggered: () {
                                setState(() => _replyTo = m);
                                _focusNode.requestFocus();
                              },
                              child: Align(
                                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                child: GestureDetector(
                                  onTap: m.status == 'failed'
                                      ? () {
                                          setState(() => _optimistic.removeWhere((o) => o.id == m.id));
                                          _sendMessage(
                                            type: m.type,
                                            overrideContent: m.content,
                                            mediaUrl: m.mediaUrl,
                                            albumUrls: m.albumUrls,
                                            fileName: m.fileName,
                                            fileSizeBytes: m.fileSizeBytes,
                                            audioDurationSec: m.audioDurationSec,
                                            stickerType: m.stickerType,
                                          );
                                        }
                                      : null,
                                  onLongPress: () => _showBubbleMenu(m, isMe),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: maxBubbleW),
                                    child: Padding(
                                      padding: EdgeInsets.only(bottom: isLastInGroup ? 10 : 2.5),
                                      child: Column(
                                        crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                        children: [
                                          if (m.replyToText != null && m.replyToText!.isNotEmpty)
                                            Container(
                                              margin: const EdgeInsets.only(bottom: 3),
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? Colors.white.withValues(alpha: 0.08)
                                                    : const Color(0xFFEAF1FF),
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 2.5,
                                                    height: 20,
                                                    decoration: BoxDecoration(
                                                      color: EnnvoColors.primaryBlue,
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 7),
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
                                            padding: isFramelessMedia
                                                ? EdgeInsets.zero
                                                : const EdgeInsets.symmetric(horizontal: 13.5, vertical: 9),
                                            decoration: isFramelessMedia
                                                ? null
                                                : BoxDecoration(
                                                    color: bubbleColor,
                                                    borderRadius: BorderRadius.only(
                                                      topLeft: Radius.circular(isMe ? topOuter : topInner),
                                                      topRight: Radius.circular(isMe ? topInner : topOuter),
                                                      bottomLeft: Radius.circular(isMe ? bottomOuter : bottomInner),
                                                      bottomRight: Radius.circular(isMe ? bottomInner : bottomOuter),
                                                    ),
                                                  ),
                                            child: _ChatMediaBubbleBody(
                                              message: m,
                                              isMe: isMe,
                                              isDark: isDark,
                                              textColor: textColor,
                                              muted: muted,
                                              senderName: (_conv.isGroup && !isMe && isFirstInGroup)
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
                                          if (isLastInGroup || m.reactions.isNotEmpty || m.status == 'failed') ...[
                                            const SizedBox(height: 2.5),
                                            Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 4),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (!isMe && m.reactions.isNotEmpty) ...[
                                                    Container(
                                                      margin: const EdgeInsets.only(right: 6),
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                                      decoration: BoxDecoration(
                                                        color: isDark ? Colors.white.withValues(alpha: 0.12) : Colors.white,
                                                        borderRadius: BorderRadius.circular(999),
                                                      ),
                                                      child: Text(
                                                        m.reactions.values.take(4).join(' '),
                                                        style: const TextStyle(fontSize: 11),
                                                      ),
                                                    ),
                                                  ],
                                                  if (isLastInGroup || m.status == 'failed')
                                                    Text(
                                                      metaText,
                                                      style: TextStyle(
                                                        fontSize: 10.2,
                                                        color: m.status == 'failed'
                                                            ? EnnvoColors.danger
                                                            : (receiptLabel == 'Seen' ? EnnvoColors.primaryBlue : muted),
                                                        fontWeight: (receiptLabel == 'Seen' || m.status == 'failed')
                                                            ? FontWeight.w600
                                                            : FontWeight.w400,
                                                      ),
                                                    ),
                                                  if (isMe && m.reactions.isNotEmpty) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                                      decoration: BoxDecoration(
                                                        color: isDark ? Colors.white.withValues(alpha: 0.12) : Colors.white,
                                                        borderRadius: BorderRadius.circular(999),
                                                      ),
                                                      child: Text(
                                                        m.reactions.values.take(4).join(' '),
                                                        style: const TextStyle(fontSize: 11),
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
                            ),
                          );
                        },
                      ),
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

                // SUPER LIGHTWEIGHT CLEAN COMPOSER (Camera left; File, Sticker & Voice/Send ALL inside pill)
                SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                        child: _isRecordingVoice
                            ? Container(
                                height: 44,
                                padding: const EdgeInsets.fromLTRB(5, 3, 5, 3),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.10)
                                      : Colors.white.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.14)
                                        : Colors.white.withValues(alpha: 0.96),
                                    width: 1,
                                  ),
                                  boxShadow: isDark
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                                            blurRadius: 14,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                ),
                                child: Row(
                                  children: [
                                    GestureDetector(
                                      onTap: _cancelVoice,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: EnnvoColors.danger.withValues(alpha: 0.12),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.close_rounded,
                                          color: EnnvoColors.danger,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    Container(
                                      width: 7.5,
                                      height: 7.5,
                                      decoration: const BoxDecoration(
                                        color: EnnvoColors.danger,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '0:${_recordSec.toString().padLeft(2, '0')}',
                                      style: TextStyle(
                                        color: fg,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                        children: [
                                          for (final lvl in _voiceLevels)
                                            Container(
                                              width: 2.4,
                                              height: (4.5 + lvl * 17.5).clamp(4.5, 22.0),
                                              decoration: BoxDecoration(
                                                color: EnnvoColors.primaryBlue,
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onTap: _stopAndSendVoice,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: const BoxDecoration(
                                          color: EnnvoColors.primaryBlue,
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: const EnnvoSendIcon(size: 15.5, color: Colors.white),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Container(
                                constraints: const BoxConstraints(minHeight: 44),
                                padding: const EdgeInsets.fromLTRB(5, 3, 5, 3),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.10)
                                      : Colors.white.withValues(alpha: 0.90),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.14)
                                        : Colors.white.withValues(alpha: 0.95),
                                    width: 1,
                                  ),
                                  boxShadow: isDark
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                                            blurRadius: 16,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    // Compact Camera icon inside left edge
                                    GestureDetector(
                                      onTap: _captureCameraPhoto,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: const BoxDecoration(
                                          color: EnnvoColors.primaryBlue,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 17),
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    // Ultra-lightweight borderless text input
                                    Expanded(
                                      child: TextField(
                                        controller: _msgCtrl,
                                        focusNode: _focusNode,
                                        style: TextStyle(fontSize: 14.5, color: fg, height: 1.25),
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
                                          hintStyle: TextStyle(color: muted, fontSize: 14.5),
                                          filled: false,
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          isDense: true,
                                          contentPadding: const EdgeInsets.symmetric(vertical: 8),
                                        ),
                                      ),
                                    ),
                                    // File attachment icon inside composer
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      onPressed: () {
                                        FocusScope.of(context).unfocus();
                                        setState(() {
                                          _showAttachMenu = !_showAttachMenu;
                                          _showStickerDrawer = false;
                                        });
                                      },
                                      icon: Icon(
                                        _showAttachMenu ? Icons.close_rounded : Icons.attach_file_rounded,
                                        color: _showAttachMenu ? EnnvoColors.primaryBlue : muted,
                                        size: 19,
                                      ),
                                    ),
                                    // Sticker icon inside composer
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      onPressed: () {
                                        FocusScope.of(context).unfocus();
                                        setState(() {
                                          _showStickerDrawer = !_showStickerDrawer;
                                          _showAttachMenu = false;
                                        });
                                      },
                                      icon: Icon(
                                        Icons.emoji_emotions_outlined,
                                        color: _showStickerDrawer ? EnnvoColors.primaryBlue : muted,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    // Smooth animated Voice / Send button inside composer pill
                                    ValueListenableBuilder<TextEditingValue>(
                                      valueListenable: _msgCtrl,
                                      builder: (_, val, __) {
                                        final hasText = val.text.trim().isNotEmpty;
                                        return GestureDetector(
                                          onTap: hasText ? _sendMessage : _startOrSendVoice,
                                          onLongPressStart: hasText ? null : (_) => _startVoiceHold(),
                                          onLongPressEnd: hasText ? null : (_) => _finishVoiceHold(),
                                          child: Container(
                                            width: 34,
                                            height: 34,
                                            decoration: const BoxDecoration(
                                              color: EnnvoColors.primaryBlue,
                                              shape: BoxShape.circle,
                                            ),
                                            alignment: Alignment.center,
                                            child: AnimatedSwitcher(
                                              duration: const Duration(milliseconds: 140),
                                              transitionBuilder: (child, anim) =>
                                                  ScaleTransition(scale: anim, child: child),
                                              child: hasText
                                                  ? const EnnvoSendIcon(
                                                      key: ValueKey('send'),
                                                      size: 15.5,
                                                      color: Colors.white,
                                                    )
                                                  : const Icon(
                                                      Icons.mic_none_rounded,
                                                      key: ValueKey('mic'),
                                                      color: Colors.white,
                                                      size: 19,
                                                    ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                      ),

                      // Smooth Flush Attachment Menu BELOW Input Bar
                      AnimatedSize(
                        duration: const Duration(milliseconds: 170),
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
                                      icon: Icons.music_note_rounded,
                                      color: const Color(0xFFEC4899),
                                      label: 'Song',
                                      fg: fg,
                                      onTap: _openChatSongPicker,
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),

                      // Smooth Flush Live Stickers Drawer BELOW Input Bar
                      AnimatedSize(
                        duration: const Duration(milliseconds: 170),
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

        // Shared Song clean cover card (tap to open & play in Song Lab)
        if (m.type == 'song' && (m.songId?.isNotEmpty ?? false)) ...[
          GestureDetector(
            onTap: onTapSharedPost,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                width: 224,
                color: isDark ? const Color(0xFF141B29) : const Color(0xFFF1F5F9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 152,
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if ((m.mediaUrl ?? '').isNotEmpty)
                            EnnvoMediaImage(
                              source: m.mediaUrl!,
                              fit: BoxFit.cover,
                              memCacheWidth: 480,
                            )
                          else
                            Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [Color(0xFF0A84FF), Color(0xFF1DB954)],
                                ),
                              ),
                            ),
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: 0.12),
                                    Colors.black.withValues(alpha: 0.58),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.52),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.music_note_rounded, color: Color(0xFF1DB954), size: 13),
                                  SizedBox(width: 3),
                                  Text(
                                    'Song Lab',
                                    style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Center(
                            child: Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1DB954),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.28),
                                    blurRadius: 12,
                                  ),
                                ],
                              ),
                              child: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 30),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.songArtist ?? m.postAuthorName ?? 'Ennvo Creator',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            m.songTitle ?? m.content,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : EnnvoColors.lightTextPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ] else if (m.type == 'photolab' && (m.photoLabId?.isNotEmpty ?? false)) ...[
          GestureDetector(
            onTap: onTapSharedPost,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                width: 204,
                height: 248,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if ((m.mediaUrl ?? '').isNotEmpty)
                      EnnvoMediaImage(source: m.mediaUrl!, fit: BoxFit.cover, memCacheWidth: 480)
                    else
                      Container(color: const Color(0xFF1E293B)),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.55, 1.0],
                            colors: [
                              Colors.black.withValues(alpha: 0.28),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.72),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 9,
                      left: 9,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.48),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.auto_awesome_mosaic_rounded, color: Colors.white, size: 12),
                            SizedBox(width: 4),
                            Text('Photo Lab', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                    if (m.photoLabIsVideo)
                      const Center(
                        child: CircleAvatar(
                          radius: 22,
                          backgroundColor: Colors.black54,
                          child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                        ),
                      ),
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Text(
                        m.postPreviewText ?? m.content,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12.2, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ] else if (m.postId != null && m.postId!.isNotEmpty) ...[
          GestureDetector(
            onTap: onTapSharedPost,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                width: 196,
                height: m.type == 'reel' ? 276 : 210,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if ((m.mediaUrl ?? '').isNotEmpty)
                      EnnvoMediaImage(
                        source: m.mediaUrl!,
                        fit: BoxFit.cover,
                        memCacheWidth: 480,
                      )
                    else
                      Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [EnnvoColors.deepRoyalBlue, Color(0xFF0F172A)],
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.55, 1.0],
                            colors: [
                              Colors.black.withValues(alpha: 0.28),
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.78),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 9,
                      left: 9,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              m.type == 'reel' ? Icons.play_arrow_rounded : Icons.article_outlined,
                              color: Colors.white,
                              size: 13,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              m.type == 'reel' ? 'Reel' : 'Post',
                              style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (m.type == 'reel')
                      Center(
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.42),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withValues(alpha: 0.55)),
                          ),
                          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                        ),
                      ),
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            m.postAuthorName ?? (m.type == 'reel' ? 'Ennvo Reel' : 'Ennvo Post'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          if ((m.postPreviewText ?? '').isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              m.postPreviewText!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.86), fontSize: 11.2, height: 1.25),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ] else if (m.type == 'album' && m.albumUrls.isNotEmpty) ...[
          // Borderless grouped photo collage grid (NO background bubble box)
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 238),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: m.albumUrls.length == 2 ? 2 : 2,
                  crossAxisSpacing: 2,
                  mainAxisSpacing: 2,
                  childAspectRatio: m.albumUrls.length == 2 ? 0.82 : 1.0,
                ),
                itemCount: m.albumUrls.length > 4 ? 4 : m.albumUrls.length,
                itemBuilder: (_, idx) {
                  final url = m.albumUrls[idx];
                  final extra = idx == 3 && m.albumUrls.length > 4 ? m.albumUrls.length - 4 : 0;
                  return GestureDetector(
                    onTap: () => _openImageLightbox(context, url),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        EnnvoMediaImage(source: url, fit: BoxFit.cover, memCacheWidth: 420),
                        if (extra > 0)
                          ColoredBox(
                            color: Colors.black.withValues(alpha: 0.52),
                            child: Center(
                              child: Text(
                                '+$extra',
                                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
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
        ] else if (m.type == 'image' && (m.mediaUrl ?? '').isNotEmpty) ...[
          // Frameless clean single photo (NO background bubble box)
          GestureDetector(
            onTap: () => _openImageLightbox(context, m.mediaUrl!),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 236, maxHeight: 290),
                    child: EnnvoMediaImage(
                      source: m.mediaUrl!,
                      fit: BoxFit.cover,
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
                        color: Colors.black.withValues(alpha: 0.52),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.download_rounded, color: Colors.white, size: 15),
                    ),
                  ),
                ),
              ],
            ),
          ),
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
                final isThis = activeUrl == m.mediaUrl;
                final active = playing && isThis;
                return ValueListenableBuilder<Duration>(
                  valueListenable: EnnvoAudioPlaybackService.instance.position,
                  builder: (_, pos, __) {
                    final totalMs = math.max(
                      1,
                      isThis && EnnvoAudioPlaybackService.instance.duration.value.inMilliseconds > 0
                          ? EnnvoAudioPlaybackService.instance.duration.value.inMilliseconds
                          : (m.audioDurationSec ?? 1) * 1000,
                    );
                    final progress = isThis ? (pos.inMilliseconds / totalMs).clamp(0.0, 1.0) : 0.0;
                    final displaySec = isThis && active
                        ? (pos.inSeconds).clamp(0, m.audioDurationSec ?? 999)
                        : (m.audioDurationSec ?? 1);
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
                            progress: progress,
                            seed: m.id.hashCode,
                            waveform: m.waveform,
                            color: isMe ? Colors.white : EnnvoColors.primaryBlue,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '0:${displaySec.toString().padLeft(2, '0')}',
                            style: TextStyle(color: textColor, fontWeight: FontWeight.w600, fontSize: 12),
                          ),
                        ],
                      ),
                    );
                  },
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
            !(m.type == 'image' && m.content == 'Photo') &&
            m.content.trim().isNotEmpty)
          Text(
            m.content,
            style: TextStyle(fontSize: 14.5, color: textColor, height: 1.35),
          ),
      ],
    );
  }
}

class _VoiceEqualizerBars extends StatelessWidget {
  final bool active;
  final double progress;
  final int seed;
  final List<double> waveform;
  final Color color;
  const _VoiceEqualizerBars({
    required this.active,
    this.progress = 0.0,
    this.seed = 0,
    this.waveform = const [],
    required this.color,
  });

  List<double> _computeHeights() {
    if (waveform.isNotEmpty) {
      return waveform
          .take(24)
          .map((v) => (4.5 + v.clamp(0.12, 1.0) * 18.5).clamp(4.5, 23.0))
          .toList();
    }
    final rng = math.Random(seed);
    return List<double>.generate(22, (i) {
      final envelope = math.sin((i / 21.0) * math.pi).clamp(0.32, 1.0);
      return (5.0 + rng.nextDouble() * 14.5 * envelope).clamp(4.5, 20.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final heights = _computeHeights();
    final safeProgress = progress.clamp(0.0, 1.0);
    final playedCount = (safeProgress * heights.length).floor();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < heights.length; i++)
          Container(
            width: 2.6,
            height: heights[i],
            margin: const EdgeInsets.symmetric(horizontal: 1.15),
            decoration: BoxDecoration(
              color: color.withValues(
                alpha: (active && i <= playedCount) || (!active && safeProgress > 0 && i < playedCount)
                    ? 1.0
                    : 0.34,
              ),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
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
  final String callId;
  final String calleeId;
  final bool initiallyConnected;

  const _CallingOverlay({
    required this.peerName,
    required this.peerAvatar,
    required this.isVideo,
    this.callId = '',
    this.calleeId = '',
    this.initiallyConnected = false,
  });

  @override
  State<_CallingOverlay> createState() => _CallingOverlayState();
}

class _CallingOverlayState extends State<_CallingOverlay> {
  bool _muted = false;
  bool _speaker = false;
  bool _connected = false;
  int _elapsedSec = 0;
  late String _statusText;
  StreamSubscription<CallSession?>? _callSub;
  Timer? _ringTimeoutTimer;
  Timer? _durationTimer;

  String _formatCallDuration(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _startConnectedTimer() {
    if (_connected && _durationTimer != null) return;
    _connected = true;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    _durationTimer?.cancel();
    _statusText = 'Connected · ${_formatCallDuration(_elapsedSec)}';
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _elapsedSec += 1;
        _statusText = 'Connected · ${_formatCallDuration(_elapsedSec)}';
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _connected = widget.initiallyConnected;
    _statusText = _connected
        ? 'Connected · 00:00'
        : (widget.isVideo ? 'Video calling...' : 'Calling...');
    if (_connected) {
      _startConnectedTimer();
    } else if (widget.callId.isNotEmpty) {
      _ringTimeoutTimer = Timer(const Duration(seconds: 45), () {
        if (!mounted || _connected) return;
        unawaited(
          ChatService.instance.updateCallStatus(
            callId: widget.callId,
            calleeId: widget.calleeId,
            status: 'ended',
          ),
        );
        Navigator.of(context).maybePop();
      });
    }
    if (widget.callId.isNotEmpty) {
      _callSub = ChatService.instance.subscribeCallSession(widget.callId).listen((session) {
        if (!mounted || session == null) return;
        if (session.isConnected) {
          setState(_startConnectedTimer);
        } else if (session.isEnded) {
          Navigator.of(context).maybePop();
        }
      });
    }
  }

  @override
  void dispose() {
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    _callSub?.cancel();
    super.dispose();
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
                _statusText,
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
                    onTap: () {
                      if (widget.callId.isNotEmpty) {
                        unawaited(
                          ChatService.instance.updateCallStatus(
                            callId: widget.callId,
                            calleeId: widget.calleeId,
                            status: 'ended',
                          ),
                        );
                      }
                      Navigator.of(context).pop();
                    },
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
  late bool _muted;

  @override
  void initState() {
    super.initState();
    _muted = widget.conversation.isMutedFor(widget.currentUser.uid);
  }

  void _openThemePage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ChatThemePage(conversation: widget.conversation),
      ),
    );
  }

  void _openAllMediaSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = widget.messages
        .where((m) => (m.type == 'image' || m.type == 'album' || m.type == 'video') && (m.mediaUrl ?? '').isNotEmpty)
        .toList();
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Shared Media (${media.length})', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              if (media.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 34),
                  child: Text('No shared photos or videos yet'),
                )
              else
                SizedBox(
                  height: 300,
                  child: GridView.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 2,
                      mainAxisSpacing: 2,
                    ),
                    itemCount: media.length,
                    itemBuilder: (_, idx) => EnnvoMediaImage(
                      source: media[idx].mediaUrl!,
                      fit: BoxFit.cover,
                      memCacheWidth: 320,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F8FC);
    final card = isDark ? EnnvoColors.darkCard : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.arrow_back_rounded, color: fg),
        ),
        title: Text('Chat Settings', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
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
            child: Text(
              widget.peerName,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: fg),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!widget.conversation.isGroup)
                _QuickDetailAction(
                  icon: Icons.person_outline_rounded,
                  label: 'Profile',
                  isDark: isDark,
                  fg: fg,
                  onTap: widget.onOpenPeerProfile,
                ),
              _QuickDetailAction(
                icon: Icons.palette_outlined,
                label: 'Theme',
                isDark: isDark,
                fg: fg,
                onTap: _openThemePage,
              ),
              _QuickDetailAction(
                icon: _muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
                label: _muted ? 'Unmute' : 'Mute',
                isDark: isDark,
                fg: fg,
                onTap: () {
                  final next = !_muted;
                  setState(() => _muted = next);
                  ChatService.instance.toggleMuteConversation(
                    conversationId: widget.conversation.id,
                    myUid: widget.currentUser.uid,
                    mute: next,
                  );
                },
              ),
              _QuickDetailAction(
                icon: Icons.ios_share_rounded,
                label: 'Share',
                isDark: isDark,
                fg: fg,
                onTap: () => SharePlus.instance.share(ShareParams(text: 'Connect with ${widget.peerName} on Ennvo!')),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Container(
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.palette_outlined, color: EnnvoColors.primaryBlue),
                  title: Text('Chat Theme & Wallpaper', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                  subtitle: Text('Colors, gradients & custom photo', style: TextStyle(fontSize: 12, color: muted)),
                  trailing: Icon(Icons.chevron_right_rounded, color: muted),
                  onTap: _openThemePage,
                ),
                Divider(height: 1, color: divider),
                ListTile(
                  leading: const Icon(Icons.perm_media_outlined, color: EnnvoColors.primaryBlue),
                  title: Text('Shared Media & Files', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                  subtitle: Text('${widget.messages.where((m) => m.type == 'image' || m.type == 'album' || m.type == 'video').length} items', style: TextStyle(fontSize: 12, color: muted)),
                  trailing: Icon(Icons.chevron_right_rounded, color: muted),
                  onTap: _openAllMediaSheet,
                ),
                Divider(height: 1, color: divider),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_off_outlined, color: EnnvoColors.primaryBlue),
                  title: Text('Mute Notifications', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                  value: _muted,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) {
                    setState(() => _muted = v);
                    ChatService.instance.toggleMuteConversation(
                      conversationId: widget.conversation.id,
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
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(20)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (!widget.conversation.isGroup && widget.peerId.isNotEmpty) ...[
                  ListTile(
                    leading: const Icon(Icons.block_rounded, color: EnnvoColors.danger),
                    title: const Text('Block User', style: TextStyle(color: EnnvoColors.danger, fontWeight: FontWeight.w600)),
                    onTap: () async {
                      try {
                        await UserService.instance.blockUser(
                          myUid: widget.currentUser.uid,
                          targetUid: widget.peerId,
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Blocked ${widget.peerName}'), behavior: SnackBarBehavior.floating),
                        );
                        widget.onConversationDeleted();
                      } catch (e) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(formatFriendlyFirestoreError(e, fallback: 'Could not block user right now.')),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.flag_outlined, color: EnnvoColors.danger),
                    title: const Text('Report User', style: TextStyle(color: EnnvoColors.danger, fontWeight: FontWeight.w600)),
                    onTap: () async {
                      await ChatService.instance.reportUser(
                        reporterUid: widget.currentUser.uid,
                        reportedUid: widget.peerId,
                        conversationId: widget.conversation.id,
                        reason: 'Chat report',
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Report submitted'), behavior: SnackBarBehavior.floating),
                        );
                      }
                    },
                  ),
                  Divider(height: 1, color: divider),
                ],
                ListTile(
                  leading: const Icon(Icons.delete_forever_outlined, color: EnnvoColors.danger),
                  title: const Text('Delete Chat', style: TextStyle(color: EnnvoColors.danger, fontWeight: FontWeight.w600)),
                  onTap: () async {
                    await ChatService.instance.deleteConversation(widget.conversation.id);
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

class _QuickDetailAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isDark;
  final Color fg;
  final VoidCallback onTap;

  const _QuickDetailAction({
    required this.icon,
    required this.label,
    required this.isDark,
    required this.fg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: isDark ? EnnvoColors.darkCard : Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: EnnvoColors.primaryBlue, size: 21),
            ),
            const SizedBox(height: 5),
            Text(label, style: TextStyle(fontSize: 11.5, color: fg, fontWeight: FontWeight.w500)),
          ],
        ),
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
  late String _selectedId;
  late String _selectedType;
  late String _selectedValue;
  late double _blur;
  late double _brightness;
  bool _saving = false;

  static const _presets = [
    ('default', 'Classic', '', ''),
    ('midnight', 'Midnight', 'solid', '#0B1F4D'),
    ('ocean', 'Ocean', 'solid', '#0C4A6E'),
    ('emerald', 'Emerald', 'solid', '#064E3B'),
    ('aurora', 'Aurora', 'solid', '#4C1D95'),
    ('rose', 'Velvet', 'solid', '#881337'),
    ('slate', 'Obsidian', 'solid', '#0F172A'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedId = widget.conversation.themeId ?? 'default';
    _selectedType = widget.conversation.themeType ?? '';
    _selectedValue = widget.conversation.themeValue ?? '';
    _blur = widget.conversation.themeBlur;
    _brightness = widget.conversation.themeBrightness;
  }

  Future<void> _saveTheme(String id, String type, String value) async {
    setState(() {
      _selectedId = id;
      _selectedType = type;
      _selectedValue = value;
      _saving = true;
    });
    try {
      await ChatService.instance.updateConversationTheme(
        conversationId: widget.conversation.id,
        themeId: id,
        themeType: type,
        themeValue: value,
        blur: _blur,
        brightness: _brightness,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickWallpaper() async {
    final file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 92);
    if (file == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final bytes = await file.readAsBytes();
      final url = await EnnvoMediaUploadService.instance.uploadFileBytes(
        bytes: bytes,
        filename: 'wallpaper_${DateTime.now().millisecondsSinceEpoch}.jpg',
        pathPrefix: 'chats/themes',
      );
      await _saveTheme('custom', 'image', url);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Wallpaper applied'), behavior: SnackBarBehavior.floating),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to upload wallpaper'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F8FC);
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    Color? previewBgColor;
    if (_selectedType == 'solid' && _selectedValue.isNotEmpty) {
      final parsed = int.tryParse(_selectedValue.replaceFirst('#', ''), radix: 16);
      if (parsed != null) previewBgColor = Color(0xFF000000 | parsed);
    }

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.arrow_back_rounded, color: fg),
        ),
        title: Text('Chat Theme', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg)),
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: EnnvoColors.primaryBlue)),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
        children: [
          // Live Preview Box
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Container(
              height: 180,
              color: previewBgColor ?? (isDark ? EnnvoColors.darkCard : Colors.white),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_selectedType == 'image' && _selectedValue.isNotEmpty)
                    ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: _blur, sigmaY: _blur),
                      child: Opacity(
                        opacity: _brightness.clamp(0.4, 1.0),
                        child: EnnvoMediaImage(source: _selectedValue, fit: BoxFit.cover),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.black.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Text('Hey! Love this theme', style: TextStyle(color: fg, fontSize: 13.5)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: EnnvoColors.primaryBlue,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: const Text('So clean and fast!', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          Text('Theme Presets', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 12,
              mainAxisSpacing: 14,
              childAspectRatio: 0.85,
            ),
            itemCount: _presets.length + 1,
            itemBuilder: (_, idx) {
              if (idx == _presets.length) {
                return GestureDetector(
                  onTap: _pickWallpaper,
                  child: Column(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _selectedId == 'custom' ? EnnvoColors.primaryBlue : Colors.transparent,
                            width: 2.2,
                          ),
                        ),
                        child: const Icon(Icons.wallpaper_rounded, color: EnnvoColors.primaryBlue),
                      ),
                      const SizedBox(height: 5),
                      Text('Photo', style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w500)),
                    ],
                  ),
                );
              }
              final p = _presets[idx];
              final selected = _selectedId == p.$1;
              return GestureDetector(
                onTap: () => _saveTheme(p.$1, p.$3, p.$4),
                child: Column(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: p.$4.isEmpty
                            ? (isDark ? EnnvoColors.darkCard : const Color(0xFFE2E8F0))
                            : Color(0xFF000000 | int.parse(p.$4.substring(1), radix: 16)),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? EnnvoColors.primaryBlue : muted.withValues(alpha: 0.2),
                          width: selected ? 2.5 : 1,
                        ),
                      ),
                      child: selected
                          ? const Icon(Icons.check_rounded, color: Colors.white, size: 22)
                          : null,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      p.$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: selected ? EnnvoColors.primaryBlue : muted,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          if (_selectedValue.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Background Blur (${_blur.round()})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
            Slider(
              value: _blur,
              min: 0,
              max: 16,
              activeColor: EnnvoColors.primaryBlue,
              onChanged: (v) => setState(() => _blur = v),
              onChangeEnd: (_) => _saveTheme(_selectedId, _selectedType, _selectedValue),
            ),
            const SizedBox(height: 6),
            Text('Brightness (${(_brightness * 100).round()}%)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
            Slider(
              value: _brightness,
              min: 0.4,
              max: 1.2,
              activeColor: EnnvoColors.primaryBlue,
              onChanged: (v) => setState(() => _brightness = v),
              onChangeEnd: (_) => _saveTheme(_selectedId, _selectedType, _selectedValue),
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
