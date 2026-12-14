import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../services/chat_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../create/create_screen.dart';
import '../feed/feed_screen.dart';
import '../messages/messages_screen.dart';
import '../profile/profile_screen.dart';
import '../profile/settings_screen.dart';
import '../reels/reels_screen.dart';
import '../search/search_screen.dart';

class EnnvoAppShell extends StatefulWidget {
  final EnnvoUser currentUser;
  final ThemeMode themeMode;
  final String navStyle;
  final bool dataSaver;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<String> onNavStyleChanged;
  final ValueChanged<bool> onDataSaverChanged;
  final VoidCallback onSignedOut;

  const EnnvoAppShell({
    super.key,
    required this.currentUser,
    required this.themeMode,
    required this.navStyle,
    required this.dataSaver,
    required this.onThemeModeChanged,
    required this.onNavStyleChanged,
    required this.onDataSaverChanged,
    required this.onSignedOut,
  });

  @override
  State<EnnvoAppShell> createState() => _EnnvoAppShellState();
}

class _EnnvoAppShellState extends State<EnnvoAppShell> {
  // Exact Web Ennvo mobile order:
  // 0: Home (Reels), 1: Feed, (Create modal button in center), 2: Inbox, 3: Profile
  int _tabIndex = 0;
  late EnnvoUser _user;
  int _unreadMessages = 0;
  StreamSubscription<List<ChatConversation>>? _convSub;

  @override
  void initState() {
    super.initState();
    _user = widget.currentUser;
    _convSub = ChatService.instance.subscribeConversations(_user.uid).listen((list) {
      var total = 0;
      for (final c in list) {
        total += c.unreadFor(_user.uid);
      }
      if (mounted && total != _unreadMessages) {
        setState(() => _unreadMessages = total);
      }
    });
  }

  @override
  void dispose() {
    _convSub?.cancel();
    super.dispose();
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          currentUser: _user,
          onOpenProfile: _openUserProfile,
        ),
      ),
    );
  }

  void _openUserProfile(EnnvoUser target) {
    if (target.uid == _user.uid) {
      setState(() => _tabIndex = 3);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          currentUser: _user,
          targetUser: target,
        ),
      ),
    );
  }

  void _openCreateModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateContentSheet(
        currentUser: _user,
        initialMode: _tabIndex == 0 ? 'reel' : 'post',
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          currentUser: _user,
          themeMode: widget.themeMode,
          navStyle: widget.navStyle,
          dataSaver: widget.dataSaver,
          onThemeModeChanged: widget.onThemeModeChanged,
          onNavStyleChanged: widget.onNavStyleChanged,
          onDataSaverChanged: widget.onDataSaverChanged,
          onUserUpdated: (updated) => setState(() => _user = updated),
          onSignOut: () async {
            await AuthService.instance.signOut();
            widget.onSignedOut();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isReels = _tabIndex == 0;
    final isDarkNav = isReels || Theme.of(context).brightness == Brightness.dark;
    final isGlass = widget.navStyle == 'glass';

    return Scaffold(
      extendBody: isGlass,
      backgroundColor: isReels ? Colors.black : (Theme.of(context).brightness == Brightness.dark ? EnnvoColors.darkCanvas : EnnvoColors.lightCanvas),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ReelsScreen(
            currentUser: _user,
            isScreenVisible: _tabIndex == 0,
            onOpenSearch: _openSearch,
            onOpenProfile: _openUserProfile,
          ),
          FeedScreen(
            currentUser: _user,
            onOpenSearch: _openSearch,
            onOpenProfile: _openUserProfile,
          ),
          MessagesScreen(
            currentUser: _user,
            onOpenProfile: _openUserProfile,
          ),
          ProfileScreen(
            currentUser: _user,
            onOpenSettings: _openSettings,
            onUserUpdated: (updated) => setState(() => _user = updated),
          ),
        ],
      ),
      bottomNavigationBar: isGlass
          ? _FloatingGlassNavBar(
              tabIndex: _tabIndex,
              isDarkNav: isDarkNav,
              user: _user,
              unreadBadge: _unreadMessages,
              onSelectTab: (idx) => setState(() => _tabIndex = idx),
              onCreateTap: _openCreateModal,
            )
          : _ClassicBottomNavBar(
              tabIndex: _tabIndex,
              isReels: isReels,
              isDarkNav: isDarkNav,
              user: _user,
              unreadBadge: _unreadMessages,
              onSelectTab: (idx) => setState(() => _tabIndex = idx),
              onCreateTap: _openCreateModal,
            ),
    );
  }
}

class _ClassicBottomNavBar extends StatelessWidget {
  final int tabIndex;
  final bool isReels;
  final bool isDarkNav;
  final EnnvoUser user;
  final int unreadBadge;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onCreateTap;

