import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_pickers.dart';
import 'edit_profile_screen.dart';

class SettingsScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final ThemeMode themeMode;
  final String navStyle; // 'classic' | 'glass'
  final bool dataSaver;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<String> onNavStyleChanged;
  final ValueChanged<bool> onDataSaverChanged;
  final ValueChanged<EnnvoUser> onUserUpdated;
  final VoidCallback onSignOut;

  const SettingsScreen({
    super.key,
    required this.currentUser,
    required this.themeMode,
    required this.navStyle,
    required this.dataSaver,
    required this.onThemeModeChanged,
    required this.onNavStyleChanged,
    required this.onDataSaverChanged,
    required this.onUserUpdated,
    required this.onSignOut,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  late EnnvoUser _user;
  late bool _isPrivate;
  late bool _isOnline;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _user = widget.currentUser;
    _isPrivate = _user.isPrivate;
    _isOnline = _user.isOnline;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openEditProfile() async {
    final updated = await Navigator.of(context).push<EnnvoUser>(
      MaterialPageRoute(
        builder: (_) => EditProfileScreen(currentUser: _user),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _user = updated);
      widget.onUserUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated'), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> _openVerificationSheet() async {
    if (_user.isDemo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create an account to request verification'), behavior: SnackBarBehavior.floating),
      );
      return;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    var badgeType = 'verified';
    var category = 'Creator / Public Figure';
    final reasonCtrl = TextEditingController();
    var submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          decoration: BoxDecoration(
            gradient: ennvoSheetGradient(isDark),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const EnnvoVerifiedBadge(size: 22),
                      const SizedBox(width: 8),
                      Text('Ennvo Verification', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg)),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded, color: muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_user.isVerified || _user.verificationStatus == 'pending')
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        _user.isVerified
                            ? 'Your account is already verified on Ennvo.'
                            : 'Your verification request is currently under review.',
                        style: TextStyle(color: fg, fontSize: 13.5),
                      ),
                    )
                  else ...[
                    Text('Select badge type', style: TextStyle(fontSize: 12.5, color: muted)),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'verified', label: Text('Verified Badge')),
                        ButtonSegment(value: 'creator', label: Text('Creator Badge')),
                      ],
                      selected: {badgeType},
                      showSelectedIcon: false,
                      onSelectionChanged: (v) => setSheetState(() => badgeType = v.first),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      value: category,
                      decoration: InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Creator / Public Figure', child: Text('Creator / Public Figure')),
                        DropdownMenuItem(value: 'Music & Artist', child: Text('Music & Artist')),
                        DropdownMenuItem(value: 'Tech & Developer', child: Text('Tech & Developer')),
                        DropdownMenuItem(value: 'Brand / Community', child: Text('Brand / Community')),
                      ],
                      onChanged: (v) {
                        if (v != null) setSheetState(() => category = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonCtrl,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: 'Why should this account be verified?',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: submitting
                          ? null
                          : () async {
                              if (reasonCtrl.text.trim().isEmpty) return;
                              setSheetState(() => submitting = true);
                              await UserService.instance.submitVerificationRequest(
                                user: _user,
                                badgeType: badgeType,
                                category: category,
                                reason: reasonCtrl.text,
                              );
                              final next = _user.copyWith(verificationStatus: 'pending');
                              await AuthService.instance.saveCachedUser(next);
                              if (mounted) {
                                setState(() => _user = next);
                                widget.onUserUpdated(next);
                              }
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: submitting
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Submit Request', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openBlockedUsersSheet() async {
    final users = await UserService.instance.fetchBlockedUsers(_user.blockedUserIds);
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final list = List<EnnvoUser>.from(users);

    await showModalBottomSheet(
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
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(Icons.block_rounded, color: EnnvoColors.danger),
                      const SizedBox(width: 8),
                      Text('Blocked Users', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
                    ],
                  ),
                ),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 34),
                    child: Text('No blocked accounts', style: TextStyle(color: muted)),
                  )
                else
                  SizedBox(
                    height: 290,
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, idx) {
                        final blocked = list[idx];
                        return ListTile(
                          leading: EnnvoAvatar(imageUrl: blocked.avatar, fallbackName: blocked.name, radius: 19),
                          title: Text(blocked.name, style: TextStyle(color: fg)),
                          subtitle: Text('@${blocked.username}', style: TextStyle(color: muted)),
                          trailing: TextButton(
                            onPressed: () async {
                              await UserService.instance.unblockUser(myUid: _user.uid, targetUid: blocked.uid);
                              final updatedIds = _user.blockedUserIds.where((id) => id != blocked.uid).toList();
                              final next = _user.copyWith(blockedUserIds: updatedIds);
                              await AuthService.instance.saveCachedUser(next);
                              if (mounted) {
                                setState(() => _user = next);
                                widget.onUserUpdated(next);
                              }
                              setSheetState(() => list.removeAt(idx));
                            },
                            child: const Text('Unblock', style: TextStyle(color: EnnvoColors.primaryBlue)),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _sendPasswordReset() async {
    if (_user.isDemo || _user.email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in with an email account to reset password'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    try {
      final email = await AuthService.instance.sendPasswordReset(_user.email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Password reset email sent to $email'), behavior: SnackBarBehavior.floating),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  Future<void> _togglePrivacyField(String field, bool value) async {
    if (!_user.isDemo) {
      await FirebaseFirestore.instance.collection('users').doc(_user.uid).set({
        field: value,
      }, SetOptions(merge: true));
    }
    final next = _user.copyWith(
      isPrivate: field == 'isPrivate' ? value : _isPrivate,
      isOnline: field == 'isOnline' ? value : _isOnline,
    );
    await AuthService.instance.saveCachedUser(next);
    if (mounted) setState(() => _user = next);
    widget.onUserUpdated(next);
  }

  void _clearCache() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Media cache cleared'), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account?'),
        content: const Text(
          'This will remove your Ennvo session and request account deletion. You may need a recent login for permanent deletion.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: TextStyle(color: EnnvoColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await FirebaseAuth.instance.currentUser?.delete();
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onSignOut();
  }

  bool _matches(String text) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return text.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          title: Text('Settings & Privacy', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
          children: [
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(fontSize: 14, color: fg),
              decoration: InputDecoration(
                hintText: 'Search settings...',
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
            const SizedBox(height: 18),

            if (_matches('account profile name bio location verified badge')) ...[
              _SectionHeading(title: 'ACCOUNT', muted: muted),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: EnnvoAvatar(
                  imageUrl: _user.avatar,
                  fallbackName: _user.name,
                  radius: 22,
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(_user.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg)),
                    ),
                    const SizedBox(width: 5),
                    EnnvoUserBadges(
                      isVerified: _user.isVerified,
                      isCeo: _user.isCeo,
                      isCreator: _user.isCreator,
                      size: 15,
                    ),
                  ],
                ),
                subtitle: Text('@${_user.username} · ${_user.locationCity}', style: TextStyle(fontSize: 12.5, color: muted)),
                trailing: TextButton(
                  onPressed: _openEditProfile,
                  child: const Text('Edit', style: TextStyle(color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w600)),
                ),
                onTap: _openEditProfile,
              ),
              Divider(height: 1, color: divider),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const EnnvoVerifiedBadge(size: 21),
                title: Text('Verification & Creator Badge', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text(
                  _user.isVerified
                      ? 'Verified account'
                      : (_user.verificationStatus == 'pending' ? 'Application under review' : 'Apply for Ennvo Verified badge'),
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: muted),
                onTap: _openVerificationSheet,
              ),
              Divider(height: 1, color: divider),
            ],

            if (_matches('password reset security login email')) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.lock_outline_rounded, color: EnnvoColors.primaryBlue, size: 21),
                title: Text('Password & Login Reset', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text('Send a password reset email', style: TextStyle(fontSize: 12.5, color: muted)),
                trailing: Icon(Icons.chevron_right_rounded, color: muted),
                onTap: _sendPasswordReset,
              ),
              Divider(height: 1, color: divider),
            ],

            const SizedBox(height: 16),
            if (_matches('appearance dark light system mode theme navigation bar classic glass')) ...[
              _SectionHeading(title: 'APPEARANCE & NAVIGATION', muted: muted),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.palette_outlined, color: EnnvoColors.primaryBlue, size: 21),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text('App Theme', style: TextStyle(fontSize: 14.5, color: fg)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(value: ThemeMode.system, label: Text('System', style: TextStyle(fontSize: 12))),
                        ButtonSegment(value: ThemeMode.light, label: Text('Light', style: TextStyle(fontSize: 12))),
                        ButtonSegment(value: ThemeMode.dark, label: Text('Dark', style: TextStyle(fontSize: 12))),
                      ],
                      selected: {widget.themeMode},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => widget.onThemeModeChanged(s.first),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: divider),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.space_dashboard_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Navigation Bar Style', style: TextStyle(fontSize: 14.5, color: fg)),
                          Text('Classic flat bar or Floating Glass pill', style: TextStyle(fontSize: 12.5, color: muted)),
                        ],
                      ),
                    ),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'classic', label: Text('Classic', style: TextStyle(fontSize: 11.5))),
                        ButtonSegment(value: 'glass', label: Text('Glass', style: TextStyle(fontSize: 11.5))),
                      ],
                      selected: {widget.navStyle},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => widget.onNavStyleChanged(s.first),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: divider),
            ],

            const SizedBox(height: 16),
            if (_matches('privacy activity online status private account blocked data saver performance cache version about build')) ...[
              _SectionHeading(title: 'PRIVACY & PERFORMANCE', muted: muted),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const EnnvoSvgIcon('closed_eye.svg', size: 21, color: EnnvoColors.primaryBlue),
                title: Text('Private Account', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text('Only approved followers can view your full updates', style: TextStyle(fontSize: 12.5, color: muted)),
                value: _isPrivate,
                activeColor: EnnvoColors.primaryBlue,
                onChanged: (v) {
                  setState(() => _isPrivate = v);
                  _togglePrivacyField('isPrivate', v);
                },
              ),
              Divider(height: 1, color: divider),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.circle_notifications_outlined, color: EnnvoColors.primaryBlue, size: 21),
                title: Text('Activity Status', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text('Show when you are active in Messages', style: TextStyle(fontSize: 12.5, color: muted)),
                value: _isOnline,
                activeColor: EnnvoColors.primaryBlue,
                onChanged: (v) {
                  setState(() => _isOnline = v);
                  _togglePrivacyField('isOnline', v);
                },
              ),
              Divider(height: 1, color: divider),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.block_rounded, color: EnnvoColors.primaryBlue, size: 21),
                title: Text('Blocked Accounts', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text('${_user.blockedUserIds.length} blocked', style: TextStyle(fontSize: 12.5, color: muted)),
                trailing: Icon(Icons.chevron_right_rounded, color: muted),
                onTap: _openBlockedUsersSheet,
              ),
              Divider(height: 1, color: divider),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.speed_rounded, color: EnnvoColors.primaryBlue, size: 21),
                title: Text('Low-End Device Saver', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text('Optimize image memory & animations for smoother scrolling', style: TextStyle(fontSize: 12.5, color: muted)),
                value: widget.dataSaver,
                activeColor: EnnvoColors.primaryBlue,
                onChanged: widget.onDataSaverChanged,
              ),
              Divider(height: 1, color: divider),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cleaning_services_outlined, color: EnnvoColors.primaryBlue, size: 21),
                title: Text('Clear Media Cache', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text('Free up temporary image memory', style: TextStyle(fontSize: 12.5, color: muted)),
                trailing: Icon(Icons.chevron_right_rounded, color: muted),
                onTap: _clearCache,
              ),
              Divider(height: 1, color: divider),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.info_outline_rounded, color: EnnvoColors.primaryBlue, size: 21),
                title: Text('App Version', style: TextStyle(fontSize: 14.5, color: fg)),
                subtitle: Text('Ennvo Android Release Build', style: TextStyle(fontSize: 12.5, color: muted)),
                trailing: Text(
                  'v2.5.0 (Build 6)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: muted),
                ),
              ),
              Divider(height: 1, color: divider),
            ],

            const SizedBox(height: 20),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.logout_rounded, color: EnnvoColors.danger, size: 21),
              title: const Text('Log Out', style: TextStyle(color: EnnvoColors.danger, fontSize: 15, fontWeight: FontWeight.w500)),
              subtitle: Text('Sign out and return to Ennvo login', style: TextStyle(fontSize: 12.5, color: muted)),
              onTap: () {
                Navigator.of(context).pop();
                widget.onSignOut();
              },
            ),
            if (!_user.isDemo)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_forever_rounded, color: EnnvoColors.danger, size: 21),
                title: const Text('Delete Account', style: TextStyle(color: EnnvoColors.danger, fontSize: 14.5)),
                subtitle: Text('Permanently remove your Ennvo account', style: TextStyle(fontSize: 12.5, color: muted)),
                onTap: _confirmDeleteAccount,
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String title;
  final Color muted;

  const _SectionHeading({required this.title, required this.muted});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.9,
          color: muted,
        ),
      ),
    );
  }
}
