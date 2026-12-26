import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/ennvo_user.dart';
import '../../services/media_upload_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_auto_loop_video.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_video_trim_sheet.dart';
import '../../widgets/ennvo_photo_lab_picker_sheet.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';

class EditProfileScreen extends StatefulWidget {
  final EnnvoUser currentUser;

  const EditProfileScreen({
    super.key,
    required this.currentUser,
  });

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final ImagePicker _picker = ImagePicker();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _bioCtrl;
  late final TextEditingController _linkCtrl;

  late String _avatar;
  late String _banner;
  late String _location;
  late List<String> _highlights;

  bool _saving = false;
  bool _uploadingAvatar = false;
  bool _uploadingBanner = false;
  bool _uploadingHighlight = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.currentUser.name);
    _usernameCtrl = TextEditingController(text: widget.currentUser.username);
    _bioCtrl = TextEditingController(text: widget.currentUser.bio);
    _linkCtrl = TextEditingController(text: widget.currentUser.link);
    _avatar = widget.currentUser.avatar;
    _banner = widget.currentUser.banner;
    _location = widget.currentUser.location;
    _highlights = List<String>.from(widget.currentUser.highlights);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _bioCtrl.dispose();
    _linkCtrl.dispose();
    super.dispose();
  }

  Uint8List? _decodeDataUriBytes(String dataUri) {
    try {
      final idx = dataUri.indexOf(',');
      if (idx == -1) return null;
      return base64Decode(dataUri.substring(idx + 1));
    } catch (_) {
      return null;
    }
  }

  Future<String> _uploadCroppedOrDataUri(String dataUri, String prefix) async {
    if (!dataUri.startsWith('data:image')) return dataUri;
    final bytes = _decodeDataUriBytes(dataUri);
    if (bytes == null || bytes.isEmpty) return dataUri;
    try {
      return await EnnvoMediaUploadService.instance.uploadFileBytes(
        bytes: bytes,
        filename: '${prefix}_${DateTime.now().millisecondsSinceEpoch}.png',
        pathPrefix: 'profiles/$prefix',
        mimeTypeHint: 'image/png',
      );
    } catch (_) {
      return dataUri;
    }
  }

  Future<void> _pickAndCrop({required bool isBanner}) async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 100,
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || !mounted) return;

    final cropped = await openEnnvoImageCropEditor(
      context,
      imageBytes: bytes,
      isCircle: !isBanner,
      aspectRatio: isBanner ? 16 / 9 : 1.0,
      title: isBanner ? 'Crop Cover Banner' : 'Crop Profile Photo',
    );
    if (cropped == null || !mounted) return;

    setState(() {
      if (isBanner) {
        _uploadingBanner = true;
      } else {
        _uploadingAvatar = true;
      }
    });

    final uploadedUrl = await _uploadCroppedOrDataUri(
      cropped,
      isBanner ? 'banners' : 'avatars',
    );

    if (!mounted) return;
    setState(() {
      if (isBanner) {
        _banner = uploadedUrl;
        _uploadingBanner = false;
      } else {
        _avatar = uploadedUrl;
        _uploadingAvatar = false;
      }
    });
  }

  Future<void> _pickVideoMedia({required bool isBanner}) async {
    final maxSec = isBanner ? 20 : 5;
    final picked = await _picker.pickVideo(
      source: ImageSource.gallery,
    );
    if (picked == null || !mounted) return;
    final trim = await showEnnvoVideoTrimSheet(
      context,
      filePath: picked.path,
      maxSeconds: maxSec,
      isCircle: !isBanner,
      title: isBanner ? 'Cut Video Banner' : 'Cut Live Profile Pic',
    );
    if (trim == null || !mounted) return;
    setState(() {
      if (isBanner) {
        _uploadingBanner = true;
      } else {
        _uploadingAvatar = true;
      }
    });
    try {
      final uploadedUrl = await EnnvoMediaUploadService.instance.uploadFilePath(
        filePath: picked.path,
        filename: '${isBanner ? 'banner_vid' : 'pfp_live'}_${DateTime.now().millisecondsSinceEpoch}.mp4',
        pathPrefix: isBanner ? 'banners' : 'avatars',
        mimeTypeHint: 'video/mp4',
      );
      final finalMediaUrl = '$uploadedUrl${trim.toMediaFragment()}';
      if (!mounted) return;
      setState(() {
        if (isBanner) {
          _banner = finalMediaUrl;
          _uploadingBanner = false;
        } else {
          _avatar = finalMediaUrl;
          _uploadingAvatar = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isBanner
              ? 'Video banner updated'
              : 'Live profile photo updated'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (isBanner) {
          _uploadingBanner = false;
        } else {
          _uploadingAvatar = false;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Video upload failed: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openMediaSourceSheet({required bool isBanner}) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 22),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Text(
                isBanner ? 'Update Cover Banner' : 'Update Profile Picture',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: fg),
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1F0A84FF),
                  child: Icon(Icons.photo_library_rounded, color: EnnvoColors.primaryBlue),
                ),
                title: Text('Photo from Device', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.of(ctx).pop('photo'),
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1FEC4899),
                  child: Icon(Icons.videocam_rounded, color: Color(0xFFEC4899)),
                ),
                title: Text('Video from Device', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.of(ctx).pop('video'),
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1F8B5CF6),
                  child: Icon(Icons.auto_awesome_rounded, color: Color(0xFF8B5CF6)),
                ),
                title: Text('Choose from Photo Lab', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.of(ctx).pop('photolab'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'photo') {
      await _pickAndCrop(isBanner: isBanner);
    } else if (choice == 'video') {
      await _pickVideoMedia(isBanner: isBanner);
    } else if (choice == 'photolab') {
      final picked = await showEnnvoPhotoLabPickerSheet(
        context,
        title: isBanner ? 'Pick Banner from Photo Lab' : 'Pick Photo from Photo Lab',
        mediaFilter: 'all',
      );
      if (picked == null || !mounted) return;
      final url = (picked.isVideo && picked.videoUrl.isNotEmpty)
          ? picked.videoUrl
          : picked.imageUrl;
      if (url.isEmpty) return;
      setState(() {
        if (isBanner) {
          _banner = url;
        } else {
          _avatar = url;
        }
      });
    }
  }

  Future<void> _addHighlightPhoto() async {
    if (_highlights.length >= 12) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('You can add up to 12 highlight photos'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final files = await _picker.pickMultiImage(imageQuality: 100);
    if (files.isEmpty || !mounted) return;

    setState(() => _uploadingHighlight = true);
    try {
      final remaining = 12 - _highlights.length;
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        final url = await EnnvoMediaUploadService.instance.uploadFileBytes(
          bytes: bytes,
          filename: file.name,
          pathPrefix: 'profiles/highlights',
        );
        if (mounted) {
          setState(() => _highlights.add(url));
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not upload highlight photo'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingHighlight = false);
    }
  }

  Future<void> _pickLocation() async {
    final chosen = await showEnnvoLocationPicker(
      context,
      currentLocation: _location.isNotEmpty ? _location : null,
    );
    if (chosen != null && mounted) {
      setState(() => _location = chosen);
    }
  }

  Future<void> _saveProfile() async {
    if (_saving || _uploadingAvatar || _uploadingBanner || _uploadingHighlight) return;
    final cleanName = _nameCtrl.text.trim();
    if (cleanName.isEmpty) {
      setState(() => _error = 'Display name cannot be empty');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final updated = await UserService.instance.updateProfile(
        currentUser: widget.currentUser,
        name: cleanName,
        username: _usernameCtrl.text.trim(),
        bio: _bioCtrl.text.trim(),
        link: _linkCtrl.text.trim(),
        location: _location.trim(),
        avatar: _avatar,
        banner: _banner,
        highlights: _highlights,
      );
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : Colors.white;
    final cardBg = isDark ? EnnvoColors.darkSurface : const Color(0xFFF8FAFC);
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final borderColor = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE2E8F0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: bg,
          elevation: 0,
          leading: IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.close_rounded, color: fg),
          ),
          title: Text(
            'Edit Profile',
            style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: fg),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton(
                onPressed: _saving ? null : _saveProfile,
                style: TextButton.styleFrom(
                  backgroundColor: EnnvoColors.primaryBlue,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Save', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
          children: [
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: EnnvoColors.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(_error!, style: const TextStyle(color: EnnvoColors.danger, fontSize: 13)),
              ),
              const SizedBox(height: 14),
            ],

            // Banner & Avatar Editor Header (expanded height keeps avatar fully hit-testable)
            SizedBox(
              height: 198,
              width: double.infinity,
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 152,
                    child: GestureDetector(
                      onTap: _uploadingBanner ? null : () => _openMediaSourceSheet(isBanner: true),
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [EnnvoColors.royalBlue, EnnvoColors.deepRoyalBlue, EnnvoColors.skyAccent],
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_banner.isNotEmpty)
                              (isEnnvoVideoMediaUrl(_banner)
                                  ? EnnvoAutoLoopVideo(url: _banner, fit: BoxFit.cover)
                                  : EnnvoMediaImage(
                                      source: _banner,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 1400,
                                    )),
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    bg.withValues(alpha: 0.65),
                                  ],
                                ),
                              ),
                            ),
                            if (_uploadingBanner)
                              const Center(
                                child: CircularProgressIndicator(color: Colors.white),
                              ),
                            Positioned(
                              right: 12,
                              top: 12,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_banner.isNotEmpty) ...[
                                    GestureDetector(
                                      onTap: () => setState(() => _banner = ''),
                                      child: Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.56),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 16),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.58),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.photo_camera_outlined, color: Colors.white, size: 15),
                                        SizedBox(width: 5),
                                        Text(
                                          'Change Cover',
                                          style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 18,
                    bottom: 0,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _uploadingAvatar ? null : () => _openMediaSourceSheet(isBanner: false),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          EnnvoAvatar(
                            imageUrl: _avatar,
                            fallbackName: _nameCtrl.text,
                            radius: 44,
                            ringColor: bg,
                            ringWidth: 4,
                          ),
                          if (_uploadingAvatar)
                            Container(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.45),
                                shape: BoxShape.circle,
                              ),
                              child: const Center(
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                              ),
                            ),
                          Positioned(
                            right: 0,
                            bottom: 2,
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: EnnvoColors.primaryBlue,
                                shape: BoxShape.circle,
                                border: Border.all(color: bg, width: 2.5),
                              ),
                              child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 15),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            _FieldCard(
              label: 'Display Name',
              controller: _nameCtrl,
              hint: 'Your name',
              cardBg: cardBg,
              borderColor: borderColor,
              fg: fg,
              muted: muted,
            ),
            const SizedBox(height: 12),

            _FieldCard(
              label: 'Username',
              controller: _usernameCtrl,
              hint: 'username',
              prefixText: '@',
              cardBg: cardBg,
              borderColor: borderColor,
              fg: fg,
              muted: muted,
            ),
            const SizedBox(height: 12),

            _FieldCard(
              label: 'Bio',
              controller: _bioCtrl,
              hint: 'Tell people about yourself...',
              maxLines: 4,
              maxLength: 180,
              cardBg: cardBg,
              borderColor: borderColor,
              fg: fg,
              muted: muted,
            ),
            const SizedBox(height: 12),

            _FieldCard(
              label: 'Website or Social Link',
              controller: _linkCtrl,
              hint: 'https://yourlink.com',
              keyboardType: TextInputType.url,
              cardBg: cardBg,
              borderColor: borderColor,
              fg: fg,
              muted: muted,
            ),
            const SizedBox(height: 12),

            // Location Picker Tile
            GestureDetector(
              onTap: _pickLocation,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_outlined, color: EnnvoColors.primaryBlue, size: 21),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Location', style: TextStyle(fontSize: 11.5, color: muted)),
                          const SizedBox(height: 2),
                          Text(
                            _location.isNotEmpty ? _location : 'Add city or neighborhood',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w500,
                              color: _location.isNotEmpty ? fg : muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: muted),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),

            // Highlights Gallery
            Row(
              children: [
                Text(
                  'Profile Highlights (${_highlights.length}/12)',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: fg),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _uploadingHighlight ? null : _addHighlightPhoto,
                  icon: _uploadingHighlight
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: const Text('Add 4K Photos'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_highlights.isEmpty)
              GestureDetector(
                onTap: _uploadingHighlight ? null : _addHighlightPhoto,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.auto_awesome_rounded, color: EnnvoColors.primaryBlue, size: 28),
                      const SizedBox(height: 6),
                      Text(
                        'Pin favorite 4K moments on your profile',
                        style: TextStyle(fontSize: 13, color: muted),
                      ),
                    ],
                  ),
                ),
              )
            else
              SizedBox(
                height: 118,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _highlights.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                  itemBuilder: (_, idx) {
                    final url = _highlights[idx];
                    return SizedBox(
                      width: 84,
                      child: Column(
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: 80,
                                height: 80,
                                padding: const EdgeInsets.all(2.5),
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [EnnvoColors.primaryBlue, EnnvoColors.skyAccent],
                                  ),
                                ),
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: bg,
                                    shape: BoxShape.circle,
                                  ),
                                  child: ClipOval(
                                    child: EnnvoMediaImage(
                                      source: url,
                                      fit: BoxFit.cover,
                                      memCacheWidth: 480,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: -2,
                                top: -2,
                                child: GestureDetector(
                                  onTap: () => setState(() => _highlights.removeAt(idx)),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.72),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: bg, width: 1.5),
                                    ),
                                    child: const Icon(Icons.close_rounded, color: Colors.white, size: 13),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              GestureDetector(
                                onTap: idx > 0
                                    ? () => setState(() {
                                          final item = _highlights.removeAt(idx);
                                          _highlights.insert(idx - 1, item);
                                        })
                                    : null,
                                child: Container(
                                  width: 26,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.chevron_left_rounded,
                                    size: 16,
                                    color: idx > 0 ? fg : muted.withValues(alpha: 0.3),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: idx < _highlights.length - 1
                                    ? () => setState(() {
                                          final item = _highlights.removeAt(idx);
                                          _highlights.insert(idx + 1, item);
                                        })
                                    : null,
                                child: Container(
                                  width: 26,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    size: 16,
                                    color: idx < _highlights.length - 1 ? fg : muted.withValues(alpha: 0.3),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FieldCard extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String hint;
  final String? prefixText;
  final int maxLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final Color cardBg;
  final Color borderColor;
  final Color fg;
  final Color muted;

  const _FieldCard({
    required this.label,
    required this.controller,
    required this.hint,
    this.prefixText,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    required this.cardBg,
    required this.borderColor,
    required this.fg,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w500)),
          TextField(
            controller: controller,
            maxLines: maxLines,
            maxLength: maxLength,
            keyboardType: keyboardType,
            style: TextStyle(fontSize: 14.5, color: fg),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: muted.withValues(alpha: 0.7)),
              prefixText: prefixText,
              prefixStyle: TextStyle(color: muted, fontSize: 14.5),
              border: InputBorder.none,
              isDense: true,
              counterStyle: TextStyle(fontSize: 11, color: muted),
              contentPadding: const EdgeInsets.symmetric(vertical: 6),
            ),
          ),
        ],
      ),
    );
  }
}
