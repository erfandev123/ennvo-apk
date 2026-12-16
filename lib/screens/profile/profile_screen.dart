import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/audio_playback_service.dart';
import '../../services/chat_service.dart';
import '../../services/drafts_and_songs_service.dart';
import '../../services/feed_service.dart';
import '../../services/reels_service.dart';
import '../../services/sticker_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../../widgets/ennvo_skeletons.dart';
import '../../widgets/feed_post_card.dart';
import '../create/reel_story_studio_screen.dart';
import '../messages/chat_screen.dart';
import '../reels/reels_screen.dart';
import 'edit_profile_screen.dart';

class ProfileScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final EnnvoUser? targetUser;
  final VoidCallback? onOpenSettings;
  final ValueChanged<EnnvoUser>? onUserUpdated;

  const ProfileScreen({
    super.key,
    required this.currentUser,
    this.targetUser,
    this.onOpenSettings,
    this.onUserUpdated,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late EnnvoUser _profile;
  List<ReelPost> _posts = [];
  List<ReelPost> _reposts = [];
  List<ReelPost> _savedPosts = [];
  List<EnnvoSongItem> _savedSongs = [];
  List<EnnvoStickerItem> _savedStickers = [];
  List<EnnvoDraftItem> _drafts = const [];

  bool _loading = true;
  bool _following = false;
  int _tab = 0; // 0: Feed, 1: Reels, 2: Reposts, 3: Saved, 4: Private
  String _savedFilter = 'all'; // 'all' | 'reels' | 'posts' | 'songs' | 'stickers' | 'drafts'

  bool get _isOwn => _profile.uid == widget.currentUser.uid;

  @override
  void initState() {
    super.initState();
    _profile = widget.targetUser ?? widget.currentUser;
    DraftsService.instance.version.addListener(_refreshLocalSaved);
    SavedSongsService.instance.version.addListener(_refreshLocalSaved);
    _load();
  }

  @override
  void dispose() {
    DraftsService.instance.version.removeListener(_refreshLocalSaved);
    SavedSongsService.instance.version.removeListener(_refreshLocalSaved);
    super.dispose();
  }

  Future<void> _refreshLocalSaved() async {
    if (!_isOwn) return;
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
    });
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = widget.targetUser ?? widget.currentUser;
    if (incoming.uid != _profile.uid ||
        incoming.name != _profile.name ||
        incoming.username != _profile.username ||
        incoming.avatar != _profile.avatar ||
        incoming.banner != _profile.banner ||
        incoming.bio != _profile.bio ||
        incoming.link != _profile.link ||
        incoming.location != _profile.location ||
        incoming.highlights.length != _profile.highlights.length) {
      _profile = incoming;
      _load();
    }
  }

  Future<void> _load() async {
    final freshProfile = await UserService.instance.fetchUser(_profile.uid);
    final posts = await UserService.instance.fetchUserPosts(_profile.uid);
    final reposts = await UserService.instance.fetchUserReposts(_profile.uid);

    List<ReelPost> savedPosts = const [];
    List<EnnvoDraftItem> drafts = const [];
    List<EnnvoSongItem> savedSongs = const [];
    List<EnnvoStickerItem> savedStickers = const [];

    if (_isOwn) {
      final res = await Future.wait([
        UserService.instance.fetchSavedPosts(_profile.uid),
        DraftsService.instance.loadDrafts(),
        SavedSongsService.instance.getSavedSongs(),
        EnnvoStickerService.instance.getSavedStickers(_profile.uid),
      ]);
      savedPosts = res[0] as List<ReelPost>;
      drafts = res[1] as List<EnnvoDraftItem>;
      savedSongs = res[2] as List<EnnvoSongItem>;
      savedStickers = res[3] as List<EnnvoStickerItem>;
    }

    bool isFollowing = false;
    if (!_isOwn) {
      final st = await ReelsService.instance.fetchReelUserState(
        reelId: posts.isNotEmpty ? posts.first.id : '',
        authorId: _profile.uid,
        userId: widget.currentUser.uid,
      );
      isFollowing = st.following;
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
      _following = isFollowing;
      _loading = false;
    });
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

  void _openReelsViewer(List<ReelPost> reels, int index) {
    if (reels.isEmpty) return;
    Navigator.of(context).push(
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
  }

  void _openPostModal(ReelPost post) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? EnnvoColors.darkCanvas : EnnvoColors.lightCanvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: DraggableScrollableSheet(
          initialChildSize: 0.86,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          expand: false,
          builder: (_, scrollCtrl) => ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.only(top: 10, bottom: 28),
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              FeedPostCard(
                post: post,
                currentUser: widget.currentUser,
                isFollowingAuthor: _following,
                onOpenProfile: (u) {
                  Navigator.of(ctx).pop();
                  _openUserProfile(u);
                },
                onDeleted: () {
                  Navigator.of(ctx).pop();
                  setState(() => _posts.removeWhere((p) => p.id == post.id));
                },
              ),
            ],
          ),
        ),
      ),
    );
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
    final conv = await ChatService.instance.getOrCreateDirectConversation(
      currentUser: widget.currentUser,
      otherUser: _profile,
    );
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUser: widget.currentUser,
          conversation: conv,
        ),
      ),
    );
  }

  Future<void> _openFollowList({required bool followers}) async {
    final list = await UserService.instance.fetchFollowConnections(_profile.uid, followers: followers);
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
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
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  followers ? 'Followers' : 'Following',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: fg),
                ),
              ),
              Divider(height: 1, color: muted.withValues(alpha: 0.16)),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Text('No users to display', style: TextStyle(color: muted)),
                )
              else
                SizedBox(
                  height: 310,
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, idx) {
                      final u = list[idx];
                      return ListTile(
                        leading: EnnvoAvatar(imageUrl: u.avatar, fallbackName: u.name, radius: 20),
                        title: Text(u.name, style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                        subtitle: Text('@${u.username}', style: TextStyle(color: muted)),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _openUserProfile(u);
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
  }

  void _openOtherUserMenu() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
              leading: const Icon(Icons.block_rounded, color: EnnvoColors.danger),
              title: Text('Block @${_profile.username}', style: const TextStyle(color: EnnvoColors.danger)),
              onTap: () async {
                Navigator.of(ctx).pop();
                await UserService.instance.blockUser(
                  myUid: widget.currentUser.uid,
                  targetUid: _profile.uid,
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Blocked @${_profile.username}'), behavior: SnackBarBehavior.floating),
                  );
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
    final showPrivateTab = _isOwn && privatePosts.isNotEmpty;
    final activeTab = (_tab == 4 && !showPrivateTab) ? 0 : _tab;
    final topPad = MediaQuery.of(context).padding.top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bg,
        body: RefreshIndicator(
          color: EnnvoColors.primaryBlue,
          onRefresh: _load,
          child: CustomScrollView(
            slivers: [
              // Web Ennvo Banner + Adaptive Light/Dark Bottom Glow Blend
              SliverToBoxAdapter(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: 196 + topPad * 0.45,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? const [Color(0xFF0B2763), Color(0xFF0A162D), EnnvoColors.darkCanvas]
                              : const [EnnvoColors.royalBlue, EnnvoColors.skyAccent, Color(0xFFDBEAFE)],
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_profile.banner.isNotEmpty)
                            EnnvoMediaImage(
                              source: _profile.banner,
                              fit: BoxFit.cover,
                            ),
                          // Ambient top-to-bottom adaptive glow fade into canvas
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.0, 0.34, 0.68, 0.90, 1.0],
                                colors: [
                                  Colors.black.withValues(alpha: isDark ? 0.28 : 0.12),
                                  Colors.transparent,
                                  bg.withValues(alpha: isDark ? 0.56 : 0.64),
                                  bg.withValues(alpha: isDark ? 0.94 : 0.96),
                                  bg,
                                ],
                              ),
                            ),
                          ),
                          // Soft luminous bottom glow rim matching light/dark theme
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 44,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    bg.withValues(alpha: 0.0),
                                    bg.withValues(alpha: 0.85),
                                    bg,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Top Navigation Overlay Buttons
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

                    // Elevated Circular Avatar anchored smoothly over adaptive glow
                    Positioned(
                      bottom: -30,
                      left: 20,
                      child: GestureDetector(
                        onTap: _openAvatarLightbox,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: bg.withValues(alpha: 0.9),
                                blurRadius: 18,
                                spreadRadius: 4,
                              ),
                            ],
                          ),
                          child: EnnvoAvatar(
                            imageUrl: _profile.avatar,
                            fallbackName: _profile.name,
                            radius: 44,
                            ringColor: bg,
                            ringWidth: 4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Profile Identity + Bio + Link + Highlights + Stats + Actions + Tabs
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 38, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              _profile.name,
                              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: fg),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_profile.isVerified || _profile.isCeo || _profile.isCreator) ...[
                            const SizedBox(width: 6),
                            EnnvoUserBadges(
                              isVerified: _profile.isVerified,
                              isCeo: _profile.isCeo,
                              isCreator: _profile.isCreator,
                              size: 18,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text('@${_profile.username}', style: TextStyle(fontSize: 13.5, color: muted)),

                      if (_profile.bio.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(_profile.bio, style: TextStyle(fontSize: 14, color: fg, height: 1.42)),
                      ],

                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children: [
                          if (_profile.location.trim().isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.location_on_outlined, size: 15, color: EnnvoColors.primaryBlue),
                                const SizedBox(width: 4),
                                Text(_profile.location, style: TextStyle(fontSize: 12.5, color: muted)),
                              ],
                            ),
                          if (_profile.link.trim().isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: _profile.link));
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
                                  const Icon(Icons.link_rounded, size: 15, color: EnnvoColors.primaryBlue),
                                  const SizedBox(width: 4),
                                  Text(
                                    _profile.link.replaceFirst(RegExp(r'^https?://'), ''),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: EnnvoColors.primaryBlue,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),

                      if (_profile.highlights.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 76,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _profile.highlights.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 10),
                            itemBuilder: (_, idx) => GestureDetector(
                              onTap: () => _openHighlightViewer(idx),
                              child: Container(
                                width: 64,
                                height: 76,
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  gradient: const LinearGradient(
                                    colors: [EnnvoColors.primaryBlue, EnnvoColors.skyAccent],
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: EnnvoMediaImage(
                                    source: _profile.highlights[idx],
                                    fit: BoxFit.cover,
                                    memCacheWidth: 320,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),

                      // Stats Bar
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: divider),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _ProfileStat(
                              label: 'Posts',
                              value: formatCompactCount(
                                _posts.length > _profile.postsCount ? _posts.length : _profile.postsCount,
                              ),
                              fg: fg,
                              muted: muted,
                            ),
                            GestureDetector(
                              onTap: () => _openFollowList(followers: true),
                              child: _ProfileStat(
                                label: 'Followers',
                                value: formatCompactCount(_profile.followersCount),
                                fg: fg,
                                muted: muted,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => _openFollowList(followers: false),
                              child: _ProfileStat(
                                label: 'Following',
                                value: formatCompactCount(_profile.followingCount),
                                fg: fg,
                                muted: muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Action Buttons
                      Row(
                        children: [
                          if (_isOwn) ...[
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _openEditProfile,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isDark ? Colors.white.withValues(alpha: 0.09) : const Color(0xFFF1F5F9),
                                  foregroundColor: fg,
                                  elevation: 0,
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                icon: const Icon(Icons.edit_outlined, size: 17),
                                label: const Text('Edit Profile', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  SharePlus.instance.share(ShareParams(text: 'Check out @${_profile.username} on Ennvo: https://ennvo.vercel.app/@${_profile.username}'));
                                },
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: divider),
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                icon: Icon(Icons.ios_share_rounded, size: 16, color: fg),
                                label: Text('Share', style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600)),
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
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                child: Text(
                                  _following ? 'Following' : 'Follow',
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _openMessage,
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: divider),
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                                icon: const EnnvoSendIcon(size: 16, color: EnnvoColors.primaryBlue),
                                label: Text('Message', style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600)),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Profile 5 Tabs: Feed, Reels, Reposts, Saved (own), Private (own)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _ProfileTabButton(
                              icon: Icons.dynamic_feed_rounded,
                              label: 'Feed',
                              active: activeTab == 0,
                              fg: fg,
                              muted: muted,
                              onTap: () => setState(() => _tab = 0),
                            ),
                            _ProfileTabButton(
                              icon: Icons.play_circle_outline_rounded,
                              label: 'Reels',
                              active: activeTab == 1,
                              fg: fg,
                              muted: muted,
                              onTap: () => setState(() => _tab = 1),
                            ),
                            _ProfileTabButton(
                              icon: Icons.repeat_rounded,
                              label: 'Reposts',
                              active: activeTab == 2,
                              fg: fg,
                              muted: muted,
                              onTap: () => setState(() => _tab = 2),
                            ),
                            if (_isOwn)
                              _ProfileTabButton(
                                icon: Icons.bookmark_border_rounded,
                                label: 'Saved',
                                active: activeTab == 3,
                                fg: fg,
                                muted: muted,
                                onTap: () => setState(() => _tab = 3),
                              ),
                            if (showPrivateTab)
                              _ProfileTabButton(
                                icon: Icons.lock_outline_rounded,
                                label: 'Private (${privatePosts.length})',
                                active: activeTab == 4,
                                fg: fg,
                                muted: muted,
                                onTap: () => setState(() => _tab = 4),
                              ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: divider),
                    ],
                  ),
                ),
              ),

              if (_loading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: EnnvoFeedSkeletonList(count: 2),
                  ),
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
    // Tab 0: Feed posts rendered natively like Home Feed
    if (activeTab == 0) {
      if (publicFeedPosts.isEmpty) {
        return [_EmptySliver(icon: Icons.dynamic_feed_rounded, message: 'No feed posts yet', muted: muted)];
      }
      return [
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 100),
          sliver: SliverList.builder(
            itemCount: publicFeedPosts.length,
            itemBuilder: (_, idx) {
              final post = publicFeedPosts[idx];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isOwn)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          GestureDetector(
                            onTap: () => _setPostPrivacy(post, 'private'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lock_outline_rounded, size: 13, color: muted),
                                  const SizedBox(width: 4),
                                  Text('Make Private', style: TextStyle(fontSize: 11, color: muted)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  FeedPostCard(
                    post: post,
                    currentUser: widget.currentUser,
                    isFollowingAuthor: _following,
                    onOpenProfile: _openUserProfile,
                    onOpenSettings: widget.onOpenSettings,
                    onDeleted: () => setState(() => _posts.removeWhere((p) => p.id == post.id)),
                  ),
                ],
              );
            },
          ),
        ),
      ];
    }

    // Tab 1: Reels fast 3-column grid
    if (activeTab == 1) {
      if (publicReelPosts.isEmpty) {
        return [_EmptySliver(icon: Icons.play_circle_outline_rounded, message: 'No reels yet', muted: muted)];
      }
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 9 / 14,
            ),
            itemCount: publicReelPosts.length,
            itemBuilder: (_, idx) {
              final reel = publicReelPosts[idx];
              return _ReelGridTile(
                reel: reel,
                isDark: isDark,
                fg: fg,
                onTap: () => _openReelsViewer(publicReelPosts, idx),
                onLongPress: _isOwn ? () => _showOwnReelOptions(reel) : null,
              );
            },
          ),
        ),
      ];
    }

    // Tab 2: Reposts
    if (activeTab == 2) {
      if (_reposts.isEmpty) {
        return [_EmptySliver(icon: Icons.repeat_rounded, message: 'No reposts yet', muted: muted)];
      }
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          sliver: SliverList.separated(
            itemCount: _reposts.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, idx) {
              final item = _reposts[idx];
              final thumb = item.thumbnailUrl ??
                  (item.media.isNotEmpty && !isVideoUrl(item.media.first) ? item.media.first : '');
              return GestureDetector(
                onTap: () {
                  if (item.type == 'reel') {
                    _openReelsViewer([item], 0);
                  } else {
                    _openPostModal(item);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? EnnvoColors.darkSurface : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: divider),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: 68,
                          height: 82,
                          child: thumb.isNotEmpty
                              ? EnnvoMediaImage(source: thumb, fit: BoxFit.cover, memCacheWidth: 320)
                              : Container(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                  child: Icon(
                                    item.type == 'reel' ? Icons.play_arrow_rounded : Icons.article_outlined,
                                    color: EnnvoColors.primaryBlue,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.repeat_rounded, size: 14, color: EnnvoColors.primaryBlue),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    'Reposted from @${item.authorUsername}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ],
                            ),
                            if ((item.repostNote ?? '').trim().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '"${item.repostNote}"',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12.5, color: fg, fontStyle: FontStyle.italic),
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            Text(
                              item.text.isNotEmpty ? item.text : (item.type == 'reel' ? 'Ennvo Reel' : 'Ennvo Post'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, color: fg, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ];
    }

    // Tab 3: Saved (Reels, Posts, Songs, Stickers, Drafts)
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
                  ('posts', 'Posts (${savedFeed.length})'),
                  ('songs', 'Songs (${_savedSongs.length})'),
                  ('stickers', 'Stickers (${_savedStickers.length})'),
                  ('drafts', 'Drafts (${_drafts.length})'),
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

    // Tab 4: Private (Own posts & reels set to privacy == 'private')
    if (privatePosts.isEmpty) {
      return [
        _EmptySliver(
          icon: Icons.lock_outline_rounded,
          message: 'Private posts and reels appear here when set to Private',
          muted: muted,
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 100),
        sliver: SliverList.separated(
          itemCount: privatePosts.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, idx) {
            final item = privatePosts[idx];
            final thumb = item.thumbnailUrl ??
                (item.media.isNotEmpty && !isVideoUrl(item.media.first) ? item.media.first : '');
            return GestureDetector(
              onTap: () {
                if (item.type == 'reel') {
                  _openReelsViewer([item], 0);
                } else {
                  _openPostModal(item);
                }
              },
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? EnnvoColors.darkSurface : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: divider),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: 64,
                        height: 76,
                        child: thumb.isNotEmpty
                            ? EnnvoMediaImage(source: thumb, fit: BoxFit.cover, memCacheWidth: 320)
                            : Container(
                                color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                child: const Icon(Icons.lock_rounded, color: EnnvoColors.primaryBlue),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.lock_rounded, size: 13, color: EnnvoColors.primaryBlue),
                              const SizedBox(width: 4),
                              Text(
                                item.type == 'reel' ? 'Private Reel' : 'Private Post',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: EnnvoColors.primaryBlue,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.text.isNotEmpty ? item.text : 'Tap to preview',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, color: fg),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => _setPostPrivacy(item, 'public'),
                      style: TextButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      child: const Text(
                        'Make Public',
                        style: TextStyle(
                          color: EnnvoColors.primaryBlue,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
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
    final showPosts = (_savedFilter == 'all' || _savedFilter == 'posts') && savedFeed.isNotEmpty;
    final showSongs = (_savedFilter == 'all' || _savedFilter == 'songs') && _savedSongs.isNotEmpty;
    final showStickers = (_savedFilter == 'all' || _savedFilter == 'stickers') && _savedStickers.isNotEmpty;
    final showDrafts = (_savedFilter == 'all' || _savedFilter == 'drafts') && _drafts.isNotEmpty;

    if (!showReels && !showPosts && !showSongs && !showStickers && !showDrafts) {
      return [_EmptySliver(icon: Icons.bookmark_border_rounded, message: 'Nothing saved in this section yet', muted: muted)];
    }

    return [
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
          padding: const EdgeInsets.symmetric(horizontal: 12),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 9 / 14,
            ),
            itemCount: savedReels.length,
            itemBuilder: (_, idx) => _ReelGridTile(
              reel: savedReels[idx],
              isDark: isDark,
              fg: fg,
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
          ),
        ),
      ],

      const SliverToBoxAdapter(child: SizedBox(height: 100)),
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

class _ProfileStat extends StatelessWidget {
  final String label;
  final String value;
  final Color fg;
  final Color muted;

  const _ProfileStat({required this.label, required this.value, required this.fg, required this.muted});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700, color: fg)),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 12, color: muted)),
      ],
    );
  }
}

