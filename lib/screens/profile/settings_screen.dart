import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';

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
  late bool _isPrivate;
  late bool _isOnline;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _isPrivate = widget.currentUser.isPrivate;
    _isOnline = widget.currentUser.isOnline;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openEditProfileDialog() async {
    final picker = ImagePicker();
    final nameCtrl = TextEditingController(text: widget.currentUser.name);
    final bioCtrl = TextEditingController(text: widget.currentUser.bio);
    final locCtrl = TextEditingController(text: widget.currentUser.location);
    var avatarData = widget.currentUser.avatar;
    var bannerData = widget.currentUser.banner;
    var saving = false;

    final updated = await showModalBottomSheet<EnnvoUser>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? EnnvoColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> pickAndCrop({required bool isBanner}) async {
            final file = await picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: isBanner ? 1200 : 800,
              maxHeight: isBanner ? 720 : 800,
              imageQuality: 82,
            );
            if (file == null || !ctx.mounted) return;
            final bytes = await file.readAsBytes();
            if (bytes.isEmpty || !ctx.mounted) return;
            final cropped = await openEnnvoImageCropEditor(
              ctx,
              imageBytes: bytes,
              isCircle: !isBanner,
              aspectRatio: isBanner ? 16 / 9 : 1.0,
              title: isBanner ? 'Crop Cover Banner' : 'Crop Profile Photo',
            );
            if (cropped != null && ctx.mounted) {
              setSheetState(() {
                if (isBanner) {
                  bannerData = cropped;
                } else {
                  avatarData = cropped;
                }
              });
            }
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Edit Profile', style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 14),
                  // Live Banner + Circular Avatar Preview & Crop triggers
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: () => pickAndCrop(isBanner: true),
                        child: Container(
                          height: 100,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            gradient: const LinearGradient(
                              colors: [EnnvoColors.royalBlue, EnnvoColors.deepRoyalBlue, EnnvoColors.skyAccent],
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (bannerData.isNotEmpty)
                                EnnvoMediaImage(source: bannerData, fit: BoxFit.cover),
                              Positioned(
                                right: 10,
                                bottom: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.58),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.crop_rounded, color: Colors.white, size: 13),
                                      SizedBox(width: 4),
                                      Text('Edit Banner', style: TextStyle(color: Colors.white, fontSize: 11)),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 14,
                        bottom: -26,
                        child: GestureDetector(
                          onTap: () => pickAndCrop(isBanner: false),
                          child: Stack(
                            children: [
                              EnnvoAvatar(
                                imageUrl: avatarData,
                                fallbackName: nameCtrl.text,
                                radius: 32,
                                ringColor: Colors.white,
                                ringWidth: 3,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: EnnvoColors.primaryBlue,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 2),
                                  ),
                                  child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 36),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => pickAndCrop(isBanner: false),
                          style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                          icon: const Icon(Icons.account_circle_outlined, size: 17),
                          label: const Text('Crop Photo', style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => pickAndCrop(isBanner: true),
                          style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                          icon: const Icon(Icons.wallpaper_rounded, size: 17),
                          label: const Text('Crop Banner', style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Full Name',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bioCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Bio',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: locCtrl,
                    decoration: InputDecoration(
                      labelText: 'City / Location',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton(
                    onPressed: saving
                        ? null
                        : () async {
                            setSheetState(() => saving = true);
                            final next = await UserService.instance.updateProfile(
                              currentUser: widget.currentUser,
                              name: nameCtrl.text,
                              bio: bioCtrl.text,
                              location: locCtrl.text,
                              avatar: avatarData,
                              banner: bannerData,
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop(next);
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: EnnvoColors.primaryBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    child: saving
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Save Changes'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (updated != null) {
      widget.onUserUpdated(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  Future<void> _sendPasswordReset() async {
    if (widget.currentUser.isDemo || widget.currentUser.email.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in with an email account to reset password'), behavior: SnackBarBehavior.floating),
      );
      return;
    }
    try {
      final email = await AuthService.instance.sendPasswordReset(widget.currentUser.email);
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
    if (!widget.currentUser.isDemo) {
      await FirebaseFirestore.instance.collection('users').doc(widget.currentUser.uid).set({
        field: value,
      }, SetOptions(merge: true));
    }
    final next = widget.currentUser.copyWith(
      isPrivate: field == 'isPrivate' ? value : _isPrivate,
      isOnline: field == 'isOnline' ? value : _isOnline,
    );
    await AuthService.instance.saveCachedUser(next);
    widget.onUserUpdated(next);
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
        title: Text('Settings & Privacy', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: fg)),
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

          if (_matches('account profile name bio location')) ...[
            _SectionHeading(title: 'ACCOUNT', muted: muted),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: EnnvoAvatar(
                imageUrl: widget.currentUser.avatar,
                fallbackName: widget.currentUser.name,
                radius: 21,
              ),
              title: Text(widget.currentUser.name, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: fg)),
              subtitle: Text('@${widget.currentUser.username} · ${widget.currentUser.locationCity}', style: TextStyle(fontSize: 12.5, color: muted)),
              trailing: TextButton(
                onPressed: _openEditProfileDialog,
                child: const Text('Edit', style: TextStyle(color: EnnvoColors.primaryBlue)),
              ),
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
          if (_matches('appearance dark mode theme navigation bar classic glass')) ...[
            _SectionHeading(title: 'APPEARANCE & NAVIGATION', muted: muted),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.dark_mode_outlined, color: EnnvoColors.primaryBlue, size: 21),
              title: Text('Dark Mode', style: TextStyle(fontSize: 14.5, color: fg)),
              subtitle: Text('Use dark background across Feed, Chat & Profile', style: TextStyle(fontSize: 12.5, color: muted)),
              value: widget.themeMode == ThemeMode.dark,
              activeColor: EnnvoColors.primaryBlue,
              onChanged: (v) => widget.onThemeModeChanged(v ? ThemeMode.dark : ThemeMode.light),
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
          if (_matches('privacy activity online status private account data saver performance')) ...[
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
          fontWeight: FontWeight.w500,
          letterSpacing: 0.9,
          color: muted,
        ),
      ),
    );
  }
}
