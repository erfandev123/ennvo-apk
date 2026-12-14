import 'package:flutter/material.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../services/chat_service.dart';
import '../../services/search_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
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
  List<EnnvoUser> _activePeople = [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadPeople();
  }

  Future<void> _loadPeople() async {
    final users = await SearchService.instance.fetchUsersDirectory(limitCount: 25);
    if (!mounted) return;
    setState(() {
      _activePeople = users.where((u) => u.uid != widget.currentUser.uid).toList();
    });
  }

  @override
  void dispose() {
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
        title: Text(
          'Inbox',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w500, color: fg),
        ),
        actions: [
          IconButton(
            onPressed: _loadPeople,
            icon: Icon(Icons.refresh_rounded, color: muted, size: 21),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(fontSize: 14, color: fg),
              decoration: InputDecoration(
                hintText: 'Search messages or friends...',
                hintStyle: TextStyle(color: muted, fontSize: 13.5),
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 8),
                  child: EnnvoSearchIcon(size: 18, color: muted, bold: true),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                filled: true,
                fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          // Active Friends / Quick DM Strip
          if (_activePeople.isNotEmpty)
            SizedBox(
              height: 92,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: _activePeople.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (_, idx) {
                  final u = _activePeople[idx];
                  return GestureDetector(
                    onTap: () => _openDirectUser(u),
                    child: SizedBox(
                      width: 60,
                      child: Column(
                        children: [
                          EnnvoAvatar(
                            imageUrl: u.avatar,
                            fallbackName: u.name,
                            radius: 26,
                            showOnlineDot: true,
                            isOnline: u.isOnline,
                            ringColor: EnnvoColors.primaryBlue.withValues(alpha: 0.4),
                            ringWidth: 1.5,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            u.name.split(' ').first,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: fg),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

          Divider(height: 1, color: divider),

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
                  return const Center(child: CircularProgressIndicator(color: EnnvoColors.primaryBlue));
                }

                if (list.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EnnvoIonChatIcon(size: 42, color: muted.withValues(alpha: 0.35)),
                        const SizedBox(height: 10),
                        Text('No conversations yet', style: TextStyle(fontSize: 15, color: fg)),
                        const SizedBox(height: 4),
                        Text('Tap a friend above to start chatting', style: TextStyle(fontSize: 13, color: muted)),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: 90),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => Divider(height: 1, indent: 76, color: divider),
                  itemBuilder: (_, idx) {
                    final conv = list[idx];
                    final title = conv.displayTitle(widget.currentUser.uid);
                    final avatar = conv.displayAvatar(widget.currentUser.uid);
                    final unread = conv.unreadFor(widget.currentUser.uid);

                    return ListTile(
                      onTap: () => _openConv(conv),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      leading: EnnvoAvatar(
                        imageUrl: avatar,
                        fallbackName: title,
                        radius: 25,
                      ),
                      title: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                      subtitle: Text(
                        conv.lastMessage.isNotEmpty ? conv.lastMessage : 'Start a conversation',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: unread > 0 ? fg : muted,
                          fontWeight: unread > 0 ? FontWeight.w500 : FontWeight.w400,
                        ),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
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
                                unread > 99 ? '99+' : unread.toString(),
                                style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