  const _ClassicBottomNavBar({
    required this.tabIndex,
    required this.isReels,
    required this.isDarkNav,
    required this.user,
    required this.unreadBadge,
    required this.onSelectTab,
    required this.onCreateTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isReels
        ? Colors.black
        : (isDarkNav ? EnnvoColors.darkNavBg : Colors.white);
    final borderTop = isReels
        ? Colors.transparent
        : (isDarkNav ? EnnvoColors.darkDivider : const Color(0xFFE5E7EB));

    Color iconColor(bool active) {
      if (isDarkNav) return active ? Colors.white : const Color(0xFF9CA3AF);
      return active ? EnnvoColors.skyDeep : const Color(0xFF9CA3AF);
    }

    final dotColor = isDarkNav ? Colors.white : EnnvoColors.primaryBlue;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: borderTop, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              Expanded(
                child: _ClassicNavSlot(
                  active: tabIndex == 0,
                  dotColor: dotColor,
                  onTap: () => onSelectTab(0),
                  child: EnnvoNavHomeIcon(
                    size: 23,
                    filled: tabIndex == 0,
                    color: iconColor(tabIndex == 0),
                  ),
                ),
              ),
              Expanded(
                child: _ClassicNavSlot(
                  active: tabIndex == 1,
                  dotColor: dotColor,
                  onTap: () => onSelectTab(1),
                  child: EnnvoNavFeedIcon(
                    size: 23,
                    filled: tabIndex == 1,
                    color: iconColor(tabIndex == 1),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: onCreateTap,
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: Container(
                      width: 38,
                      height: 30,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        gradient: const LinearGradient(
                          begin: Alignment.bottomLeft,
                          end: Alignment.topRight,
                          colors: [EnnvoColors.skyAccent, EnnvoColors.primaryBlue, EnnvoColors.deepRoyalBlue],
                        ),
                      ),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _ClassicNavSlot(
                  active: tabIndex == 2,
                  dotColor: dotColor,
                  onTap: () => onSelectTab(2),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      EnnvoNavMessageIcon(
                        size: 23,
                        filled: tabIndex == 2,
                        color: iconColor(tabIndex == 2),
                      ),
                      if (unreadBadge > 0)
                        Positioned(
                          top: -4,
                          right: -7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: EnnvoColors.unreadRed,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.white, width: 1.2),
                            ),
                            child: Text(
                              unreadBadge > 99 ? '99+' : unreadBadge.toString(),
                              style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: _ClassicNavSlot(
                  active: tabIndex == 3,
                  dotColor: dotColor,
                  onTap: () => onSelectTab(3),
                  child: EnnvoAvatar(
                    imageUrl: user.avatar,
                    fallbackName: user.name,
                    radius: 12.5,
                    ringColor: tabIndex == 3 ? EnnvoColors.primaryBlue : null,
                    ringWidth: 2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClassicNavSlot extends StatelessWidget {
  final bool active;
  final Color dotColor;
  final VoidCallback onTap;
  final Widget child;

  const _ClassicNavSlot({
    required this.active,
    required this.dotColor,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        alignment: Alignment.center,
        children: [
          child,
          Positioned(
            bottom: 5,
            child: AnimatedScale(
              scale: active ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 160),
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FloatingGlassNavBar extends StatelessWidget {
  final int tabIndex;
  final bool isDarkNav;
  final EnnvoUser user;
  final int unreadBadge;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onCreateTap;

  const _FloatingGlassNavBar({
    required this.tabIndex,
    required this.isDarkNav,
    required this.user,
    required this.unreadBadge,
    required this.onSelectTab,
    required this.onCreateTap,
  });

  @override
  Widget build(BuildContext context) {
    final pillBg = isDarkNav ? Colors.black : Colors.white;
    final pillBorder = isDarkNav ? Colors.white.withValues(alpha: 0.14) : const Color(0xFFE2E8F0);
    final activePill = isDarkNav ? Colors.white.withValues(alpha: 0.16) : EnnvoColors.primaryBlue.withValues(alpha: 0.12);

    Color iconColor(bool active) {
      if (isDarkNav) return active ? Colors.white : Colors.white.withValues(alpha: 0.6);
      return active ? EnnvoColors.skyDeep : const Color(0xFF64748B);
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Center(
          heightFactor: 1,
          child: Container(
            width: 318,
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: pillBorder),
            ),
            child: Row(
              children: [
                _glassSlot(
                  active: tabIndex == 0,
                  activeBg: activePill,
                  onTap: () => onSelectTab(0),
                  child: EnnvoNavHomeIcon(size: 21, filled: tabIndex == 0, color: iconColor(tabIndex == 0)),
                ),
                _glassSlot(
                  active: tabIndex == 1,
                  activeBg: activePill,
                  onTap: () => onSelectTab(1),
                  child: EnnvoNavFeedIcon(size: 21, filled: tabIndex == 1, color: iconColor(tabIndex == 1)),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: onCreateTap,
                    child: Center(
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [EnnvoColors.skyAccent, EnnvoColors.primaryBlue, EnnvoColors.deepRoyalBlue],
                          ),
                        ),
                        child: const Icon(Icons.add_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                  ),
                ),
                _glassSlot(
                  active: tabIndex == 2,
                  activeBg: activePill,
                  onTap: () => onSelectTab(2),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      EnnvoNavMessageIcon(size: 21, filled: tabIndex == 2, color: iconColor(tabIndex == 2)),
                      if (unreadBadge > 0)
                        Positioned(
                          top: -4,
                          right: -7,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: EnnvoColors.unreadRed,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              unreadBadge > 99 ? '99+' : unreadBadge.toString(),
                              style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _glassSlot(
                  active: tabIndex == 3,
                  activeBg: activePill,
                  onTap: () => onSelectTab(3),
                  child: EnnvoAvatar(
                    imageUrl: user.avatar,
                    fallbackName: user.name,
                    radius: 12,
                    ringColor: tabIndex == 3 ? EnnvoColors.primaryBlue : null,
                    ringWidth: 2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _glassSlot({
    required bool active,
    required Color activeBg,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: double.infinity,
          decoration: BoxDecoration(
            color: active ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }
}
