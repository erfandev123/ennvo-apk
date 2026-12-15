import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../models/story_item.dart';
import '../../services/chat_service.dart';
import '../../services/feed_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/search_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../create/reel_story_studio_screen.dart';
import '../feed/story_viewer_screen.dart';
import 'activity_screen.dart';
import 'chat_screen.dart';

class MessagesScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ValueChanged<EnnvoUser> onOpenProfile;

  const MessagesScreen({
    super.key,
    required this.currentUser,
    required this.onOpenProfile,
  });

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  StreamSubscription<List<StoryItem>>? _storiesSub;
  StreamSubscription<List<EnnvoActivityNotification>>? _notifsSub;

  List<EnnvoUser> _activePeople = [];
  List<StoryItem> _stories = [];
  List<EnnvoActivityNotification> _notifications = [];

  bool _searchExpanded = false;
  String _query = '';
  late bool _isOnline;
  late String _privacyMode;
  late String _myStatusNote;

  @override
  void initState() {
    super.initState();
    _isOnline = widget.currentUser.isOnline;
    _privacyMode = widget.currentUser.privacyMode;
    _myStatusNote = widget.currentUser.statusNote;
    _loadPeople();
    _storiesSub = FeedService.instance.subscribeStories().listen((items) {
      if (mounted) setState(() => _stories = items);
    });
    _notifsSub = ChatService.instance
        .subscribeNotifications(widget.currentUser.uid)
        .listen((items) {
      if (mounted) setState(() => _notifications = items);
    });
  }

  Future<void> _loadPeople() async {
    final users = await SearchService.instance.fetchUsersDirectory(limitCount: 35);
    if (!mounted) return;
    setState(() {
      _activePeople = users.where((u) => u.uid != widget.currentUser.uid).toList();
    });
  }

  @override
  void dispose() {
    _storiesSub?.cancel();
    _notifsSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openDirectUser(EnnvoUser user) async {
    final conv = await ChatService.instance.getOrCreateDirectConversation(
      currentUser: widget.currentUser,
      otherUser: user,
    );
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUser: widget.currentUser,
          conversation: conv,
          onOpenProfile: widget.onOpenProfile,
        ),
      ),
    );
  }

  void _openConv(ChatConversation conv) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUser: widget.currentUser,
          conversation: conv,
          onOpenProfile: widget.onOpenProfile,
        ),
      ),
    );
  }

  void _openPresencePrivacySheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          decoration: BoxDecoration(
            gradient: ennvoSheetGradient(isDark),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Active Status & Privacy',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Control who sees when you are active in Chats',
                    style: TextStyle(fontSize: 12.5, color: muted),
                  ),
                  const SizedBox(height: 14),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Show Active Status', style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w500)),
                    subtitle: Text(
                      _isOnline ? 'Friends can see you are Online' : 'You appear Offline',
                      style: TextStyle(color: muted, fontSize: 12.5),
                    ),
                    value: _isOnline,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _isOnline = v);
                      setSheetState(() {});
                      ChatService.instance.updatePresencePrivacy(
                        currentUser: widget.currentUser,
                        isOnline: _isOnline,
                        privacyMode: _privacyMode,
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final mode in [
                        ('public', 'Public', Icons.public_rounded),
                        ('private', 'Private', Icons.lock_outline_rounded),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GestureDetector(
                              onTap: () {
                                setState(() => _privacyMode = mode.$1);
                                setSheetState(() {});
                                ChatService.instance.updatePresencePrivacy(
                                  currentUser: widget.currentUser,
                                  isOnline: _isOnline,
                                  privacyMode: _privacyMode,
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color: _privacyMode == mode.$1
                                      ? EnnvoColors.primaryBlue
                                      : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05)),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      mode.$3,
                                      size: 17,
                                      color: _privacyMode == mode.$1 ? Colors.white : fg,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      mode.$2,
                                      style: TextStyle(
                                        color: _privacyMode == mode.$1 ? Colors.white : fg,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13.5,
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
          ),
        ),
      ),
    );
  }

  Future<void> _openCreateGroupSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final nameCtrl = TextEditingController();
    final filterCtrl = TextEditingController();
    final picker = ImagePicker();
    final selected = <EnnvoUser>[];
    String? groupAvatarUrl;
    var uploadingPhoto = false;
    var creating = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = filterCtrl.text.trim().toLowerCase();
          final candidates = q.isEmpty
              ? _activePeople
              : _activePeople
                  .where((u) =>
                      u.name.toLowerCase().contains(q) ||
                      u.username.toLowerCase().contains(q))
                  .toList();

          Future<void> pickGroupPhoto() async {
            final file = await picker.pickImage(source: ImageSource.gallery, imageQuality: 95);
            if (file == null || !ctx.mounted) return;
            final bytes = await file.readAsBytes();
            if (bytes.isEmpty || !ctx.mounted) return;
            final cropped = await openEnnvoImageCropEditor(
              ctx,
              imageBytes: bytes,
              isCircle: true,
              aspectRatio: 1.0,
              title: 'Crop Group Photo',
            );
            if (cropped == null || !ctx.mounted) return;
            setSheetState(() => uploadingPhoto = true);
            try {
              final comma = cropped.indexOf(',');
              final rawBytes = comma != -1 ? base64Decode(cropped.substring(comma + 1)) : bytes;
              final uploaded = await EnnvoMediaUploadService.instance.uploadFileBytes(
                bytes: rawBytes,
                filename: 'group_${DateTime.now().millisecondsSinceEpoch}.png',
                pathPrefix: 'chats/groups',
                mimeTypeHint: 'image/png',
              );
              if (ctx.mounted) {
                setSheetState(() {
                  groupAvatarUrl = uploaded;
                  uploadingPhoto = false;
                });
              }
            } catch (_) {
              if (ctx.mounted) {
                setSheetState(() {
                  groupAvatarUrl = cropped;
                  uploadingPhoto = false;
                });
              }
            }
          }

          return DraggableScrollableSheet(
            initialChildSize: 0.84,
            minChildSize: 0.55,
            maxChildSize: 0.96,
            expand: false,
            builder: (ctx, scrollCtrl) => Container(
              decoration: BoxDecoration(
                gradient: ennvoSheetGradient(isDark),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.groups_2_rounded, color: EnnvoColors.primaryBlue, size: 19),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Create Group',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg),
                          ),
                          const Spacer(),
                          ElevatedButton(
                            onPressed: selected.isEmpty || creating || uploadingPhoto
                                ? null
                                : () async {
                                    setSheetState(() => creating = true);
                                    final conv = await ChatService.instance.createGroupConversation(
                                      currentUser: widget.currentUser,
                                      groupName: nameCtrl.text,
                                      groupAvatar: groupAvatarUrl,
                                      members: selected,
                                    );
                                    if (!ctx.mounted) return;
                                    Navigator.of(ctx).pop();
                                    _openConv(conv);
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: EnnvoColors.primaryBlue,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: const StadiumBorder(),
                            ),
                            child: creating
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : Text('Create (${selected.length})'),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: uploadingPhoto ? null : pickGroupPhoto,
                            child: Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.35),
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: uploadingPhoto
                                  ? const Center(
                                      child: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      ),
                                    )
                                  : (groupAvatarUrl != null && groupAvatarUrl!.isNotEmpty
                                      ? EnnvoMediaImage(source: groupAvatarUrl!, fit: BoxFit.cover)
                                      : const Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.add_a_photo_rounded, color: EnnvoColors.primaryBlue, size: 20),
                                            SizedBox(height: 2),
                                            Text('Photo', style: TextStyle(fontSize: 9.5, color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w600)),
                                          ],
                                        )),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: nameCtrl,
                              style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w500),
                              decoration: InputDecoration(
                                hintText: 'Group name (e.g. Dhaka Squad)',
                                hintStyle: TextStyle(color: muted, fontSize: 13.5),
                                filled: true,
                                fillColor: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selected.isNotEmpty)
                      SizedBox(
                        height: 52,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          scrollDirection: Axis.horizontal,
                          itemCount: selected.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final u = selected[i];
                            return GestureDetector(
                              onTap: () => setSheetState(() => selected.removeAt(i)),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
                                decoration: BoxDecoration(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    EnnvoAvatar(imageUrl: u.avatar, fallbackName: u.name, radius: 13),
                                    const SizedBox(width: 6),
                                    Text(
                                      u.name.split(' ').first,
                                      style: TextStyle(fontSize: 12.5, color: fg, fontWeight: FontWeight.w600),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(Icons.close_rounded, size: 14, color: muted),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: filterCtrl,
                        onChanged: (_) => setSheetState(() {}),
                        style: TextStyle(color: fg, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Search friends to add...',
                          hintStyle: TextStyle(color: muted, fontSize: 13.5),
                          prefixIcon: Icon(Icons.search_rounded, color: muted, size: 19),
                          filled: true,
                          fillColor: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.black.withValues(alpha: 0.04),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        itemCount: candidates.length,
                        separatorBuilder: (_, __) => Divider(height: 1, color: muted.withValues(alpha: 0.14)),
                        itemBuilder: (_, idx) {
                          final user = candidates[idx];
                          final picked = selected.any((u) => u.uid == user.uid);
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            leading: EnnvoAvatar(
                              imageUrl: user.avatar,
                              fallbackName: user.name,
                              radius: 21,
                              showOnlineDot: true,
                              isOnline: user.isOnline,
                            ),
                            title: Row(
                              children: [
                                Flexible(
                                  child: Text(user.name, style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                                ),
                                const SizedBox(width: 4),
                                EnnvoUserBadges(
                                  isVerified: user.isVerified,
                                  isCeo: user.isCeo,
                                  isCreator: user.isCreator,
                                  size: 13,
                                ),
                              ],
                            ),
                            subtitle: Text('@${user.username}', style: TextStyle(color: muted, fontSize: 12)),
                            trailing: Icon(
                              picked ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                              color: picked ? EnnvoColors.primaryBlue : muted,
                            ),
                            onTap: () {
                              setSheetState(() {
                                if (picked) {
                                  selected.removeWhere((u) => u.uid == user.uid);
                                } else {
                                  selected.add(user);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openStatusNoteModal() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final noteCtrl = TextEditingController(text: _myStatusNote);
    const quickThoughts = [
      'Listening to music 🎧',
      'Coffee break ☕',
      'Down to hang ✨',
      'Building on Ennvo 🚀',
      'Night drive 🌙',
    ];

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              12,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    EnnvoAvatar(
                      imageUrl: widget.currentUser.avatar,
                      fallbackName: widget.currentUser.name,
                      radius: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Share a Note',
                      style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: fg),
                    ),
                    const Spacer(),
                    if (_myStatusNote.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          setState(() => _myStatusNote = '');
                          ChatService.instance.updateStatusNote(
                            currentUser: widget.currentUser,
                            note: '',
                          );
                          Navigator.of(ctx).pop();
                        },
                        child: const Text('Clear Note', style: TextStyle(color: EnnvoColors.danger)),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: noteCtrl,
                  autofocus: true,
                  maxLength: 100,
                  maxLines: 2,
                  style: TextStyle(color: fg, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: "What's up? Share a thought...",
                    hintStyle: TextStyle(color: muted),
                    filled: true,
                    fillColor: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: quickThoughts.map((chip) {
                    return GestureDetector(
                      onTap: () {
                        noteCtrl.text = chip;
                        noteCtrl.selection = TextSelection.fromPosition(
                          TextPosition(offset: noteCtrl.text.length),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          chip,
                          style: const TextStyle(
                            color: EnnvoColors.primaryBlue,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    final next = noteCtrl.text.trim();
                    setState(() => _myStatusNote = next);
                    ChatService.instance.updateStatusNote(
                      currentUser: widget.currentUser,
                      note: next,
                    );
                    Navigator.of(ctx).pop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: EnnvoColors.primaryBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Share Note',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openFriendNoteSheet(EnnvoUser friend) {
    final replyCtrl = TextEditingController();
    var liked = false;

    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => Scaffold(
          backgroundColor: Colors.transparent,
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0F172A), Color(0xFF1E3A8A), Color(0xFF090D16)],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  // Story-style top progress & header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
                    child: Column(
                      children: [
                        Container(
                          height: 3,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            GestureDetector(
                              onTap: () {
                                Navigator.of(ctx).pop();
                                widget.onOpenProfile(friend);
                              },
                              child: Row(
                                children: [
                                  EnnvoAvatar(
                                    imageUrl: friend.avatar,
                                    fallbackName: friend.name,
                                    radius: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            friend.name,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          EnnvoUserBadges(
                                            isVerified: friend.isVerified,
                                            isCeo: friend.isCeo,
                                            isCreator: friend.isCreator,
                                            size: 14,
                                          ),
                                        ],
                                      ),
                                      Text(
                                        '@${friend.username} · Note',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.72),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Center Story-style Note Showcase
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: [EnnvoColors.skyAccent, EnnvoColors.primaryBlue, Color(0xFF8B5CF6)],
                                ),
                              ),
                              child: EnnvoAvatar(
                                imageUrl: friend.avatar,
                                fallbackName: friend.name,
                                radius: 52,
                              ),
                            ),
                            const SizedBox(height: 22),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(28),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.22),
                                ),
                              ),
                              child: Text(
                                '"${friend.statusNote}"',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Bottom Story Reply & Like Bar
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      MediaQuery.of(ctx).viewInsets.bottom + 14,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: replyCtrl,
                            style: const TextStyle(color: Colors.white, fontSize: 14.5),
                            decoration: InputDecoration(
                              hintText: 'Message ${friend.name.split(' ').first}...',
                              hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13.5),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.14),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () async {
                            setDlgState(() => liked = !liked);
                            final conv = await ChatService.instance.getOrCreateDirectConversation(
                              currentUser: widget.currentUser,
                              otherUser: friend,
                            );
                            await ChatService.instance.sendMessage(
                              conversationId: conv.id,
                              sender: widget.currentUser,
                              recipientId: friend.uid,
                              content: 'Liked your note: "${friend.statusNote}" ❤️',
                            );
                          },
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: liked
                                  ? const Color(0xFFF43F5E)
                                  : Colors.white.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: EnnvoHeartIcon(
                              size: 22,
                              color: Colors.white,
                              filled: liked,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () async {
                            final msg = replyCtrl.text.trim();
                            if (msg.isEmpty) return;
                            final conv = await ChatService.instance.getOrCreateDirectConversation(
                              currentUser: widget.currentUser,
                              otherUser: friend,
                            );
                            await ChatService.instance.sendMessage(
                              conversationId: conv.id,
                              sender: widget.currentUser,
                              recipientId: friend.uid,
                              content: 'Replying to note "${friend.statusNote}": $msg',
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            _openConv(conv);
                          },
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: const BoxDecoration(
                              color: EnnvoColors.primaryBlue,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const EnnvoSendIcon(size: 19, color: Colors.white),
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
      ),
    );
  }

  void _openActivitySheet() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActivityScreen(
          currentUser: widget.currentUser,
          onOpenProfile: widget.onOpenProfile,
        ),
      ),
    );
  }

  List<_StoryStripFriend> _buildStoryStripFriends() {
    final map = <String, _StoryStripFriend>{};
    for (final s in _stories) {
      if (s.authorId == widget.currentUser.uid) continue;
      map.putIfAbsent(
        s.authorId,
        () => _StoryStripFriend(
          user: EnnvoUser(
            uid: s.authorId,
            name: s.authorName,
            username: s.authorName.toLowerCase().replaceAll(' ', ''),
            email: '',
            avatar: s.authorAvatar,
            isVerified: s.authorVerified,
          ),
          stories: [],
        ),
      );
      map[s.authorId]!.stories.add(s);
    }
    for (final u in _activePeople) {
      if (map.containsKey(u.uid)) {
        map[u.uid] = _StoryStripFriend(user: u, stories: map[u.uid]!.stories);
      } else {
        map[u.uid] = _StoryStripFriend(user: u, stories: const []);
      }
    }
    final list = map.values.toList();
    list.sort((a, b) {
      final aHas = a.stories.isNotEmpty;
      final bHas = b.stories.isNotEmpty;
      if (aHas != bHas) return aHas ? -1 : 1;
      if (a.user.statusNote.isNotEmpty != b.user.statusNote.isNotEmpty) {
        return a.user.statusNote.isNotEmpty ? -1 : 1;
      }
      return 0;
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final headerButtonBg = isDark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.white.withValues(alpha: 0.78);
    final storyFriends = _buildStoryStripFriends();

    final unreadActCount = _notifications.where((n) => !n.isRead).length;
    final latestAct = _notifications.isNotEmpty
        ? '${_notifications.first.actorName} ${_notifications.first.content}'
        : 'Notifications & alerts';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.34, 0.8],
              colors: isDark
                  ? const [Color(0xFF0E2347), Color(0xFF0A101C), EnnvoColors.darkCanvas]
                  : const [Color(0xFFDCEEFF), Color(0xFFF3F8FF), Colors.white],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                // Header: Group (left), Chats v + status dot (center), Search (right)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: _searchExpanded
                      ? Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _searchCtrl,
                                autofocus: true,
                                onChanged: (v) => setState(() => _query = v),
                                style: TextStyle(fontSize: 14.5, color: fg),
                                decoration: InputDecoration(
                                  hintText: 'Search friends or messages...',
                                  hintStyle: TextStyle(color: muted, fontSize: 13.5),
                                  prefixIcon: Padding(
                                    padding: const EdgeInsets.only(left: 12, right: 8),
                                    child: EnnvoSearchIcon(size: 18, color: muted, bold: true),
                                  ),
                                  prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                                  filled: true,
                                  fillColor: isDark
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : Colors.white.withValues(alpha: 0.9),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(999),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {
                                  _query = '';
                                  _searchExpanded = false;
                                });
                              },
                              child: const Text(
                                'Cancel',
                                style: TextStyle(
                                  color: EnnvoColors.primaryBlue,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            GestureDetector(
                              onTap: _openCreateGroupSheet,
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: headerButtonBg,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.group_add_rounded, color: fg, size: 21),
                              ),
                            ),
                            GestureDetector(
                              onTap: _openPresencePrivacySheet,
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Chats',
                                      style: TextStyle(
                                        fontSize: 21,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.4,
                                        color: fg,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(Icons.keyboard_arrow_down_rounded, color: muted, size: 20),
                                    if (_isOnline) ...[
                                      const SizedBox(width: 4),
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: const BoxDecoration(
                                          color: EnnvoColors.skyAccent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() => _searchExpanded = true),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: headerButtonBg,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: EnnvoSearchIcon(size: 19, color: fg, bold: true),
                              ),
                            ),
                          ],
                        ),
                ),

                // Stories + Floating Notes Horizontal Strip
                if (!_searchExpanded)
                  SizedBox(
                    height: 132,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      scrollDirection: Axis.horizontal,
                      itemCount: storyFriends.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(width: 14),
                      itemBuilder: (_, idx) {
                        if (idx == 0) {
                          return _CurrentUserNoteStorySlot(
                            currentUser: widget.currentUser,
                            noteText: _myStatusNote,
                            isDark: isDark,
                            fg: fg,
                            muted: muted,
                            onTapNote: _openStatusNoteModal,
                            onTapCreateStory: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ReelStoryStudioScreen(
                                    currentUser: widget.currentUser,
                                    initialMode: 'Story',
                                  ),
                                ),
                              );
                            },
                          );
                        }

                        final item = storyFriends[idx - 1];
                        return _FriendNoteStorySlot(
                          friend: item.user,
                          hasStory: item.stories.isNotEmpty,
                          isDark: isDark,
                          fg: fg,
                          onTapNote: () => _openFriendNoteSheet(item.user),
                          onTapAvatar: () {
                            if (item.stories.isNotEmpty) {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => StoryViewerScreen(
                                    stories: item.stories,
                                    initialIndex: 0,
                                    currentUser: widget.currentUser,
                                  ),
                                ),
                              );
                            } else {
                              _openDirectUser(item.user);
                            }
                          },
                        );
                      },
                    ),
                  ),

                // Borderless Activity Row + Conversations Stream
                Expanded(
                  child: StreamBuilder<List<ChatConversation>>(
                    stream: ChatService.instance.subscribeConversations(widget.currentUser.uid),
                    builder: (context, snapshot) {
                      final all = snapshot.data ?? const <ChatConversation>[];
                      final q = _query.trim().toLowerCase();
                      final list = q.isEmpty
                          ? all
                          : all.where((c) {
                              final title = c.displayTitle(widget.currentUser.uid).toLowerCase();
                              return title.contains(q) || c.lastMessage.toLowerCase().contains(q);
                            }).toList();

                      if (snapshot.connectionState == ConnectionState.waiting && list.isEmpty) {
                        return const Center(
                          child: CircularProgressIndicator(color: EnnvoColors.primaryBlue),
                        );
                      }

                      return ListView.builder(
                        padding: const EdgeInsets.only(bottom: 92),
                        itemCount: (q.isEmpty ? 1 : 0) + list.length + (list.isEmpty ? 1 : 0),
                        itemBuilder: (_, idx) {
                          if (q.isEmpty && idx == 0) {
                            return InkWell(
                              onTap: _openActivitySheet,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFF43F5E),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.auto_awesome_rounded,
                                        color: Colors.white,
                                        size: 25,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Activity',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: unreadActCount > 0 ? FontWeight.w700 : FontWeight.w500,
                                              color: fg,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            latestAct,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: unreadActCount > 0 ? fg : muted,
                                              fontWeight: unreadActCount > 0 ? FontWeight.w500 : FontWeight.w400,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (unreadActCount > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF43F5E),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          unreadActCount > 9 ? '9+' : '$unreadActCount',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }

                          final convIdx = q.isEmpty ? idx - 1 : idx;
                          if (list.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 48),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  EnnvoIonChatIcon(size: 40, color: muted.withValues(alpha: 0.35)),
                                  const SizedBox(height: 10),
                                  Text(
                                    q.isEmpty ? 'No conversations yet' : 'No chats found for "$q"',
                                    style: TextStyle(fontSize: 15, color: fg),
                                  ),
                                ],
                              ),
                            );
                          }

                          final conv = list[convIdx];
                          final title = conv.displayTitle(widget.currentUser.uid);
                          final avatar = conv.displayAvatar(widget.currentUser.uid);
                          final unread = conv.unreadFor(widget.currentUser.uid);
                          final otherId = conv.otherParticipantId(widget.currentUser.uid);
                          final peerOnline = !conv.isGroup &&
                              _activePeople.any((p) => p.uid == otherId && p.isOnline);

                          return InkWell(
                            onTap: () => _openConv(conv),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              child: Row(
                                children: [
                                  EnnvoAvatar(
                                    imageUrl: avatar,
                                    fallbackName: title,
                                    radius: 27,
                                    showOnlineDot: peerOnline,
                                    isOnline: peerOnline,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w500,
                                            color: fg,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          conv.lastMessage.isNotEmpty
                                              ? conv.lastMessage
                                              : 'Start a conversation',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: unread > 0 ? fg : muted,
                                            fontWeight: unread > 0 ? FontWeight.w500 : FontWeight.w400,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        formatRelativeTime(conv.updatedAt),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: unread > 0 ? EnnvoColors.primaryBlue : muted,
                                        ),
                                      ),
                                      if (unread > 0) ...[
                                        const SizedBox(height: 5),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: EnnvoColors.primaryBlue,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            unread > 99 ? '99+' : '$unread',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StoryStripFriend {
  final EnnvoUser user;
  final List<StoryItem> stories;

  _StoryStripFriend({required this.user, required this.stories});
}

class _CurrentUserNoteStorySlot extends StatelessWidget {
  final EnnvoUser currentUser;
  final String noteText;
  final bool isDark;
  final Color fg;
  final Color muted;
  final VoidCallback onTapNote;
  final VoidCallback onTapCreateStory;

  const _CurrentUserNoteStorySlot({
    required this.currentUser,
    required this.noteText,
    required this.isDark,
    required this.fg,
    required this.muted,
    required this.onTapNote,
    required this.onTapCreateStory,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            GestureDetector(
              onTap: onTapCreateStory,
              child: Container(
                padding: const EdgeInsets.all(2.5),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF7C3AED), Color(0xFFEC4899), Color(0xFFF59E0B)],
                  ),
                ),
                child: EnnvoAvatar(
                  imageUrl: currentUser.avatar,
                  fallbackName: currentUser.name,
                  radius: 38,
                  ringColor: isDark ? EnnvoColors.darkCanvas : Colors.white,
                  ringWidth: 2.5,
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: GestureDetector(
                onTap: onTapCreateStory,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: EnnvoColors.primaryBlue,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDark ? EnnvoColors.darkCanvas : Colors.white,
                      width: 2,
                    ),
                  ),
                  child: const Icon(Icons.add_rounded, color: Colors.white, size: 15),
                ),
              ),
            ),
            Positioned(
              top: -12,
              child: GestureDetector(
                onTap: onTapNote,
                child: _FloatingNoteBubble(
                  text: noteText.isNotEmpty ? noteText : "What's up?",
                  isPlaceholder: noteText.isEmpty,
                  isDark: isDark,
                  fg: fg,
                  muted: muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Create',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
        ),
      ],
    );
  }
}

class _FriendNoteStorySlot extends StatelessWidget {
  final EnnvoUser friend;
  final bool hasStory;
  final bool isDark;
  final Color fg;
  final VoidCallback onTapNote;
  final VoidCallback onTapAvatar;

  const _FriendNoteStorySlot({
    required this.friend,
    required this.hasStory,
    required this.isDark,
    required this.fg,
    required this.onTapNote,
    required this.onTapAvatar,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 84,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              GestureDetector(
                onTap: onTapAvatar,
                child: Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: hasStory
                        ? const LinearGradient(
                            colors: [EnnvoColors.skyAccent, EnnvoColors.primaryBlue, Color(0xFF4F46E5)],
                          )
                        : null,
                    color: hasStory
                        ? null
                        : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                  ),
                  child: EnnvoAvatar(
                    imageUrl: friend.avatar,
                    fallbackName: friend.name,
                    radius: 38,
                    ringColor: isDark ? EnnvoColors.darkCanvas : Colors.white,
                    ringWidth: 2.5,
                  ),
                ),
              ),
              if (friend.statusNote.trim().isNotEmpty)
                Positioned(
                  top: -12,
                  child: GestureDetector(
                    onTap: onTapNote,
                    child: _FloatingNoteBubble(
                      text: friend.statusNote.trim(),
                      isPlaceholder: false,
                      isDark: isDark,
                      fg: fg,
                      muted: fg,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            friend.name.split(' ').first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg),
          ),
        ],
      ),
    );
  }
}

class _FloatingNoteBubble extends StatelessWidget {
  final String text;
  final bool isPlaceholder;
  final bool isDark;
  final Color fg;
  final Color muted;

  const _FloatingNoteBubble({
    required this.text,
    required this.isPlaceholder,
    required this.isDark,
    required this.fg,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 72, maxWidth: 112),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF171E2E).withValues(alpha: 0.92)
                : Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? Colors.white.withValues(alpha: 0.14) : Colors.white,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.15,
              fontWeight: isPlaceholder ? FontWeight.w500 : FontWeight.w700,
              color: isPlaceholder ? muted : fg,
            ),
          ),
        ),
        Transform.translate(
          offset: const Offset(-14, -1),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF171E2E) : Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ],
    );
  }
}
