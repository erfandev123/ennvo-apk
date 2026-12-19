import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../models/story_item.dart';
import '../../services/chat_service.dart';
import '../../services/feed_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/search_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../../widgets/ennvo_skeletons.dart';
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
  String get _pinnedKey => 'ennvo_pinned_friends_v1_${widget.currentUser.uid}';
  String get _mutedKey => 'ennvo_muted_friends_v1_${widget.currentUser.uid}';
  String get _hiddenKey => 'ennvo_hidden_friends_v1_${widget.currentUser.uid}';

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _convScrollCtrl = ScrollController();
  StreamSubscription<List<StoryItem>>? _storiesSub;
  StreamSubscription<List<EnnvoActivityNotification>>? _notifsSub;
  StreamSubscription<List<ChatConversation>>? _convsSub;

  List<EnnvoUser> _activePeople = [];
  List<StoryItem> _stories = [];
  List<EnnvoActivityNotification> _notifications = [];
  List<ChatConversation> _conversations = [];
  bool _convsLoading = true;
  int _visibleConvCount = 24;

  Set<String> _pinnedFriendIds = {};
  Set<String> _mutedFriendIds = {};
  Set<String> _hiddenFriendIds = {};
  Set<String> _friendIds = {};

  bool _searchExpanded = false;
  String _query = '';
  late bool _isOnline;
  late String _privacyMode;
  late String _myStatusNote;

  Timer? _loadingFallbackTimer;

  @override
  void initState() {
    super.initState();
    _isOnline = widget.currentUser.isOnline;
    _privacyMode = widget.currentUser.privacyMode;
    _myStatusNote = widget.currentUser.statusNote;
    _convScrollCtrl.addListener(_onConvScroll);
    _loadFriendPrefs();
    _seedInitialPeople();
    _subscribeForUser(widget.currentUser);
  }

  @override
  void didUpdateWidget(covariant MessagesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentUser.uid != widget.currentUser.uid) {
      _loadingFallbackTimer?.cancel();
      _storiesSub?.cancel();
      _notifsSub?.cancel();
      _convsSub?.cancel();
      _searchCtrl.clear();
      setState(() {
        _activePeople = [];
        _conversations = [];
        _notifications = [];
        _pinnedFriendIds = {};
        _mutedFriendIds = {};
        _hiddenFriendIds = {};
        _friendIds = {};
        _convsLoading = true;
        _visibleConvCount = 24;
        _searchExpanded = false;
        _query = '';
        _isOnline = widget.currentUser.isOnline;
        _privacyMode = widget.currentUser.privacyMode;
        _myStatusNote = widget.currentUser.statusNote;
      });
      _loadFriendPrefs();
      _seedInitialPeople();
      _subscribeForUser(widget.currentUser);
    }
  }

  void _seedInitialPeople() {
    final initialById = <String, EnnvoUser>{};
    final selfNorm = widget.currentUser.uid.trim().toLowerCase();
    final cached = SearchService.instance.cachedUsersForViewer(
      allowDemoFallback: widget.currentUser.isDemo,
    );
    for (final u in cached) {
      final k = u.uid.trim().toLowerCase();
      if (k.isEmpty || k == selfNorm || u.isDeactivated) continue;
      if (!widget.currentUser.isDemo && (u.isDemo || k.startsWith('demo-'))) continue;
      if (!isUserBlockedBetween(widget.currentUser, u)) {
        initialById[k] = u;
      }
    }
    for (final u in UserService.instance.liveUsers.value.values) {
      final k = u.uid.trim().toLowerCase();
      if (k.isEmpty || k == selfNorm || u.isDeactivated) continue;
      if (!widget.currentUser.isDemo && (u.isDemo || k.startsWith('demo-'))) continue;
      if (!isUserBlockedBetween(widget.currentUser, u)) {
        initialById[k] = u;
      }
    }
    _activePeople = initialById.values.toList();
  }

  void _subscribeForUser(EnnvoUser user) {
    final selfNorm = user.uid.trim().toLowerCase();
    _preloadCachedConvs();
    _loadPeople();
    _loadingFallbackTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted && _convsLoading) {
        setState(() => _convsLoading = false);
      }
    });
    _convsSub = ChatService.instance.subscribeConversations(user.uid).listen(
      (convs) {
        if (!mounted) return;
        final peerSeeds = <EnnvoUser>[];
        for (final c in convs) {
          if (c.isGroup) continue;
          final pid = c.otherParticipantId(user.uid).trim();
          if (pid.isEmpty || pid.toLowerCase() == selfNorm) continue;
          final name = c.displayTitle(user.uid);
          final avatar = c.displayAvatar(user.uid);
          peerSeeds.add(
            UserService.instance.resolveLiveUser(pid) ??
                EnnvoUser(
                  uid: pid,
                  name: name,
                  username: sanitizeUsername(name),
                  email: '',
                  avatar: avatar,
                ),
          );
        }
        if (peerSeeds.isNotEmpty) {
          UserService.instance.seedUsers(peerSeeds);
        }
        setState(() {
          _conversations = convs;
          _convsLoading = false;
        });
      },
      onError: (_) {
        if (mounted && _convsLoading) {
          setState(() => _convsLoading = false);
        }
      },
    );
    _storiesSub = FeedService.instance.subscribeStories().listen(
      (items) {
        if (mounted) setState(() => _stories = items);
      },
      onError: (_) {},
    );
    _notifsSub = ChatService.instance.subscribeNotifications(user.uid).listen(
      (items) {
        if (mounted) setState(() => _notifications = items);
      },
      onError: (_) {},
    );
  }

  Future<void> _preloadCachedConvs() async {
    final cached = await ChatService.instance.loadCachedConversations(widget.currentUser.uid);
    if (!mounted) return;
    if (cached.isNotEmpty) {
      setState(() {
        if (_conversations.isEmpty) _conversations = cached;
        _convsLoading = false;
      });
    }
  }

  void _onConvScroll() {
    if (!_convScrollCtrl.hasClients) return;
    if (_convScrollCtrl.position.pixels >=
        _convScrollCtrl.position.maxScrollExtent - 260) {
      if (_visibleConvCount < _conversations.length) {
        setState(() => _visibleConvCount += 16);
      }
    }
  }

  Future<void> _loadFriendPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _pinnedFriendIds = (prefs.getStringList(_pinnedKey) ?? const []).toSet();
      _mutedFriendIds = (prefs.getStringList(_mutedKey) ?? const []).toSet();
      _hiddenFriendIds = (prefs.getStringList(_hiddenKey) ?? const []).toSet();
    });
  }

  Future<void> _saveFriendPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_pinnedKey, _pinnedFriendIds.toList());
    await prefs.setStringList(_mutedKey, _mutedFriendIds.toList());
    await prefs.setStringList(_hiddenKey, _hiddenFriendIds.toList());
  }

  Future<void> _loadPeople() async {
    final selfNorm = widget.currentUser.uid.trim().toLowerCase();
    final isDemoViewer = widget.currentUser.isDemo;
    final byId = <String, EnnvoUser>{};
    void addCandidate(EnnvoUser u) {
      final k = u.uid.trim().toLowerCase();
      if (k.isEmpty || k == selfNorm || u.isDeactivated) return;
      if (!isDemoViewer && (u.isDemo || k.startsWith('demo-'))) return;
      final existing = byId[k];
      if (existing == null || (existing.avatar.isEmpty && u.avatar.isNotEmpty) || (!existing.isOnline && u.isOnline)) {
        byId[k] = u;
      }
    }

    for (final u in SearchService.instance.cachedUsersForViewer(allowDemoFallback: isDemoViewer)) {
      addCandidate(u);
    }
    for (final u in UserService.instance.liveUsers.value.values) {
      addCandidate(u);
    }
    if (byId.isNotEmpty && mounted) {
      setState(() {
        _activePeople = byId.values.toList();
      });
    }

    List<List<EnnvoUser>> results = const [];
    try {
      results = await Future.wait([
        SearchService.instance
            .fetchUsersDirectory(limitCount: 80, allowDemoFallback: isDemoViewer)
            .catchError((_) => <EnnvoUser>[]),
        UserService.instance.fetchFollowConnections(widget.currentUser.uid, followers: false).catchError((_) => <EnnvoUser>[]),
        UserService.instance.fetchFollowConnections(widget.currentUser.uid, followers: true).catchError((_) => <EnnvoUser>[]),
      ]).timeout(const Duration(seconds: 6));
    } catch (_) {
      results = [
        SearchService.instance.cachedUsersForViewer(allowDemoFallback: isDemoViewer),
      ];
    }

    final friendKeys = <String>{};
    if (results.length >= 2) {
      for (final u in results[1]) {
        final k = u.uid.trim().toLowerCase();
        if (k.isNotEmpty && k != selfNorm) friendKeys.add(k);
      }
    }
    if (results.length >= 3) {
      for (final u in results[2]) {
        final k = u.uid.trim().toLowerCase();
        if (k.isNotEmpty && k != selfNorm) friendKeys.add(k);
      }
    }

    for (final list in results) {
      for (final u in list) {
        addCandidate(u);
      }
    }
    for (final c in _conversations) {
      if (c.isGroup) continue;
      final pid = c.otherParticipantId(widget.currentUser.uid).trim();
      final k = pid.toLowerCase();
      if (k.isEmpty || k == selfNorm) continue;
      if (!isDemoViewer && k.startsWith('demo-')) continue;
      friendKeys.add(k);
      byId.putIfAbsent(
        k,
        () => EnnvoUser(
          uid: pid,
          name: c.displayTitle(widget.currentUser.uid),
          username: sanitizeUsername(c.displayTitle(widget.currentUser.uid)),
          email: '',
          avatar: c.displayAvatar(widget.currentUser.uid),
        ),
      );
    }

    final merged = byId.values.toList();
    UserService.instance.seedUsers(merged);
    if (!mounted) return;
    setState(() {
      _activePeople = merged;
      _friendIds = friendKeys;
    });
  }

  @override
  void dispose() {
    _loadingFallbackTimer?.cancel();
    _storiesSub?.cancel();
    _notifsSub?.cancel();
    _convsSub?.cancel();
    _convScrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openDirectUser(EnnvoUser user) async {
    try {
      final conv = await ChatService.instance
          .getOrCreateDirectConversation(
            currentUser: widget.currentUser,
            otherUser: user,
          )
          .timeout(const Duration(seconds: 5));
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
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open chat with ${user.name}. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openConv(ChatConversation conv) {
    ChatService.instance.markConversationUnreadCleared(conv.id);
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
    if (_activePeople.isEmpty) {
      _loadPeople();
    }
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

    final meLive = UserService.instance.liveUsers.value[widget.currentUser.uid] ?? widget.currentUser;
    final convPeerKeys = _conversations
        .where((c) => !c.isGroup)
        .map((c) => c.otherParticipantId(meLive.uid).trim().toLowerCase())
        .where((id) => id.isNotEmpty)
        .toSet();
    final classified = classifyChatContacts(
      currentUser: meLive,
      candidates: [
        ..._activePeople,
        ..._buildStoryStripFriends(UserService.instance.liveUsers.value).map((e) => e.user),
      ],
      friendIdsLower: _friendIds,
      conversationPeerIdsLower: convPeerKeys,
      hiddenIds: _hiddenFriendIds,
    );
    final basePeople = deduplicateFriendsByUid(
      [...classified.friends, ...classified.creators],
      excludeUid: meLive.uid,
    );

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = filterCtrl.text.trim().toLowerCase();
          final candidates = q.isEmpty
              ? basePeople
              : basePeople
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
                                    try {
                                      final conv = await ChatService.instance.createGroupConversation(
                                        currentUser: widget.currentUser,
                                        groupName: nameCtrl.text,
                                        groupAvatar: groupAvatarUrl,
                                        members: selected,
                                      );
                                      if (!ctx.mounted) return;
                                      Navigator.of(ctx).pop();
                                      _openConv(conv);
                                    } catch (e) {
                                      if (ctx.mounted) {
                                        setSheetState(() => creating = false);
                                      }
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              formatFriendlyFirestoreError(
                                                e,
                                                fallback: 'Could not create group. Check connection and try again.',
                                              ),
                                            ),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      }
                                    }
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
                    // Live Group Card Preview (Photo + Name + Members)
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: nameCtrl,
                      builder: (_, nameVal, __) {
                        final liveTitle = nameVal.text.trim().isEmpty
                            ? 'New Ennvo Group'
                            : nameVal.text.trim();
                        return Container(
                          margin: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: isDark
                                  ? [
                                      EnnvoColors.primaryBlue.withValues(alpha: 0.20),
                                      Colors.white.withValues(alpha: 0.04),
                                    ]
                                  : [
                                      EnnvoColors.primaryBlue.withValues(alpha: 0.11),
                                      Colors.white.withValues(alpha: 0.92),
                                    ],
                            ),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: EnnvoColors.primaryBlue.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Row(
                            children: [
                              GestureDetector(
                                onTap: uploadingPhoto ? null : pickGroupPhoto,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      width: 58,
                                      height: 58,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [EnnvoColors.primaryBlue, EnnvoColors.skyAccent],
                                        ),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white.withValues(alpha: 0.6),
                                          width: 1.5,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: uploadingPhoto
                                          ? const Center(
                                              child: SizedBox(
                                                width: 20,
                                                height: 20,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            )
                                          : (groupAvatarUrl != null && groupAvatarUrl!.isNotEmpty
                                              ? EnnvoMediaImage(source: groupAvatarUrl!, fit: BoxFit.cover)
                                              : Center(
                                                  child: nameVal.text.trim().isNotEmpty
                                                      ? Text(
                                                          nameVal.text.trim()[0].toUpperCase(),
                                                          style: const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 22,
                                                            fontWeight: FontWeight.w800,
                                                          ),
                                                        )
                                                      : const Icon(
                                                          Icons.groups_2_rounded,
                                                          color: Colors.white,
                                                          size: 26,
                                                        ),
                                                )),
                                    ),
                                    Positioned(
                                      right: -2,
                                      bottom: -2,
                                      child: Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          color: EnnvoColors.primaryBlue,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isDark ? EnnvoColors.darkSurface : Colors.white,
                                            width: 2,
                                          ),
                                        ),
                                        child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 11),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      liveTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                        color: fg,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      selected.isEmpty
                                          ? 'Tap photo & pick friends below'
                                          : '${selected.length + 1} members · Live preview',
                                      style: TextStyle(fontSize: 12, color: muted),
                                    ),
                                  ],
                                ),
                              ),
                              if (selected.isNotEmpty)
                                SizedBox(
                                  width: (selected.take(3).length * 16 + 14).toDouble(),
                                  height: 28,
                                  child: Stack(
                                    children: [
                                      for (var i = 0; i < selected.take(3).length; i++)
                                        Positioned(
                                          right: i * 14.0,
                                          child: EnnvoAvatar(
                                            imageUrl: selected[i].avatar,
                                            fallbackName: selected[i].name,
                                            radius: 13,
                                            ringColor: isDark ? EnnvoColors.darkSurface : Colors.white,
                                            ringWidth: 1.5,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                      child: TextField(
                        controller: nameCtrl,
                        style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w500),
                        decoration: InputDecoration(
                          hintText: 'Group name (e.g. Dhaka Squad)',
                          hintStyle: TextStyle(color: muted, fontSize: 13.5),
                          prefixIcon: const Icon(Icons.edit_rounded, size: 18, color: EnnvoColors.primaryBlue),
                          filled: true,
                          fillColor: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.black.withValues(alpha: 0.05),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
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
    if (_notifications.isNotEmpty) {
      ChatService.instance.markActivityIdsCleared(_notifications.map((n) => n.id));
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActivityScreen(
          currentUser: widget.currentUser,
          onOpenProfile: widget.onOpenProfile,
        ),
      ),
    );
  }

  void _openFriendHoldMenu({required EnnvoUser user, ChatConversation? conv}) {
    HapticFeedback.mediumImpact();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final isPinned = _pinnedFriendIds.contains(user.uid);
    final isMuted = _mutedFriendIds.contains(user.uid) ||
        (conv != null && conv.mutedBy.contains(widget.currentUser.uid));

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                child: Row(
                  children: [
                    EnnvoAvatar(
                      imageUrl: user.avatar,
                      fallbackName: user.name,
                      radius: 22,
                      showOnlineDot: user.isOnline,
                      isOnline: user.isOnline,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  user.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg),
                                ),
                              ),
                              const SizedBox(width: 5),
                              EnnvoUserBadges(
                                isVerified: user.isVerified,
                                isCeo: user.isCeo,
                                isCreator: user.isCreator,
                                size: 14,
                              ),
                            ],
                          ),
                          Text('@${user.username}', style: TextStyle(fontSize: 12.5, color: muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: muted.withValues(alpha: 0.16)),
              ListTile(
                leading: Icon(
                  isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                  color: EnnvoColors.primaryBlue,
                ),
                title: Text(isPinned ? 'Unpin Friend' : 'Pin to Top', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    if (isPinned) {
                      _pinnedFriendIds.remove(user.uid);
                    } else {
                      _pinnedFriendIds.add(user.uid);
                    }
                  });
                  _saveFriendPrefs();
                },
              ),
              ListTile(
                leading: Icon(
                  isMuted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined,
                  color: EnnvoColors.primaryBlue,
                ),
                title: Text(isMuted ? 'Unmute Notifications' : 'Mute Notifications', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  setState(() {
                    if (isMuted) {
                      _mutedFriendIds.remove(user.uid);
                    } else {
                      _mutedFriendIds.add(user.uid);
                    }
                  });
                  await _saveFriendPrefs();
                  if (conv != null && !conv.id.startsWith('demo-')) {
                    await ChatService.instance.toggleMuteConversation(
                      conversationId: conv.id,
                      myUid: widget.currentUser.uid,
                      mute: !isMuted,
                    );
                  }
                },
              ),
              ListTile(
                leading: const EnnvoSendIcon(size: 19, color: EnnvoColors.primaryBlue),
                title: Text('Open Chat', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  if (conv != null) {
                    _openConv(conv);
                  } else {
                    _openDirectUser(user);
                  }
                },
              ),
              if (user.uid.isNotEmpty)
                ListTile(
                  leading: Icon(Icons.person_outline_rounded, color: fg),
                  title: Text('View Profile', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    widget.onOpenProfile(user);
                  },
                ),
                if (!user.uid.startsWith('demo-'))
                  ListTile(
                    leading: const Icon(Icons.block_rounded, color: EnnvoColors.danger),
                    title: Text(
                      'Block ${user.name}',
                      style: const TextStyle(color: EnnvoColors.danger, fontWeight: FontWeight.w600),
                    ),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      try {
                        await UserService.instance.blockUser(
                          myUid: widget.currentUser.uid,
                          targetUid: user.uid,
                        );
                        if (!mounted) return;
                        setState(() {
                          _hiddenFriendIds.add(user.uid);
                          _pinnedFriendIds.remove(user.uid);
                          _conversations.removeWhere((c) => !c.isGroup && c.otherParticipantId(widget.currentUser.uid) == user.uid);
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Blocked ${user.name}'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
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
                ListTile(
                  leading: const EnnvoDeleteIcon(size: 20, color: EnnvoColors.danger),
                  title: Text(
                    conv != null ? 'Delete Chat & Hide' : 'Remove from List',
                    style: const TextStyle(color: EnnvoColors.danger, fontWeight: FontWeight.w600),
                  ),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _hiddenFriendIds.add(user.uid);
                      _pinnedFriendIds.remove(user.uid);
                      _conversations.removeWhere((c) => !c.isGroup && c.otherParticipantId(widget.currentUser.uid) == user.uid);
                    });
                    await _saveFriendPrefs();
                    if (conv != null && !conv.id.startsWith('demo-')) {
                      await ChatService.instance.deleteConversation(conv.id);
                    }
                  },
                ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  List<_StoryStripFriend> _buildStoryStripFriends(Map<String, EnnvoUser> liveMap) {
    final me = liveMap[widget.currentUser.uid] ?? widget.currentUser;
    final selfNorm = me.uid.trim().toLowerCase();
    final map = <String, _StoryStripFriend>{};
    bool isEligible(EnnvoUser u) {
      final k = u.uid.trim().toLowerCase();
      if (k.isEmpty || k == selfNorm) return false;
      if (!me.isDemo && (u.isDemo || k.startsWith('demo-'))) return false;
      if (u.isDeactivated || _hiddenFriendIds.contains(u.uid)) return false;
      if (isUserBlockedBetween(me, u)) return false;
      return true;
    }

    for (final s in _stories) {
      final key = s.authorId.trim().toLowerCase();
      if (key.isEmpty || key == selfNorm || _hiddenFriendIds.contains(s.authorId)) {
        continue;
      }
      final resolved = liveMap[s.authorId] ??
          EnnvoUser(
            uid: s.authorId.trim(),
            name: s.authorName,
            username: s.authorName.toLowerCase().replaceAll(' ', ''),
            email: '',
            avatar: s.authorAvatar,
            isVerified: s.authorVerified,
          );
      if (!isEligible(resolved)) continue;
      map.putIfAbsent(
        key,
        () => _StoryStripFriend(user: resolved, stories: []),
      );
      map[key]!.stories.add(s);
    }

    // Only show real Friends / active chat peers in the Inbox story & active strip (never random strangers)
    for (final raw in _activePeople) {
      final key = raw.uid.trim().toLowerCase();
      if (!_friendIds.contains(key)) continue;
      final u = liveMap[raw.uid] ?? raw;
      if (!isEligible(u)) continue;
      if (map.containsKey(key)) {
        map[key] = _StoryStripFriend(user: u, stories: map[key]!.stories);
      } else {
        map[key] = _StoryStripFriend(user: u, stories: const []);
      }
    }
    for (final c in _conversations) {
      if (c.isGroup) continue;
      final pid = c.otherParticipantId(me.uid).trim();
      final key = pid.toLowerCase();
      if (key.isEmpty || key == selfNorm) continue;
      final u = liveMap[pid] ??
          EnnvoUser(
            uid: pid,
            name: c.displayTitle(me.uid),
            username: sanitizeUsername(c.displayTitle(me.uid)),
            email: '',
            avatar: c.displayAvatar(me.uid),
          );
      if (!isEligible(u)) continue;
      map.putIfAbsent(key, () => _StoryStripFriend(user: u, stories: const []));
    }
    final list = map.values.toList();
    list.sort((a, b) {
      final aPinned = _pinnedFriendIds.contains(a.user.uid);
      final bPinned = _pinnedFriendIds.contains(b.user.uid);
      if (aPinned != bPinned) return aPinned ? -1 : 1;
      final aHas = a.stories.isNotEmpty;
      final bHas = b.stories.isNotEmpty;
      if (aHas != bHas) return aHas ? -1 : 1;
      if (a.user.statusNote.isNotEmpty != b.user.statusNote.isNotEmpty) {
        return a.user.statusNote.isNotEmpty ? -1 : 1;
      }
      if (a.user.isOnline != b.user.isOnline) return a.user.isOnline ? -1 : 1;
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

    return AnimatedBuilder(
      animation: Listenable.merge([
        UserService.instance.liveUsers,
        ChatService.instance.clearedActivityIds,
        ChatService.instance.clearedUnreadConvIds,
      ]),
      builder: (context, _) {
        final liveMap = UserService.instance.liveUsers.value;
        final clearedActIds = ChatService.instance.clearedActivityIds.value;
        final clearedConvIds = ChatService.instance.clearedUnreadConvIds.value;
        final me = liveMap[widget.currentUser.uid] ?? widget.currentUser;
        final storyFriends = _buildStoryStripFriends(liveMap);

        final pureNotifications = _notifications
            .where((n) => isPureActivityNotificationType(n.type))
            .toList();
        final unreadActCount = pureNotifications
            .where((n) => !n.isRead && !clearedActIds.contains(n.id))
            .length;
        final latestAct = pureNotifications.isNotEmpty
            ? '${liveMap[pureNotifications.first.actorId]?.name ?? pureNotifications.first.actorName} ${formatActivityBody(type: pureNotifications.first.type, targetType: pureNotifications.first.targetType, content: pureNotifications.first.content)}'
            : 'Likes, comments & followers';

        final q = _query.trim().toLowerCase();
        final selfNorm = me.uid.trim().toLowerCase();

        // Deduplicate 1:1 conversations strictly by peer UID (keep the most recently updated)
        final rawSortedConvs = List<ChatConversation>.from(_conversations)
          ..sort((a, b) {
            final ta = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final tb = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return tb.compareTo(ta);
          });
        final seenPeerConvKeys = <String>{};
        final dedupedConvs = <ChatConversation>[];
        for (final c in rawSortedConvs) {
          if (c.isGroup) {
            dedupedConvs.add(c);
            continue;
          }
          final otherKey = c.otherParticipantId(me.uid).trim().toLowerCase();
          if (otherKey.isEmpty || otherKey == selfNorm) continue;
          if (seenPeerConvKeys.add(otherKey)) {
            dedupedConvs.add(c);
          }
        }

        final filteredConvs = dedupedConvs.where((c) {
          final otherId = c.isGroup ? '' : c.otherParticipantId(me.uid);
          final livePeer = otherId.isNotEmpty ? liveMap[otherId] : null;
          if (!c.isGroup && _hiddenFriendIds.contains(otherId)) return false;
          if (!c.isGroup && (me.blockedUserIds.contains(otherId) || (livePeer != null && isUserBlockedBetween(me, livePeer)))) {
            return false;
          }
          if (q.isEmpty) return true;
          final title = (livePeer?.name ?? c.displayTitle(me.uid)).toLowerCase();
          return title.contains(q) || c.lastMessage.toLowerCase().contains(q);
        }).toList();

        filteredConvs.sort((a, b) {
          final aPeer = a.isGroup ? '' : a.otherParticipantId(me.uid);
          final bPeer = b.isGroup ? '' : b.otherParticipantId(me.uid);
          final aPinned = aPeer.isNotEmpty && _pinnedFriendIds.contains(aPeer);
          final bPinned = bPeer.isNotEmpty && _pinnedFriendIds.contains(bPeer);
          if (aPinned != bPinned) return aPinned ? -1 : 1;
          final ta = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final tb = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return tb.compareTo(ta);
        });

        final visibleConvs = filteredConvs.take(_visibleConvCount).toList();

        final convPeerKeys = visibleConvs
            .where((c) => !c.isGroup)
            .map((c) => c.otherParticipantId(me.uid).trim().toLowerCase())
            .where((id) => id.isNotEmpty)
            .toSet();

        final unreadByPeer = <String, int>{};
        for (final c in dedupedConvs) {
          if (c.isGroup) continue;
          final peerKey = c.otherParticipantId(me.uid).trim().toLowerCase();
          if (peerKey.isEmpty) continue;
          final cnt = clearedConvIds.contains(c.id) ? 0 : c.unreadFor(me.uid);
          if (cnt > 0) unreadByPeer[peerKey] = cnt;
        }

        final classified = classifyChatContacts(
          currentUser: me,
          candidates: [
            ..._activePeople,
            ...storyFriends.map((e) => e.user),
          ].map((u) => liveMap[u.uid] ?? u),
          friendIdsLower: _friendIds,
          conversationPeerIdsLower: convPeerKeys,
          hiddenIds: _hiddenFriendIds,
          query: q,
        );
        final visibleFriends = classified.friends
            .where((u) =>
                q.isNotEmpty ||
                visibleConvs.isEmpty ||
                !convPeerKeys.contains(u.uid.trim().toLowerCase()))
            .take(20)
            .toList();
        final visibleCreators = classified.creators.take(20).toList();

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

                    // Stories + Floating Notes + Friends Horizontal Strip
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
                                currentUser: me,
                                noteText: _myStatusNote,
                                isDark: isDark,
                                fg: fg,
                                muted: muted,
                                onTapNote: _openStatusNoteModal,
                                onTapCreateStory: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ReelStoryStudioScreen(
                                        currentUser: me,
                                        initialMode: 'Story',
                                      ),
                                    ),
                                  );
                                },
                              );
                            }

                            final item = storyFriends[idx - 1];
                            final friend = liveMap[item.user.uid] ?? item.user;
                            return _FriendNoteStorySlot(
                              friend: friend,
                              hasStory: item.stories.isNotEmpty,
                              isPinned: _pinnedFriendIds.contains(friend.uid),
                              isMuted: _mutedFriendIds.contains(friend.uid),
                              isDark: isDark,
                              fg: fg,
                              onTapNote: () => _openFriendNoteSheet(friend),
                              onLongPress: () => _openFriendHoldMenu(user: friend),
                              onTapAvatar: () {
                                if (item.stories.isNotEmpty) {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => StoryViewerScreen(
                                        stories: item.stories,
                                        initialIndex: 0,
                                        currentUser: me,
                                      ),
                                    ),
                                  );
                                } else {
                                  _openDirectUser(friend);
                                }
                              },
                            );
                          },
                        ),
                      ),

                    // Borderless Activity & Follower Row + Conversations + Friends & Creators List
                    Expanded(
                      child: _convsLoading && visibleConvs.isEmpty && visibleFriends.isEmpty && visibleCreators.isEmpty
                          ? const EnnvoConversationSkeletonList(count: 6)
                          : ListView.builder(
                              controller: _convScrollCtrl,
                              cacheExtent: 500,
                              padding: const EdgeInsets.only(bottom: 108),
                              itemCount: (q.isEmpty ? 1 : 0) +
                                  visibleConvs.length +
                                  (visibleFriends.isNotEmpty || visibleCreators.isNotEmpty || visibleConvs.isEmpty ? 1 : 0),
                              itemBuilder: (_, idx) {
                                if (q.isEmpty && idx == 0) {
                                  return InkWell(
                                    onTap: _openActivitySheet,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8.5),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 50,
                                            height: 50,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              gradient: LinearGradient(
                                                begin: Alignment.topLeft,
                                                end: Alignment.bottomRight,
                                                colors: isDark
                                                    ? [
                                                        const Color(0xFFF43F5E).withValues(alpha: 0.30),
                                                        EnnvoColors.primaryBlue.withValues(alpha: 0.34),
                                                      ]
                                                    : [
                                                        const Color(0xFFF43F5E).withValues(alpha: 0.16),
                                                        EnnvoColors.primaryBlue.withValues(alpha: 0.22),
                                                      ],
                                              ),
                                              border: Border.all(
                                                color: isDark
                                                    ? Colors.white.withValues(alpha: 0.18)
                                                    : Colors.white.withValues(alpha: 0.78),
                                                width: 1.1,
                                              ),
                                            ),
                                            child: Icon(
                                              Icons.notifications_active_rounded,
                                              color: isDark ? Colors.white : EnnvoColors.primaryBlue,
                                              size: 23,
                                            ),
                                          ),
                                          const SizedBox(width: 13),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Activity and Follower',
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: unreadActCount > 0 ? FontWeight.w700 : FontWeight.w600,
                                                    color: fg,
                                                  ),
                                                ),
                                                const SizedBox(height: 1),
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
                                          if (unreadActCount > 0) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF43F5E),
                                                borderRadius: BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                unreadActCount > 99 ? '99+' : '$unreadActCount',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                }

                                final convIdx = q.isEmpty ? idx - 1 : idx;
                                if (convIdx >= visibleConvs.length) {
                                  Widget buildPersonRow(EnnvoUser f) {
                                    final peerUnread = unreadByPeer[f.uid.trim().toLowerCase()] ?? 0;
                                    return InkWell(
                                      onTap: () => _openDirectUser(f),
                                      onLongPress: () => _openFriendHoldMenu(user: f),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7.5),
                                        child: Row(
                                          children: [
                                            EnnvoAvatar(
                                              imageUrl: f.avatar,
                                              fallbackName: f.name,
                                              radius: 25,
                                              showOnlineDot: f.isOnline,
                                              isOnline: f.isOnline,
                                            ),
                                            const SizedBox(width: 13),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Flexible(
                                                        child: Text(
                                                          f.name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 15,
                                                            fontWeight: peerUnread > 0 ? FontWeight.w700 : FontWeight.w500,
                                                            color: fg,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      EnnvoUserBadges(
                                                        isVerified: f.isVerified,
                                                        isCeo: f.isCeo,
                                                        isCreator: f.isCreator,
                                                        size: 13.5,
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Text(
                                                    '@${f.username} · Tap to message',
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(fontSize: 12.5, color: muted),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (peerUnread > 0)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                                decoration: BoxDecoration(
                                                  color: EnnvoColors.primaryBlue,
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: Text(
                                                  peerUnread > 99 ? '99+' : '$peerUnread',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              )
                                            else
                                              const EnnvoSendIcon(size: 18, color: EnnvoColors.primaryBlue),
                                          ],
                                        ),
                                      ),
                                    );
                                  }

                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (visibleFriends.isNotEmpty) ...[
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                                          child: Text(
                                            'Friends',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: muted,
                                            ),
                                          ),
                                        ),
                                        for (final f in visibleFriends) buildPersonRow(f),
                                      ],
                                      if (visibleCreators.isNotEmpty) ...[
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                                          child: Text(
                                            'Suggested Creators',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: muted,
                                            ),
                                          ),
                                        ),
                                        for (final c in visibleCreators) buildPersonRow(c),
                                      ],
                                      if (visibleFriends.isEmpty && visibleCreators.isEmpty)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 48),
                                          child: Center(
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
                                          ),
                                        ),
                                    ],
                                  );
                                }

                                final conv = visibleConvs[convIdx];
                                final otherId = conv.otherParticipantId(me.uid);
                                final livePeer = (!conv.isGroup && otherId.isNotEmpty)
                                    ? liveMap[otherId]
                                    : null;
                                final title = livePeer?.name ?? conv.displayTitle(me.uid);
                                final avatar = livePeer?.avatar ?? conv.displayAvatar(me.uid);
                                final unread = clearedConvIds.contains(conv.id) ? 0 : conv.unreadFor(me.uid);
                                final rowState = resolveConversationRowState(unreadCount: unread);
                                final peerTyping = conv.isPeerTyping(me.uid);
                                final peerOnline = !conv.isGroup &&
                                    ((livePeer?.isOnline ?? false) ||
                                        _activePeople.any((p) => p.uid == otherId && p.isOnline));
                                final isPinned = otherId.isNotEmpty && _pinnedFriendIds.contains(otherId);
                                final isMuted = (otherId.isNotEmpty && _mutedFriendIds.contains(otherId)) ||
                                    conv.mutedBy.contains(me.uid);
                                final peerObj = livePeer ??
                                    EnnvoUser(
                                      uid: otherId,
                                      name: title,
                                      username: sanitizeUsername(title),
                                      email: '',
                                      avatar: avatar,
                                      isOnline: peerOnline,
                                    );

                                return InkWell(
                                  onTap: () => _openConv(conv),
                                  onLongPress: conv.isGroup
                                      ? null
                                      : () => _openFriendHoldMenu(user: peerObj, conv: conv),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8.5),
                                    child: Row(
                                      children: [
                                        EnnvoAvatar(
                                          imageUrl: avatar,
                                          fallbackName: title,
                                          radius: 26,
                                          showOnlineDot: peerOnline,
                                          isOnline: peerOnline,
                                        ),
                                        const SizedBox(width: 13),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      title,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        fontWeight: rowState.isBold ? FontWeight.w800 : FontWeight.w500,
                                                        color: fg,
                                                      ),
                                                    ),
                                                  ),
                                                  if (livePeer != null) ...[
                                                    const SizedBox(width: 4),
                                                    EnnvoUserBadges(
                                                      isVerified: livePeer.isVerified,
                                                      isCeo: livePeer.isCeo,
                                                      isCreator: livePeer.isCreator,
                                                      size: 13.5,
                                                    ),
                                                  ],
                                                  if (isPinned) ...[
                                                    const SizedBox(width: 5),
                                                    const Icon(Icons.push_pin_rounded, size: 13, color: EnnvoColors.primaryBlue),
                                                  ],
                                                  if (isMuted) ...[
                                                    const SizedBox(width: 4),
                                                    Icon(Icons.notifications_off_rounded, size: 13, color: muted),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 1.5),
                                              Text(
                                                peerTyping
                                                    ? 'Typing...'
                                                    : (conv.lastMessage.isNotEmpty
                                                        ? conv.lastMessage
                                                        : 'Start a conversation'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: peerTyping
                                                      ? EnnvoColors.primaryBlue
                                                      : (rowState.isBold ? fg : muted),
                                                  fontWeight: peerTyping
                                                      ? FontWeight.w600
                                                      : (rowState.isBold ? FontWeight.w700 : FontWeight.w400),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment: CrossAxisAlignment.center,
                                          children: [
                                            Text(
                                              formatRelativeTime(conv.updatedAt),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: rowState.isBold ? FontWeight.w600 : FontWeight.w400,
                                                color: rowState.isBold ? EnnvoColors.primaryBlue : muted,
                                              ),
                                            ),
                                            if (rowState.showCounter) ...[
                                              const SizedBox(width: 7),
                                              Container(
                                                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: EnnvoColors.primaryBlue,
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                alignment: Alignment.center,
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
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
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
  final bool isPinned;
  final bool isMuted;
  final bool isDark;
  final Color fg;
  final VoidCallback onTapNote;
  final VoidCallback onTapAvatar;
  final VoidCallback? onLongPress;

  const _FriendNoteStorySlot({
    required this.friend,
    required this.hasStory,
    this.isPinned = false,
    this.isMuted = false,
    required this.isDark,
    required this.fg,
    required this.onTapNote,
    required this.onTapAvatar,
    this.onLongPress,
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
                onLongPress: onLongPress,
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
                    showOnlineDot: friend.isOnline,
                    isOnline: friend.isOnline,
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
                    onLongPress: onLongPress,
                    child: _FloatingNoteBubble(
                      text: friend.statusNote.trim(),
                      isPlaceholder: false,
                      isDark: isDark,
                      fg: fg,
                      muted: fg,
                    ),
                  ),
                ),
              if (isPinned || isMuted)
                Positioned(
                  right: -2,
                  top: 2,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF171E2E) : Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 4),
                      ],
                    ),
                    child: Icon(
                      isPinned ? Icons.push_pin_rounded : Icons.notifications_off_rounded,
                      size: 11,
                      color: isPinned ? EnnvoColors.primaryBlue : Colors.grey,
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
