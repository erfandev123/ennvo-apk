import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import '../../models/ennvo_user.dart';
import '../../services/feed_service.dart';
import '../../services/search_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';

class PostMakerScreen extends StatefulWidget {
  final EnnvoUser currentUser;

  const PostMakerScreen({super.key, required this.currentUser});

  @override
  State<PostMakerScreen> createState() => _PostMakerScreenState();
}

class _PostMakerScreenState extends State<PostMakerScreen> {
  static const List<String> _categories = ['Trending', 'Lifestyle', 'Tech', 'Music', 'Comedy', 'Gaming'];
  static const List<({String hex, Color start, Color end})> _bgSwatches = [
    (hex: '', start: Color(0xFFF1F5F9), end: Color(0xFFE2E8F0)),
    (hex: '#2563EB', start: Color(0xFF2563EB), end: Color(0xFF38BDF8)),
    (hex: '#7C3AED', start: Color(0xFF7C3AED), end: Color(0xFFEC4899)),
    (hex: '#0F172A', start: Color(0xFF0F172A), end: Color(0xFF1E40AF)),
    (hex: '#059669', start: Color(0xFF059669), end: Color(0xFF0EA5E9)),
    (hex: '#EA580C', start: Color(0xFFEA580C), end: Color(0xFFF43F5E)),
  ];

  static const List<({String title, String artist})> _presetSongs = [
    (title: 'Original Audio', artist: 'You'),
    (title: 'Aesthetic Sunset Beats', artist: 'Lofi Chillvibes'),
    (title: 'Midnight Dhaka Drive', artist: 'Synthwave Dreams'),
    (title: 'Summer Breeze Acoustic', artist: 'Sunny Rhythms'),
    (title: 'Skyline Blue Echo', artist: 'Nova Wave'),
    (title: 'Late Night Rain', artist: 'Acoustic Lounge'),
  ];

  static const List<String> _presetFeelings = [
    '😊 Feeling Happy',
    '✨ Inspired',
    '🔥 Excited',
    '☕ Relaxing',
    '🎧 Listening to Music',
    '✈️ Traveling',
    '💻 Building Cool Things',
    '💙 Grateful',
  ];

  static const List<String> _presetLocations = [
    'Dhaka, Bangladesh',
    'Chattogram, Bangladesh',
    'Sylhet, Bangladesh',
    'Rajshahi, Bangladesh',
    'Cox\'s Bazar, Bangladesh',
    'London, United Kingdom',
    'New York, USA',
  ];

  final ImagePicker _picker = ImagePicker();
  final TextEditingController _textCtrl = TextEditingController();
  final PageController _mediaPageCtrl = PageController();

  final List<String> _photoDataUris = [];
  String? _videoPath;
  String _selectedBgColor = '';
  String _category = 'Trending';
  String _privacy = 'public';
  bool _allowComments = true;
  bool _hideLikeCount = false;

  String? _songTitle;
  String? _songArtist;
  String? _location;
  String? _feeling;
  final List<EnnvoUser> _mentionedFriends = [];
  int _mediaPreviewIdx = 0;

  bool _bigTextMode = false;
  bool _publishing = false;
  double _uploadProgress = 0.0;
  String? _error;

  @override
  void dispose() {
    _textCtrl.dispose();
    _mediaPageCtrl.dispose();
    super.dispose();
  }