class _ProfileTabButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final Color fg;
  final Color muted;
  final VoidCallback onTap;

  const _ProfileTabButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.fg,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: active ? EnnvoColors.primaryBlue : Colors.transparent,
              width: 2.4,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: active ? EnnvoColors.primaryBlue : muted),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                color: active ? EnnvoColors.primaryBlue : muted,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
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
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _ReelGridTile({
    required this.reel,
    required this.isDark,
    required this.fg,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final thumb = reel.thumbnailUrl ??
        (reel.media.isNotEmpty && !isVideoUrl(reel.media.first) ? reel.media.first : '');
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (thumb.isNotEmpty)
              EnnvoMediaImage(
                source: thumb,
                fit: BoxFit.cover,
                memCacheWidth: 420,
                errorWidget: (_) => Container(color: EnnvoColors.darkCard),
              )
            else
              Container(
                color: isDark ? EnnvoColors.darkCard : const Color(0xFF0F172A),
                padding: const EdgeInsets.all(10),
                child: Center(
                  child: Text(
                    reel.text.isNotEmpty ? reel.text : 'Ennvo Reel',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  ),
                ),
              ),
            const Positioned(
              right: 6,
              top: 6,
              child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(7, 16, 7, 6),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.72),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.play_circle_outline_rounded, color: Colors.white, size: 12),
                    const SizedBox(width: 4),
                    Text(
                      formatCompactCount(reel.viewsCount),
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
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

class _EmptySliver extends StatelessWidget {
  final IconData icon;
  final String message;
  final Color muted;

  const _EmptySliver({required this.icon, required this.message, required this.muted});

  @override
  Widget build(BuildContext context) {
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 46),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 38, color: muted.withValues(alpha: 0.55)),
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
