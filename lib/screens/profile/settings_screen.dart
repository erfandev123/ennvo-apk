import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  static const String _prefReadReceipts = 'ennvo_read_receipts_v1';
  static const String _prefTypingIndicators = 'ennvo_typing_indicators_v1';
  static const String _prefAutoplay = 'ennvo_autoplay_v1';
  static const String _prefHighQualityUploads = 'ennvo_hq_uploads_v1';
  static const String _prefWhoMessage = 'ennvo_who_message_v1';
  static const String _prefWhoComment = 'ennvo_who_comment_v1';
  static const String _prefNotifMessages = 'ennvo_notif_messages_v1';
  static const String _prefNotifCalls = 'ennvo_notif_calls_v1';
  static const String _prefNotifSocial = 'ennvo_notif_social_v1';
  static const String _prefNotifInApp = 'ennvo_notif_inapp_v1';
  static const String _prefNotifSound = 'ennvo_notif_sound_v1';
  static const String _prefLanguage = 'ennvo_language_v1';
  static const String _prefReduceMotion = 'ennvo_reduce_motion_v1';
  static const String _prefSensitiveFilter = 'ennvo_sensitive_filter_v1';

  final TextEditingController _searchCtrl = TextEditingController();
  late EnnvoUser _user;
  late bool _isPrivate;
  late bool _isOnline;
  bool _readReceipts = true;
  bool _typingIndicators = true;
  bool _autoplayMedia = true;
  bool _highQualityUploads = true;
  bool _notifMessages = true;
  bool _notifCalls = true;
  bool _notifSocial = true;
  bool _notifInApp = true;
  bool _notifSound = true;
  bool _reduceMotion = false;
  bool _sensitiveFilter = true;
  String _language = 'English';
  String _whoCanMessage = 'Everyone';
  String _whoCanComment = 'Everyone';
  String _query = '';

  @override
  void initState() {
    super.initState();
    _user = widget.currentUser;
    _isPrivate = _user.isPrivate;
    _isOnline = _user.isOnline;
    _loadExtendedPrefs();
  }

  Future<void> _loadExtendedPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _readReceipts = prefs.getBool(_prefReadReceipts) ?? true;
      _typingIndicators = prefs.getBool(_prefTypingIndicators) ?? true;
      _autoplayMedia = prefs.getBool(_prefAutoplay) ?? true;
      _highQualityUploads = prefs.getBool(_prefHighQualityUploads) ?? true;
      _whoCanMessage = prefs.getString(_prefWhoMessage) ?? 'Everyone';
      _whoCanComment = prefs.getString(_prefWhoComment) ?? 'Everyone';
      _notifMessages = prefs.getBool(_prefNotifMessages) ?? true;
      _notifCalls = prefs.getBool(_prefNotifCalls) ?? true;
      _notifSocial = prefs.getBool(_prefNotifSocial) ?? true;
      _notifInApp = prefs.getBool(_prefNotifInApp) ?? true;
      _notifSound = prefs.getBool(_prefNotifSound) ?? true;
      _language = prefs.getString(_prefLanguage) ?? 'English';
      _reduceMotion = prefs.getBool(_prefReduceMotion) ?? false;
      _sensitiveFilter = prefs.getBool(_prefSensitiveFilter) ?? true;
    });
  }

  Future<void> _saveBoolPref(String key, bool val) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, val);
    if (!_user.isDemo) {
      unawaitedSaveRemote({key: val});
    }
  }

  Future<void> _saveStringPref(String key, String val) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, val);
    if (!_user.isDemo) {
      unawaitedSaveRemote({key: val});
    }
  }

  void unawaitedSaveRemote(Map<String, dynamic> data) {
    FirebaseFirestore.instance
        .collection('users')
        .doc(_user.uid)
        .set(data, SetOptions(merge: true))
        .catchError((_) {});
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

  Future<void> _openBlockedUsersPage() async {
    final users = await UserService.instance.fetchBlockedUsers(_user.blockedUserIds);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _BlockedAccountsPage(
          currentUser: _user,
          initialBlocked: users,
          onUserUpdated: (next) {
            if (mounted) {
              setState(() => _user = next);
              widget.onUserUpdated(next);
            }
          },
        ),
      ),
    );
  }

  Future<void> _pickAudienceOption({
    required String title,
    required String current,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    await showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg)),
            const SizedBox(height: 6),
            for (final opt in options)
              ListTile(
                title: Text(opt, style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                trailing: current == opt
                    ? const Icon(Icons.check_circle_rounded, color: EnnvoColors.primaryBlue)
                    : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  onSelected(opt);
                },
              ),
            const SizedBox(height: 10),
          ],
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
    final prevCount = PaintingBinding.instance.imageCache.currentSize;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          prevCount > 0 ? 'Cleared $prevCount cached images & freed memory' : 'Media cache cleared',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openTextDocumentPage({required String title, required String body}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: bg,
            elevation: 0,
            title: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg)),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            child: Text(
              body,
              style: TextStyle(fontSize: 14.5, height: 1.6, color: fg.withValues(alpha: 0.88)),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openHelpSupportDialog() async {
    final ctrl = TextEditingController();
    var sending = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Help & Report a Problem'),
          content: TextField(
            controller: ctrl,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'Describe the issue or feedback...',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: sending
                  ? null
                  : () async {
                      final text = ctrl.text.trim();
                      if (text.isEmpty) return;
                      setDlgState(() => sending = true);
                      try {
                        await FirebaseFirestore.instance.collection('support_reports').add({
                          'userId': _user.uid,
                          'username': _user.username,
                          'message': text,
                          'appVersion': '2.9.0+11',
                          'createdAt': FieldValue.serverTimestamp(),
                        });
                      } catch (_) {}
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Feedback submitted. Thank you!'), behavior: SnackBarBehavior.floating),
                        );
                      }
                    },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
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
    final bg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF7F9FC);
    final cardBg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final divider = isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          elevation: 0,
          title: Text('Settings & Privacy', style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700, color: fg)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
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
                fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 18),

            if (_matches('account profile name bio location verified badge password reset login security')) ...[
              _SectionHeading(title: 'ACCOUNT & SECURITY', muted: muted),
              _SettingsCard(
                color: cardBg,
                children: [
                  ListTile(
                    leading: EnnvoAvatar(
                      imageUrl: _user.avatar,
                      fallbackName: _user.name,
                      radius: 23,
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
                  ListTile(
                    leading: const Icon(Icons.lock_outline_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Password & Login Reset', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Send a password reset email', style: TextStyle(fontSize: 12.5, color: muted)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: _sendPasswordReset,
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            if (_matches('privacy activity online status private account blocked read receipts typing message comment')) ...[
              _SectionHeading(title: 'PRIVACY & INTERACTIONS', muted: muted),
              _SettingsCard(
                color: cardBg,
                children: [
                  SwitchListTile(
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
                  SwitchListTile(
                    secondary: const Icon(Icons.done_all_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Read Receipts', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Let friends see when you have read messages', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _readReceipts,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _readReceipts = v);
                      _saveBoolPref(_prefReadReceipts, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.more_horiz_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Typing Indicators', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Show when you are typing in real-time chat', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _typingIndicators,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _typingIndicators = v);
                      _saveBoolPref(_prefTypingIndicators, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.chat_bubble_outline_rounded, color: EnnvoColors.primaryBlue, size: 20),
                    title: Text('Who Can Message You', style: TextStyle(fontSize: 14.5, color: fg)),
                    trailing: Text(_whoCanMessage, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: muted)),
                    onTap: () => _pickAudienceOption(
                      title: 'Who Can Message You',
                      current: _whoCanMessage,
                      options: const ['Everyone', 'Followers', 'Nobody'],
                      onSelected: (v) {
                        setState(() => _whoCanMessage = v);
                        _saveStringPref(_prefWhoMessage, v);
                      },
                    ),
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.mode_comment_outlined, color: EnnvoColors.primaryBlue, size: 20),
                    title: Text('Who Can Comment', style: TextStyle(fontSize: 14.5, color: fg)),
                    trailing: Text(_whoCanComment, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: muted)),
                    onTap: () => _pickAudienceOption(
                      title: 'Who Can Comment',
                      current: _whoCanComment,
                      options: const ['Everyone', 'Followers', 'Nobody'],
                      onSelected: (v) {
                        setState(() => _whoCanComment = v);
                        _saveStringPref(_prefWhoComment, v);
                      },
                    ),
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.block_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Blocked Accounts', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('${_user.blockedUserIds.length} blocked', style: TextStyle(fontSize: 12.5, color: muted)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: _openBlockedUsersPage,
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            if (_matches('notifications push alerts messages calls likes comments followers sound vibration in-app banner')) ...[
              _SectionHeading(title: 'NOTIFICATIONS', muted: muted),
              _SettingsCard(
                color: cardBg,
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.mark_chat_unread_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Direct Messages', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Get notified for new chats and voice notes', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _notifMessages,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _notifMessages = v);
                      _saveBoolPref(_prefNotifMessages, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.ring_volume_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Audio & Video Calls', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Incoming call alerts and missed call reminders', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _notifCalls,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _notifCalls = v);
                      _saveBoolPref(_prefNotifCalls, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.favorite_border_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Likes, Comments & Followers', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Activity on your posts, reels, stories, and reposts', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _notifSocial,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _notifSocial = v);
                      _saveBoolPref(_prefNotifSocial, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.notifications_active_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('In-App Notification Banners', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Show live floating alerts while using Ennvo', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _notifInApp,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _notifInApp = v);
                      _saveBoolPref(_prefNotifInApp, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.volume_up_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Notification Sound & Vibration', style: TextStyle(fontSize: 14.5, color: fg)),
                    value: _notifSound,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _notifSound = v);
                      _saveBoolPref(_prefNotifSound, v);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            if (_matches('language accessibility content sensitive motion security sessions 2fa')) ...[
              _SectionHeading(title: 'CONTENT, LANGUAGE & ACCESSIBILITY', muted: muted),
              _SettingsCard(
                color: cardBg,
                children: [
                  ListTile(
                    leading: const Icon(Icons.language_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('App Language', style: TextStyle(fontSize: 14.5, color: fg)),
                    trailing: Text(_language, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: muted)),
                    onTap: () => _pickAudienceOption(
                      title: 'App Language',
                      current: _language,
                      options: const ['English', 'বাংলা (Bangla)', 'हिन्दी (Hindi)', 'العربية (Arabic)'],
                      onSelected: (v) {
                        setState(() => _language = v);
                        _saveStringPref(_prefLanguage, v);
                      },
                    ),
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.shield_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Sensitive Content Filter', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Limit potentially sensitive media in Feed & Reels', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _sensitiveFilter,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _sensitiveFilter = v);
                      _saveBoolPref(_prefSensitiveFilter, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.accessibility_new_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Reduce Motion', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Minimize decorative animations for faster performance', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _reduceMotion,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _reduceMotion = v);
                      _saveBoolPref(_prefReduceMotion, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.devices_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Active Sessions & Security', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('This Android device · Signed in securely', style: TextStyle(fontSize: 12.5, color: muted)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: () => _openTextDocumentPage(
                      title: 'Active Sessions & Security',
                      body: 'Security Overview\n\n'
                          '• Active Device: Android App (Current session)\n'
                          '• Account Email: ${_user.email.isNotEmpty ? _user.email : "Managed securely"}\n'
                          '• Protection: All media, messages, and sessions use encrypted HTTPS & Firebase Security Rules.\n\n'
                          'If you suspect unauthorized access, use Password & Login Reset in Settings to secure your account immediately.',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            if (_matches('appearance dark light system mode theme navigation bar classic glass')) ...[
              _SectionHeading(title: 'APPEARANCE & NAVIGATION', muted: muted),
              _SettingsCard(
                color: cardBg,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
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
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(
                      children: [
                        const Icon(Icons.space_dashboard_outlined, color: EnnvoColors.primaryBlue, size: 21),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Navigation Bar', style: TextStyle(fontSize: 14.5, color: fg)),
                              Text('Classic bar or Glass pill', style: TextStyle(fontSize: 12, color: muted)),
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
                ],
              ),
              const SizedBox(height: 18),
            ],

            if (_matches('media autoplay 4k upload data saver performance cache version about build')) ...[
              _SectionHeading(title: 'MEDIA, DATA & STORAGE', muted: muted),
              _SettingsCard(
                color: cardBg,
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.play_circle_outline_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Autoplay Reels & Songs', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Automatically play visible videos and song-tagged posts', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _autoplayMedia,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _autoplayMedia = v);
                      _saveBoolPref(_prefAutoplay, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.hd_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Upload in 4K Quality', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Preserve full crisp resolution for photos & reels', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: _highQualityUploads,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _highQualityUploads = v);
                      _saveBoolPref(_prefHighQualityUploads, v);
                    },
                  ),
                  Divider(height: 1, color: divider),
                  SwitchListTile(
                    secondary: const Icon(Icons.speed_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Low-End Device Saver', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Optimize image memory & animations for smoother scrolling', style: TextStyle(fontSize: 12.5, color: muted)),
                    value: widget.dataSaver,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: widget.onDataSaverChanged,
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Clear Media Cache', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Free up temporary image memory', style: TextStyle(fontSize: 12.5, color: muted)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: _clearCache,
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            if (_matches('help report feedback support privacy policy terms about version')) ...[
              _SectionHeading(title: 'SUPPORT & ABOUT', muted: muted),
              _SettingsCard(
                color: cardBg,
                children: [
                  ListTile(
                    leading: const Icon(Icons.help_outline_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Help & Report a Problem', style: TextStyle(fontSize: 14.5, color: fg)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: _openHelpSupportDialog,
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.privacy_tip_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Privacy Policy', style: TextStyle(fontSize: 14.5, color: fg)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: () => _openTextDocumentPage(
                      title: 'Privacy Policy',
                      body: 'Ennvo respects your privacy.\n\n'
                          '• Account Information: Your name, username, profile photo, and bio are displayed on your public profile unless set to Private.\n'
                          '• Media & Content: Photos, Reels, Stories, and messages are stored securely to deliver your social experience.\n'
                          '• Direct Messages: Conversations and voice notes are delivered only to conversation participants.\n'
                          '• Controls: You can toggle Private Account, Activity Status, Read Receipts, and Blocked Accounts at any time in Settings.',
                    ),
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.description_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('Terms of Service', style: TextStyle(fontSize: 14.5, color: fg)),
                    trailing: Icon(Icons.chevron_right_rounded, color: muted),
                    onTap: () => _openTextDocumentPage(
                      title: 'Terms of Service',
                      body: 'Welcome to Ennvo.\n\n'
                          '• Respectful Community: Treat creators and friends with respect; harassment, spam, and harmful content are prohibited.\n'
                          '• Your Content: You retain ownership of photos, videos, and Reels you share on Ennvo.\n'
                          '• Account Security: Keep your login credentials secure and report suspicious activity via Help & Support.',
                    ),
                  ),
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.info_outline_rounded, color: EnnvoColors.primaryBlue, size: 21),
                    title: Text('App Version', style: TextStyle(fontSize: 14.5, color: fg)),
                    subtitle: Text('Ennvo Android Release Build', style: TextStyle(fontSize: 12.5, color: muted)),
                    trailing: Text(
                      'v2.9.1 (Build 12)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: muted),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],

            _SettingsCard(
              color: cardBg,
              children: [
                if (!_user.isDemo) ...[
                  ListTile(
                    leading: const Icon(Icons.pause_circle_outline_rounded, color: Color(0xFFF59E0B), size: 21),
                    title: Text('Deactivate Account', style: TextStyle(color: fg, fontSize: 14.5, fontWeight: FontWeight.w600)),
                    subtitle: Text('Temporarily hide your profile until you log back in', style: TextStyle(fontSize: 12.5, color: muted)),
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Deactivate Account?'),
                          content: const Text('Your profile will be temporarily hidden. You can reactivate anytime by logging back in.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
                            TextButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                unawaitedSaveRemote({'isOnline': false, 'isPrivate': true, 'deactivated': true});
                                Navigator.of(context).pop();
                                widget.onSignOut();
                              },
                              child: const Text('Deactivate', style: TextStyle(color: Color(0xFFF59E0B))),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  Divider(height: 1, color: divider),
                ],
                ListTile(
                  leading: const Icon(Icons.logout_rounded, color: EnnvoColors.danger, size: 21),
                  title: const Text('Log Out', style: TextStyle(color: EnnvoColors.danger, fontSize: 15, fontWeight: FontWeight.w600)),
                  subtitle: Text('Sign out and return to Ennvo login', style: TextStyle(fontSize: 12.5, color: muted)),
                  onTap: () {
                    Navigator.of(context).pop();
                    widget.onSignOut();
                  },
                ),
                if (!_user.isDemo) ...[
                  Divider(height: 1, color: divider),
                  ListTile(
                    leading: const Icon(Icons.delete_forever_rounded, color: EnnvoColors.danger, size: 21),
                    title: const Text('Delete Account', style: TextStyle(color: EnnvoColors.danger, fontSize: 14.5)),
                    subtitle: Text('Permanently remove your Ennvo account', style: TextStyle(fontSize: 12.5, color: muted)),
                    onTap: _confirmDeleteAccount,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final Color color;
  final List<Widget> children;

  const _SettingsCard({required this.color, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(22),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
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
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
          color: muted,
        ),
      ),
    );
  }
}

class _BlockedAccountsPage extends StatefulWidget {
  final EnnvoUser currentUser;
  final List<EnnvoUser> initialBlocked;
  final ValueChanged<EnnvoUser> onUserUpdated;

  const _BlockedAccountsPage({
    required this.currentUser,
    required this.initialBlocked,
    required this.onUserUpdated,
  });

  @override
  State<_BlockedAccountsPage> createState() => _BlockedAccountsPageState();
}

class _BlockedAccountsPageState extends State<_BlockedAccountsPage> {
  late EnnvoUser _user;
  late List<EnnvoUser> _blocked;

  @override
  void initState() {
    super.initState();
    _user = widget.currentUser;
    _blocked = List<EnnvoUser>.from(widget.initialBlocked);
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
        elevation: 0,
        title: Text('Blocked Accounts', style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700, color: fg)),
      ),
      body: _blocked.isEmpty
          ? Center(
              child: Text('No blocked accounts', style: TextStyle(color: muted, fontSize: 14)),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: _blocked.length,
              separatorBuilder: (_, __) => Divider(height: 1, color: divider),
              itemBuilder: (_, idx) {
                final target = _blocked[idx];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                  leading: EnnvoAvatar(imageUrl: target.avatar, fallbackName: target.name, radius: 22),
                  title: Text(target.name, style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                  subtitle: Text('@${target.username}', style: TextStyle(color: muted)),
                  trailing: TextButton(
                    onPressed: () async {
                      await UserService.instance.unblockUser(myUid: _user.uid, targetUid: target.uid);
                      final updatedIds = _user.blockedUserIds.where((id) => id != target.uid).toList();
                      final next = _user.copyWith(blockedUserIds: updatedIds);
                      await AuthService.instance.saveCachedUser(next);
                      if (!mounted) return;
                      setState(() {
                        _user = next;
                        _blocked.removeAt(idx);
                      });
                      widget.onUserUpdated(next);
                    },
                    child: const Text('Unblock', style: TextStyle(color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w600)),
                  ),
                );
              },
            ),
    );
  }
}
