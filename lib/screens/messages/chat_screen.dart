import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../services/chat_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';

class ChatScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ChatConversation conversation;
  final ValueChanged<EnnvoUser>? onOpenProfile;

  const ChatScreen({
    super.key,
    required this.currentUser,
    required this.conversation,
    this.onOpenProfile,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<ChatMessage> _optimistic = [];
  EnnvoUser? _peerUser;

  String get _peerId => widget.conversation.otherParticipantId(widget.currentUser.uid);

  @override
  void initState() {
    super.initState();
    ChatService.instance.markConversationRead(widget.conversation.id, widget.currentUser.uid);
    _loadPeer();
  }

  Future<void> _loadPeer() async {
    if (_peerId.isEmpty) return;
    final fetched = await UserService.instance.fetchUser(_peerId);
    if (mounted && fetched != null) setState(() => _peerUser = fetched);
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    _msgCtrl.clear();

    final temp = ChatMessage(
      id: 'local_${DateTime.now().millisecondsSinceEpoch}',
      senderId: widget.currentUser.uid,
      content: text,
      createdAt: DateTime.now(),
      status: 'sending',
    );
    setState(() => _optimistic.add(temp));
    _scrollToBottom();

    await ChatService.instance.sendMessage(
      conversationId: widget.conversation.id,
      sender: widget.currentUser,
      recipientId: _peerId,
      content: text,
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 80,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showBubbleMenu(ChatMessage msg, bool isMe) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: ['💙', '😂', '😮', '🔥', '👏'].map((e) {
                  return GestureDetector(
                    onTap: () {
                      Navigator.of(context).pop();
                      ChatService.instance.reactToMessage(
                        conversationId: widget.conversation.id,
                        messageId: msg.id,
                        userId: widget.currentUser.uid,
                        emoji: e,
                      );
                    },
                    child: Text(e, style: const TextStyle(fontSize: 28)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: EnnvoColors.primaryBlue),
                title: const Text('Copy text'),
                onTap: () async {
                  final nav = Navigator.of(context);
                  await Clipboard.setData(ClipboardData(text: msg.content));
                  if (mounted) nav.pop();
                },
              ),
              if (isMe && !msg.id.startsWith('local_') && !widget.conversation.id.startsWith('demo-'))
                ListTile(
                  leading: const EnnvoDeleteIcon(size: 20, color: EnnvoColors.danger),
                  title: const Text('Unsend message', style: TextStyle(color: EnnvoColors.danger)),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await ChatService.instance.deleteMessage(
                      conversationId: widget.conversation.id,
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F9FF);
    final surface = isDark ? EnnvoColors.darkSurface : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    final peerName = _peerUser?.name ?? widget.conversation.displayTitle(widget.currentUser.uid);
    final peerAvatar = _peerUser?.avatar ?? widget.conversation.displayAvatar(widget.currentUser.uid);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        titleSpacing: 0,
        title: GestureDetector(
          onTap: () {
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
          child: Row(
            children: [
              EnnvoAvatar(
                imageUrl: peerAvatar,
                fallbackName: peerName,
                radius: 18,
                showOnlineDot: true,
                isOnline: _peerUser?.isOnline ?? true,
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
                            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: fg),
                          ),
                        ),
                        if (_peerUser?.isVerified == true) ...[
                          const SizedBox(width: 4),
                          const EnnvoVerifiedBadge(size: 14),
                        ],
                      ],
                    ),
                    Text(
                      (_peerUser?.isOnline ?? false) ? 'Active now' : 'Ennvo Chat',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: (_peerUser?.isOnline ?? false) ? EnnvoColors.success : muted,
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
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Audio call ready for $peerName'), behavior: SnackBarBehavior.floating),
              );
            },
            icon: const Icon(Icons.call_outlined, color: EnnvoColors.primaryBlue, size: 21),
          ),
          IconButton(
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Video call ready for $peerName'), behavior: SnackBarBehavior.floating),
              );
            },
            icon: const Icon(Icons.videocam_outlined, color: EnnvoColors.primaryBlue, size: 23),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<ChatMessage>>(
              stream: ChatService.instance.subscribeMessages(widget.conversation.id),
              builder: (context, snapshot) {
                final remote = snapshot.data ?? const <ChatMessage>[];
                final remoteContents = remote.map((m) => '${m.senderId}:${m.content}').toSet();
                final pending = _optimistic
                    .where((o) => !remoteContents.contains('${o.senderId}:${o.content}'))
                    .toList();
                final messages = [...remote, ...pending];

                if (snapshot.connectionState == ConnectionState.waiting && messages.isEmpty) {
                  return const Center(child: CircularProgressIndicator(color: EnnvoColors.primaryBlue));
                }

                if (messages.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EnnvoAvatar(imageUrl: peerAvatar, fallbackName: peerName, radius: 34),
                        const SizedBox(height: 12),
                        Text(peerName, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: fg)),
                        const SizedBox(height: 4),
                        Text('Say hi on Ennvo', style: TextStyle(fontSize: 13, color: muted)),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                  itemCount: messages.length,
                  itemBuilder: (_, idx) {
                    final m = messages[idx];
                    final isMe = m.senderId == widget.currentUser.uid;
                    final bubbleColor = isMe
                        ? EnnvoColors.primaryBlue
                        : (isDark ? EnnvoColors.darkCard : Colors.white);
                    final textColor = isMe ? Colors.white : fg;

                    return Align(
                      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                      child: GestureDetector(
                        onLongPress: () => _showBubbleMenu(m, isMe),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.74),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: bubbleColor,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(20),
                              topRight: const Radius.circular(20),
                              bottomLeft: Radius.circular(isMe ? 20 : 6),
                              bottomRight: Radius.circular(isMe ? 6 : 20),
                            ),
                            border: isMe
                                ? null
                                : Border.all(
                                    color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider,
                                  ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (m.storyReply != null) ...[
                                Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: isMe
                                        ? Colors.white.withValues(alpha: 0.16)
                                        : (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.auto_stories_rounded, size: 13, color: EnnvoColors.skyAccent),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          'Story reply: ${m.storyReply!.previewText}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: textColor.withValues(alpha: 0.85),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (m.postId != null && m.mediaUrl != null && m.mediaUrl!.isNotEmpty) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: EnnvoMediaImage(
                                    source: m.mediaUrl!,
                                    width: 190,
                                    height: 120,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 360,
                                  ),
                                ),
                                const SizedBox(height: 6),
                              ],
                              Text(
                                m.content,
                                style: TextStyle(fontSize: 14.5, color: textColor, height: 1.35),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    m.status == 'sending' ? 'Sending' : formatRelativeTime(m.createdAt),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: textColor.withValues(alpha: 0.65),
                                    ),
                                  ),
                                  if (m.reactions.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      m.reactions.values.take(3).join(''),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // Ennvo Blue-Bordered Rounded Pill Composer
          SafeArea(
            top: false,
            child: Container(
              color: surface,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: EnnvoColors.primaryBlue, width: 1.2),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _msgCtrl,
                        style: TextStyle(fontSize: 14.5, color: fg),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: 'Message...',
                          hintStyle: TextStyle(color: muted, fontSize: 14),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _msgCtrl,
                    builder: (_, val, __) {
                      final hasText = val.text.trim().isNotEmpty;
                      return GestureDetector(
                        onTap: hasText
                            ? _send
                            : () {
                                _msgCtrl.text = '💙';
                                _send();
                              },
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: const BoxDecoration(
                            color: EnnvoColors.primaryBlue,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: hasText
                              ? const EnnvoSendIcon(size: 18, color: Colors.white)
                              : const EnnvoHeartIcon(size: 19, color: Colors.white, filled: true),
                        ),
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
    );
  }
}
