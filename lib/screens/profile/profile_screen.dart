import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/chat_service.dart';
import '../../services/drafts_and_songs_service.dart';
import '../../services/reels_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';
import '../create/reel_story_studio_screen.dart';
import '../messages/chat_screen.dart';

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
  List<ReelPost> _saved = [];
  List<EnnvoDraftItem> _drafts = const [];
  bool _loading = true;
  bool _following = false;
  int _tab = 0; // 0: Posts, 1: Reels, 2: Saved

  bool get _isOwn => _profile.uid == widget.currentUser.uid;

  @override
  void initState() {
    super.initState();
    _profile = widget.targetUser ?? widget.currentUser;
    DraftsService.instance.version.addListener(_onDraftsChanged);
    _load();
  }

  @override
  void dispose() {
    DraftsService.instance.version.removeListener(_onDraftsChanged);
    super.dispose();
  }

  void _onDraftsChanged() {
    if (_isOwn) {
      DraftsService.instance.loadDrafts().then((list) {
        if (mounted) setState(() => _drafts = list);
      });
    }
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = widget.targetUser ?? widget.currentUser;
    if (incoming.uid != _profile.uid ||
        incoming.name != _profile.name ||
        incoming.avatar != _profile.avatar ||
        incoming.banner != _profile.banner ||
        incoming.bio != _profile.bio ||
        incoming.location != _profile.location) {
      _profile = incoming;
      _load();
    }
  }

  Future<void> _load() async {
    final freshProfile = await UserService.instance.fetchUser(_profile.uid);
    final posts = await UserService.instance.fetchUserPosts(_profile.uid);
    final saved = _isOwn ? await UserService.instance.fetchSavedPosts(_profile.uid) : const <ReelPost>[];
    final drafts = _isOwn ? await DraftsService.instance.loadDrafts() : const <EnnvoDraftItem>[];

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
      _saved = saved;
      _drafts = drafts;
      _following = isFollowing;
      _loading = false;
    });
  }

  Future<void> _openDraftsSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          height: MediaQuery.of(ctx).size.height * 0.65,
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
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
                  child: Row(
                    children: [
                      const Icon(Icons.bookmark_rounded, color: EnnvoColors.primaryBlue),
                      const SizedBox(width: 8),
                      Text(
                        'Drafts (${_drafts.length})',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded, color: muted),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _drafts.isEmpty
                      ? Center(
                          child: Text(
                            'No saved drafts yet',
                            style: TextStyle(color: muted, fontSize: 14),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                          itemCount: _drafts.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: muted.withValues(alpha: 0.14),
                          ),
                          itemBuilder: (_, idx) {
                            final draft = _drafts[idx];
                            final thumb = draft.coverDataUri.isNotEmpty
                                ? draft.coverDataUri
                                : (draft.photoDataUris.isNotEmpty ? draft.photoDataUris.first : '');
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 52,
                                  height: 60,
                                  child: thumb.isNotEmpty
                                      ? EnnvoMediaImage(source: thumb, fit: BoxFit.cover)
                                      : Container(
                                          color: EnnvoColors.primaryBlue.withValues(alpha: 0.15),
                                          child: Icon(
                                            draft.kind == 'story'
                                                ? Icons.auto_stories_rounded
                                                : Icons.movie_creation_outlined,
                                            color: EnnvoColors.primaryBlue,
                                          ),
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
                                  final updated = await DraftsService.instance.loadDrafts();
                                  if (mounted) setState(() => _drafts = updated);
                                  if (ctx.mounted) setSheetState(() {});
                                },
                                icon: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger, size: 20),
                              ),
                              onTap: () {
                                Navigator.of(ctx).pop();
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
            ),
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
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Text(
              followers ? 'Followers' : 'Following',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
            const Divider(),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Text('No users to display'),
              )
            else
              SizedBox(
                height: 280,
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, idx) {
                    final u = list[idx];
                    return ListTile(
                      leading: EnnvoAvatar(imageUrl: u.avatar, fallbackName: u.name, radius: 19),
                      title: Text(u.name),
                      subtitle: Text('@${u.username}'),
                    );
                  },
                ),
              ),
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

    final feedPosts = _posts.where((p) => p.type != 'reel').toList();
    final reelPosts = _posts.where((p) => p.type == 'reel').toList();
    final activeList = _tab == 0 ? feedPosts : (_tab == 1 ? reelPosts : _saved);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
      backgroundColor: bg,
      body: RefreshIndicator(
        color: EnnvoColors.primaryBlue,
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            // Cover Banner + Back / Settings Action
            SliverToBoxAdapter(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    height: 150 + MediaQuery.of(context).padding.top * 0.4,
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [EnnvoColors.royalBlue, EnnvoColors.deepRoyalBlue, EnnvoColors.skyAccent],
                      ),
                    ),
                    child: _profile.banner.isNotEmpty
                        ? EnnvoMediaImage(
                            source: _profile.banner,
                            fit: BoxFit.cover,
                            memCacheWidth: 900,
                          )
                        : null,
                  ),
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 8,
                    left: 12,
                    right: 12,
                    child: Row(
                      children: [
                        if (widget.targetUser != null)
                          GestureDetector(
                            onTap: () => Navigator.of(context).pop(),
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.35),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                            ),
                          ),
                        const Spacer(),
                        if (_isOwn && widget.onOpenSettings != null)
                          GestureDetector(
                            onTap: widget.onOpenSettings,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.35),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const EnnvoSettingsIcon(size: 19, color: Colors.white),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Positioned(
                    bottom: -38,
                    left: 20,
                    child: EnnvoAvatar(
                      imageUrl: _profile.avatar,
                      fallbackName: _profile.name,
                      radius: 42,
                      ringColor: bg,
                      ringWidth: 4,
                    ),
                  ),
                ],
              ),
            ),

            // Profile Identity + Bio + Stats + Actions
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 46, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _profile.name,
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: fg),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (_profile.isVerified) ...[
                          const SizedBox(width: 5),
                          const EnnvoVerifiedBadge(size: 18),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('@${_profile.username}', style: TextStyle(fontSize: 13.5, color: muted)),
                    if (_profile.bio.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(_profile.bio, style: TextStyle(fontSize: 13.5, color: fg, height: 1.4)),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 14, color: EnnvoColors.primaryBlue),
                        const SizedBox(width: 4),
                        Text(_profile.location, style: TextStyle(fontSize: 12.5, color: muted)),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Stats
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.symmetric(horizontal: BorderSide(color: divider)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _ProfileStat(label: 'Posts', value: formatCompactCount(_posts.length > _profile.postsCount ? _posts.length : _profile.postsCount), fg: fg, muted: muted),
                          GestureDetector(
                            onTap: () => _openFollowList(followers: true),
                            child: _ProfileStat(label: 'Followers', value: formatCompactCount(_profile.followersCount), fg: fg, muted: muted),
                          ),
                          GestureDetector(
                            onTap: () => _openFollowList(followers: false),
                            child: _ProfileStat(label: 'Following', value: formatCompactCount(_profile.followingCount), fg: fg, muted: muted),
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
                            child: OutlinedButton(
                              onPressed: widget.onOpenSettings,
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: divider),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                              ),
                              child: Text('Edit Profile', style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w500)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                Share.share('Check out @${_profile.username} on Ennvo: https://ennvo.vercel.app/@${_profile.username}');
                              },
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: divider),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                              ),
                              child: Text('Share Profile', style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w500)),
                            ),
                          ),
                        ] else ...[
                          Expanded(
                            child: ElevatedButton(
                              onPressed: _toggleFollow,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _following ? (isDark ? Colors.white10 : const Color(0xFFF1F5F9)) : EnnvoColors.primaryBlue,
                                foregroundColor: _following ? fg : Colors.white,
                                elevation: 0,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                              ),
                              child: Text(_following ? 'Following' : 'Follow', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _openMessage,
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: divider),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                              ),
                              icon: const EnnvoSendIcon(size: 16, color: EnnvoColors.primaryBlue),
                              label: Text('Message', style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w500)),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),

                    if (_isOwn && _drafts.isNotEmpty) ...[
                      GestureDetector(
                        onTap: _openDraftsSheet,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            color: EnnvoColors.primaryBlue.withValues(alpha: isDark ? 0.16 : 0.08),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: EnnvoColors.primaryBlue.withValues(alpha: 0.24),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: const Icon(Icons.bookmark_rounded, color: EnnvoColors.primaryBlue, size: 18),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Drafts (${_drafts.length})',
                                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg),
                                    ),
                                    Text(
                                      'Saved Reels & Stories ready to finish',
                                      style: TextStyle(fontSize: 12, color: muted),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, color: muted),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Profile Media Tabs
                    Row(
                      children: [
                        _GridTab(label: 'Posts', active: _tab == 0, fg: fg, muted: muted, onTap: () => setState(() => _tab = 0)),
                        _GridTab(label: 'Reels', active: _tab == 1, fg: fg, muted: muted, onTap: () => setState(() => _tab = 1)),
                        if (_isOwn)
                          _GridTab(label: 'Saved', active: _tab == 2, fg: fg, muted: muted, onTap: () => setState(() => _tab = 2)),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            if (_loading)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator(color: EnnvoColors.primaryBlue)),
              )
            else if (activeList.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 42),
                  child: Center(
                    child: Text(
                      _tab == 0 ? 'No posts yet' : _tab == 1 ? 'No reels yet' : 'No saved items yet',
                      style: TextStyle(color: muted, fontSize: 14),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                    childAspectRatio: 0.82,
                  ),
                  itemCount: activeList.length,
                  itemBuilder: (_, idx) {
                    final item = activeList[idx];
                    final thumb = item.thumbnailUrl ?? (item.media.isNotEmpty && !isVideoUrl(item.media.first) ? item.media.first : '');
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: thumb.isNotEmpty
                          ? Stack(
                              fit: StackFit.expand,
                              children: [
                                EnnvoMediaImage(
                                  source: thumb,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 320,
                                  errorWidget: (_) => Container(color: EnnvoColors.softBlueWash),
                                ),
                                if (item.type == 'reel')
                                  const Positioned(
                                    right: 6,
                                    top: 6,
                                    child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 18),
                                  ),
                              ],
                            )
                          : Container(
                              color: isDark ? EnnvoColors.darkCard : const Color(0xFFF1F5F9),
                              padding: const EdgeInsets.all(8),
                              child: Center(
                                child: Text(
                                  item.text,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11, color: fg),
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
        Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: fg)),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 12, color: muted)),
      ],
    );
  }
}

class _GridTab extends StatelessWidget {
  final String label;
  final bool active;
  final Color fg;
  final Color muted;
  final VoidCallback onTap;

  const _GridTab({
    required this.label,
    required this.active,
    required this.fg,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  color: active ? EnnvoColors.primaryBlue : muted,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Container(
              height: 2.2,
              color: active ? EnnvoColors.primaryBlue : Colors.transparent,
            ),
          ],
        ),
      ),
    );
  }
}
