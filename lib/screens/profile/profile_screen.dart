import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/account_switcher_service.dart';
import '../../services/audio_playback_service.dart';
import '../../services/auth_service.dart';
import '../../services/chat_service.dart';
import '../../services/drafts_and_songs_service.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../services/sticker_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_auto_loop_video.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_skeletons.dart';
import '../../widgets/feed_post_card.dart';
import '../../widgets/feed_post_full_screen.dart';
import '../create/reel_story_studio_screen.dart';
import '../messages/chat_screen.dart';
import '../../models/photo_lab_item.dart';
import '../../models/song_track.dart';
import '../../services/photo_lab_service.dart';
import '../../services/song_lab_service.dart';
import '../music/song_lab_screen.dart';
import '../photo_lab/photo_lab_screen.dart';
import '../reels/reels_screen.dart';
import '../search/search_screen.dart';
import 'edit_profile_screen.dart';

class ProfileScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final EnnvoUser? targetUser;
  final VoidCallback? onOpenSettings;
  final ValueChanged<EnnvoUser>? onUserUpdated;
  final ValueChanged<EnnvoUser>? onAccountSwitched;
  final VoidCallback? onAddAccountRequested;

  const ProfileScreen({
    super.key,
    required this.currentUser,
    this.targetUser,
    this.onOpenSettings,
    this.onUserUpdated,
    this.onAccountSwitched,
    this.onAddAccountRequested,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  late EnnvoUser _profile;
  List<ReelPost> _posts = [];
  List<ReelPost> _reposts = [];
  List<ReelPost> _savedPosts = [];
  List<EnnvoSongItem> _savedSongs = [];
  List<EnnvoStickerItem> _savedStickers = [];
  List<EnnvoSongTrack> _userSongs = const [];
  List<PhotoLabItem> _userPhotoLab = const [];
  List<PhotoLabItem> _savedPhotoLab = const [];
  List<EnnvoDraftItem> _drafts = const [];
  List<ProfileViewerEntry> _profileViewers = const [];

  bool _loading = true;
  bool _following = false;
  bool _followsMe = false;
  int _tab = 1; // Default Reels (1); 0: Feed, 1: Reels, 2: Reposts, 3: Saved, 4: Private, 5: Drafts, 6: Songs, 7: Photo Lab
  String _savedFilter = 'all'; // 'all' | 'reels' | 'posts' | 'songs' | 'stickers'
  int _visibleFeedCount = 12;

  bool get _isOwn => _profile.uid == widget.currentUser.uid;

  @override
  void initState() {
    super.initState();
    _profile = widget.targetUser ?? widget.currentUser;
    DraftsService.instance.version.addListener(_refreshLocalSaved);
    SavedSongsService.instance.version.addListener(_refreshLocalSaved);
    PhotoLabService.instance.savedVersion.addListener(_refreshLocalSaved);
    _load();
  }

  bool _handleInnerScroll(ScrollNotification notification) {
    if (notification.metrics.pixels >= notification.metrics.maxScrollExtent - 340) {
      if (_visibleFeedCount < _posts.length) {
        setState(() => _visibleFeedCount += 10);
      }
    }
    return false;
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    DraftsService.instance.version.removeListener(_refreshLocalSaved);
    SavedSongsService.instance.version.removeListener(_refreshLocalSaved);
    PhotoLabService.instance.savedVersion.removeListener(_refreshLocalSaved);
    super.dispose();
  }

  Future<void> _refreshLocalSaved() async {
    if (!_isOwn) return;
    await PhotoLabService.instance.ensureLocalLoaded();
    final results = await Future.wait([
      DraftsService.instance.loadDrafts(),
      SavedSongsService.instance.getSavedSongs(),
      EnnvoStickerService.instance.getSavedStickers(widget.currentUser.uid),
    ]);
    if (!mounted) return;
    setState(() {
      _drafts = results[0] as List<EnnvoDraftItem>;
      _savedSongs = results[1] as List<EnnvoSongItem>;
      _savedStickers = results[2] as List<EnnvoStickerItem>;
      _savedPhotoLab = List<PhotoLabItem>.from(PhotoLabService.instance.savedItems.value);
    });
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = widget.targetUser ?? widget.currentUser;
    if (incoming.uid != _profile.uid) {
      _profile = incoming;
      _posts = [];
      _reposts = [];
      _userSongs = const [];
      _userPhotoLab = const [];
      _savedPosts = [];
      _profileViewers = [];
      _following = false;
      _followsMe = false;
      _loading = true;
      _tab = 1;
      _visibleFeedCount = 12;
      _load();
    } else if (incoming.name != _profile.name ||
        incoming.username != _profile.username ||
        incoming.avatar != _profile.avatar ||
        incoming.banner != _profile.banner ||
        incoming.bio != _profile.bio ||
        incoming.link != _profile.link ||
        incoming.location != _profile.location ||
        incoming.isPrivate != _profile.isPrivate ||
        incoming.isDeactivated != _profile.isDeactivated ||
        incoming.highlights.length != _profile.highlights.length) {
      _profile = incoming;
      _load();
    }
  }

  Future<void> _load() async {
    // 1. Instant local cache hydration before remote fetches
    final cachedProfile = await UserService.instance.loadCachedUser(_profile.uid);
    final cachedPosts = await UserService.instance.loadCachedUserPosts(_profile.uid);
    final cachedReposts = await UserService.instance.loadCachedUserReposts(_profile.uid);
    final cachedSaved = _isOwn
        ? await UserService.instance.loadCachedSavedPosts(_profile.uid)
        : const <ReelPost>[];

    if (mounted &&
        (cachedProfile != null ||
            cachedPosts.isNotEmpty ||
            cachedReposts.isNotEmpty ||
            cachedSaved.isNotEmpty)) {
      setState(() {
        if (cachedProfile != null) _profile = cachedProfile;
        if (cachedPosts.isNotEmpty) _posts = cachedPosts;
        if (cachedReposts.isNotEmpty) _reposts = cachedReposts;
        if (cachedSaved.isNotEmpty) _savedPosts = cachedSaved;
        _loading = false;
      });
    }
    if (_isOwn) {
      unawaited(_refreshLocalSaved());
    }

    if (!_isOwn) {
      unawaited(
        UserService.instance.recordProfileView(
          profileUid: _profile.uid,
          viewer: widget.currentUser,
        ),
      );
    }

    unawaited(
      SongLabService.instance.fetchUserSongs(_profile.uid).then((songs) {
        if (mounted) setState(() => _userSongs = songs);
      }),
    );
    unawaited(
      PhotoLabService.instance.fetchUserUploadsByUid(_profile.uid).then((pl) {
        if (mounted) setState(() => _userPhotoLab = pl);
      }),
    );
    if (_isOwn) {
      unawaited(PhotoLabService.instance.syncSavedFromCloud(_profile.uid));
    }
    final coreResults = await Future.wait([
      UserService.instance.fetchUser(_profile.uid),
      UserService.instance.fetchUserPosts(_profile.uid),
      UserService.instance.fetchUserReposts(_profile.uid),
    ]);
    final freshProfile = coreResults[0] as EnnvoUser?;
    final posts = coreResults[1] as List<ReelPost>;
    final reposts = coreResults[2] as List<ReelPost>;

    List<ReelPost> savedPosts = const [];
    List<EnnvoDraftItem> drafts = const [];
    List<EnnvoSongItem> savedSongs = const [];
    List<EnnvoStickerItem> savedStickers = const [];
    List<ProfileViewerEntry> viewers = const [];

    if (_isOwn) {
      final res = await Future.wait([
        UserService.instance.fetchSavedPosts(_profile.uid),
        DraftsService.instance.loadDrafts(),
        SavedSongsService.instance.getSavedSongs(),
        EnnvoStickerService.instance.getSavedStickers(_profile.uid),
        UserService.instance.fetchProfileViewers(_profile.uid),
      ]);
      savedPosts = res[0] as List<ReelPost>;
      drafts = res[1] as List<EnnvoDraftItem>;
      savedSongs = res[2] as List<EnnvoSongItem>;
      savedStickers = res[3] as List<EnnvoStickerItem>;
      viewers = res[4] as List<ProfileViewerEntry>;
    }

    bool isFollowing = false;
    bool followsMe = false;
    if (!_isOwn) {
      final followRes = await Future.wait([
        ReelsService.instance.fetchReelUserState(
          reelId: posts.isNotEmpty ? posts.first.id : '',
          authorId: _profile.uid,
          userId: widget.currentUser.uid,
        ),
        UserService.instance.isFollowedByUser(
          myUid: widget.currentUser.uid,
          targetUid: _profile.uid,
        ),
      ]);
      isFollowing = (followRes[0] as dynamic).following as bool;
      followsMe = followRes[1] as bool;
    }

    if (!mounted) return;
    setState(() {
      if (freshProfile != null) _profile = freshProfile;
      _posts = posts;
      _reposts = reposts;
      _savedPosts = savedPosts;
      _drafts = drafts;
      _savedSongs = savedSongs;
      _savedStickers = savedStickers;
      _profileViewers = viewers;
      _following = isFollowing;
      _followsMe = followsMe;
      _loading = false;
    });
  }

  Future<void> _openAccountSwitcherSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    var accounts = await AccountSwitcherService.instance.loadSavedAccounts();
    if (accounts.every((e) => e.user.uid != widget.currentUser.uid)) {
      await AccountSwitcherService.instance.registerUser(widget.currentUser);
      accounts = await AccountSwitcherService.instance.loadSavedAccounts();
    }
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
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
                  Expanded(
                    child: Text(
                      'Switch Account',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg),
                    ),
                  ),
                  Text(
                    'Hold account to manage',
                    style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: accounts.length,
                  itemBuilder: (_, idx) {
                    final entry = accounts[idx];
                    final user = entry.user;
                    final isCurrent = user.uid == widget.currentUser.uid;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      leading: EnnvoAvatar(
                        imageUrl: user.avatar,
                        fallbackName: user.name,
                        radius: 22,
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              user.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                            ),
                          ),
                          if (user.isVerified || user.isCeo || user.isCreator) ...[
                            const SizedBox(width: 4),
                            EnnvoUserBadges(
                              isVerified: user.isVerified,
                              isCeo: user.isCeo,
                              isCreator: user.isCreator,
                              size: 14,
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text('@${user.username}', style: TextStyle(fontSize: 12.5, color: muted)),
                      trailing: isCurrent
                          ? const Icon(Icons.check_circle_rounded, color: EnnvoColors.primaryBlue, size: 22)
                          : Icon(Icons.chevron_right_rounded, color: muted, size: 20),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        if (isCurrent) return;
                        final switched = await AuthService.instance.switchAccount(user);
                        widget.onAccountSwitched?.call(switched);
                      },
                      onLongPress: () {
                        Navigator.of(ctx).pop();
                        _openAccountManagerSheet(targetUser: user);
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  widget.onAddAccountRequested?.call();
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: EnnvoColors.primaryBlue,
                  side: BorderSide(color: EnnvoColors.primaryBlue.withValues(alpha: 0.45)),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 19),
                label: const Text('Add Another Account', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openAccountManagerSheet({required EnnvoUser targetUser}) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;
    var accounts = await AccountSwitcherService.instance.loadSavedAccounts();
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMgrState) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Account Manager',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg),
                ),
                const SizedBox(height: 2),
                Text(
                  'All Accounts (${accounts.length})',
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: accounts.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: divider),
                    itemBuilder: (_, idx) {
                      final entry = accounts[idx];
                      final user = entry.user;
                      final isCurrent = user.uid == widget.currentUser.uid;
                      final isSelected = user.uid == targetUser.uid;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        leading: EnnvoAvatar(
                          imageUrl: user.avatar,
                          fallbackName: user.name,
                          radius: 20,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                user.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                              ),
                            ),
                            if (isCurrent) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Active',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: EnnvoColors.primaryBlue,
                                  ),
                                ),
                              ),
                            ] else if (isSelected) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: muted.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Selected',
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: muted),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text('@${user.username}', style: TextStyle(fontSize: 12, color: muted)),
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          if (isCurrent) return;
                          final switched = await AuthService.instance.switchAccount(user);
                          widget.onAccountSwitched?.call(switched);
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: divider),
                if (widget.onOpenSettings != null)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const EnnvoSettingsIcon(size: 20, color: EnnvoColors.primaryBlue),
                    title: Text('Settings & Privacy', style: TextStyle(fontWeight: FontWeight.w600, color: fg)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      widget.onOpenSettings?.call();
                    },
                  ),
                if (targetUser.uid != widget.currentUser.uid)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const Icon(Icons.person_remove_outlined, color: EnnvoColors.danger),
                    title: Text(
                      'Remove @${targetUser.username} from device',
                      style: const TextStyle(fontWeight: FontWeight.w600, color: EnnvoColors.danger),
                    ),
                    onTap: () async {
                      await AccountSwitcherService.instance.removeAccount(targetUser.uid);
                      accounts = await AccountSwitcherService.instance.loadSavedAccounts();
                      if (!ctx.mounted) return;
                      Navigator.of(ctx).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Removed @${targetUser.username} from this device'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  )
                else
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: Icon(Icons.info_outline_rounded, color: muted),
                    title: Text(
                      'Switch to another account first to remove @${targetUser.username}',
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openProfileViewersSheet() async {
    final viewers = _profileViewers.isNotEmpty
        ? _profileViewers
        : await UserService.instance.fetchProfileViewers(_profile.uid);
    if (!mounted) return;
    setState(() => _profileViewers = viewers);

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ProfileViewersScreen(
          profileUid: _profile.uid,
          initialViewers: viewers,
          onOpenProfile: _openUserProfile,
        ),
      ),
    );
  }

  void _openHashtagSearch(String tag) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          currentUser: widget.currentUser,
          onOpenProfile: _openUserProfile,
          initialQuery: tag.replaceFirst('#', ''),
        ),
      ),
    );
  }

  Future<void> _openEditProfile() async {
    final updated = await Navigator.of(context).push<EnnvoUser>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(currentUser: _profile),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _profile = updated);
      widget.onUserUpdated?.call(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile updated'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(milliseconds: 1200),
        ),
      );
    }
  }

  void _openUserProfile(EnnvoUser target) {
    if (target.uid == _profile.uid) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          currentUser: widget.currentUser,
          targetUser: target,
        ),
      ),
    );
  }

  Future<void> _openReelsViewer(List<ReelPost> reels, int index) async {
    if (reels.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReelsScreen(
          currentUser: widget.currentUser,
          initialReels: reels,
          initialIndex: index,
          showBackButton: true,
          onOpenProfile: _openUserProfile,
        ),
      ),
    );
    if (mounted) {
      unawaited(_load());
    }
  }

  Future<void> _setPostPrivacy(ReelPost post, String privacy) async {
    await UserService.instance.updatePostPrivacy(postId: post.id, privacy: privacy);
    if (!mounted) return;
    setState(() {
      _posts = _posts
          .map((p) => p.id == post.id ? p.copyWith(privacy: privacy) : p)
          .toList();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(privacy == 'private' ? 'Moved to Private tab' : 'Published to Public profile'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  Future<void> _deleteOwnItem(ReelPost post) async {
    await FeedService.instance.deletePost(postId: post.id, user: widget.currentUser);
    if (!mounted) return;
    setState(() => _posts.removeWhere((p) => p.id == post.id));
  }

  void _showOwnReelOptions(ReelPost reel) {
    if (!_isOwn) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isPrivate = reel.privacy == 'private';
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            ListTile(
              leading: Icon(
                isPrivate ? Icons.public_rounded : Icons.lock_outline_rounded,
                color: EnnvoColors.primaryBlue,
              ),
              title: Text(isPrivate ? 'Make Public' : 'Move to Private'),
              onTap: () {
                Navigator.of(ctx).pop();
                _setPostPrivacy(reel, isPrivate ? 'public' : 'private');
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger),
              title: const Text('Delete Reel', style: TextStyle(color: EnnvoColors.danger)),
              onTap: () {
                Navigator.of(ctx).pop();
                _deleteOwnItem(reel);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _openHighlightViewer(int initialIndex) {
    if (_profile.highlights.isEmpty) return;
    final ctrl = PageController(initialPage: initialIndex);
    var current = initialIndex;
    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                PageView.builder(
                  controller: ctrl,
                  itemCount: _profile.highlights.length,
                  onPageChanged: (i) => setDlgState(() => current = i),
                  itemBuilder: (_, idx) => Center(
                    child: InteractiveViewer(
                      child: EnnvoMediaImage(
                        source: _profile.highlights[idx],
                        fit: BoxFit.contain,
                        memCacheWidth: 1800,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 16,
                  right: 16,
                  child: Row(
                    children: [
                      EnnvoAvatar(
                        imageUrl: _profile.avatar,
                        fallbackName: _profile.name,
                        radius: 17,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${_profile.name} · Highlight ${current + 1}/${_profile.highlights.length}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openAvatarLightbox() {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.94),
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.of(ctx).pop(),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Center(
                child: ClipOval(
                  child: SizedBox(
                    width: 280,
                    height: 280,
                    child: EnnvoMediaImage(
                      source: _profile.avatar,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: MediaQuery.of(ctx).padding.top + 12,
                right: 16,
                child: IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleFollow() {
    final prev = _following;
    setState(() {
      _following = !prev;
      _profile = _profile.copyWith(
        followersCount: prev
            ? (_profile.followersCount > 0 ? _profile.followersCount - 1 : 0)
            : _profile.followersCount + 1,
      );
    });
    ReelsService.instance.toggleFollow(
      currentUser: widget.currentUser,
      targetUserId: _profile.uid,
      targetName: _profile.name,
      targetAvatar: _profile.avatar,
      currentlyFollowing: prev,
    );
  }

  Future<void> _openMessage() async {
    final meLive = UserService.instance.liveUsers.value[widget.currentUser.uid] ?? widget.currentUser;
    final targetLive = UserService.instance.liveUsers.value[_profile.uid] ?? _profile;
    if (isUserBlockedBetween(meLive, targetLive) || targetLive.isDeactivated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Messaging is unavailable for this account'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    if (!canMessageWithPolicy(
      sender: meLive,
      recipient: targetLive,
      recipientMessagePolicy: targetLive.whoCanMessage,
      senderFollowsRecipient: _following,
      recipientFollowsSender: _followsMe,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This account restricts who can message them'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    final conv = await ChatService.instance.getOrCreateDirectConversation(
      currentUser: meLive,
      otherUser: targetLive,
    );
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUser: meLive,
          conversation: conv,
        ),
      ),
    );
  }

  Future<void> _removeRepost(ReelPost item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Repost?'),
        content: const Text('Remove this item from your reposts?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove', style: TextStyle(color: EnnvoColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _reposts.removeWhere((r) => r.id == item.id));
    await ReelsService.instance.toggleRepost(
      postId: item.id,
      user: widget.currentUser,
      currentlyReposted: true,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Repost removed'), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _openFollowList({required bool followers}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FollowConnectionsScreen(
          profile: UserService.instance.resolveLiveUser(_profile.uid, fallback: _profile) ?? _profile,
          currentUser: widget.currentUser,
          initialTab: followers ? 0 : 1,
          onOpenProfile: _openUserProfile,
        ),
      ),
    );
  }

  void _openOtherUserMenu() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final meLive = UserService.instance.liveUsers.value[widget.currentUser.uid] ?? widget.currentUser;
    final alreadyBlocked = meLive.blockedUserIds.contains(_profile.uid);
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(
                alreadyBlocked ? Icons.lock_open_rounded : Icons.block_rounded,
                color: alreadyBlocked ? EnnvoColors.primaryBlue : EnnvoColors.danger,
              ),
              title: Text(
                alreadyBlocked ? 'Unblock @${_profile.username}' : 'Block @${_profile.username}',
                style: TextStyle(color: alreadyBlocked ? EnnvoColors.primaryBlue : EnnvoColors.danger),
              ),
              onTap: () async {
                Navigator.of(ctx).pop();
                try {
                  if (alreadyBlocked) {
                    await UserService.instance.unblockUser(
                      myUid: meLive.uid,
                      targetUid: _profile.uid,
                    );
                    final nextUser = meLive.copyWith(
                      blockedUserIds: meLive.blockedUserIds.where((id) => id != _profile.uid).toList(),
                    );
                    await AuthService.instance.saveCachedUser(nextUser);
                    widget.onUserUpdated?.call(nextUser);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Unblocked @${_profile.username}'), behavior: SnackBarBehavior.floating),
                      );
                    }
                  } else {
                    await UserService.instance.blockUser(
                      myUid: meLive.uid,
                      targetUid: _profile.uid,
                    );
                    final nextUser = meLive.copyWith(
                      blockedUserIds: {...meLive.blockedUserIds, _profile.uid}.toList(),
                    );
                    await AuthService.instance.saveCachedUser(nextUser);
                    widget.onUserUpdated?.call(nextUser);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Blocked @${_profile.username}'), behavior: SnackBarBehavior.floating),
                      );
                    }
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          formatFriendlyFirestoreError(
                            e,
                            fallback: alreadyBlocked
                                ? 'Could not unblock user. Please try again.'
                                : 'Could not block user. Please try again.',
                          ),
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.flag_outlined, color: EnnvoColors.danger),
              title: const Text('Report User', style: TextStyle(color: EnnvoColors.danger)),
              onTap: () async {
                Navigator.of(ctx).pop();
                await ChatService.instance.reportUser(
                  reporterUid: widget.currentUser.uid,
                  reportedUid: _profile.uid,
                  reason: 'Profile report',
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Report submitted'), behavior: SnackBarBehavior.floating),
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    final publicFeedPosts = _posts.where((p) => p.type != 'reel' && p.privacy != 'private').toList();
    final publicReelPosts = _posts.where((p) => p.type == 'reel' && p.privacy != 'private').toList();
    final privatePosts = _posts.where((p) => p.privacy == 'private').toList();
    final showFeedTab = publicFeedPosts.isNotEmpty;
    final showSongsTab = _userSongs.isNotEmpty;
    final showPhotoLabTab = _userPhotoLab.isNotEmpty;
    final showRepostsTab = _reposts.isNotEmpty;
    final showPrivateTab = _isOwn && privatePosts.isNotEmpty;
    final showDraftsTab = _isOwn && _drafts.isNotEmpty;
    var activeTab = _tab;
    if (activeTab == 0 && !showFeedTab) activeTab = 1;
    if (activeTab == 6 && !showSongsTab) activeTab = 1;
    if (activeTab == 7 && !showPhotoLabTab) activeTab = 1;
    if (activeTab == 2 && !showRepostsTab) activeTab = 1;
    if (activeTab == 4 && !showPrivateTab) activeTab = 1;
    if (activeTab == 5 && !showDraftsTab) activeTab = 1;
    final topPad = MediaQuery.of(context).padding.top;
    final totalLikes = computeProfileTotalLikes(_posts);

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final liveProfile = liveMap[_profile.uid] ?? _profile;
        final meLive = liveMap[widget.currentUser.uid] ?? widget.currentUser;
        final iBlockedTarget = !_isOwn && meLive.blockedUserIds.contains(liveProfile.uid);
        final isBlocked = !_isOwn && isUserBlockedBetween(meLive, liveProfile);
        final isDeactivated = !_isOwn && liveProfile.isDeactivated;
        final canViewProfile = _isOwn ||
            (!isBlocked &&
                !isDeactivated &&
                canViewPrivateAccount(
                  viewer: meLive,
                  target: liveProfile,
                  isFollowing: _following,
                ));
        final followBtnLabel = resolveProfileRelationshipLabel(
          isFollowing: _following,
          followsMe: _followsMe,
        );

        final hasBanner = liveProfile.banner.trim().isNotEmpty;
        final bannerHeight = hasBanner ? (136 + topPad * 0.44) : (topPad + 54);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
          child: Scaffold(
            backgroundColor: bg,
            body: Stack(
              children: [
                // Scrollable body: Banner scrolls UP cleanly with content when scrolling up;
                // when dragging DOWN to refresh, banner stays pinned at top while content pulls down.
                RefreshIndicator(
                  edgeOffset: bannerHeight * 0.65,
                  notificationPredicate: (n) => n.depth <= 1,
                  color: EnnvoColors.primaryBlue,
                  onRefresh: _load,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleInnerScroll,
                    child: NestedScrollView(
                      controller: _scrollCtrl,
                      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                      headerSliverBuilder: (_, __) => [
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: bannerHeight,
                            width: double.infinity,
                            child: ColoredBox(
                              color: bg,
                              child: ClipRect(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (liveProfile.banner.isNotEmpty)
                                      Positioned(
                                        top: 0,
                                        left: 0,
                                        right: 0,
                                        bottom: 2,
                                        child: isEnnvoVideoMediaUrl(liveProfile.banner)
                                            ? EnnvoAutoLoopVideo(
                                                url: liveProfile.banner,
                                                fit: BoxFit.cover,
                                              )
                                            : EnnvoMediaImage(
                                                source: liveProfile.banner,
                                                fit: BoxFit.cover,
                                              ),
                                      ),
                                    if (liveProfile.banner.isNotEmpty)
                                      Positioned.fill(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              stops: const [0.0, 0.32, 0.64, 0.84, 0.93, 1.0],
                                              colors: [
                                                Colors.black.withValues(alpha: isDark ? 0.22 : 0.06),
                                                Colors.transparent,
                                                bg.withValues(alpha: isDark ? 0.42 : 0.50),
                                                bg.withValues(alpha: isDark ? 0.88 : 0.92),
                                                bg,
                                                bg,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    // Opaque bottom feather strip hides any subpixel video surface seam
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      height: 10,
                                      child: ColoredBox(color: bg),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 2, 18, 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                  // Tight Top Identity: Large Bold Name + @username + Count-Above-Label Stats (Left) + Crisp Avatar (Right)
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            GestureDetector(
                                              onTap: _isOwn ? _openAccountSwitcherSheet : null,
                                              behavior: HitTestBehavior.opaque,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      liveProfile.name,
                                                      style: TextStyle(
                                                        fontSize: 23.5,
                                                        fontWeight: FontWeight.w800,
                                                        color: fg,
                                                        letterSpacing: -0.35,
                                                        height: 1.15,
                                                      ),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  if (liveProfile.isVerified ||
                                                      liveProfile.isCeo ||
                                                      liveProfile.isCreator) ...[
                                                    const SizedBox(width: 6),
                                                    EnnvoUserBadges(
                                                      isVerified: liveProfile.isVerified,
                                                      isCeo: liveProfile.isCeo,
                                                      isCreator: liveProfile.isCreator,
                                                      size: 19,
                                                    ),
                                                  ],
                                                  if (_isOwn) ...[
                                                    const SizedBox(width: 3),
                                                    Icon(
                                                      Icons.keyboard_arrow_down_rounded,
                                                      size: 20,
                                                      color: muted,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              '@${liveProfile.username}',
                                              style: TextStyle(fontSize: 13, color: muted),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                GestureDetector(
                                                  onTap: () => _openFollowList(followers: false),
                                                  behavior: HitTestBehavior.opaque,
                                                  child: _CompactProfileStat(
                                                    value: formatCompactCount(liveProfile.followingCount),
                                                    label: 'Following',
                                                    fg: fg,
                                                    muted: muted,
                                                  ),
                                                ),
                                                const SizedBox(width: 20),
                                                GestureDetector(
                                                  onTap: () => _openFollowList(followers: true),
                                                  behavior: HitTestBehavior.opaque,
                                                  child: _CompactProfileStat(
                                                    value: formatCompactCount(liveProfile.followersCount),
                                                    label: 'Follower',
                                                    fg: fg,
                                                    muted: muted,
                                                  ),
                                                ),
                                                const SizedBox(width: 20),
                                                _CompactProfileStat(
                                                  value: formatCompactCount(totalLikes),
                                                  label: 'Like',
                                                  fg: fg,
                                                  muted: muted,
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      GestureDetector(
                                        onTap: _openAvatarLightbox,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.10),
                                                blurRadius: 14,
                                                spreadRadius: 1,
                                              ),
                                            ],
                                          ),
                                          child: EnnvoAvatar(
                                            imageUrl: liveProfile.avatar,
                                            fallbackName: liveProfile.name,
                                            radius: 52,
                                            ringColor: bg,
                                            ringWidth: 3.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),

                                  // Action Buttons placed ABOVE Bio, Location, Link & Highlights
                                  Row(
                                    children: [
                                      if (_isOwn) ...[
                                        Expanded(
                                          child: ElevatedButton(
                                            onPressed: _openEditProfile,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: isDark
                                                  ? Colors.white.withValues(alpha: 0.09)
                                                  : const Color(0xFFF1F5F9),
                                              foregroundColor: fg,
                                              elevation: 0,
                                              shape: const StadiumBorder(),
                                              padding: const EdgeInsets.symmetric(vertical: 10),
                                            ),
                                            child: const Text(
                                              'Edit Profile',
                                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: () {
                                              SharePlus.instance.share(
                                                ShareParams(
                                                  text: 'Check out @${liveProfile.username} on Ennvo: https://ennvo.vercel.app/@${liveProfile.username}',
                                                ),
                                              );
                                            },
                                            style: OutlinedButton.styleFrom(
                                              side: BorderSide(color: divider),
                                              shape: const StadiumBorder(),
                                              padding: const EdgeInsets.symmetric(vertical: 10),
                                            ),
                                            child: Text(
                                              'Share',
                                              style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ),
                                      ] else ...[
                                        Expanded(
                                          child: ElevatedButton(
                                            onPressed: _toggleFollow,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: _following
                                                  ? (isDark ? Colors.white10 : const Color(0xFFF1F5F9))
                                                  : EnnvoColors.primaryBlue,
                                              foregroundColor: _following ? fg : Colors.white,
                                              elevation: 0,
                                              shape: const StadiumBorder(),
                                              padding: const EdgeInsets.symmetric(vertical: 10),
                                            ),
                                            child: Text(
                                              followBtnLabel,
                                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: _openMessage,
                                            style: OutlinedButton.styleFrom(
                                              side: BorderSide(color: divider),
                                              shape: const StadiumBorder(),
                                              padding: const EdgeInsets.symmetric(vertical: 10),
                                            ),
                                            child: Text(
                                              'Message',
                                              style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        GestureDetector(
                                          onTap: () {
                                            SharePlus.instance.share(
                                              ShareParams(
                                                text: 'Check out @${liveProfile.username} on Ennvo: https://ennvo.vercel.app/@${liveProfile.username}',
                                              ),
                                            );
                                          },
                                          child: Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(color: divider),
                                            ),
                                            child: Icon(Icons.ios_share_rounded, size: 17, color: fg),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),

                                  if (liveProfile.bio.trim().isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      liveProfile.bio,
                                      style: TextStyle(fontSize: 13.5, color: fg, height: 1.32),
                                    ),
                                  ],

                                  if (liveProfile.location.trim().isNotEmpty ||
                                      liveProfile.link.trim().isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Wrap(
                                      spacing: 12,
                                      runSpacing: 4,
                                      children: [
                                        if (liveProfile.location.trim().isNotEmpty)
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.location_on_outlined,
                                                size: 14,
                                                color: EnnvoColors.primaryBlue,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                liveProfile.location,
                                                style: TextStyle(fontSize: 12.2, color: muted),
                                              ),
                                            ],
                                          ),
                                        if (liveProfile.link.trim().isNotEmpty)
                                          GestureDetector(
                                            onTap: () {
                                              Clipboard.setData(ClipboardData(text: liveProfile.link));
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(
                                                  content: Text('Profile link copied'),
                                                  behavior: SnackBarBehavior.floating,
                                                  duration: Duration(milliseconds: 1100),
                                                ),
                                              );
                                            },
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons.link_rounded,
                                                  size: 14,
                                                  color: EnnvoColors.primaryBlue,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  liveProfile.link.replaceFirst(RegExp(r'^https?://'), ''),
                                                  style: const TextStyle(
                                                    fontSize: 12.2,
                                                    color: EnnvoColors.primaryBlue,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],

                                  if (canViewProfile) ...[
                                    if (liveProfile.highlights.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      SizedBox(
                                        height: 62,
                                        child: ListView.separated(
                                          scrollDirection: Axis.horizontal,
                                          itemCount: liveProfile.highlights.length,
                                          separatorBuilder: (_, __) => const SizedBox(width: 10),
                                          itemBuilder: (_, idx) => GestureDetector(
                                            onTap: () => _openHighlightViewer(idx),
                                            child: Container(
                                              width: 60,
                                              height: 60,
                                              padding: const EdgeInsets.all(2.2),
                                              decoration: const BoxDecoration(
                                                shape: BoxShape.circle,
                                                gradient: LinearGradient(
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                  colors: [EnnvoColors.primaryBlue, EnnvoColors.skyAccent],
                                                ),
                                              ),
                                              child: Container(
                                                padding: const EdgeInsets.all(2),
                                                decoration: BoxDecoration(
                                                  color: bg,
                                                  shape: BoxShape.circle,
                                                ),
                                                child: ClipOval(
                                                  child: EnnvoMediaImage(
                                                    source: liveProfile.highlights[idx],
                                                    fit: BoxFit.cover,
                                                    memCacheWidth: 320,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],

                                    const SizedBox(height: 10),

                                    // Clean Scrollable Profile Tabs: Feed | Reels | Songs | Photo Lab | Reposts | Saved? | Private? | Drafts?
                                    SizedBox(
                                      height: 72,
                                      width: double.infinity,
                                      child: Center(
                                        child: SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          physics: const BouncingScrollPhysics(),
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                          SizedBox(
                                            width: 68,
                                            child: _ProfileTabButton(
                                              icon: Icons.smart_display_outlined,
                                              label: 'Reels',
                                              active: activeTab == 1,
                                              isDark: isDark,
                                              fg: fg,
                                              muted: muted,
                                              onTap: () => setState(() => _tab = 1),
                                            ),
                                          ),
                                          if (showFeedTab)
                                            SizedBox(
                                              width: 68,
                                              child: _ProfileTabButton(
                                                icon: Icons.grid_view_rounded,
                                                label: 'Feed',
                                                active: activeTab == 0,
                                                isDark: isDark,
                                                fg: fg,
                                                muted: muted,
                                                onTap: () => setState(() => _tab = 0),
                                              ),
                                            ),
                                          if (showSongsTab)
                                            SizedBox(
                                              width: 68,
                                              child: _ProfileTabButton(
                                                icon: Icons.music_note_rounded,
                                                label: 'Songs',
                                                active: activeTab == 6,
                                                isDark: isDark,
                                                fg: fg,
                                                muted: muted,
                                                onTap: () => setState(() => _tab = 6),
                                              ),
                                            ),
                                          if (showPhotoLabTab)
                                            SizedBox(
                                              width: 78,
                                              child: _ProfileTabButton(
                                                icon: Icons.auto_awesome_mosaic_outlined,
                                                label: 'Photo Lab',
                                                active: activeTab == 7,
                                                isDark: isDark,
                                                fg: fg,
                                                muted: muted,
                                                onTap: () => setState(() => _tab = 7),
                                              ),
                                            ),
                                          if (showRepostsTab)
                                            SizedBox(
                                              width: 72,
                                              child: _ProfileTabButton(
                                                icon: Icons.repeat_rounded,
                                                label: 'Reposts',
                                                active: activeTab == 2,
                                                isDark: isDark,
                                                fg: fg,
                                                muted: muted,
                                                onTap: () => setState(() => _tab = 2),
                                              ),
                                            ),
                                          if (_isOwn)
                                            SizedBox(
                                              width: 68,
                                              child: _ProfileTabButton(
                                                icon: Icons.bookmark_outline_rounded,
                                                label: 'Saved',
                                                active: activeTab == 3,
                                                isDark: isDark,
                                                fg: fg,
                                                muted: muted,
                                                onTap: () => setState(() => _tab = 3),
                                              ),
                                            ),
                                          if (showPrivateTab)
                                            SizedBox(
                                              width: 68,
                                              child: _ProfileTabButton(
                                                icon: Icons.lock_outline_rounded,
                                                label: 'Private',
                                                active: activeTab == 4,
                                                isDark: isDark,
                                                fg: fg,
                                                muted: muted,
                                                onTap: () => setState(() => _tab = 4),
                                              ),
                                            ),
                                          if (showDraftsTab)
                                            SizedBox(
                                              width: 68,
                                              child: _ProfileTabButton(
                                                icon: Icons.edit_note_rounded,
                                                label: 'Drafts',
                                                active: activeTab == 5,
                                                isDark: isDark,
                                                fg: fg,
                                                muted: muted,
                                                onTap: () => setState(() => _tab = 5),
                                              ),
                                            ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                        body: CustomScrollView(
                          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                          slivers: [
                            if (_loading)
                              const SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsets.only(top: 12),
                                  child: EnnvoFeedSkeletonList(count: 2),
                                ),
                              )
                            else if (isDeactivated)
                              _EmptySliver(
                                icon: Icons.pause_circle_outline_rounded,
                                message: 'This account is currently deactivated',
                                muted: muted,
                              )
                            else if (isBlocked)
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(28),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.block_rounded, size: 40, color: muted.withValues(alpha: 0.45)),
                                        const SizedBox(height: 10),
                                        Text(
                                          iBlockedTarget
                                              ? 'You blocked @${liveProfile.username}'
                                              : 'Profile unavailable',
                                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg),
                                        ),
                                        if (iBlockedTarget) ...[
                                          const SizedBox(height: 12),
                                          OutlinedButton(
                                            onPressed: () async {
                                              await UserService.instance.unblockUser(
                                                myUid: meLive.uid,
                                                targetUid: liveProfile.uid,
                                              );
                                              final nextUser = meLive.copyWith(
                                                blockedUserIds: meLive.blockedUserIds
                                                    .where((id) => id != liveProfile.uid)
                                                    .toList(),
                                              );
                                              await AuthService.instance.saveCachedUser(nextUser);
                                              widget.onUserUpdated?.call(nextUser);
                                            },
                                            style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                                            child: const Text('Unblock'),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              )
                            else if (!canViewProfile)
                              _EmptySliver(
                                icon: Icons.lock_outline_rounded,
                                message: 'This Account is Private\nFollow @${liveProfile.username} to see their posts and reels',
                                muted: muted,
                              )
                            else ..._buildActiveTabSlivers(
                              activeTab: activeTab,
                              isDark: isDark,
                              fg: fg,
                              muted: muted,
                              divider: divider,
                              publicFeedPosts: publicFeedPosts,
                              publicReelPosts: publicReelPosts,
                              privatePosts: privatePosts,
                            ),
                          ],
                      ),
                    ),
                  ),
                ),
                // Clean floating top action bar (back, profile views, settings / menu)
                Positioned(
                  top: topPad + 8,
                  left: 14,
                  right: 14,
                  child: Row(
                    children: [
                      if (widget.targetUser != null)
                        _GlassCircleBtn(
                          onTap: () => Navigator.of(context).pop(),
                          child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                        ),
                      const Spacer(),
                      if (_isOwn) ...[
                        GestureDetector(
                          onTap: _openProfileViewersSheet,
                          child: Container(
                            height: 38,
                            padding: EdgeInsets.symmetric(
                              horizontal: _profileViewers.isNotEmpty ? 9 : 0,
                            ),
                            constraints: const BoxConstraints(minWidth: 38),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.visibility_outlined,
                                  color: Colors.white,
                                  size: 18,
                                ),
                                if (_profileViewers.isNotEmpty) ...[
                                  const SizedBox(width: 6),
                                  EnnvoAvatar(
                                    imageUrl: _profileViewers.first.avatar,
                                    fallbackName: _profileViewers.first.name,
                                    radius: 12,
                                    ringColor: Colors.white.withValues(alpha: 0.85),
                                    ringWidth: 1.4,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (widget.onOpenSettings != null) const SizedBox(width: 8),
                      ],
                      if (_isOwn && widget.onOpenSettings != null)
                        _GlassCircleBtn(
                          onTap: widget.onOpenSettings!,
                          child: const EnnvoSettingsIcon(size: 19, color: Colors.white),
                        )
                      else if (!_isOwn)
                        _GlassCircleBtn(
                          onTap: _openOtherUserMenu,
                          child: const Icon(Icons.more_horiz_rounded, color: Colors.white, size: 20),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildActiveTabSlivers({
    required int activeTab,
    required bool isDark,
    required Color fg,
    required Color muted,
    required Color divider,
    required List<ReelPost> publicFeedPosts,
    required List<ReelPost> publicReelPosts,
    required List<ReelPost> privatePosts,
  }) {
    // Tab 6: User's uploaded Songs
    if (activeTab == 6) {
      if (_userSongs.isEmpty) {
        return [
          _EmptySliver(
            icon: Icons.music_note_rounded,
            message: _isOwn ? 'You have not uploaded any songs yet' : 'No songs uploaded yet',
            muted: muted,
          ),
        ];
      }
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
          sliver: SliverList.separated(
            itemCount: _userSongs.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: divider),
            itemBuilder: (_, idx) {
              final song = _userSongs[idx];
              return ValueListenableBuilder<String?>(
                valueListenable: EnnvoAudioPlaybackService.instance.activeUrl,
                builder: (_, activeUrl, __) => ValueListenableBuilder<bool>(
                  valueListenable: EnnvoAudioPlaybackService.instance.isPlaying,
                  builder: (_, playing, __) {
                    final isThisPlaying = playing && activeUrl == song.previewUrl && song.previewUrl.isNotEmpty;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 50,
                          height: 50,
                          child: song.coverUrl.isNotEmpty
                              ? EnnvoMediaImage(source: song.coverUrl, fit: BoxFit.cover, memCacheWidth: 160)
                              : Container(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.16),
                                  child: const Icon(Icons.music_note_rounded, color: EnnvoColors.primaryBlue),
                                ),
                        ),
                      ),
                      title: Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted),
                      ),
                      subtitle: Text(
                        '${song.title} · ${song.durationLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg),
                      ),
                      trailing: IconButton(
                        onPressed: song.previewUrl.isNotEmpty
                            ? () => EnnvoAudioPlaybackService.instance.playUrl(song.previewUrl, ownerId: 'profile_${song.id}')
                            : null,
                        icon: Icon(
                          isThisPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                          color: EnnvoColors.primaryBlue,
                          size: 32,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SongLabScreen(
                              currentUser: widget.currentUser,
                              onOpenProfile: _openUserProfile,
                              initialSongId: song.id,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              );
            },
          ),
        ),
      ];
    }

    // Tab 7: User's Photo Lab uploads
    if (activeTab == 7) {
      if (_userPhotoLab.isEmpty) {
        return [
          _EmptySliver(
            icon: Icons.auto_awesome_mosaic_outlined,
            message: _isOwn ? 'No Photo Lab uploads yet' : 'No Photo Lab uploads yet',
            muted: muted,
          ),
        ];
      }
      return [
        SliverToBoxAdapter(
          child: PhotoLabMasonryGrid(
            items: _userPhotoLab,
            showFooter: false,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 110),
            onTapItem: (item) {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PhotoLabDetailScreen(
                    item: item,
                    currentUser: widget.currentUser,
                    onOpenProfile: _openUserProfile,
                  ),
                ),
              );
            },
          ),
        ),
      ];
    }

    // Tab 0: Clean 2-column Reel-box-style cards with visible captions (matches Search discovery feel)
    if (activeTab == 0) {
      if (publicFeedPosts.isEmpty) {
        return [_EmptySliver(icon: Icons.dynamic_feed_rounded, message: 'No feed posts yet', muted: muted)];
      }
      final visibleFeed = publicFeedPosts.take(_visibleFeedCount).toList();
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 108),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 12,
              childAspectRatio: 0.72,
            ),
            itemCount: visibleFeed.length,
            itemBuilder: (_, idx) {
              final post = visibleFeed[idx];
              return RepaintBoundary(
                child: _ProfileFeedGridCard(
                  post: post,
                  isDark: isDark,
                  fg: fg,
                  muted: muted,
                  isOwn: _isOwn,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FeedPostFullScreenPage(
                          post: post,
                          currentUser: widget.currentUser,
                          followingIds: _following ? {post.authorId} : const {},
                          onOpenProfile: _openUserProfile,
                          similarPosts: visibleFeed.where((p) => p.id != post.id).take(8).toList(),
                          onHashtagTap: _openHashtagSearch,
                        ),
                      ),
                    );
                  },
                  onLongPress: _isOwn ? () => _showOwnReelOptions(post) : null,
                ),
              );
            },
          ),
        ),
      ];
    }

    // Tab 1: Flush edge-to-edge 3-column Reels grid (no rounded boxes, lag-free)
    if (activeTab == 1) {
      if (publicReelPosts.isEmpty) {
        return [_EmptySliver(icon: Icons.play_circle_outline_rounded, message: 'No reels yet', muted: muted)];
      }
      return [
        SliverPadding(
          padding: const EdgeInsets.only(top: 2, bottom: 108),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 1.0,
              mainAxisSpacing: 1.0,
              childAspectRatio: 9 / 15,
            ),
            itemCount: publicReelPosts.length,
            itemBuilder: (_, idx) {
              final reel = publicReelPosts[idx];
              return RepaintBoundary(
                child: _ReelGridTile(
                  reel: reel,
                  isDark: isDark,
                  fg: fg,
                  viewerUid: widget.currentUser.uid,
                  onTap: () => _openReelsViewer(publicReelPosts, idx),
                  onLongPress: _isOwn ? () => _showOwnReelOptions(reel) : null,
                ),
              );
            },
          ),
        ),
      ];
    }

    // Tab 2: Reposts (Reels in flush 3-col grid + Feed posts below)
    if (activeTab == 2) {
      if (_reposts.isEmpty) {
        return [_EmptySliver(icon: Icons.repeat_rounded, message: 'No reposts yet', muted: muted)];
      }
      final repostReels = _reposts.where((r) => r.type == 'reel').toList();
      final repostFeed = _reposts.where((r) => r.type != 'reel').toList();

      return [
        if (repostReels.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.only(top: 2, bottom: 10),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 1.0,
                mainAxisSpacing: 1.0,
                childAspectRatio: 9 / 14,
              ),
              itemCount: repostReels.length,
              itemBuilder: (_, idx) {
                final item = repostReels[idx];
                return _ReelGridTile(
                  reel: item,
                  isDark: isDark,
                  fg: fg,
                  viewerUid: widget.currentUser.uid,
                  repostBadgeText: (item.repostNote ?? '').trim().isNotEmpty
                      ? item.repostNote!.trim()
                      : 'Reposted',
                  onTap: () => _openReelsViewer(repostReels, idx),
                  onLongPress: _isOwn ? () => _removeRepost(item) : null,
                );
              },
            ),
          ),
        if (repostFeed.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 108),
            sliver: SliverList.builder(
              itemCount: repostFeed.length,
              itemBuilder: (_, idx) {
                final item = repostFeed[idx];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                      child: Row(
                        children: [
                          const Icon(Icons.repeat_rounded, size: 14, color: EnnvoColors.primaryBlue),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              (item.repostNote ?? '').trim().isNotEmpty
                                  ? 'Reposted · "${item.repostNote!.trim()}"'
                                  : 'Reposted from @${item.authorUsername}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (_isOwn)
                            GestureDetector(
                              onTap: () => _removeRepost(item),
                              behavior: HitTestBehavior.opaque,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                child: Text(
                                  'Remove',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: EnnvoColors.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    FeedPostCard(
                      post: item,
                      currentUser: widget.currentUser,
                      isFollowingAuthor: false,
                      onOpenProfile: _openUserProfile,
                      onHashtagTap: _openHashtagSearch,
                    ),
                  ],
                );
              },
            ),
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: 108)),
      ];
    }

    // Tab 3: Saved (Reels, Posts, Songs, Stickers)
    if (activeTab == 3) {
      final savedReels = _savedPosts.where((p) => p.type == 'reel').toList();
      final savedFeed = _savedPosts.where((p) => p.type != 'reel').toList();

      return [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              children: [
                for (final item in [
                  ('all', 'All'),
                  ('reels', 'Reels (${savedReels.length})'),
                  ('photos', 'Photos (${_savedPhotoLab.length})'),
                  ('posts', 'Posts (${savedFeed.length})'),
                  ('songs', 'Songs (${_savedSongs.length})'),
                  ('stickers', 'Stickers (${_savedStickers.length})'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => setState(() => _savedFilter = item.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: _savedFilter == item.$1
                              ? EnnvoColors.primaryBlue
                              : (isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Center(
                          child: Text(
                            item.$2,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: _savedFilter == item.$1 ? Colors.white : fg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        ..._buildSavedContent(
          isDark: isDark,
          fg: fg,
          muted: muted,
          divider: divider,
          savedReels: savedReels,
          savedFeed: savedFeed,
        ),
      ];
    }

    // Tab 5: Conditional Drafts Tab (only shown when drafts exist)
    if (activeTab == 5) {
      if (_drafts.isEmpty) {
        return [
          _EmptySliver(
            icon: Icons.edit_note_rounded,
            message: 'No saved drafts yet',
            muted: muted,
          ),
        ];
      }
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
          sliver: SliverList.separated(
            itemCount: _drafts.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: divider),
            itemBuilder: (_, idx) {
              final draft = _drafts[idx];
              final thumb = draft.coverDataUri.isNotEmpty
                  ? draft.coverDataUri
                  : (draft.photoDataUris.isNotEmpty ? draft.photoDataUris.first : '');
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 48,
                    height: 58,
                    child: thumb.isNotEmpty
                        ? EnnvoMediaImage(source: thumb, fit: BoxFit.cover, memCacheWidth: 240)
                        : Container(
                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                            child: const Icon(Icons.auto_stories_rounded, color: EnnvoColors.primaryBlue),
                          ),
                  ),
                ),
                title: Text(
                  draft.title.isNotEmpty ? draft.title : 'Untitled ${draft.kind}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                ),
                subtitle: Text(
                  '${draft.kind.toUpperCase()} · ${formatRelativeTime(draft.updatedAt)}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                trailing: IconButton(
                  onPressed: () async {
                    await DraftsService.instance.deleteDraft(draft.id);
                    _refreshLocalSaved();
                  },
                  icon: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger, size: 20),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReelStoryStudioScreen(
                        currentUser: widget.currentUser,
                        initialDraft: draft,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ];
    }

    // Tab 4: Private (Private Reels in tight grid + Private Posts natively like Feed)
    if (privatePosts.isEmpty) {
      return [
        _EmptySliver(
          icon: Icons.lock_outline_rounded,
          message: 'Private posts and reels appear here when set to Private',
          muted: muted,
        ),
      ];
    }
    final privateReels = privatePosts.where((p) => p.type == 'reel').toList();
    final privateFeed = privatePosts.where((p) => p.type != 'reel').toList();

    return [
      if (privateReels.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.only(top: 2, bottom: 10),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 1.0,
              mainAxisSpacing: 1.0,
              childAspectRatio: 9 / 15,
            ),
            itemCount: privateReels.length,
            itemBuilder: (_, idx) {
              final reel = privateReels[idx];
              return RepaintBoundary(
                child: _ReelGridTile(
                  reel: reel,
                  isDark: isDark,
                  fg: fg,
                  viewerUid: widget.currentUser.uid,
                  isPrivate: true,
                  onTap: () => _openReelsViewer(privateReels, idx),
                  onLongPress: () => _showOwnReelOptions(reel),
                ),
              );
            },
          ),
        ),
      if (privateFeed.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 108),
          sliver: SliverList.builder(
            itemCount: privateFeed.length,
            itemBuilder: (_, idx) {
              final post = privateFeed[idx];
              return FeedPostCard(
                post: post,
                currentUser: widget.currentUser,
                isFollowingAuthor: _following,
                onOpenProfile: _openUserProfile,
                onOpenSettings: widget.onOpenSettings,
                onHashtagTap: _openHashtagSearch,
                onPrivacyChanged: (next) => _setPostPrivacy(post, next),
                onDeleted: () => setState(() => _posts.removeWhere((p) => p.id == post.id)),
              );
            },
          ),
        )
      else
        const SliverToBoxAdapter(child: SizedBox(height: 108)),
    ];
  }

  List<Widget> _buildSavedContent({
    required bool isDark,
    required Color fg,
    required Color muted,
    required Color divider,
    required List<ReelPost> savedReels,
    required List<ReelPost> savedFeed,
  }) {
    final showReels = (_savedFilter == 'all' || _savedFilter == 'reels') && savedReels.isNotEmpty;
    final showPhotos = (_savedFilter == 'all' || _savedFilter == 'photos') && _savedPhotoLab.isNotEmpty;
    final showPosts = (_savedFilter == 'all' || _savedFilter == 'posts') && savedFeed.isNotEmpty;
    final showSongs = (_savedFilter == 'all' || _savedFilter == 'songs') && _savedSongs.isNotEmpty;
    final showStickers = (_savedFilter == 'all' || _savedFilter == 'stickers') && _savedStickers.isNotEmpty;
    final showDrafts = (_savedFilter == 'all' || _savedFilter == 'drafts') && _drafts.isNotEmpty;

    if (!showPhotos && !showReels && !showPosts && !showSongs && !showStickers && !showDrafts) {
      return [_EmptySliver(icon: Icons.bookmark_border_rounded, message: 'Nothing saved in this section yet', muted: muted)];
    }

    return [
      if (showPhotos) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              'Saved Photos (Offline Ready)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: PhotoLabMasonryGrid(
            items: _savedPhotoLab,
            showFooter: true,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            onTapItem: (item) {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PhotoLabDetailScreen(
                    item: item,
                    currentUser: widget.currentUser,
                    onOpenProfile: _openUserProfile,
                  ),
                ),
              );
            },
            onLongPressItem: (item) async {
              await PhotoLabService.instance.toggleSave(item, userId: widget.currentUser.uid);
              _refreshLocalSaved();
            },
          ),
        ),
      ],
      if (showSongs) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text('Saved Songs', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.separated(
            itemCount: _savedSongs.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: divider),
            itemBuilder: (_, idx) {
              final song = _savedSongs[idx];
              return ValueListenableBuilder<String?>(
                valueListenable: EnnvoAudioPlaybackService.instance.activeUrl,
                builder: (_, activeUrl, __) => ValueListenableBuilder<bool>(
                  valueListenable: EnnvoAudioPlaybackService.instance.isPlaying,
                  builder: (_, playing, __) {
                    final isThisPlaying = playing && activeUrl == song.previewUrl && song.previewUrl.isNotEmpty;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 46,
                          height: 46,
                          child: song.coverUrl.isNotEmpty
                              ? EnnvoMediaImage(source: song.coverUrl, fit: BoxFit.cover, memCacheWidth: 160)
                              : Container(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.16),
                                  child: const Icon(Icons.music_note_rounded, color: EnnvoColors.primaryBlue),
                                ),
                        ),
                      ),
                      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                      subtitle: Text('${song.artist} · ${song.durationLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 12.5)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (song.previewUrl.isNotEmpty)
                            IconButton(
                              onPressed: () => EnnvoAudioPlaybackService.instance.playUrl(song.previewUrl),
                              icon: Icon(
                                isThisPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                                color: EnnvoColors.primaryBlue,
                                size: 30,
                              ),
                            ),
                          IconButton(
                            onPressed: () async {
                              await SavedSongsService.instance.toggleSaveSong(song, userId: widget.currentUser.uid);
                              _refreshLocalSaved();
                            },
                            icon: const EnnvoBookmarkIcon(size: 19, color: Color(0xFFFACC15), filled: true),
                          ),
                        ],
                      ),
                      onTap: song.previewUrl.isNotEmpty
                          ? () => EnnvoAudioPlaybackService.instance.playUrl(song.previewUrl)
                          : null,
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],

      if (showStickers) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text('Saved Stickers', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: _savedStickers.length,
            itemBuilder: (_, idx) {
              final stk = _savedStickers[idx];
              return GestureDetector(
                onLongPress: () async {
                  await EnnvoStickerService.instance.toggleSaveSticker(widget.currentUser.uid, stk);
                  _refreshLocalSaved();
                },
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isDark ? EnnvoColors.darkSurface : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: divider),
                  ),
                  child: EnnvoMediaImage(
                    source: stk.url,
                    fit: BoxFit.contain,
                    errorWidget: (_) => Center(
                      child: Text(stk.fallbackEmoji ?? '✨', style: const TextStyle(fontSize: 28)),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],

      if (showDrafts) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text('Saved Drafts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.separated(
            itemCount: _drafts.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: divider),
            itemBuilder: (_, idx) {
              final draft = _drafts[idx];
              final thumb = draft.coverDataUri.isNotEmpty
                  ? draft.coverDataUri
                  : (draft.photoDataUris.isNotEmpty ? draft.photoDataUris.first : '');
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 48,
                    height: 58,
                    child: thumb.isNotEmpty
                        ? EnnvoMediaImage(source: thumb, fit: BoxFit.cover, memCacheWidth: 240)
                        : Container(
                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                            child: const Icon(Icons.auto_stories_rounded, color: EnnvoColors.primaryBlue),
                          ),
                  ),
                ),
                title: Text(
                  draft.title.isNotEmpty ? draft.title : 'Untitled ${draft.kind}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                ),
                subtitle: Text('${draft.kind.toUpperCase()} · ${formatRelativeTime(draft.updatedAt)}', style: TextStyle(fontSize: 12, color: muted)),
                trailing: IconButton(
                  onPressed: () async {
                    await DraftsService.instance.deleteDraft(draft.id);
                    _refreshLocalSaved();
                  },
                  icon: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger, size: 20),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReelStoryStudioScreen(
                        currentUser: widget.currentUser,
                        initialDraft: draft,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],

      if (showReels) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('Saved Reels', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 2.5,
              mainAxisSpacing: 2.5,
              childAspectRatio: 9 / 15,
            ),
            itemCount: savedReels.length,
            itemBuilder: (_, idx) => _ReelGridTile(
              reel: savedReels[idx],
              isDark: isDark,
              fg: fg,
              viewerUid: widget.currentUser.uid,
              onTap: () => _openReelsViewer(savedReels, idx),
            ),
          ),
        ),
      ],

      if (showPosts) ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('Saved Posts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          ),
        ),
        SliverList.builder(
          itemCount: savedFeed.length,
          itemBuilder: (_, idx) => FeedPostCard(
            post: savedFeed[idx],
            currentUser: widget.currentUser,
            isFollowingAuthor: false,
            onOpenProfile: _openUserProfile,
            onHashtagTap: _openHashtagSearch,
          ),
        ),
      ],

      const SliverToBoxAdapter(child: SizedBox(height: 108)),
    ];
  }
}

class _GlassCircleBtn extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;
  const _GlassCircleBtn({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.42),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}

class _CompactProfileStat extends StatelessWidget {
  final String value;
  final String label;
  final Color fg;
  final Color muted;

  const _CompactProfileStat({
    required this.value,
    required this.label,
    required this.fg,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: fg, height: 1.1),
        ),
        const SizedBox(height: 1),
        Text(label, style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w500)),
      ],
    );
  }
}

class _ProfileTabButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool isDark;
  final Color fg;
  final Color muted;
  final VoidCallback onTap;

  const _ProfileTabButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.isDark,
    required this.fg,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = EnnvoColors.primaryBlue;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? activeColor.withValues(alpha: isDark ? 0.18 : 0.10)
                    : Colors.transparent,
                border: Border.all(
                  color: active
                      ? activeColor.withValues(alpha: 0.72)
                      : muted.withValues(alpha: isDark ? 0.24 : 0.28),
                  width: active ? 1.35 : 0.9,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: 18,
                color: active ? activeColor : muted,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: active ? activeColor : muted,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReelGridTile extends StatelessWidget {
  final ReelPost reel;
  final bool isDark;
  final Color fg;
  final String viewerUid;
  final String? repostBadgeText;
  final bool isPrivate;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _ReelGridTile({
    required this.reel,
    required this.isDark,
    required this.fg,
    this.viewerUid = '',
    this.repostBadgeText,
    this.isPrivate = false,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final thumb = reel.thumbnailUrl ??
        (reel.media.isNotEmpty && !isVideoUrl(reel.media.first) ? reel.media.first : '');
    final hasMultiPhotos = reel.media.length > 1 && reel.media.every((u) => !isVideoUrl(u));
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ColoredBox(
        color: isDark ? EnnvoColors.darkCard : const Color(0xFF0F172A),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (thumb.isNotEmpty)
              EnnvoMediaImage(
                source: thumb,
                fit: BoxFit.cover,
                memCacheWidth: 480,
                errorWidget: (_) => Container(color: EnnvoColors.darkCard),
              )
            else
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      EnnvoColors.deepRoyalBlue.withValues(alpha: 0.72),
                      const Color(0xFF0F172A),
                    ],
                  ),
                ),
                padding: const EdgeInsets.all(10),
                child: Center(
                  child: Text(
                    reel.text.isNotEmpty ? reel.text : 'Ennvo Reel',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            if (isPrivate)
              Positioned(
                top: 7,
                left: 7,
                child: Container(
                  padding: const EdgeInsets.all(4.5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.56),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock_rounded, color: Colors.white, size: 12),
                ),
              ),
            if (hasMultiPhotos)
              Positioned(
                top: 7,
                right: 7,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.48),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.collections_rounded, color: Colors.white, size: 11),
                ),
              ),
            if (repostBadgeText != null && repostBadgeText!.isNotEmpty)
              Positioned(
                top: 6,
                left: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.repeat_rounded, color: EnnvoColors.skyAccent, size: 11),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          repostBadgeText!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.48),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.remove_red_eye_outlined,
                      color: Colors.white,
                      size: 13,
                    ),
                    const SizedBox(width: 4.5),
                    Text(
                      formatCompactCount(reel.viewsCount),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.1,
                      ),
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

class _ProfileFeedGridCard extends StatelessWidget {
  final ReelPost post;
  final bool isDark;
  final Color fg;
  final Color muted;
  final bool isOwn;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _ProfileFeedGridCard({
    required this.post,
    required this.isDark,
    required this.fg,
    required this.muted,
    required this.isOwn,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final hasPhoto = post.media.isNotEmpty && !isVideoUrl(post.media.first);
    final isVideo = post.media.isNotEmpty && isVideoUrl(post.media.first);
    final thumb = post.thumbnailUrl?.trim().isNotEmpty == true
        ? post.thumbnailUrl!.trim()
        : (hasPhoto ? post.media.first : '');
    final cardBg = isDark ? EnnvoColors.darkSurface : const Color(0xFFF3F6FA);
    final caption = post.text.trim();

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb.isNotEmpty)
                    EnnvoMediaImage(
                      source: thumb,
                      fit: BoxFit.cover,
                      memCacheWidth: 480,
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? const [Color(0xFF151C2B), Color(0xFF0E1420)]
                              : const [Color(0xFFF1F5F9), Color(0xFFE6EEF9)],
                        ),
                      ),
                      child: Center(
                        child: Text(
                          caption.isNotEmpty ? caption : 'Post',
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: fg,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
                  if (post.media.length > 1)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '1/${post.media.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  else if (isVideo)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.52),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 15),
                      ),
                    ),
                  if (post.privacy == 'private' || post.privacy == 'only_me')
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.all(4.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.54),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.lock_rounded, color: Colors.white, size: 12),
                      ),
                    ),
                  if (thumb.isEmpty && post.text.trim().isEmpty)
                    Container(color: cardBg),
                ],
              ),
            ),
          ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w500,
                  color: fg,
                  height: 1.25,
                ),
              ),
            ),
          ],
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              formatRelativeTime(post.createdAt),
              style: TextStyle(fontSize: 10.5, color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _FollowConnectionsScreen extends StatefulWidget {
  final EnnvoUser profile;
  final EnnvoUser currentUser;
  final int initialTab; // 0 = Followers, 1 = Following
  final ValueChanged<EnnvoUser> onOpenProfile;

  const _FollowConnectionsScreen({
    required this.profile,
    required this.currentUser,
    required this.initialTab,
    required this.onOpenProfile,
  });

  @override
  State<_FollowConnectionsScreen> createState() => _FollowConnectionsScreenState();
}

class _FollowConnectionsScreenState extends State<_FollowConnectionsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  StreamSubscription<Set<String>>? _followingSub;
  late int _tab;
  String _query = '';
  bool _loading = true;
  List<EnnvoUser> _followers = const [];
  List<EnnvoUser> _following = const [];
  Set<String> _myFollowingIds = const {};
  Set<String> _myFollowerIds = const {};

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _followingSub = ReelsService.instance
        .subscribeFollowingIds(widget.currentUser.uid)
        .listen((ids) {
      if (mounted) setState(() => _myFollowingIds = ids);
    });
    _load();
  }

  Future<void> _load() async {
    final res = await Future.wait([
      UserService.instance.fetchFollowConnections(widget.profile.uid, followers: true),
      UserService.instance.fetchFollowConnections(widget.profile.uid, followers: false),
      UserService.instance.fetchFollowerIds(widget.currentUser.uid),
    ]);
    if (!mounted) return;
    setState(() {
      _followers = res[0] as List<EnnvoUser>;
      _following = res[1] as List<EnnvoUser>;
      _myFollowerIds = res[2] as Set<String>;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _followingSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggleFollow(EnnvoUser target) {
    final prev = _myFollowingIds.contains(target.uid);
    setState(() {
      final next = Set<String>.from(_myFollowingIds);
      if (prev) {
        next.remove(target.uid);
      } else {
        next.add(target.uid);
      }
      _myFollowingIds = next;
    });
    ReelsService.instance.toggleFollow(
      currentUser: widget.currentUser,
      targetUserId: target.uid,
      targetName: target.name,
      targetAvatar: target.avatar,
      currentlyFollowing: prev,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    return ValueListenableBuilder<Map<String, EnnvoUser>>(
      valueListenable: UserService.instance.liveUsers,
      builder: (context, liveMap, _) {
        final rawList = _tab == 0 ? _followers : _following;
        final resolved = rawList.map((u) => liveMap[u.uid] ?? u).toList();
        final filtered = filterUsersByQuery(resolved, _query);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
          child: Scaffold(
            backgroundColor: bg,
            appBar: AppBar(
              backgroundColor: bg,
              elevation: 0,
              leading: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.arrow_back_rounded, color: fg),
              ),
              title: Text(
                widget.profile.name,
                style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700, color: fg),
              ),
            ),
            body: Column(
              children: [
                Row(
                  children: [
                    for (final item in [(0, 'Followers'), (1, 'Following')])
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _tab = item.$1),
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: _tab == item.$1 ? EnnvoColors.primaryBlue : divider,
                                  width: _tab == item.$1 ? 2.4 : 1,
                                ),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${item.$2} (${item.$1 == 0 ? _followers.length : _following.length})',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: _tab == item.$1 ? FontWeight.w700 : FontWeight.w500,
                                color: _tab == item.$1 ? EnnvoColors.primaryBlue : muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 14, color: fg),
                    decoration: InputDecoration(
                      hintText: 'Search people...',
                      hintStyle: TextStyle(color: muted, fontSize: 13.5),
                      prefixIcon: Icon(Icons.search_rounded, size: 19, color: muted),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withValues(alpha: 0.07)
                          : const Color(0xFFF1F5F9),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const EnnvoConversationSkeletonList(count: 7)
                      : filtered.isEmpty
                          ? Center(
                              child: Text(
                                _query.isEmpty ? 'No users to display' : 'No match for "$_query"',
                                style: TextStyle(color: muted, fontSize: 14),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => Divider(height: 1, color: divider),
                              itemBuilder: (_, idx) {
                                final u = filtered[idx];
                                final isMe = u.uid == widget.currentUser.uid;
                                final isFollowing = _myFollowingIds.contains(u.uid);
                                final followsMe = _myFollowerIds.contains(u.uid);
                                final btnLabel = isFollowing
                                    ? 'Following'
                                    : (followsMe ? 'Follow back' : 'Follow');
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                                  leading: EnnvoAvatar(
                                    imageUrl: u.avatar,
                                    fallbackName: u.name,
                                    radius: 23,
                                    showOnlineDot: u.isOnline,
                                    isOnline: u.isOnline,
                                  ),
                                  title: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          u.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      EnnvoUserBadges(
                                        isVerified: u.isVerified,
                                        isCeo: u.isCeo,
                                        isCreator: u.isCreator,
                                        size: 14,
                                      ),
                                    ],
                                  ),
                                  subtitle: Text('@${u.username}', style: TextStyle(color: muted, fontSize: 12.5)),
                                  trailing: isMe
                                      ? null
                                      : ElevatedButton(
                                          onPressed: () => _toggleFollow(u),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: isFollowing
                                                ? (isDark ? Colors.white10 : const Color(0xFFF1F5F9))
                                                : EnnvoColors.primaryBlue,
                                            foregroundColor: isFollowing ? fg : Colors.white,
                                            elevation: 0,
                                            shape: const StadiumBorder(),
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                          ),
                                          child: Text(
                                            btnLabel,
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                  onTap: () {
                                    Navigator.of(context).pop();
                                    widget.onOpenProfile(u);
                                  },
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EmptySliver extends StatelessWidget {
  final IconData icon;
  final String message;
  final Color muted;

  const _EmptySliver({required this.icon, required this.message, required this.muted});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SizedBox(
        height: 185,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 36, color: muted.withValues(alpha: 0.52)),
                const SizedBox(height: 9),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 13.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileViewersScreen extends StatefulWidget {
  final String profileUid;
  final List<ProfileViewerEntry> initialViewers;
  final ValueChanged<EnnvoUser> onOpenProfile;

  const _ProfileViewersScreen({
    required this.profileUid,
    required this.initialViewers,
    required this.onOpenProfile,
  });

  @override
  State<_ProfileViewersScreen> createState() => _ProfileViewersScreenState();
}

class _ProfileViewersScreenState extends State<_ProfileViewersScreen> {
  late List<ProfileViewerEntry> _viewers;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _viewers = List<ProfileViewerEntry>.from(widget.initialViewers);
    _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = _viewers.isEmpty);
    try {
      final fresh = await UserService.instance.fetchProfileViewers(widget.profileUid);
      if (mounted) {
        setState(() {
          _viewers = fresh;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Profile Views',
              style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w800, color: fg),
            ),
            Text(
              _viewers.isEmpty
                  ? 'People who visited your profile'
                  : '${_viewers.length} recent ${_viewers.length == 1 ? 'viewer' : 'viewers'}',
              style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        color: EnnvoColors.primaryBlue,
        onRefresh: _refresh,
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: EnnvoColors.primaryBlue))
            : _viewers.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 120),
                      Icon(Icons.visibility_outlined, size: 48, color: muted.withValues(alpha: 0.45)),
                      const SizedBox(height: 12),
                      Text(
                        'No profile views yet',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 40),
                        child: Text(
                          'When people visit your profile, they will show up right here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _viewers.length,
                    separatorBuilder: (_, __) => Divider(height: 1, indent: 74, color: divider),
                    itemBuilder: (_, idx) {
                      final viewer = _viewers[idx];
                      final viewedLabel = 'Viewed ${formatRelativeTime(viewer.viewedAt)}';
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        leading: EnnvoAvatar(
                          imageUrl: viewer.avatar,
                          fallbackName: viewer.name,
                          radius: 25,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                viewer.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: fg),
                              ),
                            ),
                            if (viewer.isVerified) ...[
                              const SizedBox(width: 4),
                              const Icon(Icons.verified_rounded, size: 15, color: EnnvoColors.primaryBlue),
                            ],
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '@${viewer.username}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: muted),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              viewedLabel,
                              style: TextStyle(fontSize: 11.5, color: EnnvoColors.primaryBlue.withValues(alpha: 0.9), fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                        trailing: Icon(Icons.chevron_right_rounded, color: muted),
                        onTap: () {
                          final user = EnnvoUser(
                            uid: viewer.uid,
                            name: viewer.name,
                            username: viewer.username,
                            email: '',
                            avatar: viewer.avatar,
                            isVerified: viewer.isVerified,
                          );
                          widget.onOpenProfile(user);
                        },
                      );
                    },
                  ),
      ),
    );
  }
}

