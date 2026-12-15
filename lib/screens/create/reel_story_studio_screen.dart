import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import '../../models/ennvo_user.dart';
import '../../services/feed_service.dart';
import '../../services/search_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';

class ReelStoryStudioScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final String initialMode; // 'Reel' | 'Story' | 'Video' | 'Photo'

  const ReelStoryStudioScreen({
    super.key,
    required this.currentUser,
    this.initialMode = 'Reel',
  });

  @override
  State<ReelStoryStudioScreen> createState() => _ReelStoryStudioScreenState();
}

class _StudioFilterPreset {
  final String name;
  final Color previewColor;
  final List<double>? matrix;

  const _StudioFilterPreset({
    required this.name,
    required this.previewColor,
    required this.matrix,
  });
}

class _ReelStoryStudioScreenState extends State<ReelStoryStudioScreen> with TickerProviderStateMixin {
  static const List<String> _modes = ['Photo', 'Video', 'Story', 'Reel'];
  static const List<double> _speeds = [0.5, 1.0, 2.0, 3.0];
  static const List<int> _timers = [0, 3, 10];
  static const List<String> _categories = ['Trending', 'Music', 'Comedy', 'Gaming', 'Tech', 'Lifestyle'];
  static const List<String> _quickHashtags = ['#ennvo', '#reels', '#viral', '#music', '#dhaka', '#vibes'];

  static const List<({String title, String artist})> _presetSongs = [
    (title: 'Original Audio', artist: 'You'),
    (title: 'Aesthetic Sunset Beats', artist: 'Lofi Chillvibes'),
    (title: 'Midnight Highway Drive', artist: 'Synthwave Dreams'),
    (title: 'Summer Breeze Acoustic', artist: 'Sunny Rhythms'),
    (title: 'Skyline Blue Echo', artist: 'Nova Wave'),
  ];

  static const List<_StudioFilterPreset> _filters = [
    _StudioFilterPreset(name: 'Original', previewColor: Color(0xFF94A3B8), matrix: null),
    _StudioFilterPreset(
      name: 'Sky Blue',
      previewColor: Color(0xFF38BDF8),
      matrix: [
        0.92, 0, 0, 0, 0,
        0, 1.02, 0, 0, 8,
        0, 0, 1.18, 0, 18,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Golden',
      previewColor: Color(0xFFF59E0B),
      matrix: [
        1.14, 0.04, 0, 0, 12,
        0, 1.05, 0, 0, 6,
        0, 0, 0.85, 0, 0,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Noir',
      previewColor: Color(0xFF334155),
      matrix: [
        0.33, 0.59, 0.08, 0, 0,
        0.33, 0.59, 0.08, 0, 0,
        0.33, 0.59, 0.08, 0, 0,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Neon',
      previewColor: Color(0xFFEC4899),
      matrix: [
        1.18, 0, 0.08, 0, 8,
        0, 0.94, 0.08, 0, 0,
        0.08, 0, 1.24, 0, 16,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Vintage',
      previewColor: Color(0xFFD97706),
      matrix: [
        1.06, 0.14, 0.06, 0, 10,
        0.06, 0.98, 0.04, 0, 6,
        0.02, 0.06, 0.78, 0, 8,
        0, 0, 0, 1, 0,
      ],
    ),
  ];

  final ImagePicker _picker = ImagePicker();
  final PageController _previewPageCtrl = PageController();
  final TextEditingController _titleCtrl = TextEditingController();

  // Stage 1 Camera & Studio controls
  CameraController? _cameraCtrl;
  List<CameraDescription> _cameras = const [];
  int _cameraIdx = 0;
  bool _cameraReady = false;
  String? _cameraError;
  FlashMode _flashMode = FlashMode.off;

  late String _mode;
  int _stage = 0; // 0: Camera / Preview Studio, 1: Upload & Publish Page
  double _speed = 1.0;
  int _timerSec = 0;
  int _countdownRemaining = 0;
  Timer? _countdownTimer;

  bool _gridEnabled = false;
  bool _mirrorFront = true;
  bool _highResolution = true;
  bool _showFiltersStrip = false;
  int _filterIdx = 0;

  bool _isRecording = false;
  Timer? _recordingTick;
  int _recordedSeconds = 0;
  late final AnimationController _recordRingCtrl;

  // Captured / Picked Media state
  final List<String> _photoDataUris = [];
  String? _videoPath;
  VideoPlayerController? _videoPreviewCtrl;
  bool _videoPreviewReady = false;
  bool _videoMuted = false;
  int _previewPageIdx = 0;

  // Media Editor overlays
  String _overlayText = '';
  Color _overlayTextColor = Colors.white;
  String _overlaySticker = '';
  double _brightness = 0.0;
  double _contrast = 1.0;

  // Stage 2 Publish metadata
  String _coverDataUri = '';
  String _songTitle = '';
  String _songArtist = '';
  String? _location;
  final List<EnnvoUser> _mentionedFriends = [];
  String _category = 'Trending';
  String _privacy = 'public';
  bool _allowComments = true;
  bool _allowReposts = true;
  bool _publishing = false;
  double _uploadProgress = 0.0;
  String? _error;

  bool get _hasMedia => _photoDataUris.isNotEmpty || (_videoPath != null && _videoPath!.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _mode = _modes.contains(widget.initialMode) ? widget.initialMode : 'Reel';
    _recordRingCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) {
          setState(() {
            _cameraReady = false;
            _cameraError = 'Camera unavailable on this device. Use Gallery below to import media.';
          });
        }
        return;
      }
      _cameras = cams;
      _cameraIdx = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
      if (_cameraIdx < 0) _cameraIdx = 0;
      await _startCameraAt(_cameraIdx);
    } catch (_) {
      if (mounted) {
        setState(() {
          _cameraReady = false;
          _cameraError = 'Allow camera permission or pick photos & videos from Gallery.';
        });
      }
    }
  }

  Future<void> _startCameraAt(int idx) async {
    if (_cameras.isEmpty) return;
    final prev = _cameraCtrl;
    _cameraCtrl = null;
    if (mounted) setState(() => _cameraReady = false);
    await prev?.dispose();

    final ctrl = CameraController(
      _cameras[idx],
      _highResolution ? ResolutionPreset.high : ResolutionPreset.medium,
      enableAudio: true,
    );
    try {
      await ctrl.initialize();
      await ctrl.setFlashMode(_flashMode);
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _cameraCtrl = ctrl;
        _cameraReady = true;
        _cameraError = null;
      });
    } catch (_) {
      await ctrl.dispose();
      if (mounted) {
        setState(() {
          _cameraReady = false;
          _cameraError = 'Camera permission denied. Tap Retry or choose from Gallery.';
        });
      }
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _recordingTick?.cancel();
    _recordRingCtrl.dispose();
    _previewPageCtrl.dispose();
    _titleCtrl.dispose();
    _cameraCtrl?.dispose();
    _videoPreviewCtrl?.dispose();
    super.dispose();
  }

