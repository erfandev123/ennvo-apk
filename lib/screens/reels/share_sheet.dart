import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/ennvo_user.dart';
import '../../models/photo_lab_item.dart';
import '../../models/reel_post.dart';
import '../../services/chat_service.dart';
import '../../services/device_media_saver.dart';
import '../../services/feed_service.dart';
import '../../services/photo_lab_service.dart';
import '../../services/search_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../photo_lab/photo_lab_screen.dart';

class ReelShareSheet extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final bool isReposted;
  final bool isSaved;
  final VoidCallback onToggleRepost;
  final VoidCallback onToggleSave;
  final VoidCallback onNotInterested;
  final VoidCallback? onDelete;
  final VoidCallback? onOpenSettings;

  const ReelShareSheet({
    super.key,
    required this.reel,
    required this.currentUser,
    this.isReposted = false,
    this.isSaved = false,
    required this.onToggleRepost,
    required this.onToggleSave,
    required this.onNotInterested,
    this.onDelete,
    this.onOpenSettings,
  });

  @override
  State<ReelShareSheet> createState() => _ReelShareSheetState();
}

class _ReelShareSheetState extends State<ReelShareSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _friendsScrollCtrl = ScrollController();
  final Set<String> _selectedFriendIds = {};
  List<EnnvoUser> _friends = [];
  List<PhotoLabItem> _aestheticPicks = const [];
  final ScrollController _plStripCtrl = ScrollController();
  String _plStripCursor = '';
  bool _plStripLoading = false;
  int _visibleFriendLimit = 15;
  String _query = '';
  bool _sending = false;

  String get _shareUrl =>
      'https://ennvo.vercel.app/${widget.reel.type == 'reel' ? 'reels' : 'posts'}/${widget.reel.id}';

  @override
  void initState() {
    super.initState();
    _friends = orderShareFriends(
      SearchService.instance
          .cachedUsersForViewer(allowDemoFallback: widget.currentUser.isDemo)
          .where((u) => !u.isDeactivated && !isUserBlockedBetween(widget.currentUser, u))
          .toList(),
      ChatService.instance.cachedRecentPeerIds,
      excludeUid: widget.currentUser.uid,
    );
    _friendsScrollCtrl.addListener(_onFriendsScroll);
    _refreshFriends();
    _plStripCtrl.addListener(_onPlStripScroll);
    _loadAestheticPicks();
  }

  void _onPlStripScroll() {
    if (!_plStripCtrl.hasClients || _plStripLoading) return;
    if (_plStripCtrl.position.extentAfter < 160) {
      _loadMorePlStrip();
    }
  }

  Future<void> _loadMorePlStrip() async {
    if (_plStripLoading) return;
    _plStripLoading = true;
    try {
      final res = await PhotoLabService.instance.fetchHome(
        cursor: _plStripCursor.isEmpty ? '1' : _plStripCursor,
        limit: 12,
        media: 'all',
      );
      if (!mounted) return;
      final seen = _aestheticPicks.map((e) => e.id).toSet();
      final fresh = res.items.where((p) => p.imageUrl.trim().isNotEmpty && seen.add(p.id)).toList();
      setState(() {
        if (fresh.isNotEmpty) _aestheticPicks = [..._aestheticPicks, ...fresh];
        _plStripCursor = res.nextCursor ?? '${(int.tryParse(_plStripCursor) ?? 1) + 1}';
        _plStripLoading = false;
      });
    } catch (_) {
      _plStripLoading = false;
    }
  }

  Future<void> _loadAestheticPicks() async {
    try {
      final cached = await PhotoLabService.instance.loadCachedHome();
      if (mounted && cached.isNotEmpty) {
        setState(() {
          _aestheticPicks = cached.where((p) => p.imageUrl.trim().isNotEmpty).take(14).toList();
        });
        return;
      }
      final res = await PhotoLabService.instance.fetchHome(limit: 12, media: 'all');
      if (mounted && res.items.isNotEmpty) {
        setState(() {
          _aestheticPicks = res.items.where((p) => p.imageUrl.trim().isNotEmpty).take(14).toList();
        });
      }
    } catch (_) {
      // Optional visual strip; fail silently to keep share sheet lag-free.
    }
  }

  void _onFriendsScroll() {
    if (!_friendsScrollCtrl.hasClients) return;
    if (_friendsScrollCtrl.position.extentAfter < 180) {
      if (_visibleFriendLimit < _friends.length) {
        setState(() => _visibleFriendLimit += 15);
      }
    }
  }

  Future<void> _refreshFriends() async {
    final all = await SearchService.instance.fetchUsersDirectory(
      limitCount: 60,
      allowDemoFallback: widget.currentUser.isDemo,
    );
    if (!mounted) return;
    final me = UserService.instance.liveUsers.value[widget.currentUser.uid] ?? widget.currentUser;
    setState(() {
      _friends = orderShareFriends(
        all.where((u) => !u.isDeactivated && !isUserBlockedBetween(me, u)).toList(),
        ChatService.instance.cachedRecentPeerIds,
        excludeUid: me.uid,
      );
    });
  }

  @override
  void dispose() {
    _friendsScrollCtrl.removeListener(_onFriendsScroll);
    _plStripCtrl.dispose();
    _friendsScrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendToSelectedFriends() async {
    if (_sending || _selectedFriendIds.isEmpty) return;
    final targets = _friends.where((f) => _selectedFriendIds.contains(f.uid)).toList();
    if (targets.isEmpty) return;
    setState(() => _sending = true);

    final messenger = ScaffoldMessenger.maybeOf(context);
    final label = targets.length == 1
        ? 'Sent to ${targets.first.name}'
        : 'Sent to ${targets.length} friends';
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(label),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1200),
      ),
    );

    Future.wait(
      targets.map(
        (friend) => ChatService.instance.sendPostToFriend(
          sender: widget.currentUser,
          recipient: friend,
          post: widget.reel,
        ),
      ),
    ).catchError((_) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text('Could not deliver shared post to all recipients'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return const <void>[];
    });
  }

  Future<void> _addToStory() async {
    Navigator.of(context).pop();
    try {
      await FeedService.instance.createStory(
        user: widget.currentUser,
        text: 'Shared @${widget.reel.authorUsername}: ${widget.reel.text}',
        mediaUrl: widget.reel.thumbnailUrl ??
            (widget.reel.media.isNotEmpty && widget.reel.type != 'reel' ? widget.reel.media.first : ''),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Added to your Story'), behavior: SnackBarBehavior.floating),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E121B) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final isOwner = widget.reel.authorId == widget.currentUser.uid;
    final hasSelection = _selectedFriendIds.isNotEmpty;

    final filteredFriends = _query.trim().isEmpty
        ? _friends
        : _friends
            .where((u) => '${u.name} ${u.username}'.toLowerCase().contains(_query.trim().toLowerCase()))
            .toList();
    final visibleFriends = filteredFriends.take(_visibleFriendLimit).toList();

    return Container(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.84),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Top Search Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(fontSize: 13.5, color: fg),
                decoration: InputDecoration(
                  hintText: 'Search friends...',
                  hintStyle: TextStyle(color: muted, fontSize: 13.5),
                  prefixIcon: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 8),
                    child: EnnvoSearchIcon(size: 17, color: muted, bold: true),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  filled: true,
                  fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Selectable Friends Row (paginated 15 at a time, recent Messages friends first, NO divider below)
            if (visibleFriends.isNotEmpty) ...[
              SizedBox(
                height: 92,
                child: ListView.separated(
                  controller: _friendsScrollCtrl,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  scrollDirection: Axis.horizontal,
                  itemCount: visibleFriends.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (_, idx) {
                    final f = visibleFriends[idx];
                    final selected = _selectedFriendIds.contains(f.uid);
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          if (selected) {
                            _selectedFriendIds.remove(f.uid);
                          } else {
                            _selectedFriendIds.add(f.uid);
                          }
                        });
                      },
                      child: SizedBox(
                        width: 64,
                        child: Column(
                          children: [
                            Stack(
                              children: [
                                EnnvoAvatar(
                                  imageUrl: f.avatar,
                                  fallbackName: f.name,
                                  radius: 27,
                                  ringColor: selected ? EnnvoColors.primaryBlue : null,
                                  ringWidth: 2.4,
                                ),
                                if (selected)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      decoration: const BoxDecoration(
                                        color: EnnvoColors.primaryBlue,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.check_rounded, size: 13, color: Colors.white),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              f.name.split(' ').first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: selected ? EnnvoColors.primaryBlue : fg,
                                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
            ],

            // If friend(s) selected -> show fast Send button; otherwise show action circles
            if (hasSelection)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _sending ? null : _sendToSelectedFriends,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: EnnvoColors.primaryBlue,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    icon: _sending
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const EnnvoSendIcon(size: 18, color: Colors.white),
                    label: Text(
                      _selectedFriendIds.length == 1
                          ? 'Send'
                          : 'Send to ${_selectedFriendIds.length} friends',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              )
            else ...[
              SizedBox(
                height: 86,
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  scrollDirection: Axis.horizontal,
                  children: [
                    _ShareActionCircle(
                      iconBuilder: (tint) => EnnvoBookmarkIcon(
                        size: 21,
                        color: tint,
                        filled: widget.isSaved,
                      ),
                      label: widget.isSaved ? 'Saved' : 'Save',
                      active: widget.isSaved,
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onToggleSave();
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      iconBuilder: (tint) => EnnvoSvgIcon('closed_eye.svg', size: 21, color: tint),
                      label: 'Not interested',
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onNotInterested();
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      iconBuilder: (tint) => EnnvoRepostIcon(
                        size: 22,
                        color: tint,
                        active: widget.isReposted,
                      ),
                      label: widget.isReposted ? 'Reposted' : 'Repost',
                      active: widget.isReposted,
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onToggleRepost();
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      iconBuilder: (tint) => Icon(Icons.add_circle_outline_rounded, color: tint, size: 22),
                      label: 'Story',
                      onTap: _addToStory,
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      iconBuilder: (tint) => EnnvoIonShareIcon(size: 21, color: tint),
                      label: 'Share',
                      onTap: () {
                        Navigator.of(context).pop();
                        SharePlus.instance.share(ShareParams(text: '${widget.reel.authorName} on Ennvo: $_shareUrl'));
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      iconBuilder: (tint) => EnnvoExportIcon(size: 21, color: tint),
                      label: 'Copy Link',
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: _shareUrl));
                        if (context.mounted) {
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Link copied'), behavior: SnackBarBehavior.floating),
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      iconBuilder: (tint) => EnnvoSettingsIcon(size: 21, color: tint),
                      label: 'Settings',
                      onTap: () {
                        final rootNav = Navigator.of(context, rootNavigator: true);
                        final hostContext = rootNav.context;
                        Navigator.of(context).pop();
                        showModalBottomSheet(
                          context: hostContext,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => _PostReelSettingsSheet(
                            reel: widget.reel,
                            currentUser: widget.currentUser,
                            shareUrl: _shareUrl,
                            onNotInterested: widget.onNotInterested,
                            onOpenAppSettings: widget.onOpenSettings,
                          ),
                        );
                      },
                    ),
                    if (isOwner && widget.onDelete != null) ...[
                      const SizedBox(width: 14),
                      _ShareActionCircle(
                        iconBuilder: (tint) => EnnvoDeleteIcon(size: 21, color: tint),
                        label: 'Delete',
                        isDanger: true,
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onDelete!();
                        },
                      ),
                    ],
                  ],
                ),
              ),
              if (_aestheticPicks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
                  child: Row(
                    children: [
                      Text(
                        'Photo Lab',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () {
                          final rootNav = Navigator.of(context, rootNavigator: true);
                          Navigator.of(context).pop();
                          rootNav.push(
                            MaterialPageRoute(
                              builder: (_) => PhotoLabScreen(currentUser: widget.currentUser),
                            ),
                          );
                        },
                        child: Text(
                          'Explore',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: EnnvoColors.primaryBlue,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 88,
                  child: ListView.separated(
                    controller: _plStripCtrl,
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    itemCount: _aestheticPicks.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final item = _aestheticPicks[idx];
                      return GestureDetector(
                        onTap: () {
                          final rootNav = Navigator.of(context, rootNavigator: true);
                          Navigator.of(context).pop();
                          rootNav.push(
                            MaterialPageRoute(
                              builder: (_) => PhotoLabScreen(currentUser: widget.currentUser),
                            ),
                          );
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 66,
                            height: 76,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                EnnvoMediaImage(
                                  source: item.imageUrl,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 160,
                                ),
                                if (item.isVideo)
                                  const Positioned(
                                    right: 4,
                                    top: 4,
                                    child: Icon(
                                      Icons.play_circle_filled_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 10),
            ],
          ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareActionCircle extends StatelessWidget {
  final Widget Function(Color tint) iconBuilder;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool isDanger;

  const _ShareActionCircle({
    required this.iconBuilder,
    required this.label,
    required this.onTap,
    this.active = false,
    this.isDanger = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = isDanger
        ? EnnvoColors.danger
        : active
            ? EnnvoColors.primaryBlue
            : (isDark ? Colors.white : EnnvoColors.lightTextPrimary);
    final circleBg = isDanger
        ? EnnvoColors.danger.withValues(alpha: 0.12)
        : active
            ? EnnvoColors.primaryBlue.withValues(alpha: 0.16)
            : (isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9));

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: circleBg,
                shape: BoxShape.circle,
                border: active ? Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.4)) : null,
              ),
              alignment: Alignment.center,
              child: iconBuilder(tint),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: tint),
            ),
          ],
        ),
      ),
    );
  }
}

class _PostReelSettingsSheet extends StatefulWidget {
  final ReelPost reel;
  final EnnvoUser currentUser;
  final String shareUrl;
  final VoidCallback onNotInterested;
  final VoidCallback? onOpenAppSettings;

  const _PostReelSettingsSheet({
    required this.reel,
    required this.currentUser,
    required this.shareUrl,
    required this.onNotInterested,
    this.onOpenAppSettings,
  });

  @override
  State<_PostReelSettingsSheet> createState() => _PostReelSettingsSheetState();
}

class _PostReelSettingsSheetState extends State<_PostReelSettingsSheet> {
  late String _privacy;
  late bool _allowComments;
  late bool _allowReposts;
  late bool _hideLikes;
  bool _savingMedia = false;

  @override
  void initState() {
    super.initState();
    _privacy = widget.reel.privacy;
    _allowComments = widget.reel.allowComments;
    _allowReposts = widget.reel.allowReposts;
    _hideLikes = widget.reel.hideLikeCount;
  }

  Future<void> _saveToDevice() async {
    if (_savingMedia) return;
    final mediaSrc = widget.reel.type == 'reel'
        ? widget.reel.videoUrl
        : (widget.reel.media.isNotEmpty
            ? widget.reel.media.first
            : (widget.reel.thumbnailUrl ?? ''));
    if (mediaSrc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No downloadable media found'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    setState(() => _savingMedia = true);
    final res = await DeviceMediaSaver.saveMediaToDevice(
      source: mediaSrc,
      isVideo: widget.reel.type == 'reel',
      filenamePrefix: widget.reel.type == 'reel' ? 'ennvo_reel' : 'ennvo_post',
    );
    if (!mounted) return;
    setState(() => _savingMedia = false);
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _showReportPicker() async {
    const reasons = [
      'Spam or misleading',
      'Harassment or bullying',
      'Inappropriate content',
      'Intellectual property / copyright',
      'Misinformation',
    ];
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: isDark ? const Color(0xFF0E121B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Why are you reporting this ${widget.reel.type == 'reel' ? 'reel' : 'post'}?',
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              for (final r in reasons)
                ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  title: Text(r, style: const TextStyle(fontSize: 14)),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                  onTap: () => Navigator.of(ctx).pop(r),
                ),
            ],
          ),
        ),
      ),
    );
    if (reason == null || !mounted) return;
    await UserService.instance.reportPost(
      postId: widget.reel.id,
      reporterUid: widget.currentUser.uid,
      authorId: widget.reel.authorId,
      reason: reason,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Thank you. Your report has been submitted.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E121B) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final isOwner = widget.reel.authorId == widget.currentUser.uid;
    final contentLabel = widget.reel.type == 'reel' ? 'Reel' : 'Post';

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '$contentLabel Settings',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: fg),
              ),
              const SizedBox(height: 12),
              if (isOwner) ...[
                Text(
                  'Audience & Privacy',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: muted),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final opt in [
                      ('public', 'Public', Icons.public_rounded),
                      ('friends', 'Friends', Icons.people_outline_rounded),
                      ('private', 'Only Me', Icons.lock_outline_rounded),
                    ])
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _privacy = opt.$1);
                            UserService.instance.updatePostSettings(
                              postId: widget.reel.id,
                              privacy: opt.$1,
                            );
                          },
                          child: Container(
                            margin: EdgeInsets.only(right: opt.$1 == 'private' ? 0 : 8),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _privacy == opt.$1
                                  ? EnnvoColors.primaryBlue.withValues(alpha: 0.14)
                                  : (isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF3F6FB)),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _privacy == opt.$1
                                    ? EnnvoColors.primaryBlue
                                    : Colors.transparent,
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  opt.$3,
                                  size: 18,
                                  color: _privacy == opt.$1 ? EnnvoColors.primaryBlue : fg,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  opt.$2,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _privacy == opt.$1 ? EnnvoColors.primaryBlue : fg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _allowComments,
                  activeTrackColor: EnnvoColors.primaryBlue,
                  title: Text('Allow Comments', style: TextStyle(fontSize: 14, color: fg)),
                  onChanged: (v) {
                    setState(() => _allowComments = v);
                    UserService.instance.updatePostSettings(
                      postId: widget.reel.id,
                      allowComments: v,
                    );
                  },
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _allowReposts,
                  activeTrackColor: EnnvoColors.primaryBlue,
                  title: Text('Allow Reposts', style: TextStyle(fontSize: 14, color: fg)),
                  onChanged: (v) {
                    setState(() => _allowReposts = v);
                    UserService.instance.updatePostSettings(
                      postId: widget.reel.id,
                      allowReposts: v,
                    );
                  },
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _hideLikes,
                  activeTrackColor: EnnvoColors.primaryBlue,
                  title: Text('Hide Like Count', style: TextStyle(fontSize: 14, color: fg)),
                  onChanged: (v) {
                    setState(() => _hideLikes = v);
                    UserService.instance.updatePostSettings(
                      postId: widget.reel.id,
                      hideLikeCount: v,
                    );
                  },
                ),
                Divider(height: 16, color: muted.withValues(alpha: 0.14)),
              ],
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _savingMedia
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: EnnvoColors.primaryBlue),
                      )
                    : const Icon(Icons.download_rounded, color: EnnvoColors.primaryBlue),
                title: Text('Save to Device', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text(
                  widget.reel.type == 'reel' ? 'Download video to Movies/Ennvo' : 'Download to Pictures/Ennvo',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                onTap: _saveToDevice,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.link_rounded, color: fg),
                title: Text('Copy Link', style: TextStyle(fontSize: 14.5, color: fg)),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: widget.shareUrl));
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Link copied'), behavior: SnackBarBehavior.floating),
                  );
                },
              ),
              if (!isOwner) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.visibility_off_outlined, color: fg),
                  title: Text('Not Interested', style: TextStyle(fontSize: 14.5, color: fg)),
                  onTap: () {
                    Navigator.of(context).pop();
                    widget.onNotInterested();
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.block_rounded, color: Colors.orange),
                  title: Text('Block @${widget.reel.authorUsername}', style: TextStyle(fontSize: 14.5, color: fg)),
                  onTap: () async {
                    try {
                      await UserService.instance.blockUser(
                        myUid: widget.currentUser.uid,
                        targetUid: widget.reel.authorId,
                      );
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      widget.onNotInterested();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Blocked @${widget.reel.authorUsername}'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    } catch (e) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            formatFriendlyFirestoreError(
                              e,
                              fallback: 'Could not block user right now.',
                            ),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.flag_outlined, color: EnnvoColors.danger),
                  title: const Text('Report Content', style: TextStyle(fontSize: 14.5, color: EnnvoColors.danger)),
                  onTap: _showReportPicker,
                ),
              ],
              if (widget.onOpenAppSettings != null) ...[
                Divider(height: 16, color: muted.withValues(alpha: 0.14)),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: EnnvoSettingsIcon(size: 20, color: muted),
                  title: Text('App Preferences & Privacy', style: TextStyle(fontSize: 14, color: muted)),
                  trailing: Icon(Icons.chevron_right_rounded, size: 18, color: muted),
                  onTap: () {
                    Navigator.of(context).pop();
                    widget.onOpenAppSettings?.call();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
