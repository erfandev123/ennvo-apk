import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/ennvo_user.dart';
import '../../models/reel_post.dart';
import '../../services/chat_service.dart';
import '../../services/feed_service.dart';
import '../../services/search_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_avatar.dart';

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
  final Set<String> _selectedFriendIds = {};
  List<EnnvoUser> _friends = [];
  String _query = '';
  bool _sending = false;

  String get _shareUrl =>
      'https://ennvo.vercel.app/${widget.reel.type == 'reel' ? 'reels' : 'posts'}/${widget.reel.id}';

  @override
  void initState() {
    super.initState();
    _loadFriends();
  }

  Future<void> _loadFriends() async {
    final all = await SearchService.instance.fetchUsersDirectory(limitCount: 30);
    if (!mounted) return;
    setState(() {
      _friends = all.where((u) => u.uid != widget.currentUser.uid).toList();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendToSelectedFriends() async {
    if (_sending || _selectedFriendIds.isEmpty) return;
    setState(() => _sending = true);
    final targets = _friends.where((f) => _selectedFriendIds.contains(f.uid)).toList();
    try {
      await Future.wait(
        targets.map(
          (friend) => ChatService.instance.sendPostToFriend(
            sender: widget.currentUser,
            recipient: friend,
            post: widget.reel,
          ),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            targets.length == 1
                ? 'Sent to ${targets.first.name}'
                : 'Sent to ${targets.length} friends',
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _sending = false);
    }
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

    final visibleFriends = _query.trim().isEmpty
        ? _friends
        : _friends
            .where((u) => '${u.name} ${u.username}'.toLowerCase().contains(_query.trim().toLowerCase()))
            .toList();

    return Container(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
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

            // Top Search Bar (no copy link or reel preview box above it)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(fontSize: 13.5, color: fg),
                decoration: InputDecoration(
                  hintText: 'Search friends...',
                  hintStyle: TextStyle(color: muted, fontSize: 13.5),
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: muted),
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

            // Selectable Friends Row
            if (visibleFriends.isNotEmpty)
              SizedBox(
                height: 94,
                child: ListView.separated(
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

            const Divider(height: 18),

            // If friend(s) selected -> show fast Send button; otherwise show action circles
            if (hasSelection)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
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
                        : const Icon(Icons.send_rounded, size: 18),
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
                      icon: widget.isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                      label: widget.isSaved ? 'Saved' : 'Save',
                      active: widget.isSaved,
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onToggleSave();
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      icon: Icons.visibility_off_outlined,
                      label: 'Not interested',
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onNotInterested();
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      icon: Icons.repeat_rounded,
                      label: widget.isReposted ? 'Reposted' : 'Repost',
                      active: widget.isReposted,
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onToggleRepost();
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      icon: Icons.add_circle_outline_rounded,
                      label: 'Story',
                      onTap: _addToStory,
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      icon: Icons.share_rounded,
                      label: 'Share',
                      onTap: () {
                        Navigator.of(context).pop();
                        Share.share('${widget.reel.authorName} on Ennvo: $_shareUrl');
                      },
                    ),
                    const SizedBox(width: 14),
                    _ShareActionCircle(
                      icon: Icons.link_rounded,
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
                      icon: Icons.settings_outlined,
                      label: 'Settings',
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onOpenSettings?.call();
                      },
                    ),
                    if (isOwner && widget.onDelete != null) ...[
                      const SizedBox(width: 14),
                      _ShareActionCircle(
                        icon: Icons.delete_outline_rounded,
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
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}

class _ShareActionCircle extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool isDanger;

  const _ShareActionCircle({
    required this.icon,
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
              child: Icon(icon, color: tint, size: 22),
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
