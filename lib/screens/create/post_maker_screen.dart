import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import '../../models/ennvo_user.dart';
import '../../services/audio_playback_service.dart';
import '../../services/drafts_and_songs_service.dart';
import '../../services/feed_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/song_lab_service.dart';
import '../../services/upload_progress_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';

class _LocalPostPhoto {
  final Uint8List bytes;
  final String dataUri;
  final String name;

  const _LocalPostPhoto({
    required this.bytes,
    required this.dataUri,
    required this.name,
  });
}

class PostMakerScreen extends StatefulWidget {
  final EnnvoUser currentUser;

  const PostMakerScreen({super.key, required this.currentUser});

  @override
  State<PostMakerScreen> createState() => _PostMakerScreenState();
}

class _PostMakerScreenState extends State<PostMakerScreen> {
  static const List<String> _categories = [
    'Trending',
    'Lifestyle',
    'Tech',
    'Music',
    'Comedy',
    'Gaming',
  ];

  static const List<({String hex, Color start, Color end})> _bgSwatches = [
    (hex: '', start: Color(0xFFF1F5F9), end: Color(0xFFE2E8F0)),
    (hex: '#2563EB', start: Color(0xFF2563EB), end: Color(0xFF38BDF8)),
    (hex: '#7C3AED', start: Color(0xFF7C3AED), end: Color(0xFFEC4899)),
    (hex: '#0F172A', start: Color(0xFF0F172A), end: Color(0xFF1E40AF)),
    (hex: '#059669', start: Color(0xFF059669), end: Color(0xFF0EA5E9)),
    (hex: '#EA580C', start: Color(0xFFEA580C), end: Color(0xFFF43F5E)),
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

  final ImagePicker _picker = ImagePicker();
  final TextEditingController _textCtrl = TextEditingController();

  final List<_LocalPostPhoto> _photos = [];
  String? _videoPath;
  VideoPlayerController? _videoCtrl;
  bool _videoReady = false;

  String _selectedBgColor = '';
  bool _bigTextMode = false;
  bool _bigTextBold = true;
  bool _bigTextItalic = false;
  String _bigTextAlign = 'center';
  double _bigTextScale = 1.0;

  String _category = 'Trending';
  String _privacy = 'public';
  bool _allowComments = true;
  bool _allowReposts = true;
  bool _allowRemix = true;
  bool _hideLikeCount = false;

  String? _songTitle;
  String? _songArtist;
  String? _songUrl;
  String? _location;
  String? _feeling;
  final List<EnnvoUser> _mentionedFriends = [];

  bool _publishing = false;
  double _uploadProgress = 0.0;
  String? _error;

  @override
  void dispose() {
    _textCtrl.dispose();
    _videoCtrl?.dispose();
    EnnvoAudioPlaybackService.instance.stop();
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

  /// Opens a sleek bottom-up Gallery source sheet supporting 4K photos, multi-photo, or HD video without FileManager.
  Future<void> _pickMediaFromGallery() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                const SizedBox(height: 14),
                Text(
                  'Select from Gallery',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => Navigator.of(ctx).pop('photos'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            children: [
                              const Icon(Icons.photo_library_rounded, color: Color(0xFF10B981), size: 30),
                              const SizedBox(height: 8),
                              Text('Photos (4K)', style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text('Up to 6 photos', style: TextStyle(color: muted, fontSize: 11.5)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => Navigator.of(ctx).pop('video'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          decoration: BoxDecoration(
                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            children: [
                              const Icon(Icons.videocam_rounded, color: EnnvoColors.primaryBlue, size: 30),
                              const SizedBox(height: 8),
                              Text('Video', style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text('HD reel or clip', style: TextStyle(color: muted, fontSize: 11.5)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (choice == null || !mounted) return;
    try {
      final remainingSlots = (6 - _photos.length).clamp(1, 6);
      if (choice == 'video') {
        final vFile = await _picker.pickVideo(source: ImageSource.gallery);
        if (vFile == null || !mounted) return;
        await _videoCtrl?.dispose();
        final ctrl = VideoPlayerController.file(File(vFile.path));
        _videoCtrl = ctrl;
        setState(() {
          _photos.clear();
          _bigTextMode = false;
          _selectedBgColor = '';
          _videoPath = vFile.path;
          _videoReady = false;
          _error = null;
        });
        await ctrl.initialize();
        await ctrl.setLooping(true);
        await ctrl.play();
        if (mounted) setState(() => _videoReady = true);
        return;
      }

      final picked = await _picker.pickMultiImage(limit: remainingSlots, imageQuality: 100);
      if (picked.isEmpty || !mounted) return;

      final added = <_LocalPostPhoto>[];
      for (final file in picked.take(remainingSlots)) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          added.add(
            _LocalPostPhoto(
              bytes: bytes,
              dataUri: encodeImageDataUri(bytes, filename: file.name),
              name: file.name.isNotEmpty ? file.name : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg',
            ),
          );
        }
      }
      if (added.isNotEmpty && mounted) {
        await _videoCtrl?.dispose();
        _videoCtrl = null;
        setState(() {
          _videoPath = null;
          _videoReady = false;
          _bigTextMode = false;
          _selectedBgColor = '';
          _photos.addAll(added);
          _error = null;
        });
      }
    } catch (_) {
      try {
        final single = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 100);
        if (single == null || !mounted) return;
        final bytes = await single.readAsBytes();
        if (bytes.isNotEmpty && mounted) {
          await _videoCtrl?.dispose();
          _videoCtrl = null;
          setState(() {
            _videoPath = null;
            _videoReady = false;
            _bigTextMode = false;
            _selectedBgColor = '';
            if (_photos.length < 6) {
              _photos.add(
                _LocalPostPhoto(
                  bytes: bytes,
                  dataUri: encodeImageDataUri(bytes, filename: single.name),
                  name: single.name.isNotEmpty ? single.name : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg',
                ),
              );
            }
            _error = null;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _error = 'Could not load photos or video from gallery.');
      }
    }
  }

  Future<void> _cropExistingPhoto(int idx) async {
    try {
      final cropped = await openEnnvoImageCropEditor(
        context,
        imageBytes: _photos[idx].bytes,
        aspectRatio: 4 / 5,
        title: 'Edit Photo ${idx + 1}',
      );
      if (cropped != null && mounted) {
        final comma = cropped.indexOf(',');
        final nextBytes = comma != -1 ? base64Decode(cropped.substring(comma + 1)) : _photos[idx].bytes;
        setState(() {
          _photos[idx] = _LocalPostPhoto(
            bytes: nextBytes,
            dataUri: cropped,
            name: _photos[idx].name,
          );
        });
      }
    } catch (_) {}
  }

  Future<void> _openSongSheet() async {
    final chosen = await showEnnvoSongPicker(
      context,
      currentUserId: widget.currentUser.uid,
      initialSelectedTitle: _songTitle,
    );
    if (chosen != null && mounted) {
      var url = chosen.previewUrl.trim();
      if (url.isEmpty) {
        url = await SavedSongsService.instance.resolvePlayableUrl(chosen);
      }
      if (!mounted) return;
      setState(() {
        _songTitle = chosen.title;
        _songArtist = chosen.artist;
        _songUrl = url;
      });
      if (url.isNotEmpty) {
        EnnvoAudioPlaybackService.instance.playUrl(
          url,
          loop: true,
          toggleIfSame: false,
        );
      }
    }
  }

  Future<void> _openLocationSheet() async {
    final picked = await showEnnvoLocationPicker(
      context,
      currentLocation: _location,
    );
    if (picked != null && mounted) {
      setState(() => _location = picked.trim().isEmpty ? null : picked.trim());
    }
  }

  Future<void> _openMentionFriendsSheet() async {
    final picked = await showEnnvoMentionPicker(
      context,
      currentUid: widget.currentUser.uid,
      initialSelected: _mentionedFriends,
    );
    if (picked != null && mounted) {
      setState(() {
        _mentionedFriends
          ..clear()
          ..addAll(picked);
      });
    }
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
          gradient: ennvoSheetGradient(isDark),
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
                              : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05)),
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
            gradient: ennvoSheetGradient(isDark),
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
                  Text('Advance Setting', style: TextStyle(fontSize: 17.5, fontWeight: FontWeight.w600, color: fg)),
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
                                      : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05)),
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
                                : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(cat, style: TextStyle(color: active ? Colors.white : fg, fontSize: 12.5)),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Allow Comments', style: TextStyle(color: fg, fontSize: 14)),
                    value: _allowComments,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _allowComments = v);
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Allow Reposts', style: TextStyle(color: fg, fontSize: 14)),
                    value: _allowReposts,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _allowReposts = v);
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Hide Like Count', style: TextStyle(color: fg, fontSize: 14)),
                    value: _hideLikeCount,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _hideLikeCount = v);
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Allow Song Remix', style: TextStyle(color: fg, fontSize: 14)),
                    subtitle: Text(
                      'Let others use audio from this post in Reels & Stories',
                      style: TextStyle(color: muted, fontSize: 11.5),
                    ),
                    value: _allowRemix,
                    activeColor: EnnvoColors.primaryBlue,
                    onChanged: (v) {
                      setState(() => _allowRemix = v);
                      setSheetState(() {});
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  TextAlign _resolvedAlign() => switch (_bigTextAlign) {
        'left' => TextAlign.left,
        'right' => TextAlign.right,
        _ => TextAlign.center,
      };

  Future<void> _publishPost() async {
    if (_publishing) return;
    final cleanText = _textCtrl.text.trim();
    if (cleanText.isEmpty && _photos.isEmpty && _videoPath == null) {
      setState(() => _error = 'Write a post or pick a photo/video from your device.');
      return;
    }

    setState(() {
      _publishing = true;
      _error = null;
    });

    final snapPhotos = List<_LocalPostPhoto>.from(_photos);
    final snapVideoPath = _videoPath;
    final snapUser = widget.currentUser;
    final snapCategory = _category;
    final snapPrivacy = _privacy;
    final snapSongTitle = _songTitle;
    final snapSongArtist = _songArtist;
    final snapSongUrl = _songUrl;
    final snapBgColor = _selectedBgColor;
    final snapBigMode = _bigTextMode;
    final snapLocation = _location;
    final snapMentions = _mentionedFriends.map((u) => '@${u.username}').toList();
    final snapFeeling = _feeling;
    final snapAllowComments = _allowComments;
    final snapAllowReposts = _allowReposts;
    final snapAllowRemix = _allowRemix;
    final snapHideLikeCount = _hideLikeCount;
    final snapBigBold = _bigTextBold;
    final snapBigItalic = _bigTextItalic;
    final snapBigAlign = _bigTextAlign;
    final snapBigScale = _bigTextScale;

    final uploadId = 'post_${DateTime.now().millisecondsSinceEpoch}';
    UploadProgressService.instance.enqueue(
      id: uploadId,
      kind: 'post',
      label: snapVideoPath != null
          ? 'Uploading video post...'
          : (snapPhotos.isNotEmpty ? 'Uploading photos...' : 'Publishing post...'),
      initialProgress: 0.14,
    );

    unawaited(EnnvoAudioPlaybackService.instance.stop());
    Navigator.of(context).pop(true);

    unawaited(
      _executeBackgroundPostUpload(
        uploadId: uploadId,
        user: snapUser,
        text: cleanText,
        photos: snapPhotos,
        videoPath: snapVideoPath,
        category: snapCategory,
        privacy: snapPrivacy,
        songTitle: snapSongTitle,
        songArtist: snapSongArtist,
        songUrl: snapSongUrl,
        bgColor: snapBgColor,
        bigTextMode: snapBigMode,
        location: snapLocation,
        mentions: snapMentions,
        feeling: snapFeeling,
        allowComments: snapAllowComments,
        allowReposts: snapAllowReposts,
        allowRemix: snapAllowRemix,
        hideLikeCount: snapHideLikeCount,
        bigTextBold: snapBigBold,
        bigTextItalic: snapBigItalic,
        bigTextAlign: snapBigAlign,
        bigTextScale: snapBigScale,
      ),
    );
  }

  static Future<String?> _autoGenerateVideoCoverUrlStatic(String videoPath) async {
    final cleanPath = videoPath.trim();
    if (cleanPath.isEmpty) return null;
    final tmpThumb = File(
      '${Directory.systemTemp.path}/ennvo_post_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    try {
      final plugin = FcNativeVideoThumbnail();
      final ok = await plugin.saveThumbnailToFile(
        srcFile: cleanPath,
        destFile: tmpThumb.path,
        width: 720,
        height: 1280,
        quality: 85,
      );
      if (!ok || !await tmpThumb.exists()) return null;
      final bytes = await tmpThumb.readAsBytes();
      if (bytes.isEmpty) return null;
      return await EnnvoMediaUploadService.instance.uploadFileBytes(
        bytes: bytes,
        filename: 'post_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
        pathPrefix: 'posts/covers',
        mimeTypeHint: 'image/jpeg',
      );
    } catch (_) {
      return null;
    } finally {
      try {
        if (await tmpThumb.exists()) await tmpThumb.delete();
      } catch (_) {}
    }
  }

  static Future<void> _executeBackgroundPostUpload({
    required String uploadId,
    required EnnvoUser user,
    required String text,
    required List<_LocalPostPhoto> photos,
    required String? videoPath,
    required String category,
    required String privacy,
    required String? songTitle,
    required String? songArtist,
    required String? songUrl,
    required String bgColor,
    required bool bigTextMode,
    required String? location,
    required List<String> mentions,
    required String? feeling,
    required bool allowComments,
    required bool allowReposts,
    required bool allowRemix,
    required bool hideLikeCount,
    required bool bigTextBold,
    required bool bigTextItalic,
    required String bigTextAlign,
    required double bigTextScale,
  }) async {
    try {
      final uploadedUrls = <String>[];
      final hasVideo = videoPath != null && videoPath.isNotEmpty;
      final totalSlots = photos.length + (hasVideo ? 1 : 0);
      final slotProgress = List<double>.filled(totalSlots == 0 ? 1 : totalSlots, 0.0);

      void reportProgress(int slotIdx, double p, String label) {
        if (totalSlots <= 0) return;
        slotProgress[slotIdx] = p.clamp(0.0, 1.0);
        final avg = slotProgress.fold<double>(0.0, (a, b) => a + b) / totalSlots;
        UploadProgressService.instance.updateProgress(
          uploadId,
          0.14 + (avg * 0.74),
          label: label,
        );
      }

      final photoFutures = <Future<String>>[
        for (int i = 0; i < photos.length; i++)
          EnnvoMediaUploadService.instance.uploadFileBytes(
            bytes: photos[i].bytes,
            filename: photos[i].name,
            pathPrefix: 'posts/photos',
            onProgress: (p) => reportProgress(
              i,
              p,
              photos.length == 1
                  ? 'Uploading photo...'
                  : 'Uploading ${photos.length} photos...',
            ),
          ),
      ];

      final stamp = DateTime.now().millisecondsSinceEpoch;
      final videoFuture = hasVideo
          ? EnnvoMediaUploadService.instance.uploadFilePath(
              filePath: videoPath,
              filename: 'post_video_$stamp.mp4',
              pathPrefix: 'posts/videos',
              onProgress: (p) => reportProgress(photos.length, p, 'Uploading video...'),
            )
          : null;
      final coverFuture = hasVideo ? _autoGenerateVideoCoverUrlStatic(videoPath) : null;

      final results = await Future.wait<dynamic>([
        Future.wait<String>(photoFutures),
        if (videoFuture != null) videoFuture else Future<String?>.value(null),
        if (coverFuture != null) coverFuture else Future<String?>.value(null),
      ]);

      uploadedUrls.addAll(results[0] as List<String>);
      final videoUrl = results[1] as String?;
      String? uploadedThumb = results[2] as String?;
      if (videoUrl != null && videoUrl.isNotEmpty) {
        uploadedUrls.add(videoUrl);
      } else if ((uploadedThumb == null || uploadedThumb.isEmpty) && uploadedUrls.isNotEmpty) {
        uploadedThumb = uploadedUrls.first;
      }

      UploadProgressService.instance.updateProgress(
        uploadId,
        0.92,
        label: 'Finishing post...',
      );

      final isBig = uploadedUrls.isEmpty && bigTextMode && bgColor.isNotEmpty;
      final resolvedCategory = autoCategorizeContent(
        text: text,
        songTitle: songTitle ?? '',
        currentCategory: category,
      );

      final createdPostId = await FeedService.instance.createPost(
        user: user,
        text: text,
        type: 'post',
        mediaUrls: uploadedUrls,
        thumbnailUrl: uploadedThumb,
        category: resolvedCategory,
        privacy: privacy,
        songTitle: songTitle,
        songArtist: songArtist,
        songUrl: songUrl,
        bgColor: isBig ? bgColor : null,
        location: location,
        mentions: mentions,
        feeling: feeling,
        allowComments: allowComments,
        allowReposts: allowReposts,
        allowRemix: allowRemix,
        hideLikeCount: hideLikeCount,
        bigTextBold: isBig ? bigTextBold : false,
        bigTextItalic: isBig ? bigTextItalic : false,
        bigTextAlign: isBig ? bigTextAlign : 'center',
        bigTextScale: isBig ? bigTextScale : 1.0,
      );

      final autoAudioUrl = (songUrl != null && songUrl.isNotEmpty) ? songUrl : (videoUrl ?? '');
      if (hasVideo && autoAudioUrl.isNotEmpty) {
        unawaited(
          SongLabService.instance.autoPublishSongFromMedia(
            author: user,
            audioOrVideoUrl: autoAudioUrl,
            sourcePostId: createdPostId ?? '',
            sourcePostType: 'post',
            songTitle: songTitle,
            songArtist: songArtist,
            coverUrl: uploadedThumb,
            allowRemix: allowRemix,
          ),
        );
      }

      UploadProgressService.instance.complete(uploadId, label: 'Post published!');
    } catch (e) {
      UploadProgressService.instance.fail(
        uploadId,
        e.toString().replaceFirst('Exception: ', ''),
        onRetry: () {
          unawaited(
            _executeBackgroundPostUpload(
              uploadId: uploadId,
              user: user,
              text: text,
              photos: photos,
              videoPath: videoPath,
              category: category,
              privacy: privacy,
              songTitle: songTitle,
              songArtist: songArtist,
              songUrl: songUrl,
              bgColor: bgColor,
              bigTextMode: bigTextMode,
              location: location,
              mentions: mentions,
              feeling: feeling,
              allowComments: allowComments,
              allowReposts: allowReposts,
              allowRemix: allowRemix,
              hideLikeCount: hideLikeCount,
              bigTextBold: bigTextBold,
              bigTextItalic: bigTextItalic,
              bigTextAlign: bigTextAlign,
              bigTextScale: bigTextScale,
            ),
          );
        },
      );
    }
  }

  Widget _buildPhotoBox(int idx, {double height = 166}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        height: height,
        width: double.infinity,
        color: isDark ? Colors.black54 : const Color(0xFFF1F5F9),
        child: Stack(
          alignment: Alignment.center,
          children: [
            EnnvoMediaImage(
              source: _photos[idx].dataUri,
              height: height,
              width: double.infinity,
              fit: BoxFit.contain,
            ),
          Positioned(
            top: 8,
            left: 8,
            child: GestureDetector(
              onTap: () => _cropExistingPhoto(idx),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Icon(Icons.crop_rotate_rounded, color: Colors.white, size: 14),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: GestureDetector(
              onTap: () => setState(() => _photos.removeAt(idx)),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close_rounded, color: Colors.white, size: 16),
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildMediaPreview(bool isDark) {
    if (_photos.length == 1) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 380, minHeight: 160),
          color: isDark ? Colors.black38 : const Color(0xFFF1F5F9),
          child: Stack(
            alignment: Alignment.center,
            children: [
              EnnvoMediaImage(
                source: _photos.first.dataUri,
                width: double.infinity,
                fit: BoxFit.contain,
              ),
              Positioned(
                top: 12,
                left: 12,
                child: GestureDetector(
                  onTap: () => _cropExistingPhoto(0),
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
                  onTap: () => setState(() => _photos.clear()),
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
        ),
      );
    }

    if (_photos.length > 1) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 0.92,
        ),
        itemCount: _photos.length,
        itemBuilder: (_, idx) => _buildPhotoBox(idx, height: 180),
      );
    }

    if (_videoPath != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 360, minHeight: 190),
          color: Colors.black,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (_videoReady && _videoCtrl != null)
                GestureDetector(
                  onTap: () {
                    setState(() {
                      if (_videoCtrl!.value.isPlaying) {
                        _videoCtrl!.pause();
                      } else {
                        _videoCtrl!.play();
                      }
                    });
                  },
                  child: AspectRatio(
                    aspectRatio: _videoCtrl!.value.aspectRatio > 0
                        ? _videoCtrl!.value.aspectRatio
                        : 16 / 9,
                    child: VideoPlayer(_videoCtrl!),
                  ),
                )
              else
                const Center(child: CircularProgressIndicator(color: EnnvoColors.skyAccent)),
              Positioned(
                top: 12,
                right: 12,
                child: GestureDetector(
                  onTap: () {
                    _videoCtrl?.dispose();
                    _videoCtrl = null;
                    setState(() {
                      _videoPath = null;
                      _videoReady = false;
                    });
                  },
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.close_rounded, color: Colors.white, size: 19),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final hasMedia = _photos.isNotEmpty || _videoPath != null;
    final activeSwatch = _bgSwatches.firstWhere(
      (s) => s.hex == _selectedBgColor,
      orElse: () => _bgSwatches[1],
    );
    final audio = EnnvoAudioPlaybackService.instance;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: isDark),
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(gradient: _feedBackgroundGradient(isDark)),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () {
                          audio.stop();
                          Navigator.of(context).pop(false);
                        },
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
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 26),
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

                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(28),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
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
                                ],
                              ),

                              const SizedBox(height: 12),

                              if (_bigTextMode && !hasMedia)
                                Container(
                                  height: 230,
                                  padding: const EdgeInsets.all(22),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [activeSwatch.start, activeSwatch.end],
                                    ),
                                    borderRadius: BorderRadius.circular(28),
                                  ),
                                  alignment: Alignment.center,
                                  child: TextField(
                                    controller: _textCtrl,
                                    textAlign: _resolvedAlign(),
                                    maxLines: 5,
                                    style: TextStyle(
                                      fontSize: (21 * _bigTextScale).clamp(16.0, 30.0),
                                      fontWeight: _bigTextBold ? FontWeight.w700 : FontWeight.w400,
                                      fontStyle: _bigTextItalic ? FontStyle.italic : FontStyle.normal,
                                      color: Colors.white,
                                      height: 1.32,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Share a bold thought...',
                                      hintStyle: TextStyle(
                                        color: Colors.white.withValues(alpha: 0.72),
                                        fontSize: 20,
                                      ),
                                      border: InputBorder.none,
                                    ),
                                  ),
                                )
                              else
                                TextField(
                                  controller: _textCtrl,
                                  maxLines: 6,
                                  minLines: 4,
                                  style: TextStyle(fontSize: 15.5, color: fg, height: 1.45),
                                  decoration: InputDecoration(
                                    hintText: "What's on your mind? Add #hashtags or share an update...",
                                    hintStyle: TextStyle(color: muted, fontSize: 15),
                                    border: InputBorder.none,
                                  ),
                                ),

                              if (!hasMedia) ...[
                                if (_bigTextMode) ...[
                                  const SizedBox(height: 10),
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        _StyleToggleChip(
                                          label: 'B',
                                          active: _bigTextBold,
                                          isBold: true,
                                          isDark: isDark,
                                          onTap: () => setState(() => _bigTextBold = !_bigTextBold),
                                        ),
                                        const SizedBox(width: 6),
                                        _StyleToggleChip(
                                          label: 'I',
                                          active: _bigTextItalic,
                                          isItalic: true,
                                          isDark: isDark,
                                          onTap: () => setState(() => _bigTextItalic = !_bigTextItalic),
                                        ),
                                        const SizedBox(width: 6),
                                        _StyleToggleChip(
                                          label: 'A-',
                                          active: false,
                                          isDark: isDark,
                                          onTap: () => setState(() => _bigTextScale = (_bigTextScale - 0.12).clamp(0.8, 1.35)),
                                        ),
                                        const SizedBox(width: 6),
                                        _StyleToggleChip(
                                          label: 'A+',
                                          active: false,
                                          isDark: isDark,
                                          onTap: () => setState(() => _bigTextScale = (_bigTextScale + 0.12).clamp(0.8, 1.35)),
                                        ),
                                        const SizedBox(width: 6),
                                        _StyleIconChip(
                                          icon: Icons.format_align_left_rounded,
                                          active: _bigTextAlign == 'left',
                                          isDark: isDark,
                                          onTap: () => setState(() => _bigTextAlign = 'left'),
                                        ),
                                        const SizedBox(width: 6),
                                        _StyleIconChip(
                                          icon: Icons.format_align_center_rounded,
                                          active: _bigTextAlign == 'center',
                                          isDark: isDark,
                                          onTap: () => setState(() => _bigTextAlign = 'center'),
                                        ),
                                        const SizedBox(width: 6),
                                        _StyleIconChip(
                                          icon: Icons.format_align_right_rounded,
                                          active: _bigTextAlign == 'right',
                                          isDark: isDark,
                                          onTap: () => setState(() => _bigTextAlign = 'right'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Row(
                                  children: _bgSwatches.map((sw) {
                                    final isNormal = sw.hex.isEmpty;
                                    final selected = isNormal ? !_bigTextMode : (_bigTextMode && _selectedBgColor == sw.hex);
                                    return GestureDetector(
                                      onTap: () {
                                        setState(() {
                                          if (isNormal) {
                                            _bigTextMode = false;
                                            _selectedBgColor = '';
                                          } else {
                                            _bigTextMode = true;
                                            _selectedBgColor = sw.hex;
                                          }
                                        });
                                      },
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        margin: const EdgeInsets.only(right: 10),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          gradient: isNormal ? null : LinearGradient(colors: [sw.start, sw.end]),
                                          color: isNormal ? (isDark ? Colors.white12 : const Color(0xFFE2E8F0)) : null,
                                          border: Border.all(
                                            color: selected ? EnnvoColors.primaryBlue : Colors.transparent,
                                            width: 2.5,
                                          ),
                                        ),
                                        child: isNormal
                                            ? Center(
                                                child: Text('Aa', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
                                              )
                                            : null,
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
                                      ValueListenableBuilder<bool>(
                                        valueListenable: audio.isMuted,
                                        builder: (_, isMuted, __) => Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _MetaTagChip(
                                              icon: Icons.music_note_rounded,
                                              label: '$_songTitle · ${_songArtist ?? ''}',
                                              onTap: _songUrl != null && _songUrl!.isNotEmpty
                                                  ? () => audio.playUrl(_songUrl!, loop: true)
                                                  : null,
                                              onRemove: () {
                                                audio.stop();
                                                setState(() {
                                                  _songTitle = null;
                                                  _songArtist = null;
                                                  _songUrl = null;
                                                });
                                              },
                                            ),
                                            if (_songUrl != null && _songUrl!.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              GestureDetector(
                                                onTap: audio.toggleMute,
                                                child: Container(
                                                  width: 26,
                                                  height: 26,
                                                  decoration: BoxDecoration(
                                                    color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: Icon(
                                                    isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                                    size: 14,
                                                    color: EnnvoColors.primaryBlue,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    for (final f in _mentionedFriends)
                                      _MetaTagChip(
                                        icon: Icons.alternate_email_rounded,
                                        label: f.name,
                                        onRemove: () => setState(
                                          () => _mentionedFriends.removeWhere((x) => x.uid == f.uid),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),

                        if (hasMedia) ...[
                          const SizedBox(height: 14),
                          _buildMediaPreview(isDark),
                        ],

                        const SizedBox(height: 16),

                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(26),
                          ),
                          child: Column(
                            children: [
                              _MakerActionTile(
                                icon: Icons.photo_library_rounded,
                                iconColor: const Color(0xFF10B981),
                                title: _photos.isNotEmpty
                                    ? 'Add Photo/Video (${_photos.length}/6 photos)'
                                    : (_videoPath != null ? 'Video Attached' : 'Add Photo/Video'),
                                subtitle: 'Open Gallery directly for 4K photos or HD video',
                                fg: fg,
                                muted: muted,
                                onTap: _pickMediaFromGallery,
                              ),
                              _MakerActionTile(
                                icon: Icons.music_note_rounded,
                                iconColor: const Color(0xFFEC4899),
                                title: _songTitle == null ? 'Song' : 'Song: $_songTitle',
                                subtitle: 'Search, attach & play music with your post',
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
                                subtitle: 'Tag people from your friends list',
                                fg: fg,
                                muted: muted,
                                onTap: _openMentionFriendsSheet,
                              ),
                              _MakerActionTile(
                                icon: Icons.location_on_rounded,
                                iconColor: const Color(0xFFF59E0B),
                                title: _location == null ? 'Add Location' : _location!,
                                subtitle: 'Detect GPS location or pick city',
                                fg: fg,
                                muted: muted,
                                onTap: _openLocationSheet,
                              ),
                              _MakerActionTile(
                                icon: Icons.mood_rounded,
                                iconColor: const Color(0xFFF97316),
                                title: _feeling ?? 'Feeling',
                                subtitle: 'Share your current mood or activity',
                                fg: fg,
                                muted: muted,
                                onTap: _openFeelingSheet,
                              ),
                              _MakerActionTile(
                                icon: Icons.tune_rounded,
                                iconColor: const Color(0xFF64748B),
                                title: 'Advance Setting',
                                subtitle: 'Privacy ($_privacy), comments, reposts & like visibility',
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

class _StyleToggleChip extends StatelessWidget {
  final String label;
  final bool active;
  final bool isBold;
  final bool isItalic;
  final bool isDark;
  final VoidCallback onTap;

  const _StyleToggleChip({
    required this.label,
    required this.active,
    this.isBold = false,
    this.isItalic = false,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? EnnvoColors.primaryBlue
              : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: active ? Colors.white : (isDark ? Colors.white : EnnvoColors.lightTextPrimary),
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
            fontStyle: isItalic ? FontStyle.italic : FontStyle.normal,
          ),
        ),
      ),
    );
  }
}

class _StyleIconChip extends StatelessWidget {
  final IconData icon;
  final bool active;
  final bool isDark;
  final VoidCallback onTap;

  const _StyleIconChip({
    required this.icon,
    required this.active,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: active
              ? EnnvoColors.primaryBlue
              : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 16,
          color: active ? Colors.white : (isDark ? Colors.white : EnnvoColors.lightTextPrimary),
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
  final VoidCallback? onTap;
  final VoidCallback onRemove;

  const _MetaTagChip({
    required this.icon,
    required this.label,
    this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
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
      ),
    );
  }
}