  Future<void> _flipCamera() async {
    if (_cameras.length < 2) return;
    _cameraIdx = (_cameraIdx + 1) % _cameras.length;
    await _startCameraAt(_cameraIdx);
  }

  Future<void> _cycleFlash() async {
    final next = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.torch,
      _ => FlashMode.off,
    };
    setState(() => _flashMode = next);
    try {
      await _cameraCtrl?.setFlashMode(next);
    } catch (_) {}
  }

  void _cycleSpeed() {
    final idx = _speeds.indexOf(_speed);
    setState(() => _speed = _speeds[(idx + 1) % _speeds.length]);
  }

  void _cycleTimer() {
    final idx = _timers.indexOf(_timerSec);
    setState(() => _timerSec = _timers[(idx + 1) % _timers.length]);
  }

  Future<void> _loadVideoPreview(String path) async {
    await _videoPreviewCtrl?.dispose();
    final ctrl = VideoPlayerController.file(File(path));
    _videoPreviewCtrl = ctrl;
    setState(() => _videoPreviewReady = false);
    try {
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(_videoMuted ? 0 : 1);
      await ctrl.setPlaybackSpeed(_speed);
      await ctrl.play();
      if (mounted) setState(() => _videoPreviewReady = true);
    } catch (_) {}
  }

  Future<void> _triggerCaptureOrRecord() async {
    if (_isRecording) {
      await _stopVideoRecording();
      return;
    }

    if (_timerSec > 0 && _countdownRemaining == 0) {
      setState(() => _countdownRemaining = _timerSec);
      _countdownTimer?.cancel();
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (_countdownRemaining <= 1) {
          t.cancel();
          setState(() => _countdownRemaining = 0);
          _executeCaptureOrStartRecording();
        } else {
          setState(() => _countdownRemaining -= 1);
        }
      });
      return;
    }

    await _executeCaptureOrStartRecording();
  }

  Future<void> _executeCaptureOrStartRecording() async {
    final ctrl = _cameraCtrl;
    if (ctrl == null || !ctrl.value.isInitialized) {
      await _pickFromGallery();
      return;
    }

    if (_mode == 'Photo') {
      try {
        final shot = await ctrl.takePicture();
        final bytes = await shot.readAsBytes();
        if (bytes.isNotEmpty && mounted) {
          final uri = 'data:image/jpeg;base64,${base64Encode(bytes)}';
          setState(() {
            _videoPath = null;
            if (_photoDataUris.length < 5) _photoDataUris.add(uri);
            if (_coverDataUri.isEmpty) _coverDataUri = uri;
          });
        }
      } catch (_) {}
      return;
    }

    // Video / Reel / Story recording with rotating progress ring
    try {
      await ctrl.startVideoRecording();
      setState(() {
        _isRecording = true;
        _recordedSeconds = 0;
      });
      _recordRingCtrl.repeat();
      _recordingTick?.cancel();
      _recordingTick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordedSeconds += 1);
        if (_recordedSeconds >= 60) {
          _stopVideoRecording();
        }
      });
    } catch (_) {}
  }

  Future<void> _stopVideoRecording() async {
    _recordingTick?.cancel();
    _recordRingCtrl.stop();
    _recordRingCtrl.reset();
    final ctrl = _cameraCtrl;
    if (ctrl == null || !_isRecording) return;
    try {
      final file = await ctrl.stopVideoRecording();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _photoDataUris.clear();
        _videoPath = file.path;
      });
      await _loadVideoPreview(file.path);
    } catch (_) {
      if (mounted) setState(() => _isRecording = false);
    }
  }

  Future<void> _pickFromGallery() async {
    if (_mode == 'Photo') {
      await _pickGalleryPhotos();
      return;
    }
    if (_mode == 'Video') {
      await _pickGalleryVideo();
      return;
    }

    // Story or Reel: allow either multi-photo or video from device gallery
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF101624),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10)),
              ),
              const SizedBox(height: 14),
              const Text('Import from Device', style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                leading: const Icon(Icons.videocam_rounded, color: EnnvoColors.skyAccent),
                title: const Text('Pick Video', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Select a Reel/Story video from device', style: TextStyle(color: Colors.white60, fontSize: 12)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickGalleryVideo();
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                leading: const Icon(Icons.photo_library_rounded, color: Color(0xFF34D399)),
                title: const Text('Pick Photos (Multi-select)', style: TextStyle(color: Colors.white)),
                subtitle: const Text('Select one or swipeable multiple photos', style: TextStyle(color: Colors.white60, fontSize: 12)),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickGalleryPhotos();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickGalleryPhotos() async {
    try {
      final files = await _picker.pickMultiImage(
        maxWidth: 720,
        maxHeight: 1120,
        imageQuality: 60,
      );
      if (files.isEmpty) return;
      final picked = <String>[];
      for (final f in files.take(4)) {
        final bytes = await f.readAsBytes();
        if (bytes.isNotEmpty) {
          picked.add('data:image/jpeg;base64,${base64Encode(bytes)}');
        }
      }
      if (picked.isNotEmpty && mounted) {
        await _videoPreviewCtrl?.dispose();
        _videoPreviewCtrl = null;
        setState(() {
          _videoPath = null;
          _videoPreviewReady = false;
          _photoDataUris.addAll(picked);
          if (_coverDataUri.isEmpty) _coverDataUri = picked.first;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickGalleryVideo() async {
    try {
      final file = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 3),
      );
      if (file == null || !mounted) return;
      setState(() {
        _photoDataUris.clear();
        _videoPath = file.path;
      });
      await _loadVideoPreview(file.path);
    } catch (_) {}
  }

  Future<void> _pickCoverPhoto() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 720,
        maxHeight: 1280,
        imageQuality: 72,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      final cropped = await openEnnvoImageCropEditor(
        context,
        imageBytes: bytes,
        aspectRatio: 9 / 16,
        title: 'Crop Reel Cover',
      );
      if (cropped != null && mounted) {
        setState(() => _coverDataUri = cropped);
      }
    } catch (_) {}
  }

  Future<void> _openMediaEditorModal() async {
    final textCtrl = TextEditingController(text: _overlayText);
    const stickers = ['', '🔥', '💙', '✨', '🎧', '🚀', '🎬', '💯'];
    const textColors = [Colors.white, Color(0xFF38BDF8), Color(0xFFFACC15), Color(0xFFF43F5E), Colors.black];

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1320),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Media Studio Editor', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 14),
                  if (_photoDataUris.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        final uri = _photoDataUris[_previewPageIdx];
                        final comma = uri.indexOf(',');
                        if (comma == -1) return;
                        final bytes = base64Decode(uri.substring(comma + 1));
                        final edited = await openEnnvoImageCropEditor(
                          context,
                          imageBytes: bytes,
                          aspectRatio: 9 / 16,
                          title: 'Crop & Rotate Frame',
                        );
                        if (edited != null && mounted) {
                          setState(() => _photoDataUris[_previewPageIdx] = edited);
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.crop_rotate_rounded, size: 18),
                      label: const Text('Crop & Rotate Current Photo'),
                    ),
                  const SizedBox(height: 12),
                  const Text('Overlay Text', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: textCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    onChanged: (v) => setState(() => _overlayText = v),
                    decoration: InputDecoration(
                      hintText: 'Add text directly onto your reel/story...',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.08),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('Text Color:', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      const SizedBox(width: 10),
                      for (final c in textColors)
                        GestureDetector(
                          onTap: () {
                            setState(() => _overlayTextColor = c);
                            setSheetState(() {});
                          },
                          child: Container(
                            width: 24,
                            height: 24,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _overlayTextColor == c ? EnnvoColors.skyAccent : Colors.white24,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('Sticker Badge', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: stickers.map((s) {
                      final active = _overlaySticker == s;
                      return GestureDetector(
                        onTap: () {
                          setState(() => _overlaySticker = s);
                          setSheetState(() {});
                        },
                        child: Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: active ? EnnvoColors.primaryBlue.withValues(alpha: 0.35) : Colors.white10,
                            borderRadius: BorderRadius.circular(12),
                            border: active ? Border.all(color: EnnvoColors.skyAccent) : null,
                          ),
                          child: s.isEmpty
                              ? const Icon(Icons.block_rounded, color: Colors.white54, size: 16)
                              : Text(s, style: const TextStyle(fontSize: 19)),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('Light', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: _brightness,
                          min: -0.3,
                          max: 0.3,
                          activeColor: EnnvoColors.skyAccent,
                          onChanged: (v) {
                            setState(() => _brightness = v);
                            setSheetState(() {});
                          },
                        ),
                      ),
                      const Text('Contrast', style: TextStyle(color: Colors.white70, fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: _contrast,
                          min: 0.75,
                          max: 1.4,
                          activeColor: EnnvoColors.primaryBlue,
                          onChanged: (v) {
                            setState(() => _contrast = v);
                            setSheetState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_videoPath != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Mute Original Video Audio', style: TextStyle(color: Colors.white, fontSize: 14)),
                      value: _videoMuted,
                      activeColor: EnnvoColors.primaryBlue,
                      onChanged: (v) {
                        setState(() => _videoMuted = v);
                        _videoPreviewCtrl?.setVolume(v ? 0 : 1);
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

  Future<void> _openStudioSettingsSheet() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0E1320),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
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
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Camera & Studio Settings', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Composition Grid Overlay', style: TextStyle(color: Colors.white, fontSize: 14)),
                  value: _gridEnabled,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) {
                    setState(() => _gridEnabled = v);
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('High Resolution Capture (HD)', style: TextStyle(color: Colors.white, fontSize: 14)),
                  value: _highResolution,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) {
                    setState(() => _highResolution = v);
                    setSheetState(() {});
                    _startCameraAt(_cameraIdx);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mirror Front Camera', style: TextStyle(color: Colors.white, fontSize: 14)),
                  value: _mirrorFront,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) {
                    setState(() => _mirrorFront = v);
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow Comments', style: TextStyle(color: Colors.white, fontSize: 14)),
                  value: _allowComments,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) {
                    setState(() => _allowComments = v);
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow Reposts', style: TextStyle(color: Colors.white, fontSize: 14)),
                  value: _allowReposts,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) {
                    setState(() => _allowReposts = v);
                    setSheetState(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSongSheet() async {
    final customCtrl = TextEditingController(text: _songTitle);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1320),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.65,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 14, 8),
                child: Row(
                  children: [
                    const Icon(Icons.music_note_rounded, color: EnnvoColors.skyAccent),
                    const SizedBox(width: 8),
                    const Text('Add Sound / Song', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    if (_songTitle.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _songTitle = '';
                            _songArtist = '';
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
                        controller: customCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Type custom song title...',
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: Colors.white10,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () {
                        setState(() {
                          _songTitle = customCtrl.text.trim();
                          _songArtist = widget.currentUser.name;
                        });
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
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  itemCount: _presetSongs.length,
                  itemBuilder: (_, idx) {
                    final s = _presetSongs[idx];
                    return ListTile(
                      leading: const Icon(Icons.audiotrack_rounded, color: EnnvoColors.skyAccent),
                      title: Text(s.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500)),
                      subtitle: Text(s.artist, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                      trailing: _songTitle == s.title
                          ? const Icon(Icons.check_circle_rounded, color: EnnvoColors.skyAccent)
                          : null,
                      onTap: () {
                        setState(() {
                          _songTitle = s.title;
                          _songArtist = s.artist == 'You' ? widget.currentUser.name : s.artist;
                        });
                        Navigator.of(ctx).pop();
                      },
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
    final locCtrl = TextEditingController(text: _location ?? '');
    var detecting = false;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1320),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Location', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: locCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Enter city or place...',
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: Colors.white10,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: detecting
                          ? null
                          : () async {
                              setSheetState(() => detecting = true);
                              try {
                                var perm = await Geolocator.checkPermission();
                                if (perm == LocationPermission.denied) {
                                  perm = await Geolocator.requestPermission();
                                }
                                if (perm != LocationPermission.denied && perm != LocationPermission.deniedForever) {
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
                                    final map = jsonDecode(res.body) as Map<String, dynamic>;
                                    locCtrl.text = formatReverseGeocodedLocation(
                                      villageOrArea: map['locality']?.toString(),
                                      districtOrCity: (map['city'] ?? map['principalSubdivision'])?.toString(),
                                      country: map['countryName']?.toString(),
                                    );
                                  }
                                }
                              } catch (_) {}
                              if (ctx.mounted) setSheetState(() => detecting = false);
                            },
                      icon: detecting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: EnnvoColors.skyAccent),
                            )
                          : const Icon(Icons.my_location_rounded, color: EnnvoColors.skyAccent),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        final v = locCtrl.text.trim();
                        setState(() => _location = v.isEmpty ? null : v);
                        Navigator.of(ctx).pop();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openMentionsSheet() async {
    final users = await SearchService.instance.fetchUsersDirectory(limitCount: 50);
    if (!mounted) return;
    final candidates = users.where((u) => u.uid != widget.currentUser.uid).toList();
    var q = '';
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1320),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final filtered = filterUsersByQuery(candidates, q);
          return SafeArea(
            top: false,
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.65,
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        const Text('Mention Friends', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Done', style: TextStyle(color: EnnvoColors.skyAccent)),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: TextField(
                      onChanged: (v) => setSheetState(() => q = v),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Search friends...',
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: Colors.white10,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                        isDense: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, idx) {
                        final f = filtered[idx];
                        final selected = _mentionedFriends.any((x) => x.uid == f.uid);
                        return ListTile(
                          leading: EnnvoAvatar(imageUrl: f.avatar, fallbackName: f.name, radius: 18),
                          title: Text(f.name, style: const TextStyle(color: Colors.white)),
                          subtitle: Text('@${f.username}', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                          trailing: Icon(
                            selected ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                            color: selected ? EnnvoColors.skyAccent : Colors.white54,
                          ),
                          onTap: () {
                            setState(() {
                              if (selected) {
                                _mentionedFriends.removeWhere((x) => x.uid == f.uid);
                              } else {
                                _mentionedFriends.add(f);
                              }
                            });
                            setSheetState(() {});
                          },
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

  Future<void> _publishStudioContent() async {
    if (_publishing) return;
    setState(() {
      _publishing = true;
      _uploadProgress = 0.25;
      _error = null;
    });

    try {
      await Future.delayed(const Duration(milliseconds: 120));
      if (mounted) setState(() => _uploadProgress = 0.6);

      final cleanTitle = _titleCtrl.text.trim();
      final mentionList = _mentionedFriends.map((u) => '@${u.username}').toList();

      if (_mode == 'Story') {
        await FeedService.instance.createStory(
          user: widget.currentUser,
          text: cleanTitle.isNotEmpty ? cleanTitle : _overlayText,
          mediaUrl: _photoDataUris.isNotEmpty
              ? _photoDataUris.first
              : (_coverDataUri.isNotEmpty ? _coverDataUri : (_videoPath ?? '')),
          songTitle: _songTitle.isNotEmpty ? _songTitle : null,
          location: _location,
          mentions: mentionList,
        );
      } else {
        final mediaList = <String>[
          if (_videoPath != null && _videoPath!.isNotEmpty) _videoPath!,
          ..._photoDataUris,
        ];
        final postType = _mode == 'Photo' && _videoPath == null ? 'post' : 'reel';
        final fallbackText = cleanTitle.isNotEmpty
            ? cleanTitle
            : (_overlayText.isNotEmpty ? _overlayText : '#ennvo #reels');

        await FeedService.instance.createPost(
          user: widget.currentUser,
          text: fallbackText,
          type: postType,
          mediaUrls: mediaList,
          thumbnailUrl: _coverDataUri.isNotEmpty
              ? _coverDataUri
              : (_photoDataUris.isNotEmpty ? _photoDataUris.first : null),
          category: _category,
          privacy: _privacy,
          songTitle: _songTitle.isNotEmpty ? _songTitle : null,
          songArtist: _songArtist.isNotEmpty ? _songArtist : widget.currentUser.name,
          location: _location,
          mentions: mentionList,
          allowComments: _allowComments,
        );
      }

      if (mounted) {
        setState(() => _uploadProgress = 1.0);
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_mode == 'Story' ? 'Story shared!' : '$_mode published to Ennvo!'),
            behavior: SnackBarBehavior.floating,
          ),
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

  List<double>? _activeColorMatrix() {
    final preset = _filters[_filterIdx].matrix;
    if (preset == null && _brightness == 0.0 && _contrast == 1.0) return null;
    if (preset != null && _brightness == 0.0 && _contrast == 1.0) return preset;
    final c = _contrast;
    final b = (_brightness * 255.0) + (1.0 - c) * 128.0;
    return [
      c, 0, 0, 0, b,
      0, c, 0, 0, b,
      0, 0, c, 0, b,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: true),
      child: _stage == 1 ? _buildUploadStage() : _buildStudioStage(),
    );
  }

  Widget _buildStudioStage() {
    final activeMatrix = _activeColorMatrix();
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Top Large Rounded Camera / Media Preview Box
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Camera OR Selected Media Preview
                      if (_hasMedia)
                        _buildCapturedPreview(activeMatrix)
                      else if (_cameraReady && _cameraCtrl != null)
                        _buildLiveCameraSurface(activeMatrix)
                      else
                        Container(
                          color: const Color(0xFF0E1420),
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.videocam_outlined, color: EnnvoColors.skyAccent, size: 52),
                              const SizedBox(height: 12),
                              Text(
                                _cameraError ?? 'Initializing Camera...',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70, fontSize: 13.5),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 10,
                                children: [
                                  OutlinedButton(
                                    onPressed: _initCamera,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(color: Colors.white24),
                                      shape: const StadiumBorder(),
                                    ),
                                    child: const Text('Retry Camera'),
                                  ),
                                  ElevatedButton.icon(
                                    onPressed: _pickFromGallery,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: EnnvoColors.primaryBlue,
                                      foregroundColor: Colors.white,
                                      shape: const StadiumBorder(),
                                    ),
                                    icon: const Icon(Icons.photo_library_rounded, size: 17),
                                    label: const Text('Open Gallery'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                      // Optional 3x3 Composition Grid
                      if (_gridEnabled && !_hasMedia)
                        IgnorePointer(
                          child: CustomPaint(painter: _GridLinesPainter()),
                        ),

                      // Live Overlay Text / Sticker preview
                      if (_overlayText.trim().isNotEmpty || _overlaySticker.isNotEmpty)
                        IgnorePointer(
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_overlaySticker.isNotEmpty)
                                  Text(_overlaySticker, style: const TextStyle(fontSize: 44)),
                                if (_overlayText.trim().isNotEmpty)
                                  Container(
                                    margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      _overlayText,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: _overlayTextColor,
                                        fontSize: 19,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),

                      // Countdown Overlay (3s / 10s)
                      if (_countdownRemaining > 0)
                        Container(
                          color: Colors.black45,
                          alignment: Alignment.center,
                          child: Text(
                            '$_countdownRemaining',
                            style: const TextStyle(color: Colors.white, fontSize: 72, fontWeight: FontWeight.w700),
                          ),
                        ),

                      // Top Controls inside Rounded Box: Close (left), Add Song (top-center), Next (right if media ready)
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 12,
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () => Navigator.of(context).pop(false),
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.48),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                              ),
                            ),
                            const Spacer(),
                            GestureDetector(
                              onTap: _openSongSheet,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.52),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.music_note_rounded, color: EnnvoColors.skyAccent, size: 16),
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 140),
                                      child: Text(
                                        _songTitle.isEmpty ? 'Add Song' : _songTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (_hasMedia)
                              ElevatedButton(
                                onPressed: () => setState(() => _stage = 1),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: EnnvoColors.primaryBlue,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  shape: const StadiumBorder(),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Next', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                    SizedBox(width: 4),
                                    Icon(Icons.arrow_forward_rounded, size: 15),
                                  ],
                                ),
                              )
                            else
                              const SizedBox(width: 38),
                          ],
                        ),
                      ),

                      // Recording duration badge
                      if (_isRecording)
                        Positioned(
                          top: 58,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              decoration: BoxDecoration(
                                color: EnnvoColors.danger.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'REC 00:${_recordedSeconds.toString().padLeft(2, '0')}',
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ),

                      // Right Vertical Studio Rail inside rounded box
                      if (!_hasMedia)
                        Positioned(
                          right: 10,
                          top: 76,
                          child: Column(
                            children: [
                              _StudioRailBtn(
                                icon: Icons.flip_camera_ios_rounded,
                                label: 'Flip',
                                onTap: _flipCamera,
                              ),
                              const SizedBox(height: 12),
                              _StudioRailBtn(
                                icon: _flashMode == FlashMode.off
                                    ? Icons.flash_off_rounded
                                    : (_flashMode == FlashMode.torch ? Icons.flash_on_rounded : Icons.flash_auto_rounded),
                                label: 'Flash',
                                active: _flashMode != FlashMode.off,
                                onTap: _cycleFlash,
                              ),
                              const SizedBox(height: 12),
                              _StudioRailBtn(
                                icon: Icons.speed_rounded,
                                label: '${_speed}x',
                                active: _speed != 1.0,
                                onTap: _cycleSpeed,
                              ),
                              const SizedBox(height: 12),
                              _StudioRailBtn(
                                icon: Icons.timer_outlined,
                                label: _timerSec == 0 ? 'Timer' : '${_timerSec}s',
                                active: _timerSec > 0,
                                onTap: _cycleTimer,
                              ),
                              const SizedBox(height: 12),
                              _StudioRailBtn(
                                icon: Icons.settings_outlined,
                                label: 'Settings',
                                onTap: _openStudioSettingsSheet,
                              ),
                            ],
                          ),
                        )
                      else ...[
                        // Left Edit + Retake floating buttons when media is loaded
                        Positioned(
                          left: 12,
                          bottom: 14,
                          child: Row(
                            children: [
                              ElevatedButton.icon(
                                onPressed: _openMediaEditorModal,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.black.withValues(alpha: 0.65),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                ),
                                icon: const Icon(Icons.auto_fix_high_rounded, size: 17, color: EnnvoColors.skyAccent),
                                label: const Text('Edit', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                onPressed: () {
                                  _videoPreviewCtrl?.dispose();
                                  _videoPreviewCtrl = null;
                                  setState(() {
                                    _photoDataUris.clear();
                                    _videoPath = null;
                                    _videoPreviewReady = false;
                                    _overlayText = '';
                                    _overlaySticker = '';
                                  });
                                },
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black.withValues(alpha: 0.65),
                                ),
                                icon: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // Expandable Filters Strip
            if (_showFiltersStrip)
              SizedBox(
                height: 66,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  scrollDirection: Axis.horizontal,
                  itemCount: _filters.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, idx) {
                    final f = _filters[idx];
                    final selected = _filterIdx == idx;
                    return GestureDetector(
                      onTap: () => setState(() => _filterIdx = idx),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: selected ? EnnvoColors.primaryBlue : Colors.white10,
                          borderRadius: BorderRadius.circular(16),
                          border: selected ? Border.all(color: EnnvoColors.skyAccent) : null,
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(radius: 9, backgroundColor: f.previewColor),
                            const SizedBox(width: 7),
                            Text(f.name, style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

            // Small Text Mode Selector (Photo | Video | Story | Reel)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: _modes.map((m) {
                  final active = _mode == m;
                  return GestureDetector(
                    onTap: _isRecording ? null : () => setState(() => _mode = m),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            m,
                            style: TextStyle(
                              color: active ? Colors.white : Colors.white54,
                              fontSize: 13,
                              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                          const SizedBox(height: 3),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            width: active ? 16 : 0,
                            height: 2.2,
                            decoration: BoxDecoration(
                              color: EnnvoColors.skyAccent,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            // Bottom Studio Action Dock: Gallery (left), Record/Capture with Rotating Ring (center), Filters (right)
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 6, 26, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GestureDetector(
                    onTap: _isRecording ? null : _pickFromGallery,
                    behavior: HitTestBehavior.opaque,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Icon(Icons.photo_library_rounded, color: Colors.white, size: 22),
                        ),
                        const SizedBox(height: 4),
                        const Text('Gallery', style: TextStyle(color: Colors.white70, fontSize: 11)),
                      ],
                    ),
                  ),

                  // Center Capture / Record Circle with Animated Rotating Progress Ring
                  GestureDetector(
                    onTap: _triggerCaptureOrRecord,
                    child: SizedBox(
                      width: 82,
                      height: 82,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (_isRecording)
                            AnimatedBuilder(
                              animation: _recordRingCtrl,
                              builder: (_, __) => Transform.rotate(
                                angle: _recordRingCtrl.value * 2 * math.pi,
                                child: CustomPaint(
                                  size: const Size.square(80),
                                  painter: _RotatingRecordRingPainter(),
                                ),
                              ),
                            )
                          else
                            Container(
                              width: 78,
                              height: 78,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 3.5),
                              ),
                            ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: _isRecording ? 34 : 62,
                            height: _isRecording ? 34 : 62,
                            decoration: BoxDecoration(
                              color: _mode == 'Photo'
                                  ? Colors.white
                                  : (_isRecording ? EnnvoColors.danger : EnnvoColors.primaryBlue),
                              borderRadius: BorderRadius.circular(_isRecording ? 10 : 999),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  GestureDetector(
                    onTap: () => setState(() => _showFiltersStrip = !_showFiltersStrip),
                    behavior: HitTestBehavior.opaque,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: _showFiltersStrip
                                ? EnnvoColors.primaryBlue.withValues(alpha: 0.35)
                                : Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _showFiltersStrip ? EnnvoColors.skyAccent : Colors.white24,
                            ),
                          ),
                          child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 22),
                        ),
                        const SizedBox(height: 4),
                        const Text('Filters', style: TextStyle(color: Colors.white70, fontSize: 11)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveCameraSurface(List<double>? matrix) {
    Widget preview = CameraPreview(_cameraCtrl!);
    if (matrix != null) {
      preview = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: preview);
    }
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: _cameraCtrl!.value.previewSize?.height ?? 720,
        height: _cameraCtrl!.value.previewSize?.width ?? 1280,
        child: preview,
      ),
    );
  }

  Widget _buildCapturedPreview(List<double>? matrix) {
    if (_videoPath != null && _videoPreviewCtrl != null && _videoPreviewReady) {
      Widget video = FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: _videoPreviewCtrl!.value.size.width > 0 ? _videoPreviewCtrl!.value.size.width : 720,
          height: _videoPreviewCtrl!.value.size.height > 0 ? _videoPreviewCtrl!.value.size.height : 1280,
          child: VideoPlayer(_videoPreviewCtrl!),
        ),
      );
      if (matrix != null) {
        video = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: video);
      }
      return GestureDetector(
        onTap: () {
          if (_videoPreviewCtrl!.value.isPlaying) {
            _videoPreviewCtrl!.pause();
          } else {
            _videoPreviewCtrl!.play();
          }
          setState(() {});
        },
        child: video,
      );
    }

    if (_photoDataUris.isNotEmpty) {
      return Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _previewPageCtrl,
            itemCount: _photoDataUris.length,
            onPageChanged: (i) => setState(() => _previewPageIdx = i),
            itemBuilder: (_, idx) {
              Widget img = EnnvoMediaImage(source: _photoDataUris[idx], fit: BoxFit.cover);
              if (matrix != null) {
                img = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: img);
              }
              return img;
            },
          ),
          if (_photoDataUris.length > 1)
            Positioned(
              bottom: 62,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(_photoDataUris.length, (i) {
                        final active = i == _previewPageIdx;
                        return Container(
                          width: active ? 16 : 6,
                          height: 6,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: active ? Colors.white : Colors.white38,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        );
                      }),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    return const Center(child: CircularProgressIndicator(color: EnnvoColors.skyAccent));
  }

  Widget _buildUploadStage() {
    final coverSource = _coverDataUri.isNotEmpty
        ? _coverDataUri
        : (_photoDataUris.isNotEmpty ? _photoDataUris.first : '');

    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0F1A),
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          onPressed: () => setState(() => _stage = 0),
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        ),
        title: Text(
          _mode == 'Story' ? 'Share Story' : 'Publish $_mode',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton(
              onPressed: _publishing ? null : _publishStudioContent,
              style: ElevatedButton.styleFrom(
                backgroundColor: EnnvoColors.primaryBlue,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              child: _publishing
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Share', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_publishing)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('Uploading to Ennvo...', style: TextStyle(color: EnnvoColors.skyAccent, fontSize: 12)),
                        const Spacer(),
                        Text('${(_uploadProgress * 100).round()}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: _uploadProgress,
                        minHeight: 4,
                        backgroundColor: Colors.white12,
                        color: EnnvoColors.primaryBlue,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: EnnvoColors.danger.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 13)),
                      ),

                    // Cover + Title & #Hashtags row
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: _pickCoverPhoto,
                          child: Container(
                            width: 96,
                            height: 134,
                            decoration: BoxDecoration(
                              color: Colors.white10,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: Colors.white24),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (coverSource.isNotEmpty)
                                  EnnvoMediaImage(source: coverSource, fit: BoxFit.cover)
                                else
                                  const Center(
                                    child: Icon(Icons.movie_creation_outlined, color: EnnvoColors.skyAccent, size: 30),
                                  ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 5),
                                    color: Colors.black.withValues(alpha: 0.65),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'Edit Cover',
                                      style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: TextField(
                              controller: _titleCtrl,
                              maxLines: 5,
                              minLines: 4,
                              style: const TextStyle(color: Colors.white, fontSize: 14.5),
                              decoration: const InputDecoration(
                                hintText: 'Write a catchy title and #hashtags...',
                                hintStyle: TextStyle(color: Colors.white38, fontSize: 14),
                                border: InputBorder.none,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _quickHashtags.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final tag = _quickHashtags[idx];
                          return GestureDetector(
                            onTap: () {
                              final cur = _titleCtrl.text.trim();
                              if (!cur.contains(tag)) {
                                _titleCtrl.text = cur.isEmpty ? tag : '$cur $tag';
                                _titleCtrl.selection = TextSelection.fromPosition(
                                  TextPosition(offset: _titleCtrl.text.length),
                                );
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: EnnvoColors.primaryBlue.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(tag, style: const TextStyle(color: EnnvoColors.skyAccent, fontSize: 12)),
                            ),
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 18),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.music_note_rounded, color: EnnvoColors.skyAccent),
                            title: const Text('Song / Audio', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                            subtitle: Text(
                              _songTitle.isEmpty ? 'Original audio' : _songTitle,
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            onTap: _openSongSheet,
                          ),
                          const Divider(height: 1, color: Colors.white12),
                          ListTile(
                            leading: const Icon(Icons.location_on_rounded, color: Color(0xFFF59E0B)),
                            title: const Text('Location', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                            subtitle: Text(
                              _location ?? 'Add city or area',
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            onTap: _openLocationSheet,
                          ),
                          const Divider(height: 1, color: Colors.white12),
                          ListTile(
                            leading: const Icon(Icons.alternate_email_rounded, color: Color(0xFF34D399)),
                            title: const Text('Mention Friends', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                            subtitle: Text(
                              _mentionedFriends.isEmpty
                                  ? 'Tag friends in this $_mode'
                                  : _mentionedFriends.map((u) => '@${u.username}').join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            onTap: _openMentionsSheet,
                          ),
                          const Divider(height: 1, color: Colors.white12),
                          ListTile(
                            leading: const Icon(Icons.tune_rounded, color: Colors.white70),
                            title: const Text('Advanced Studio Settings', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                            subtitle: Text(
                              'Privacy: $_privacy · Comments ${_allowComments ? 'On' : 'Off'}',
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            onTap: _openStudioSettingsSheet,
                          ),
                        ],
                      ),
                    ),

                    if (_mode != 'Story') ...[
                      const SizedBox(height: 18),
                      const Text('Category', style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _categories.map((cat) {
                          final active = _category == cat;
                          return GestureDetector(
                            onTap: () => setState(() => _category = cat),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: active ? EnnvoColors.primaryBlue : Colors.white10,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(cat, style: TextStyle(color: Colors.white, fontSize: 12.5)),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 18),
                      const Text('Who can watch', style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final p in [('public', 'Everyone'), ('friends', 'Friends'), ('private', 'Only Me')])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: GestureDetector(
                                  onTap: () => setState(() => _privacy = p.$1),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: _privacy == p.$1 ? EnnvoColors.primaryBlue : Colors.white10,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      p.$2,
                                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioRailBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _StudioRailBtn({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: active ? EnnvoColors.primaryBlue.withValues(alpha: 0.72) : Colors.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
            ),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w500,
              shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
            ),
          ),
        ],
      ),
    );
  }
}

class _RotatingRecordRingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [
          EnnvoColors.skyAccent,
          EnnvoColors.primaryBlue,
          Color(0xFFEF4444),
          Color(0xFFFACC15),
          EnnvoColors.skyAccent,
        ],
      ).createShader(rect);
    canvas.drawArc(rect.deflate(3), 0, math.pi * 1.72, false, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GridLinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.25)
      ..strokeWidth = 0.9;
    canvas.drawLine(Offset(size.width / 3, 0), Offset(size.width / 3, size.height), p);
    canvas.drawLine(Offset(size.width * 2 / 3, 0), Offset(size.width * 2 / 3, size.height), p);
    canvas.drawLine(Offset(0, size.height / 3), Offset(size.width, size.height / 3), p);
    canvas.drawLine(Offset(0, size.height * 2 / 3), Offset(size.width, size.height * 2 / 3), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