  LinearGradient _feedBackgroundGradient(bool isDark) {
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: isDark ? const [0.0, 0.34, 0.85] : const [0.0, 0.25, 0.58, 1.0],
      colors: isDark
          ? const [Color(0xFF0E2347), Color(0xFF0A101C), EnnvoColors.darkCanvas]
          : const [Color(0xFFA8D4FF), Color(0xFFD8ECFF), Color(0xFFF3F8FF), Colors.white],
    );
  }

  Future<void> _pickMultiplePhotos() async {
    try {
      final files = await _picker.pickMultiImage(
        maxWidth: 720,
        maxHeight: 900,
        imageQuality: 62,
      );
      if (files.isEmpty) return;
      final remainingSlots = (4 - _photoDataUris.length).clamp(0, 4);
      final added = <String>[];
      for (final file in files.take(remainingSlots)) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          added.add('data:image/jpeg;base64,${base64Encode(bytes)}');
        }
      }
      if (added.isNotEmpty && mounted) {
        setState(() {
          _videoPath = null;
          _bigTextMode = false;
          _selectedBgColor = '';
          _photoDataUris.addAll(added);
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load photos from gallery.');
      }
    }
  }

  Future<void> _pickSinglePhotoAndCrop() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 960,
        maxHeight: 1200,
        imageQuality: 74,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      final cropped = await openEnnvoImageCropEditor(
        context,
        imageBytes: bytes,
        aspectRatio: 4 / 5,
        title: 'Crop & Edit Photo',
      );
      if (cropped != null && mounted) {
        setState(() {
          _videoPath = null;
          _bigTextMode = false;
          _selectedBgColor = '';
          if (_photoDataUris.length < 4) {
            _photoDataUris.add(cropped);
          } else {
            _photoDataUris[_photoDataUris.length - 1] = cropped;
          }
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to pick photo from device.');
      }
    }
  }

  Future<void> _cropExistingPhoto(int idx) async {
    final uri = _photoDataUris[idx];
    final comma = uri.indexOf(',');
    if (comma == -1) return;
    try {
      final bytes = base64Decode(uri.substring(comma + 1));
      final cropped = await openEnnvoImageCropEditor(
        context,
        imageBytes: bytes,
        aspectRatio: 4 / 5,
        title: 'Edit Photo ${idx + 1}',
      );
      if (cropped != null && mounted) {
        setState(() => _photoDataUris[idx] = cropped);
      }
    } catch (_) {}
  }

  Future<void> _pickDeviceVideo() async {
    try {
      final file = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 3),
      );
      if (file == null || !mounted) return;
      setState(() {
        _photoDataUris.clear();
        _bigTextMode = false;
        _selectedBgColor = '';
        _videoPath = file.path;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not pick video from gallery.');
      }
    }
  }

  Future<void> _openSongSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final customTitleCtrl = TextEditingController(text: _songTitle ?? '');

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.72,
        decoration: BoxDecoration(
          gradient: _feedBackgroundGradient(isDark),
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
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                child: Row(
                  children: [
                    const Icon(Icons.music_note_rounded, color: EnnvoColors.primaryBlue),
                    const SizedBox(width: 8),
                    Text('Add Song / Sound', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
                    const Spacer(),
                    if (_songTitle != null)
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _songTitle = null;
                            _songArtist = null;
                          });
                          Navigator.of(ctx).pop();
                        },
                        child: const Text('Clear', style: TextStyle(color: EnnvoColors.danger)),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customTitleCtrl,
                        style: TextStyle(color: fg, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Type any song title...',
                          hintStyle: TextStyle(color: muted),
                          filled: true,
                          fillColor: isDark ? Colors.white10 : Colors.white.withValues(alpha: 0.85),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () {
                        final txt = customTitleCtrl.text.trim();
                        if (txt.isNotEmpty) {
                          setState(() {
                            _songTitle = txt;
                            _songArtist = widget.currentUser.name;
                          });
                        }
                        Navigator.of(ctx).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Use'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
                  itemCount: _presetSongs.length,
                  itemBuilder: (_, idx) {
                    final s = _presetSongs[idx];
                    final selected = _songTitle == s.title;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(18),
                        border: selected ? Border.all(color: EnnvoColors.primaryBlue, width: 1.4) : null,
                      ),
                      child: ListTile(
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.audiotrack_rounded, color: EnnvoColors.primaryBlue),
                        ),
                        title: Text(s.title, style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                        subtitle: Text(s.artist, style: TextStyle(color: muted, fontSize: 12.5)),
                        trailing: selected
                            ? const Icon(Icons.check_circle_rounded, color: EnnvoColors.primaryBlue)
                            : null,
                        onTap: () {
                          setState(() {
                            _songTitle = s.title;
                            _songArtist = s.artist == 'You' ? widget.currentUser.name : s.artist;
                          });
                          Navigator.of(ctx).pop();
                        },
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

  Future<void> _openLocationSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final locCtrl = TextEditingController(text: _location ?? '');
    var detecting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> detectGps() async {
            setSheetState(() => detecting = true);
            try {
              var perm = await Geolocator.checkPermission();
              if (perm == LocationPermission.denied) {
                perm = await Geolocator.requestPermission();
              }
              if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
                setSheetState(() => detecting = false);
                return;
              }
              final pos = await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.medium,
                  timeLimit: Duration(seconds: 7),
                ),
              );
              final uri = Uri.parse(
                'https://api.bigdatacloud.net/data/reverse-geocode-client'
                '?latitude=${pos.latitude}&longitude=${pos.longitude}&localityLanguage=en',
              );
              final res = await http.get(uri).timeout(const Duration(seconds: 6));
              if (res.statusCode == 200) {
                final data = jsonDecode(res.body) as Map<String, dynamic>;
                final label = formatReverseGeocodedLocation(
                  villageOrArea: data['locality']?.toString(),
                  districtOrCity: (data['city'] ?? data['principalSubdivision'])?.toString(),
                  country: data['countryName']?.toString(),
                );
                locCtrl.text = label;
              }
            } catch (_) {}
            if (ctx.mounted) setSheetState(() => detecting = false);
          }

          return Container(
            height: MediaQuery.of(ctx).size.height * 0.72,
            decoration: BoxDecoration(
              gradient: _feedBackgroundGradient(isDark),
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
                    padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.location_on_rounded, color: EnnvoColors.primaryBlue),
                        const SizedBox(width: 8),
                        Text('Add Location', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
                        const Spacer(),
                        if (_location != null)
                          TextButton(
                            onPressed: () {
                              setState(() => _location = null);
                              Navigator.of(ctx).pop();
                            },
                            child: const Text('Clear', style: TextStyle(color: EnnvoColors.danger)),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: locCtrl,
                            style: TextStyle(color: fg, fontSize: 14),
                            decoration: InputDecoration(
                              hintText: 'City, neighborhood or place...',
                              hintStyle: TextStyle(color: muted),
                              filled: true,
                              fillColor: isDark ? Colors.white10 : Colors.white.withValues(alpha: 0.88),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(18),
                                borderSide: BorderSide.none,
                              ),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: detecting ? null : detectGps,
                          style: IconButton.styleFrom(
                            backgroundColor: isDark ? Colors.white10 : Colors.white,
                          ),
                          icon: detecting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: EnnvoColors.primaryBlue),
                                )
                              : const Icon(Icons.my_location_rounded, color: EnnvoColors.primaryBlue),
                        ),
                        const SizedBox(width: 4),
                        ElevatedButton(
                          onPressed: () {
                            final txt = locCtrl.text.trim();
                            setState(() => _location = txt.isEmpty ? null : txt);
                            Navigator.of(ctx).pop();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: EnnvoColors.primaryBlue,
                            foregroundColor: Colors.white,
                            shape: const StadiumBorder(),
                          ),
                          child: const Text('Set'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
                      itemCount: _presetLocations.length,
                      itemBuilder: (_, idx) {
                        final city = _presetLocations[idx];
                        final selected = _location == city;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(16),
                            border: selected ? Border.all(color: EnnvoColors.primaryBlue, width: 1.4) : null,
                          ),
                          child: ListTile(
                            leading: const Icon(Icons.place_outlined, color: EnnvoColors.primaryBlue),
                            title: Text(city, style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                            trailing: selected ? const Icon(Icons.check_rounded, color: EnnvoColors.primaryBlue) : null,
                            onTap: () {
                              setState(() => _location = city);
                              Navigator.of(ctx).pop();
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openMentionFriendsSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final users = await SearchService.instance.fetchUsersDirectory(limitCount: 60);
    if (!mounted) return;
    final candidates = users.where((u) => u.uid != widget.currentUser.uid).toList();
    var query = '';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final filtered = filterUsersByQuery(candidates, query);
          return Container(
            height: MediaQuery.of(ctx).size.height * 0.72,
            decoration: BoxDecoration(
              gradient: _feedBackgroundGradient(isDark),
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
                    padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.alternate_email_rounded, color: EnnvoColors.primaryBlue),
                        const SizedBox(width: 8),
                        Text('Mention Friends', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Done', style: TextStyle(color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: TextField(
                      onChanged: (v) => setSheetState(() => query = v),
                      style: TextStyle(color: fg, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Search friends by name or @username...',
                        hintStyle: TextStyle(color: muted),
                        prefixIcon: Icon(Icons.search_rounded, color: muted, size: 19),
                        filled: true,
                        fillColor: isDark ? Colors.white10 : Colors.white.withValues(alpha: 0.88),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                        isDense: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
                      itemCount: filtered.length,
                      itemBuilder: (_, idx) {
                        final friend = filtered[idx];
                        final selected = _mentionedFriends.any((f) => f.uid == friend.uid);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.86),
                            borderRadius: BorderRadius.circular(18),
                            border: selected ? Border.all(color: EnnvoColors.primaryBlue, width: 1.4) : null,
                          ),
                          child: ListTile(
                            leading: EnnvoAvatar(imageUrl: friend.avatar, fallbackName: friend.name, radius: 19),
                            title: Text(friend.name, style: TextStyle(color: fg, fontWeight: FontWeight.w500)),
                            subtitle: Text('@${friend.username}', style: TextStyle(color: muted, fontSize: 12.5)),
                            trailing: Icon(
                              selected ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                              color: selected ? EnnvoColors.primaryBlue : muted,
                            ),
                            onTap: () {
                              setState(() {
                                if (selected) {
                                  _mentionedFriends.removeWhere((f) => f.uid == friend.uid);
                                } else {
                                  _mentionedFriends.add(friend);
                                }
                              });
                              setSheetState(() {});
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openFeelingSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          gradient: _feedBackgroundGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Feeling & Activity', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: fg)),
                    const Spacer(),
                    if (_feeling != null)
                      TextButton(
                        onPressed: () {
                          setState(() => _feeling = null);
                          Navigator.of(ctx).pop();
                        },
                        child: const Text('Clear', style: TextStyle(color: EnnvoColors.danger)),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _presetFeelings.map((item) {
                    final active = _feeling == item;
                    return GestureDetector(
                      onTap: () {
                        setState(() => _feeling = item);
                        Navigator.of(ctx).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: active
                              ? EnnvoColors.primaryBlue
                              : (isDark ? Colors.white10 : Colors.white.withValues(alpha: 0.9)),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          item,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: active ? Colors.white : fg,
                            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openAdvancedSettingsSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          decoration: BoxDecoration(
            gradient: _feedBackgroundGradient(isDark),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Advanced Post Settings', style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: fg)),
                  const SizedBox(height: 14),
                  Text('Audience Privacy', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: muted)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final p in [('public', 'Public'), ('friends', 'Friends'), ('private', 'Only Me')])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: GestureDetector(
                              onTap: () {
                                setState(() => _privacy = p.$1);
                                setSheetState(() {});
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _privacy == p.$1
                                      ? EnnvoColors.primaryBlue
                                      : (isDark ? Colors.white10 : Colors.white.withValues(alpha: 0.9)),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(
                                  p.$2,
                                  style: TextStyle(
                                    color: _privacy == p.$1 ? Colors.white : fg,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Category', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: muted)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _categories.map((cat) {
                      final active = _category == cat;
                      return GestureDetector(
                        onTap: () {
                          setState(() => _category = cat);
                          setSheetState(() {});
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                          decoration: BoxDecoration(
                            color: active
                                ? EnnvoColors.primaryBlue
                                : (isDark ? Colors.white10 : Colors.white.withValues(alpha: 0.9)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(cat, style: TextStyle(color: active ? Colors.white : fg, fontSize: 12.5)),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: Text('Allow Comments', style: TextStyle(color: fg, fontSize: 14)),
                          subtitle: Text('Let people comment on this post', style: TextStyle(color: muted, fontSize: 12)),
                          value: _allowComments,
                          activeColor: EnnvoColors.primaryBlue,
                          onChanged: (v) {
                            setState(() => _allowComments = v);
                            setSheetState(() {});
                          },
                        ),
                        Divider(height: 1, color: muted.withValues(alpha: 0.15)),
                        SwitchListTile(
                          title: Text('Hide Like Count', style: TextStyle(color: fg, fontSize: 14)),
                          subtitle: Text('Only you can see total likes on this post', style: TextStyle(color: muted, fontSize: 12)),
                          value: _hideLikeCount,
                          activeColor: EnnvoColors.primaryBlue,
                          onChanged: (v) {
                            setState(() => _hideLikeCount = v);
                            setSheetState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _publishPost() async {
    if (_publishing) return;
    final cleanText = _textCtrl.text.trim();
    if (cleanText.isEmpty && _photoDataUris.isEmpty && _videoPath == null) {
      setState(() => _error = 'Write a post or pick a photo/video from your device.');
      return;
    }

    setState(() {
      _publishing = true;
      _uploadProgress = 0.25;
      _error = null;
    });

    try {
      final mediaList = <String>[
        ..._photoDataUris,
        if (_videoPath != null && _videoPath!.isNotEmpty) _videoPath!,
      ];

      await Future.delayed(const Duration(milliseconds: 120));
      if (mounted) setState(() => _uploadProgress = 0.65);

      await FeedService.instance.createPost(
        user: widget.currentUser,
        text: cleanText,
        type: 'post',
        mediaUrls: mediaList,
        category: _category,
        privacy: _privacy,
        songTitle: _songTitle,
        songArtist: _songArtist,
        bgColor: mediaList.isEmpty && _selectedBgColor.isNotEmpty ? _selectedBgColor : null,
        location: _location,
        mentions: _mentionedFriends.map((u) => '@${u.username}').toList(),
        feeling: _feeling,
        allowComments: _allowComments,
        hideLikeCount: _hideLikeCount,
      );

      if (mounted) {
        setState(() => _uploadProgress = 1.0);
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Post published to Ennvo Feed!'), behavior: SnackBarBehavior.floating),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _publishing = false;
          _uploadProgress = 0.0;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final hasMedia = _photoDataUris.isNotEmpty || _videoPath != null;
    final activeSwatch = _bgSwatches.firstWhere(
      (s) => s.hex == _selectedBgColor,
      orElse: () => _bgSwatches[1],
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(gradient: _feedBackgroundGradient(isDark)),
          child: SafeArea(
            child: Column(
              children: [
                // Top Header Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        icon: Icon(Icons.close_rounded, color: fg, size: 24),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Create Post',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: fg),
                      ),
                      const Spacer(),
                      ElevatedButton(
                        onPressed: _publishing ? null : _publishPost,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: EnnvoColors.primaryBlue,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                          shape: const StadiumBorder(),
                        ),
                        child: _publishing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Post', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ),

                if (_publishing)
                  LinearProgressIndicator(
                    value: _uploadProgress,
                    minHeight: 3,
                    backgroundColor: Colors.transparent,
                    color: EnnvoColors.primaryBlue,
                  ),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(_error!, style: const TextStyle(color: Color(0xFFBE123C), fontSize: 13)),
                          ),

                        // Author identity + selected audience / feeling / location metadata
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.86),
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                                blurRadius: 14,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  EnnvoAvatar(
                                    imageUrl: widget.currentUser.avatar,
                                    fallbackName: widget.currentUser.name,
                                    radius: 21,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                widget.currentUser.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg),
                                              ),
                                            ),
                                            if (_feeling != null)
                                              Flexible(
                                                child: Text(
                                                  ' · $_feeling',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontSize: 12.5, color: EnnvoColors.primaryBlue),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            GestureDetector(
                                              onTap: _openAdvancedSettingsSheet,
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                                decoration: BoxDecoration(
                                                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: Text(
                                                  _privacy == 'friends'
                                                      ? 'Friends'
                                                      : _privacy == 'private'
                                                          ? 'Only Me'
                                                          : 'Public · $_category',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: EnnvoColors.primaryBlue,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (_location != null)
                                              Text('📍 $_location', style: TextStyle(fontSize: 11.5, color: muted)),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!hasMedia)
                                    TextButton(
                                      onPressed: () {
                                        setState(() {
                                          _bigTextMode = !_bigTextMode;
                                          if (_bigTextMode && _selectedBgColor.isEmpty) {
                                            _selectedBgColor = '#2563EB';
                                          } else if (!_bigTextMode) {
                                            _selectedBgColor = '';
                                          }
                                        });
                                      },
                                      child: Text(
                                        _bigTextMode ? 'Normal Text' : 'Big Text Card',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: EnnvoColors.primaryBlue,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),

                              const SizedBox(height: 12),

                              if (_bigTextMode && !hasMedia)
                                Container(
                                  height: 210,
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [activeSwatch.start, activeSwatch.end],
                                    ),
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  alignment: Alignment.center,
                                  child: TextField(
                                    controller: _textCtrl,
                                    textAlign: TextAlign.center,
                                    maxLines: 5,
                                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Colors.white),
                                    decoration: InputDecoration(
                                      hintText: 'Share a bold thought...',
                                      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 20),
                                      border: InputBorder.none,
                                    ),
                                  ),
                                )
                              else
                                TextField(
                                  controller: _textCtrl,
                                  maxLines: 7,
                                  minLines: 4,
                                  style: TextStyle(fontSize: 15.5, color: fg, height: 1.45),
                                  decoration: InputDecoration(
                                    hintText: "What's on your mind? Add #hashtags or share an update...",
                                    hintStyle: TextStyle(color: muted, fontSize: 15),
                                    border: InputBorder.none,
                                  ),
                                ),

                              if (!hasMedia && _bigTextMode) ...[
                                const SizedBox(height: 12),
                                Row(
                                  children: _bgSwatches.skip(1).map((sw) {
                                    final selected = _selectedBgColor == sw.hex;
                                    return GestureDetector(
                                      onTap: () => setState(() => _selectedBgColor = sw.hex),
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        margin: const EdgeInsets.only(right: 10),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: LinearGradient(colors: [sw.start, sw.end]),
                                          border: Border.all(
                                            color: selected ? Colors.white : Colors.transparent,
                                            width: 2.5,
                                          ),
                                          boxShadow: selected
                                              ? [BoxShadow(color: sw.start.withValues(alpha: 0.5), blurRadius: 8)]
                                              : null,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],

                              if (_songTitle != null || _mentionedFriends.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    if (_songTitle != null)
                                      _MetaTagChip(
                                        icon: Icons.music_note_rounded,
                                        label: '$_songTitle · ${_songArtist ?? ''}',
                                        onRemove: () => setState(() {
                                          _songTitle = null;
                                          _songArtist = null;
                                        }),
                                      ),
                                    for (final f in _mentionedFriends)
                                      _MetaTagChip(
                                        icon: Icons.alternate_email_rounded,
                                        label: f.name,
                                        onRemove: () => setState(() => _mentionedFriends.removeWhere((x) => x.uid == f.uid)),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),

                        // Device Media Preview (Multiple Photos swipeable + Crop/Edit OR Device Video)
                        if (_photoDataUris.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 290,
                            child: Stack(
                              children: [
                                PageView.builder(
                                  controller: _mediaPageCtrl,
                                  itemCount: _photoDataUris.length,
                                  onPageChanged: (i) => setState(() => _mediaPreviewIdx = i),
                                  itemBuilder: (_, idx) {
                                    final src = _photoDataUris[idx];
                                    return ClipRRect(
                                      borderRadius: BorderRadius.circular(24),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          EnnvoMediaImage(source: src, fit: BoxFit.cover),
                                          Positioned(
                                            top: 12,
                                            left: 12,
                                            child: GestureDetector(
                                              onTap: () => _cropExistingPhoto(idx),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                                decoration: BoxDecoration(
                                                  color: Colors.black.withValues(alpha: 0.62),
                                                  borderRadius: BorderRadius.circular(999),
                                                ),
                                                child: const Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.crop_rotate_rounded, color: Colors.white, size: 15),
                                                    SizedBox(width: 5),
                                                    Text('Crop / Edit', style: TextStyle(color: Colors.white, fontSize: 12)),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            top: 12,
                                            right: 12,
                                            child: GestureDetector(
                                              onTap: () {
                                                setState(() {
                                                  _photoDataUris.removeAt(idx);
                                                  if (_mediaPreviewIdx >= _photoDataUris.length && _mediaPreviewIdx > 0) {
                                                    _mediaPreviewIdx -= 1;
                                                  }
                                                });
                                              },
                                              child: Container(
                                                width: 32,
                                                height: 32,
                                                decoration: BoxDecoration(
                                                  color: Colors.black.withValues(alpha: 0.62),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                                if (_photoDataUris.length > 1)
                                  Positioned(
                                    bottom: 12,
                                    left: 0,
                                    right: 0,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: List.generate(_photoDataUris.length, (i) {
                                        final active = i == _mediaPreviewIdx;
                                        return Container(
                                          width: active ? 18 : 7,
                                          height: 7,
                                          margin: const EdgeInsets.symmetric(horizontal: 3),
                                          decoration: BoxDecoration(
                                            color: active ? Colors.white : Colors.white.withValues(alpha: 0.45),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                        );
                                      }),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ] else if (_videoPath != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(Icons.videocam_rounded, color: EnnvoColors.primaryBlue),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Device Video Selected', style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                                      Text(
                                        File(_videoPath!).uri.pathSegments.last,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: muted, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => setState(() => _videoPath = null),
                                  icon: const Icon(Icons.close_rounded, color: EnnvoColors.danger),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 16),

                        // Rich Post Maker Tools (Device Gallery Only - No URL boxes!)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.86),
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            children: [
                              _MakerActionTile(
                                icon: Icons.photo_library_rounded,
                                iconColor: const Color(0xFF10B981),
                                title: _photoDataUris.isEmpty ? 'Add Photos (Multi-select)' : 'Add More Photos (${_photoDataUris.length}/4)',
                                subtitle: 'Pick one or multiple photos directly from gallery',
                                fg: fg,
                                muted: muted,
                                onTap: _pickMultiplePhotos,
                              ),
                              _MakerActionTile(
                                icon: Icons.crop_rounded,
                                iconColor: EnnvoColors.primaryBlue,
                                title: 'Pick & Crop Single Photo',
                                subtitle: 'Frame, rotate & adjust brightness before posting',
                                fg: fg,
                                muted: muted,
                                onTap: _pickSinglePhotoAndCrop,
                              ),
                              _MakerActionTile(
                                icon: Icons.video_library_rounded,
                                iconColor: const Color(0xFF8B5CF6),
                                title: 'Pick Device Video',
                                subtitle: 'Select a clip directly from your phone gallery',
                                fg: fg,
                                muted: muted,
                                onTap: _pickDeviceVideo,
                              ),
                              _MakerActionTile(
                                icon: Icons.music_note_rounded,
                                iconColor: const Color(0xFFEC4899),
                                title: _songTitle == null ? 'Add Song / Audio' : 'Song: $_songTitle',
                                subtitle: 'Attach a track or audio vibe to your post',
                                fg: fg,
                                muted: muted,
                                onTap: _openSongSheet,
                              ),
                              _MakerActionTile(
                                icon: Icons.alternate_email_rounded,
                                iconColor: const Color(0xFF0EA5E9),
                                title: _mentionedFriends.isEmpty
                                    ? 'Mention Friends'
                                    : '${_mentionedFriends.length} Friend(s) Mentioned',
                                subtitle: 'Tag people from your Ennvo friends list',
                                fg: fg,
                                muted: muted,
                                onTap: _openMentionFriendsSheet,
                              ),
                              _MakerActionTile(
                                icon: Icons.location_on_rounded,
                                iconColor: const Color(0xFFF59E0B),
                                title: _location == null ? 'Add Location' : _location!,
                                subtitle: 'Auto-detect GPS area or choose your city',
                                fg: fg,
                                muted: muted,
                                onTap: _openLocationSheet,
                              ),
                              _MakerActionTile(
                                icon: Icons.mood_rounded,
                                iconColor: const Color(0xFFF97316),
                                title: _feeling ?? 'Feeling / Activity',
                                subtitle: 'Share how you are feeling today',
                                fg: fg,
                                muted: muted,
                                onTap: _openFeelingSheet,
                              ),
                              _MakerActionTile(
                                icon: Icons.tune_rounded,
                                iconColor: const Color(0xFF64748B),
                                title: 'Advanced Settings',
                                subtitle: 'Privacy ($_privacy), comments, like visibility & category',
                                fg: fg,
                                muted: muted,
                                showDivider: false,
                                onTap: _openAdvancedSettingsSheet,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MakerActionTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Color fg;
  final Color muted;
  final bool showDivider;
  final VoidCallback onTap;

  const _MakerActionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.fg,
    required this.muted,
    this.showDivider = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          title: Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: fg)),
          subtitle: Text(subtitle, style: TextStyle(fontSize: 12, color: muted)),
          trailing: Icon(Icons.chevron_right_rounded, color: muted, size: 20),
        ),
        if (showDivider) Divider(height: 1, color: muted.withValues(alpha: 0.12)),
      ],
    );
  }
}

class _MetaTagChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onRemove;

  const _MetaTagChip({required this.icon, required this.label, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 4, 6, 4),
      decoration: BoxDecoration(
        color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: EnnvoColors.primaryBlue),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: const Icon(Icons.close_rounded, size: 13, color: EnnvoColors.primaryBlue),
          ),
        ],
      ),
    );
  }
}
