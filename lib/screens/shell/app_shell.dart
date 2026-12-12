import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../reels/reels_screen.dart';

class EnnvoAppShell extends StatefulWidget {
  final EnnvoUser currentUser;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onSignedOut;

  const EnnvoAppShell({
    super.key,
    required this.currentUser,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onSignedOut,
  });

  @override
  State<EnnvoAppShell> createState() => _EnnvoAppShellState();
}

class _EnnvoAppShellState extends State<EnnvoAppShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final isReels = _tabIndex == 0;
    final isDark = isReels || Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : EnnvoColors.lightCanvas,
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ReelsScreen(
            currentUser: widget.currentUser,
            isScreenVisible: _tabIndex == 0,
          ),
          const _UpcomingModuleView(
            icon: Icons.dynamic_feed_rounded,
            title: 'Feed & Stories',
            subtitle: 'Reels & Auth are live now. Feed, Stories & Mini Chat are queued next in our step-by-step build.',
          ),
          const _UpcomingModuleView(
            icon: Icons.search_rounded,
            title: 'Search & Nearby Friends',
            subtitle: 'Fast instant search and nearby city discovery are ready to be connected next.',
          ),
          const _UpcomingModuleView(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Messages & Calls',
            subtitle: 'Real-time Ennvo chats, reaction menu & calling will plug directly into this tab next.',
          ),
          _AccountProfilePreview(
            user: widget.currentUser,
            themeMode: widget.themeMode,
            onThemeModeChanged: widget.onThemeModeChanged,
            onSignOut: () async {
              await AuthService.instance.signOut();
              widget.onSignedOut();
            },
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0A0C10) : Colors.white,
          border: Border(
            top: BorderSide(
              color: isDark ? Colors.white.withValues(alpha: 0.1) : EnnvoColors.lightDivider,
              width: 0.8,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _NavIconItem(
                  icon: Icons.play_circle_fill_rounded,
                  label: 'Reels',
                  selected: _tabIndex == 0,
                  isDark: isDark,
                  onTap: () => setState(() => _tabIndex = 0),
                ),
                _NavIconItem(
                  icon: Icons.home_rounded,
                  label: 'Feed',
                  selected: _tabIndex == 1,
                  isDark: isDark,
                  onTap: () => setState(() => _tabIndex = 1),
                ),
                _NavIconItem(
                  icon: Icons.search_rounded,
                  label: 'Search',
                  selected: _tabIndex == 2,
                  isDark: isDark,
                  onTap: () => setState(() => _tabIndex = 2),
                ),
                _NavIconItem(
                  icon: Icons.send_rounded,
                  label: 'Inbox',
                  selected: _tabIndex == 3,
                  isDark: isDark,
                  onTap: () => setState(() => _tabIndex = 3),
                ),
                _NavIconItem(
                  icon: Icons.person_rounded,
                  label: 'Profile',
                  selected: _tabIndex == 4,
                  isDark: isDark,
                  onTap: () => setState(() => _tabIndex = 4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavIconItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  const _NavIconItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = EnnvoColors.primaryBlue;
    final mutedColor = isDark ? Colors.white.withValues(alpha: 0.58) : EnnvoColors.lightTextMuted;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24, color: selected ? activeColor : mutedColor),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                color: selected ? activeColor : mutedColor,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpcomingModuleView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _UpcomingModuleView({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: EnnvoColors.primaryBlue),
            ),
            const SizedBox(height: 16),
            Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: fg)),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: muted, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountProfilePreview extends StatelessWidget {
  final EnnvoUser user;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onSignOut;

  const _AccountProfilePreview({
    required this.user,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: EnnvoColors.softBlueWash,
                backgroundImage: CachedNetworkImageProvider(user.avatar),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            user.name,
                            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w500, color: fg),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (user.isVerified) ...[
                          const SizedBox(width: 5),
                          const Icon(Icons.verified_rounded, size: 18, color: EnnvoColors.primaryBlue),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('@${user.username}', style: TextStyle(fontSize: 13.5, color: muted)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 14, color: EnnvoColors.primaryBlue),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            user.location,
                            style: TextStyle(fontSize: 12.5, color: muted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Divider(height: 1, color: divider),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _StatColumn(label: 'Posts', value: formatCompactCount(user.postsCount), fg: fg, muted: muted),
                _StatColumn(label: 'Followers', value: formatCompactCount(user.followersCount), fg: fg, muted: muted),
                _StatColumn(label: 'Following', value: formatCompactCount(user.followingCount), fg: fg, muted: muted),
              ],
            ),
          ),
          Divider(height: 1, color: divider),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.dark_mode_outlined, color: EnnvoColors.primaryBlue),
            title: Text('Dark Mode', style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
            subtitle: Text('Switch between clean light & dark mode', style: TextStyle(fontSize: 12.5, color: muted)),
            trailing: Switch(
              value: themeMode == ThemeMode.dark,
              thumbColor: const WidgetStatePropertyAll<Color>(Colors.white),
              trackColor: WidgetStateProperty.resolveWith<Color?>(
                (states) => states.contains(WidgetState.selected) ? EnnvoColors.primaryBlue : null,
              ),
              onChanged: (v) => onThemeModeChanged(v ? ThemeMode.dark : ThemeMode.light),
            ),
          ),
          Divider(height: 1, color: divider),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.logout_rounded, color: EnnvoColors.danger),
            title: const Text('Log Out', style: TextStyle(color: EnnvoColors.danger, fontWeight: FontWeight.w500)),
            subtitle: Text('Return to Ennvo sign-in screen', style: TextStyle(fontSize: 12.5, color: muted)),
            onTap: onSignOut,
          ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  final String label;
  final String value;
  final Color fg;
  final Color muted;

  const _StatColumn({required this.label, required this.value, required this.fg, required this.muted});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 12, color: muted)),
      ],
    );
  }
}
