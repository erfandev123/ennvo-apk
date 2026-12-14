import 'package:cached_network_image/cached_network_image.dart';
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
  });

  @override
  State<ReelShareSheet> createState() => _ReelShareSheetState();
}

class _ReelShareSheetState extends State<ReelShareSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _sentFriendIds = {};
  List<EnnvoUser> _friends = [];
  String _query = '';
  bool _copied = false;

  String get _shareUrl => 'https://ennvo.vercel.app/${widget.reel.type == 'reel' ? 'reels' : 'posts'}/${widget.reel.id}';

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

  Future<void> _sendToFriend(EnnvoUser friend) async {
    if (_sentFriendIds.contains(friend.uid)) return;
    setState(() => _sentFriendIds.add(friend.uid));
    try {
      await ChatService.instance.sendPostToFriend(
        sender: widget.currentUser,
        recipient: friend,
        post: widget.reel,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sent to ${friend.name}'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(milliseconds: 1400),
          ),
        );
      }
    } catch (_) {}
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

    final visibleFriends = _query.trim().isEmpty
        ? _friends
        : _friends
            .where((u) => '${u.name} ${u.username}'.toLowerCase().contains(_query.trim().toLowerCase()))
            .toList();

    final previewThumb = widget.reel.thumbnailUrl ??
        (widget.reel.media.isNotEmpty && widget.reel.type != 'reel' ? widget.reel.media.first : null);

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
            // Header with Copy Link pill matching Web SharePortal
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
              child: Row(
                children: [
                  Text('Share', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: fg)),
                  const Spacer(),
                  GestureDetector(
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: _shareUrl));
                      if (mounted) setState(() => _copied = true);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: _copied
                            ? EnnvoColors.success.withValues(alpha: 0.14)
                            : EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _copied ? Icons.check_rounded : Icons.link_rounded,
                            size: 14,
                            color: _copied ? EnnvoColors.success : EnnvoColors.primaryBlue,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _copied ? 'Copied!' : 'Copy Link',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: _copied ? EnnvoColors.success : EnnvoColors.primaryBlue,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: muted, size: 20),
                  ),
                ],
              ),
            ),

            // Compact Post / Reel Summary Strip
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 18),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: previewThumb != null && previewThumb.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: previewThumb,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            memCacheWidth: 120,
                            errorWidget: (_, __, ___) => _FallbackThumb(),
                          )
                        : _FallbackThumb(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.reel.authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.reel.text.isNotEmpty ? widget.reel.text : 'Ennvo ${widget.reel.type}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Friend search box + horizontal friends send strip
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(fontSize: 13.5, color: fg),
                decoration: InputDecoration(
                  hintText: 'Send to friends...',
                  hintStyle: TextStyle(color: muted, fontSize: 13.5),
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: muted),
                  filled: true,
                  fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                  contentPadding: const EdgeInsets.symmetric(vertical: 9),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            if (visibleFriends.isNotEmpty)
              SizedBox(
                height: 92,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  scrollDirection: Axis.horizontal,
                  itemCount: visibleFriends.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (_, idx) {
                    final f = visibleFriends[idx];
                    final sent = _sentFriendIds.contains(f.uid);
                    return GestureDetector(
                      onTap: () => _sendToFriend(f),
                      child: SizedBox(
                        width: 62,
                        child: Column(
                          children: [
                            Stack(
                              children: [
                                EnnvoAvatar(
                                  imageUrl: f.avatar,
                                  fallbackName: f.name,
                                  radius: 26,
                                  ringColor: sent ? EnnvoColors.primaryBlue : null,
                                ),
                                if (sent)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: const BoxDecoration(
                                        color: EnnvoColors.primaryBlue,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.check_rounded, size: 12, color: Colors.white),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              sent ? 'Sent' : f.name.split(' ').first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: sent ? EnnvoColors.primaryBlue : fg,
                                fontWeight: sent ? FontWeight.w500 : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

            const Divider(height: 20),

            // Bottom Actions Strip
            SizedBox(
              height: 86,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                scrollDirection: Axis.horizontal,
                children: [
                  _ShareActionCircle(
                    icon: Icons.repeat_rounded,
                    label: widget.isReposted ? 'Reposted' : 'Repost',
                    active: widget.isReposted,
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onToggleRepost();
                    },
                  ),
                  const SizedBox(width: 16),
                  _ShareActionCircle(
                    icon: widget.isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    label: widget.isSaved ? 'Saved' : 'Save',
                    active: widget.isSaved,
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onToggleSave();
                    },
                  ),
                  const SizedBox(width: 16),
                  _ShareActionCircle(
                    icon: Icons.add_circle_outline_rounded,
                    label: 'Story',
                    onTap: _addToStory,
                  ),
                  const SizedBox(width: 16),
                  _ShareActionCircle(
                    icon: Icons.share_rounded,
                    label: 'Share App',
                    onTap: () {
                      Navigator.of(context).pop();
                      Share.share('${widget.reel.authorName} on Ennvo: $_shareUrl');
                    },
                  ),
                  const SizedBox(width: 16),
                  _ShareActionCircle(
                    icon: Icons.visibility_off_outlined,
                    label: 'Not interested',
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onNotInterested();
                    },
                  ),
                  if (isOwner && widget.onDelete != null) ...[
                    const SizedBox(width: 16),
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
        ),
      ),
    );
  }
}

class _FallbackThumb extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
      child: const Icon(Icons.play_arrow_rounded, color: EnnvoColors.primaryBlue),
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
