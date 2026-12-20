import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:camera/camera.dart';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../models/ennvo_user.dart';
import '../../services/audio_playback_service.dart';
import '../../services/device_media_saver.dart';
import '../../services/drafts_and_songs_service.dart';
import '../../services/feed_service.dart';
import '../../services/media_upload_service.dart';
import '../../services/song_lab_service.dart';
import '../../services/upload_progress_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../widgets/ennvo_image_crop_editor.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/ennvo_pickers.dart';

class ReelStoryStudioScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final String initialMode; // 'Reel' | 'Story' | 'Video' | 'Photo'
  final String? initialSongTitle;
  final String? initialSongArtist;
  final String? initialSongUrl;
  final EnnvoDraftItem? initialDraft;

  const ReelStoryStudioScreen({
    super.key,
    required this.currentUser,
    this.initialMode = 'Reel',
    this.initialSongTitle,
    this.initialSongArtist,
    this.initialSongUrl,
    this.initialDraft,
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

class _ReelStoryStudioScreenState extends State<ReelStoryStudioScreen> {
  static const List<double> _speeds = [0.5, 1.0, 2.0, 3.0];
  static const List<int> _timers = [0, 3, 10];
  static const int _maxDurationSec = 60;
  static const List<String> _categories = [
    'Trending',
    'Music',
    'Comedy',
    'Gaming',
    'Tech',
    'Lifestyle',
  ];
  static const List<String> _quickHashtags = [
    '#ennvo',
    '#reels',
    '#viral',
    '#music',
    '#dhaka',
    '#vibes',
  ];
  static const List<({String hex, Color start, Color end})> _textStoryGradients = [
    (hex: '#2563EB', start: Color(0xFF2563EB), end: Color(0xFF38BDF8)),
    (hex: '#7C3AED', start: Color(0xFF7C3AED), end: Color(0xFFEC4899)),
    (hex: '#059669', start: Color(0xFF059669), end: Color(0xFF0EA5E9)),
    (hex: '#EA580C', start: Color(0xFFEA580C), end: Color(0xFFF43F5E)),
    (hex: '#0F172A', start: Color(0xFF0F172A), end: Color(0xFF1E3A8A)),
  ];

  static const List<_StudioFilterPreset> _filters = [
    _StudioFilterPreset(
      name: 'Original',
      previewColor: Color(0xFF94A3B8),
      matrix: null,
    ),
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
    _StudioFilterPreset(
      name: 'Cinema',
      previewColor: Color(0xFF0E7490),
      matrix: [
        1.08, 0.02, -0.06, 0, 2,
        -0.02, 1.04, 0.04, 0, 4,
        -0.06, 0.08, 1.12, 0, 10,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Rose',
      previewColor: Color(0xFFF472B6),
      matrix: [
        1.14, 0.06, 0.02, 0, 12,
        0.02, 0.96, 0.02, 0, 0,
        0.06, 0.02, 1.06, 0, 8,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Emerald',
      previewColor: Color(0xFF10B981),
      matrix: [
        0.9, 0.02, 0, 0, 0,
        0, 1.14, 0.04, 0, 8,
        0, 0.06, 1.04, 0, 4,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Moody',
      previewColor: Color(0xFF475569),
      matrix: [
        0.92, 0.04, 0.04, 0, -14,
        0.02, 0.92, 0.04, 0, -12,
        0.04, 0.06, 0.98, 0, -6,
        0, 0, 0, 1, 0,
      ],
    ),
    _StudioFilterPreset(
      name: 'Vivid',
      previewColor: Color(0xFF6366F1),
      matrix: [
        1.22, -0.05, -0.05, 0, 4,
        -0.05, 1.22, -0.05, 0, 4,
        -0.05, -0.05, 1.26, 0, 6,
        0, 0, 0, 1, 0,
      ],
    ),
  ];

  final ImagePicker _picker = ImagePicker();
  final PageController _previewPageCtrl = PageController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _textStoryCtrl = TextEditingController();

  CameraController? _cameraCtrl;
  List<CameraDescription> _cameras = const [];
  int _cameraIdx = 0;
  bool _cameraReady = false;
  bool _showRetryCamera = false;
  String? _cameraError;
  Timer? _cameraRetryTimer;
  FlashMode _flashMode = FlashMode.off;

  // Target & Stage
  late String _targetKind; // 'Reel' | 'Story'
  late String _captureFormat; // 'video' | 'photo' | 'text'
  int _stage = 0; // 0: Capture / Text Story, 1: Preview & Edit Studio, 2: Upload & Publish

  double _speed = 1.0;
  int _timerSec = 0;
  int _countdownRemaining = 0;
  Timer? _countdownTimer;

  bool _gridEnabled = false;
  bool _mirrorFront = true;
  bool _highResolution = true;
  bool _showFiltersStrip = false;
  bool _hideCameraRail = false;
  int _filterIdx = 0;

  bool _isRecording = false;
  Timer? _recordStopwatch;
  int _elapsedRecordMs = 0;

  // Media
  final List<String> _photoDataUris = [];
  String? _videoPath;
  VideoPlayerController? _videoPreviewCtrl;
  bool _videoPreviewReady = false;
  bool _videoMuted = false;
  int _previewPageIdx = 0;

  // Text Story
  String _textStoryBgHex = '#2563EB';

  // Studio Overlays & CapCut Trim State
  String _overlayText = '';
  Color _overlayTextColor = Colors.white;
  String _overlaySticker = '';
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _trimStart = 0.0;
  double _trimEnd = 1.0;
  bool _savingToDevice = false;

  // Upload & Publish Metadata
  String _coverDataUri = '';
  String _songTitle = '';
  String _songArtist = '';
  String _songUrl = '';
  String? _location;
  final List<EnnvoUser> _mentionedFriends = [];
  List<String> _draftMentionHandles = [];
  String _category = 'Trending';
  String _privacy = 'public';
  bool _allowComments = true;
  bool _allowReposts = true;
  bool _allowRemix = true;
  bool _hideLikeCount = false;
  bool _showMoreOptions = false;
  bool _publishing = false;
  double _uploadProgress = 0.0;
  String? _error;

  bool get _hasMedia =>
      _photoDataUris.isNotEmpty || (_videoPath != null && _videoPath!.isNotEmpty);

  int get _recordedSeconds => (_elapsedRecordMs / 1000).floor();

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft;
    if (draft != null) {
      _targetKind = draft.kind == 'story' ? 'Story' : 'Reel';
      _captureFormat = draft.mediaMode == 'text'
          ? 'text'
          : (draft.mediaMode == 'photo' ? 'photo' : 'video');
      _titleCtrl.text = draft.title;
      _textStoryCtrl.text = draft.mediaMode == 'text' ? draft.title : '';
      _photoDataUris.addAll(draft.photoDataUris);
      _videoPath = draft.videoPath;
      _coverDataUri = draft.coverDataUri;
      if (draft.bgColor.isNotEmpty) _textStoryBgHex = draft.bgColor;
      _songTitle = draft.songTitle;
      _songArtist = draft.songArtist;
      _songUrl = draft.songUrl;
      _location = draft.location;
      _draftMentionHandles = List<String>.from(draft.mentions);
      _category = draft.category;
      _privacy = draft.privacy;
      _allowComments = draft.allowComments;
      _allowReposts = draft.allowReposts;
      _allowRemix = draft.allowRemix;
      _hideLikeCount = draft.hideLikeCount;

      if (_videoPath != null && _videoPath!.isNotEmpty) {
        _stage = 2;
        unawaited(_loadVideoPreview(_videoPath!));
      } else if (_photoDataUris.isNotEmpty) {
        _stage = 2;
      } else if (_captureFormat == 'text') {
        _stage = 0;
      }
    } else {
      _targetKind = widget.initialMode == 'Story' ? 'Story' : 'Reel';
      _captureFormat = widget.initialMode == 'Photo' ? 'photo' : 'video';
      _songTitle = widget.initialSongTitle?.trim() ?? '';
      _songArtist = widget.initialSongArtist?.trim() ?? '';
      _songUrl = widget.initialSongUrl?.trim() ?? '';
    }

    if (_songUrl.isNotEmpty) {
      unawaited(
        EnnvoAudioPlaybackService.instance.playUrl(_songUrl, loop: true, toggleIfSame: false),
      );
    }

    _initCamera();
  }

  Future<void> _initCamera() async {
    _cameraRetryTimer?.cancel();
    if (mounted) {
      setState(() {
        _showRetryCamera = false;
        _cameraError = null;
      });
    }
    _cameraRetryTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_cameraReady) {
        setState(() => _showRetryCamera = true);
      }
    });

    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) {
          setState(() {
            _cameraReady = false;
            _showRetryCamera = true;
            _cameraError = 'Camera unavailable on this device. Use Gallery to import media.';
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
          _showRetryCamera = true;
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

    CameraController ctrl = CameraController(
      _cameras[idx],
      _highResolution ? ResolutionPreset.veryHigh : ResolutionPreset.high,
      enableAudio: true,
    );
    try {
      await ctrl.initialize();
      await ctrl.setFlashMode(_flashMode);
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      _cameraRetryTimer?.cancel();
      setState(() {
        _cameraCtrl = ctrl;
        _cameraReady = true;
        _showRetryCamera = false;
        _cameraError = null;
      });
    } catch (_) {
      await ctrl.dispose();
      if (_highResolution) {
        final fallback = CameraController(
          _cameras[idx],
          ResolutionPreset.high,
          enableAudio: true,
        );
        try {
          await fallback.initialize();
          await fallback.setFlashMode(_flashMode);
          if (!mounted) {
            await fallback.dispose();
            return;
          }
          _cameraRetryTimer?.cancel();
          setState(() {
            _cameraCtrl = fallback;
            _cameraReady = true;
            _showRetryCamera = false;
            _cameraError = null;
          });
          return;
        } catch (_) {
          await fallback.dispose();
        }
      }
      if (mounted) {
        setState(() {
          _cameraReady = false;
          _showRetryCamera = true;
          _cameraError = 'Camera permission denied. Tap Retry Camera or open Gallery.';
        });
      }
    }
  }

  @override
  void dispose() {
    _cameraRetryTimer?.cancel();
    _countdownTimer?.cancel();
    _recordStopwatch?.cancel();
    _previewPageCtrl.dispose();
    _titleCtrl.dispose();
    _textStoryCtrl.dispose();
    _cameraCtrl?.dispose();
    _videoPreviewCtrl?.dispose();
    EnnvoAudioPlaybackService.instance.stop();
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

  void _onVideoPreviewTick() {
    final ctrl = _videoPreviewCtrl;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final totalMs = ctrl.value.duration.inMilliseconds;
    if (totalMs <= 0) return;
    if (_trimStart > 0.01 || _trimEnd < 0.99) {
      final startMs = (_trimStart * totalMs).round();
      final endMs = (_trimEnd * totalMs).round();
      final posMs = ctrl.value.position.inMilliseconds;
      if (posMs >= endMs && endMs > startMs + 150) {
        ctrl.seekTo(Duration(milliseconds: startMs));
      } else if (posMs < startMs - 250) {
        ctrl.seekTo(Duration(milliseconds: startMs));
      }
    }
  }

  Future<void> _loadVideoPreview(String path) async {
    _videoPreviewCtrl?.removeListener(_onVideoPreviewTick);
    await _videoPreviewCtrl?.dispose();
    final ctrl = VideoPlayerController.file(File(path));
    _videoPreviewCtrl = ctrl;
    if (mounted) {
      setState(() {
        _videoPreviewReady = false;
        _trimStart = 0.0;
        _trimEnd = 1.0;
      });
    }
    try {
      await ctrl.initialize();
      ctrl.addListener(_onVideoPreviewTick);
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

    if (_captureFormat == 'photo') {
      try {
        final shot = await ctrl.takePicture();
        final bytes = await shot.readAsBytes();
        if (bytes.isNotEmpty && mounted) {
          final uri = encodeImageDataUri(bytes, filename: shot.name);
          setState(() {
            _videoPath = null;
            if (_photoDataUris.length < 5) _photoDataUris.add(uri);
            if (_coverDataUri.isEmpty) _coverDataUri = uri;
            _previewPageIdx = _photoDataUris.length - 1;
            _stage = 1; // Dedicated Preview & Edit stage
          });
        }
      } catch (_) {}
      return;
    }

    try {
      await ctrl.startVideoRecording();
      if (!mounted) return;
      setState(() {
        _isRecording = true;
        _elapsedRecordMs = 0;
      });
      _recordStopwatch?.cancel();
      _recordStopwatch = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!mounted) return;
        setState(() => _elapsedRecordMs += 50);
        if (_elapsedRecordMs >= _maxDurationSec * 1000) {
          _stopVideoRecording();
        }
      });
    } catch (_) {}
  }

  Future<void> _stopVideoRecording() async {
    _recordStopwatch?.cancel();
    final ctrl = _cameraCtrl;
    if (ctrl == null || !_isRecording) return;
    try {
      final file = await ctrl.stopVideoRecording();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _photoDataUris.clear();
        _videoPath = file.path;
        _stage = 1; // Advance straight into dedicated Preview & Edit stage
      });
      await _loadVideoPreview(file.path);
    } catch (_) {
      if (mounted) setState(() => _isRecording = false);
    }
  }

  /// Sleek bottom-up Gallery sheet allowing Photos (4K), Video, or Multi-Media without System FileManager.
  Future<void> _pickFromGallery() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          gradient: ennvoSheetGradient(true),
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
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Choose from Gallery',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => Navigator.of(ctx).pop('video'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          decoration: BoxDecoration(
                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: const Column(
                            children: [
                              Icon(Icons.videocam_rounded, color: EnnvoColors.skyAccent, size: 30),
                              SizedBox(height: 8),
                              Text('Video', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                              SizedBox(height: 2),
                              Text('Reel or story clip', style: TextStyle(color: Colors.white60, fontSize: 11.5)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => Navigator.of(ctx).pop('photo'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: const Column(
                            children: [
                              Icon(Icons.photo_library_rounded, color: Color(0xFF34D399), size: 30),
                              SizedBox(height: 8),
                              Text('Photos (4K)', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                              SizedBox(height: 2),
                              Text('Up to 5 photos', style: TextStyle(color: Colors.white60, fontSize: 11.5)),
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
      if (choice == 'video') {
        final vFile = await _picker.pickVideo(source: ImageSource.gallery);
        if (vFile == null || !mounted) return;
        setState(() {
          _photoDataUris.clear();
          _captureFormat = 'video';
          _videoPath = vFile.path;
          _stage = 1;
        });
        await _loadVideoPreview(vFile.path);
        return;
      }

      final remaining = (5 - _photoDataUris.length).clamp(1, 5);
      final picked = await _picker.pickMultiImage(limit: remaining, imageQuality: 100);
      if (picked.isEmpty || !mounted) return;

      final added = <String>[];
      for (final f in picked.take(remaining)) {
        final bytes = await f.readAsBytes();
        if (bytes.isNotEmpty) {
          added.add(encodeImageDataUri(bytes, filename: f.name));
        }
      }
      if (added.isNotEmpty && mounted) {
        _videoPreviewCtrl?.removeListener(_onVideoPreviewTick);
        await _videoPreviewCtrl?.dispose();
        _videoPreviewCtrl = null;
        setState(() {
          _videoPath = null;
          _videoPreviewReady = false;
          _captureFormat = 'photo';
          _photoDataUris.addAll(added);
          if (_coverDataUri.isEmpty) _coverDataUri = added.first;
          _stage = 1;
        });
      }
    } catch (_) {
      try {
        final single = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 100);
        if (single == null || !mounted) return;
        final bytes = await single.readAsBytes();
        if (bytes.isNotEmpty && mounted) {
          final uri = encodeImageDataUri(bytes, filename: single.name);
          _videoPreviewCtrl?.removeListener(_onVideoPreviewTick);
          await _videoPreviewCtrl?.dispose();
          _videoPreviewCtrl = null;
          setState(() {
            _videoPath = null;
            _videoPreviewReady = false;
            _captureFormat = 'photo';
            _photoDataUris.add(uri);
            if (_coverDataUri.isEmpty) _coverDataUri = uri;
            _stage = 1;
          });
        }
      } catch (_) {}
    }
  }

  Future<void> _saveStageMediaToDevice() async {
    if (_savingToDevice) return;
    final hasVideo = _videoPath != null && _videoPath!.isNotEmpty;
    final source = hasVideo
        ? _videoPath!
        : (_photoDataUris.isNotEmpty
            ? _photoDataUris[_previewPageIdx.clamp(0, _photoDataUris.length - 1)]
            : '');
    if (source.isEmpty) return;
    setState(() => _savingToDevice = true);
    final result = await DeviceMediaSaver.saveMediaToDevice(
      source: source,
      isVideo: hasVideo,
      filenamePrefix: _targetKind == 'Story' ? 'ennvo_story' : 'ennvo_reel',
    );
    if (!mounted) return;
    setState(() => _savingToDevice = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _cropCurrentPhoto() async {
    if (_photoDataUris.isEmpty) return;
    final idx = _previewPageIdx.clamp(0, _photoDataUris.length - 1);
    final uri = _photoDataUris[idx];
    final comma = uri.indexOf(',');
    if (comma == -1) return;
    try {
      final bytes = base64Decode(uri.substring(comma + 1));
      final edited = await openEnnvoImageCropEditor(
        context,
        imageBytes: bytes,
        aspectRatio: 9 / 16,
        title: 'Crop & Rotate Photo ${idx + 1}',
      );
      if (edited != null && mounted) {
        setState(() {
          _photoDataUris[idx] = edited;
          if (idx == 0) _coverDataUri = edited;
        });
      }
    } catch (_) {}
  }

  Future<void> _pickCoverPhoto() async {
    try {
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
        aspectRatio: 9 / 16,
        title: 'Crop Reel Cover',
      );
      if (cropped != null && mounted) {
        setState(() => _coverDataUri = cropped);
      }
    } catch (_) {}
  }

  Future<void> _openSongSheet() async {
    final chosen = await showEnnvoSongPicker(
      context,
      currentUserId: widget.currentUser.uid,
      initialSelectedTitle: _songTitle.isNotEmpty ? _songTitle : null,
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
        unawaited(
          EnnvoAudioPlaybackService.instance.playUrl(url, loop: true, toggleIfSame: false),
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

  Future<void> _openMentionsSheet() async {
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
        _draftMentionHandles = [];
      });
    }
  }

  Future<void> _openFullStudioEditor({String initialTab = ''}) async {
    final res = await Navigator.of(context).push<_StudioEditorResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _StudioFullEditorPage(
          currentUserId: widget.currentUser.uid,
          targetKind: _targetKind,
          videoController: _videoPreviewCtrl,
          videoReady: _videoPreviewReady,
          photoDataUris: List<String>.from(_photoDataUris),
          previewPageIndex: _previewPageIdx,
          trimStart: _trimStart,
          trimEnd: _trimEnd,
          speed: _speed,
          filterIdx: _filterIdx,
          brightness: _brightness,
          contrast: _contrast,
          overlayText: _overlayText,
          overlayTextColor: _overlayTextColor,
          overlaySticker: _overlaySticker,
          songTitle: _songTitle,
          songArtist: _songArtist,
          songUrl: _songUrl,
          filters: _filters,
          speeds: _speeds,
          initialTool: initialTab,
        ),
      ),
    );
    if (res == null || !mounted) return;
    setState(() {
      _trimStart = res.trimStart;
      _trimEnd = res.trimEnd;
      _speed = res.speed;
      _filterIdx = res.filterIdx;
      _brightness = res.brightness;
      _contrast = res.contrast;
      _overlayText = res.overlayText;
      _overlayTextColor = res.overlayTextColor;
      _overlaySticker = res.overlaySticker;
      _songTitle = res.songTitle;
      _songArtist = res.songArtist;
      _songUrl = res.songUrl;
      if (res.photoDataUris.isNotEmpty) {
        _photoDataUris
          ..clear()
          ..addAll(res.photoDataUris);
        _coverDataUri = _photoDataUris.first;
      }
    });
    _videoPreviewCtrl?.setPlaybackSpeed(_speed);
  }

  Future<void> _openStudioSettingsSheet() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          decoration: BoxDecoration(
            gradient: ennvoSheetGradient(true),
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
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Studio Settings',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                  ),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<String> _allMentionHandles() {
    final handles = <String>{
      ..._draftMentionHandles,
      ..._mentionedFriends.map((u) => '@${u.username}'),
    };
    return handles.toList();
  }

  Future<void> _saveToDrafts({bool popAfter = true}) async {
    final draftTitle = _captureFormat == 'text'
        ? _textStoryCtrl.text.trim()
        : (_titleCtrl.text.trim().isNotEmpty
            ? _titleCtrl.text.trim()
            : (_overlayText.trim().isNotEmpty ? _overlayText.trim() : '$_targetKind Draft'));
    final draft = EnnvoDraftItem(
      id: widget.initialDraft?.id ??
          'draft-${DateTime.now().millisecondsSinceEpoch}',
      kind: _targetKind == 'Story' ? 'story' : 'reel',
      mediaMode: _captureFormat,
      title: draftTitle,
      photoDataUris: List<String>.from(_photoDataUris),
      videoPath: _videoPath,
      coverDataUri: _coverDataUri,
      bgColor: _textStoryBgHex,
      songTitle: _songTitle,
      songArtist: _songArtist,
      songUrl: _songUrl,
      location: _location,
      mentions: _allMentionHandles(),
      category: _category,
      privacy: _privacy,
      allowComments: _allowComments,
      allowReposts: _allowReposts,
      allowRemix: _allowRemix,
      hideLikeCount: _hideLikeCount,
      updatedAt: DateTime.now(),
    );
    await DraftsService.instance.saveDraft(draft);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Saved to Drafts on your Profile'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    if (popAfter) {
      Navigator.of(context).pop(true);
    }
  }

  static Future<String> _uploadSourceStatic(
    String src,
    String prefix,
    String name, {
    void Function(double progress)? onProgress,
  }) async {
    final trimmed = src.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      onProgress?.call(1.0);
      return trimmed;
    }
    final comma = trimmed.indexOf(',');
    if (comma != -1 && trimmed.startsWith('data:image')) {
      final bytes = base64Decode(trimmed.substring(comma + 1));
      return EnnvoMediaUploadService.instance.uploadFileBytes(
        bytes: bytes,
        filename: name,
        pathPrefix: prefix,
        onProgress: onProgress,
      );
    }
    return EnnvoMediaUploadService.instance.uploadFilePath(
      filePath: trimmed,
      filename: name,
      pathPrefix: prefix,
      onProgress: onProgress,
    );
  }

  Future<void> _publishStudioContent() async {
    if (_publishing) return;

    if (_captureFormat == 'text' && _targetKind == 'Story') {
      final cleanText = _textStoryCtrl.text.trim();
      if (cleanText.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Write something on your Text Story first'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      setState(() => _publishing = true);
      final uploadId = 'story_${DateTime.now().millisecondsSinceEpoch}';
      UploadProgressService.instance.enqueue(
        id: uploadId,
        kind: 'story',
        label: 'Sharing Text Story...',
        initialProgress: 0.35,
      );
      final snapUser = widget.currentUser;
      final snapBgHex = _textStoryBgHex;
      final snapSongTitle = _songTitle;
      final snapSongUrl = _songUrl;
      final snapLocation = _location;
      final snapMentions = _allMentionHandles();
      final snapDraftId = widget.initialDraft?.id;

      unawaited(EnnvoAudioPlaybackService.instance.stop());
      Navigator.of(context).pop(true);

      unawaited(() async {
        try {
          await FeedService.instance.createStory(
            user: snapUser,
            text: cleanText,
            bgColor: snapBgHex,
            songTitle: snapSongTitle.isNotEmpty ? snapSongTitle : null,
            songUrl: snapSongUrl.isNotEmpty ? snapSongUrl : null,
            location: snapLocation,
            mentions: snapMentions,
          );
          if (snapDraftId != null) {
            await DraftsService.instance.deleteDraft(snapDraftId);
          }
          UploadProgressService.instance.complete(uploadId, label: 'Story shared!');
        } catch (e) {
          UploadProgressService.instance.fail(
            uploadId,
            e.toString().replaceFirst('Exception: ', ''),
            onRetry: () {
              unawaited(() async {
                try {
                  await FeedService.instance.createStory(
                    user: snapUser,
                    text: cleanText,
                    bgColor: snapBgHex,
                    songTitle: snapSongTitle.isNotEmpty ? snapSongTitle : null,
                    songUrl: snapSongUrl.isNotEmpty ? snapSongUrl : null,
                    location: snapLocation,
                    mentions: snapMentions,
                  );
                  UploadProgressService.instance.complete(uploadId, label: 'Story shared!');
                } catch (err) {
                  UploadProgressService.instance.fail(
                    uploadId,
                    err.toString().replaceFirst('Exception: ', ''),
                  );
                }
              }());
            },
          );
        }
      }());
      return;
    }

    setState(() {
      _publishing = true;
      _error = null;
    });

    final snapUser = widget.currentUser;
    final snapTargetKind = _targetKind;
    final snapTitle = _titleCtrl.text.trim();
    final snapOverlayText = _overlayText;
    final snapPhotos = List<String>.from(_photoDataUris);
    final snapVideoPath = _videoPath;
    final snapCoverDataUri = _coverDataUri;
    final snapBgHex = _textStoryBgHex;
    final snapSongTitle = _songTitle;
    final snapSongArtist = _songArtist;
    final snapSongUrl = _songUrl;
    final snapLocation = _location;
    final snapMentions = _allMentionHandles();
    final snapCategory = _category;
    final snapPrivacy = _privacy;
    final snapAllowComments = _allowComments;
    final snapAllowReposts = _allowReposts;
    final snapAllowRemix = _allowRemix;
    final snapHideLikeCount = _hideLikeCount;
    final snapDraftId = widget.initialDraft?.id;

    final uploadId = '${snapTargetKind.toLowerCase()}_${DateTime.now().millisecondsSinceEpoch}';
    UploadProgressService.instance.enqueue(
      id: uploadId,
      kind: snapTargetKind == 'Story' ? 'story' : 'reel',
      label: snapTargetKind == 'Story' ? 'Sharing Story...' : 'Uploading Reel...',
      initialProgress: 0.15,
    );

    unawaited(EnnvoAudioPlaybackService.instance.stop());
    Navigator.of(context).pop(true);

    unawaited(
      _executeBackgroundStudioUpload(
        uploadId: uploadId,
        user: snapUser,
        targetKind: snapTargetKind,
        cleanTitle: snapTitle,
        overlayText: snapOverlayText,
        photoDataUris: snapPhotos,
        videoPath: snapVideoPath,
        coverDataUri: snapCoverDataUri,
        bgHex: snapBgHex,
        songTitle: snapSongTitle,
        songArtist: snapSongArtist,
        songUrl: snapSongUrl,
        location: snapLocation,
        mentions: snapMentions,
        category: snapCategory,
        privacy: snapPrivacy,
        allowComments: snapAllowComments,
        allowReposts: snapAllowReposts,
        allowRemix: snapAllowRemix,
        hideLikeCount: snapHideLikeCount,
        draftId: snapDraftId,
      ),
    );
  }

  static Future<String?> _autoGenerateVideoCoverUrlStatic(
    String videoPath, {
    required String prefix,
  }) async {
    final cleanPath = videoPath.trim();
    if (cleanPath.isEmpty) return null;
    final tmpThumb = File(
      '${Directory.systemTemp.path}/ennvo_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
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
        filename: 'auto_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
        pathPrefix: prefix,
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

  static Future<void> _executeBackgroundStudioUpload({
    required String uploadId,
    required EnnvoUser user,
    required String targetKind,
    required String cleanTitle,
    required String overlayText,
    required List<String> photoDataUris,
    required String? videoPath,
    required String coverDataUri,
    required String bgHex,
    required String songTitle,
    required String songArtist,
    required String songUrl,
    required String? location,
    required List<String> mentions,
    required String category,
    required String privacy,
    required bool allowComments,
    required bool allowReposts,
    required bool allowRemix,
    required bool hideLikeCount,
    required String? draftId,
  }) async {
    try {
      if (targetKind == 'Story') {
        String uploadedMedia = '';
        String mediaType = 'text';
        String? storyThumb;
        final stamp = DateTime.now().millisecondsSinceEpoch;
        if (photoDataUris.isNotEmpty) {
          uploadedMedia = await _uploadSourceStatic(
            photoDataUris.first,
            'stories/photos',
            'story_$stamp.jpg',
            onProgress: (p) => UploadProgressService.instance.updateProgress(
              uploadId,
              0.12 + (p * 0.76),
              label: 'Uploading Story...',
            ),
          );
          mediaType = 'image';
        } else if (videoPath != null && videoPath.isNotEmpty) {
          mediaType = 'video';
          final coverFuture = coverDataUri.isNotEmpty
              ? _uploadSourceStatic(
                  coverDataUri,
                  'stories/covers',
                  'story_cover_$stamp.jpg',
                ).then<String?>((v) => v.isEmpty ? null : v)
              : _autoGenerateVideoCoverUrlStatic(
                  videoPath,
                  prefix: 'stories/covers',
                );
          final videoFuture = EnnvoMediaUploadService.instance.uploadFilePath(
            filePath: videoPath,
            filename: 'story_video_$stamp.mp4',
            pathPrefix: 'stories/videos',
            onProgress: (p) => UploadProgressService.instance.updateProgress(
              uploadId,
              0.12 + (p * 0.76),
              label: 'Uploading Story video...',
            ),
          );
          final results = await Future.wait<dynamic>([videoFuture, coverFuture]);
          uploadedMedia = results[0] as String;
          storyThumb = results[1] as String?;
        } else if (coverDataUri.isNotEmpty) {
          uploadedMedia = await _uploadSourceStatic(
            coverDataUri,
            'stories/covers',
            'story_cover_$stamp.jpg',
            onProgress: (p) => UploadProgressService.instance.updateProgress(
              uploadId,
              0.12 + (p * 0.76),
              label: 'Uploading Story...',
            ),
          );
          mediaType = 'image';
        }
        UploadProgressService.instance.updateProgress(uploadId, 0.9, label: 'Finishing Story...');

        final createdStoryId = await FeedService.instance.createStory(
          user: user,
          text: cleanTitle.isNotEmpty ? cleanTitle : overlayText,
          mediaUrl: uploadedMedia,
          mediaType: mediaType,
          thumbnailUrl: storyThumb,
          bgColor: bgHex,
          songTitle: songTitle.isNotEmpty ? songTitle : null,
          songArtist: songArtist.isNotEmpty ? songArtist : user.name,
          songUrl: songUrl.isNotEmpty ? songUrl : null,
          location: location,
          mentions: mentions,
          allowRemix: allowRemix,
        );
        if (mediaType == 'video' && uploadedMedia.isNotEmpty) {
          unawaited(
            SongLabService.instance.autoPublishSongFromMedia(
              author: user,
              audioOrVideoUrl: songUrl.isNotEmpty ? songUrl : uploadedMedia,
              sourcePostId: createdStoryId ?? '',
              sourcePostType: 'story',
              songTitle: songTitle,
              songArtist: songArtist,
              coverUrl: storyThumb,
              allowRemix: allowRemix,
            ),
          );
        }
      } else {
        final uploadedMedia = <String>[];
        String? uploadedThumb;
        final stamp = DateTime.now().millisecondsSinceEpoch;
        final hasVideo = videoPath != null && videoPath.isNotEmpty;

        Future<String?>? coverFuture;
        if (coverDataUri.isNotEmpty) {
          coverFuture = _uploadSourceStatic(
            coverDataUri,
            'reels/covers',
            'reel_cover_$stamp.jpg',
          ).then<String?>((v) => v.isEmpty ? null : v);
        } else if (hasVideo) {
          coverFuture = _autoGenerateVideoCoverUrlStatic(
            videoPath,
            prefix: 'reels/covers',
          );
        }

        final videoFuture = hasVideo
            ? EnnvoMediaUploadService.instance.uploadFilePath(
                filePath: videoPath,
                filename: 'reel_video_$stamp.mp4',
                pathPrefix: 'reels/videos',
                onProgress: (p) => UploadProgressService.instance.updateProgress(
                  uploadId,
                  0.12 + (p * 0.74),
                  label: 'Uploading Reel video...',
                ),
              )
            : null;

        final photoProgress = List<double>.filled(photoDataUris.length, 0.0);
        final photoFutures = <Future<String>>[
          for (int i = 0; i < photoDataUris.length; i++)
            _uploadSourceStatic(
              photoDataUris[i],
              'reels/photos',
              'reel_photo_${stamp}_$i.jpg',
              onProgress: (p) {
                photoProgress[i] = p;
                final avg = photoProgress.fold<double>(0.0, (a, b) => a + b) /
                    photoDataUris.length;
                UploadProgressService.instance.updateProgress(
                  uploadId,
                  0.12 + (avg * 0.74),
                  label: 'Uploading Reel photos...',
                );
              },
            ),
        ];

        final waitList = await Future.wait<dynamic>([
          if (videoFuture != null) videoFuture else Future<String?>.value(null),
          if (coverFuture != null) coverFuture else Future<String?>.value(null),
          Future.wait<String>(photoFutures),
        ]);

        final vUrl = waitList[0] as String?;
        if (vUrl != null && vUrl.isNotEmpty) {
          uploadedMedia.add(vUrl);
        }
        uploadedThumb = waitList[1] as String?;
        final pUrls = waitList[2] as List<String>;
        uploadedMedia.addAll(pUrls.where((u) => u.isNotEmpty));

        if ((uploadedThumb == null || uploadedThumb.isEmpty) &&
            uploadedMedia.isNotEmpty &&
            !uploadedMedia.first.toLowerCase().contains('.mp4')) {
          uploadedThumb = uploadedMedia.first;
        }

        UploadProgressService.instance.updateProgress(uploadId, 0.92, label: 'Publishing Reel...');
        final fallbackText = cleanTitle.isNotEmpty
            ? cleanTitle
            : (overlayText.isNotEmpty ? overlayText : '#ennvo #reels');
        final resolvedCategory = autoCategorizeContent(
          text: fallbackText,
          songTitle: songTitle,
          currentCategory: category,
        );

        final createdReelId = await FeedService.instance.createPost(
          user: user,
          text: fallbackText,
          type: 'reel',
          mediaUrls: uploadedMedia,
          thumbnailUrl: uploadedThumb,
          category: resolvedCategory,
          privacy: privacy,
          songTitle: songTitle.isNotEmpty ? songTitle : null,
          songArtist: songArtist.isNotEmpty ? songArtist : user.name,
          songUrl: songUrl.isNotEmpty ? songUrl : null,
          location: location,
          mentions: mentions,
          allowComments: allowComments,
          allowReposts: allowReposts,
          allowRemix: allowRemix,
          hideLikeCount: hideLikeCount,
        );
        final mediaAudioUrl = songUrl.isNotEmpty ? songUrl : (vUrl ?? '');
        if (mediaAudioUrl.isNotEmpty) {
          unawaited(
            SongLabService.instance.autoPublishSongFromMedia(
              author: user,
              audioOrVideoUrl: mediaAudioUrl,
              sourcePostId: createdReelId ?? '',
              sourcePostType: 'reel',
              songTitle: songTitle,
              songArtist: songArtist,
              coverUrl: uploadedThumb,
              allowRemix: allowRemix,
            ),
          );
        }
      }

      if (draftId != null) {
        await DraftsService.instance.deleteDraft(draftId);
      }

      UploadProgressService.instance.complete(
        uploadId,
        label: targetKind == 'Story' ? 'Story shared!' : 'Reel published!',
      );
    } catch (e) {
      UploadProgressService.instance.fail(
        uploadId,
        e.toString().replaceFirst('Exception: ', ''),
        onRetry: () {
          unawaited(
            _executeBackgroundStudioUpload(
              uploadId: uploadId,
              user: user,
              targetKind: targetKind,
              cleanTitle: cleanTitle,
              overlayText: overlayText,
              photoDataUris: photoDataUris,
              videoPath: videoPath,
              coverDataUri: coverDataUri,
              bgHex: bgHex,
              songTitle: songTitle,
              songArtist: songArtist,
              songUrl: songUrl,
              location: location,
              mentions: mentions,
              category: category,
              privacy: privacy,
              allowComments: allowComments,
              allowReposts: allowReposts,
              allowRemix: allowRemix,
              hideLikeCount: hideLikeCount,
              draftId: draftId,
            ),
          );
        },
      );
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
      child: switch (_stage) {
        1 => _buildPreviewEditStage(),
        2 => _buildUploadStage(),
        _ => _buildCaptureStage(),
      },
    );
  }

  /// Stage 0: Camera Capture (Video default / Photo toggle) OR Text Story mode under Story.
  Widget _buildCaptureStage() {
    final activeMatrix = _activeColorMatrix();
    final isTextStory = _targetKind == 'Story' && _captureFormat == 'text';
    final textPalette = _textStoryGradients.firstWhere(
      (g) => g.hex == _textStoryBgHex,
      orElse: () => _textStoryGradients.first,
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: AspectRatio(
                    aspectRatio: 9 / 14.2,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                      if (isTextStory)
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [textPalette.start, textPalette.end],
                            ),
                          ),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: TextField(
                            controller: _textStoryCtrl,
                            textAlign: TextAlign.center,
                            maxLines: 6,
                            minLines: 2,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w600,
                              height: 1.32,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Type a Story...',
                              hintStyle: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 26,
                                fontWeight: FontWeight.w500,
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        )
                      else if (_cameraReady && _cameraCtrl != null)
                        _buildLiveCameraSurface(activeMatrix)
                      else
                        Container(
                          color: const Color(0xFF0E1420),
                          padding: const EdgeInsets.all(24),
                          child: _showRetryCamera || _cameraError != null
                              ? Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.videocam_outlined,
                                      color: EnnvoColors.skyAccent,
                                      size: 48,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      _cameraError ?? 'Camera is taking longer than expected.',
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
                                          label: const Text('Gallery'),
                                        ),
                                      ],
                                    ),
                                  ],
                                )
                              : const Center(
                                  child: SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white38,
                                    ),
                                  ),
                                ),
                        ),

                      if (_gridEnabled && !isTextStory)
                        IgnorePointer(child: CustomPaint(painter: _GridLinesPainter())),

                      if (_countdownRemaining > 0)
                        Container(
                          color: Colors.black45,
                          alignment: Alignment.center,
                          child: Text(
                            '$_countdownRemaining',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 72,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),

                      // Top bar: Close, Add Song, Text Story toggle (when Story) or Video/Photo chip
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
                                    const Icon(
                                      Icons.music_note_rounded,
                                      color: EnnvoColors.skyAccent,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 140),
                                      child: Text(
                                        _songTitle.isEmpty ? 'Add Song' : _songTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (_songUrl.isNotEmpty)
                              ValueListenableBuilder<bool>(
                                valueListenable: EnnvoAudioPlaybackService.instance.isMuted,
                                builder: (_, isMuted, __) => GestureDetector(
                                  onTap: EnnvoAudioPlaybackService.instance.toggleMute,
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.52),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                                    ),
                                    child: Icon(
                                      isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              )
                            else
                              const SizedBox(width: 38),
                          ],
                        ),
                      ),

                      // Right Camera Controls (frameless clean icons + hide/unhide toggle)
                      if (!isTextStory)
                        Positioned(
                          right: 12,
                          top: 72,
                          child: Column(
                            children: [
                              GestureDetector(
                                onTap: () => setState(() => _hideCameraRail = !_hideCameraRail),
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Icon(
                                    _hideCameraRail
                                        ? Icons.keyboard_arrow_down_rounded
                                        : Icons.keyboard_arrow_up_rounded,
                                    color: Colors.white,
                                    size: 24,
                                    shadows: const [Shadow(color: Colors.black87, blurRadius: 8)],
                                  ),
                                ),
                              ),
                              if (!_hideCameraRail) ...[
                                _StudioRailBtn(
                                  icon: Icons.flip_camera_ios_rounded,
                                  label: 'Flip',
                                  onTap: _flipCamera,
                                ),
                                const SizedBox(height: 14),
                                _StudioRailBtn(
                                  icon: _flashMode == FlashMode.off
                                      ? Icons.flash_off_rounded
                                      : (_flashMode == FlashMode.torch
                                          ? Icons.flash_on_rounded
                                          : Icons.flash_auto_rounded),
                                  label: 'Flash',
                                  active: _flashMode != FlashMode.off,
                                  onTap: _cycleFlash,
                                ),
                                const SizedBox(height: 14),
                                _StudioRailBtn(
                                  icon: Icons.speed_rounded,
                                  label: '${_speed}x',
                                  active: _speed != 1.0,
                                  onTap: _cycleSpeed,
                                ),
                                const SizedBox(height: 14),
                                _StudioRailBtn(
                                  icon: Icons.timer_outlined,
                                  label: _timerSec == 0 ? 'Timer' : '${_timerSec}s',
                                  active: _timerSec > 0,
                                  onTap: _cycleTimer,
                                ),
                                const SizedBox(height: 14),
                                _StudioRailBtn(
                                  icon: Icons.tune_rounded,
                                  label: 'More',
                                  onTap: _openStudioSettingsSheet,
                                ),
                              ],
                            ],
                          ),
                        ),

                      // Color Swatches at bottom of Text Story canvas
                      if (isTextStory)
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 16,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: _textStoryGradients.map((g) {
                              final selected = g.hex == _textStoryBgHex;
                              return GestureDetector(
                                onTap: () => setState(() => _textStoryBgHex = g.hex),
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  margin: const EdgeInsets.symmetric(horizontal: 6),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(colors: [g.start, g.end]),
                                    border: Border.all(
                                      color: selected ? Colors.white : Colors.white30,
                                      width: selected ? 2.8 : 1.4,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        )
                      else
                        // Video (Default) / Photo toggle chip inside bottom-center of viewfinder
                        Positioned(
                          bottom: 14,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.52),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final fmt in [('video', 'Video'), ('photo', 'Photo')])
                                    GestureDetector(
                                      onTap: _isRecording
                                          ? null
                                          : () => setState(() => _captureFormat = fmt.$1),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _captureFormat == fmt.$1
                                              ? EnnvoColors.primaryBlue
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          fmt.$2,
                                          style: TextStyle(
                                            color: _captureFormat == fmt.$1
                                                ? Colors.white
                                                : Colors.white70,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      // Right Vertical Draggable Circular Filter Rail
                      if (_showFiltersStrip && !isTextStory)
                        Positioned(
                          right: 12,
                          bottom: 70,
                          child: _VerticalDraggableFilterRail(
                            filters: _filters,
                            selectedIndex: _filterIdx,
                            onChanged: (idx) => setState(() => _filterIdx = idx),
                          ),
                        ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Bottom Mode Switcher: Story | Reel + Bottom Story Text Toggle (Aa Text / Camera)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final kind in ['Story', 'Reel'])
                    GestureDetector(
                      onTap: _isRecording
                          ? null
                          : () => setState(() {
                                _targetKind = kind;
                                if (kind == 'Reel' && _captureFormat == 'text') {
                                  _captureFormat = 'video';
                                }
                              }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              kind,
                              style: TextStyle(
                                color: _targetKind == kind ? Colors.white : Colors.white54,
                                fontSize: 14,
                                fontWeight: _targetKind == kind ? FontWeight.w600 : FontWeight.w400,
                              ),
                            ),
                            const SizedBox(height: 3),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              width: _targetKind == kind ? 20 : 0,
                              height: 2.5,
                              decoration: BoxDecoration(
                                color: EnnvoColors.skyAccent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_targetKind == 'Story') ...[
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: _isRecording
                          ? null
                          : () => setState(() {
                                _captureFormat = _captureFormat == 'text' ? 'video' : 'text';
                              }),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                        decoration: BoxDecoration(
                          color: isTextStory
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                        ),
                        child: Text(
                          isTextStory ? 'Camera' : 'Aa Text',
                          style: TextStyle(
                            color: isTextStory ? Colors.black : Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Bottom Dock: either sleek frosted Text Story Save Draft + Share Story OR Camera Gallery / Shutter / Filters
            if (isTextStory)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: _publishing ? null : () => _saveToDrafts(),
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.26)),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.bookmark_add_outlined, size: 18, color: Colors.white),
                              SizedBox(width: 6),
                              Text(
                                'Save Draft',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _publishing ? null : _publishStudioContent,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: EnnvoColors.primaryBlue,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          icon: _publishing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.auto_stories_rounded, size: 19),
                          label: const Text(
                            'Share Story',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 2, 26, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isRecording)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '0:${_recordedSeconds.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                            shadows: [Shadow(color: Colors.black87, blurRadius: 8)],
                          ),
                        ),
                      ),
                    Row(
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
                        GestureDetector(
                          onTap: _triggerCaptureOrRecord,
                          child: SizedBox(
                            width: 84,
                            height: 84,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (_isRecording)
                                  CustomPaint(
                                    size: const Size.square(82),
                                    painter: _RecordingSweepPainter(
                                      progress: (_elapsedRecordMs / (_maxDurationSec * 1000)).clamp(0.02, 1.0),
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
                                  width: _isRecording ? 32 : 62,
                                  height: _isRecording ? 32 : 62,
                                  decoration: BoxDecoration(
                                    color: _captureFormat == 'photo'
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
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Stage 1: Dedicated Preview & Studio Edit Screen
  Widget _buildPreviewEditStage() {
    final activeMatrix = _activeColorMatrix();
    final hasPhotos = _photoDataUris.isNotEmpty;
    final hasVideo = _videoPath != null && _videoPath!.isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildCapturedPreview(activeMatrix),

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
                                      color: Colors.black.withValues(alpha: 0.48),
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

                      // Top bar: Close back to capture + Add Song
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 12,
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () {
                                _videoPreviewCtrl?.pause();
                                setState(() => _stage = 0);
                              },
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.52),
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
                                  color: Colors.black.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.music_note_rounded,
                                      color: EnnvoColors.skyAccent,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 150),
                                      child: Text(
                                        _songTitle.isEmpty ? 'Add Song' : _songTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Spacer(),
                            const SizedBox(width: 38),
                          ],
                        ),
                      ),

                      // Right Vertical Studio Rail: Settings, Share, Text, Crop (photos only), Studio, Save, Mute (video only)
                      Positioned(
                        right: 10,
                        top: 72,
                        child: Column(
                          children: [
                            _StudioRailBtn(
                              icon: Icons.settings_outlined,
                              label: 'Settings',
                              onTap: _openStudioSettingsSheet,
                            ),
                            const SizedBox(height: 11),
                            _StudioRailBtn(
                              icon: Icons.share_outlined,
                              label: 'Share',
                              onTap: () => SharePlus.instance.share(ShareParams(text: 'Creating a new $_targetKind on Ennvo!')),
                            ),
                            const SizedBox(height: 11),
                            _StudioRailBtn(
                              icon: Icons.title_rounded,
                              label: 'Text',
                              active: _overlayText.isNotEmpty || _overlaySticker.isNotEmpty,
                              onTap: () => _openFullStudioEditor(initialTab: 'text'),
                            ),
                            if (hasPhotos) ...[
                              const SizedBox(height: 11),
                              _StudioRailBtn(
                                icon: Icons.crop_rotate_rounded,
                                label: 'Crop',
                                onTap: _cropCurrentPhoto,
                              ),
                            ],
                            const SizedBox(height: 11),
                            _StudioRailBtn(
                              icon: Icons.auto_fix_high_rounded,
                              label: 'Filters',
                              active: _showFiltersStrip || _filterIdx > 0,
                              onTap: () => setState(() => _showFiltersStrip = !_showFiltersStrip),
                            ),
                            const SizedBox(height: 11),
                            _StudioRailBtn(
                              icon: Icons.download_rounded,
                              label: _savingToDevice ? 'Saving...' : 'Save',
                              active: _savingToDevice,
                              onTap: _saveStageMediaToDevice,
                            ),
                            if (hasVideo) ...[
                              const SizedBox(height: 11),
                              _StudioRailBtn(
                                icon: _videoMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                label: _videoMuted ? 'Muted' : 'Audio',
                                active: _videoMuted,
                                onTap: () {
                                  setState(() => _videoMuted = !_videoMuted);
                                  _videoPreviewCtrl?.setVolume(_videoMuted ? 0 : 1);
                                },
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (_showFiltersStrip)
                        Positioned(
                          right: 12,
                          bottom: 20,
                          child: _VerticalDraggableFilterRail(
                            filters: _filters,
                            selectedIndex: _filterIdx,
                            onChanged: (idx) => setState(() => _filterIdx = idx),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Multi-Photo Thumbnail Strip above Next
            if (hasPhotos && _photoDataUris.length > 1)
              SizedBox(
                height: 68,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  scrollDirection: Axis.horizontal,
                  itemCount: _photoDataUris.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final active = idx == _previewPageIdx;
                    return GestureDetector(
                      onTap: () {
                        setState(() => _previewPageIdx = idx);
                        _previewPageCtrl.animateToPage(
                          idx,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        );
                      },
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: Colors.black,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: active ? EnnvoColors.skyAccent : Colors.white24,
                                  width: active ? 2.2 : 1,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: EnnvoMediaImage(
                                source: _photoDataUris[idx],
                                fit: BoxFit.contain,
                              ),
                            ),
                          Positioned(
                            top: -4,
                            right: -4,
                            child: GestureDetector(
                              onTap: () {
                                setState(() {
                                  _photoDataUris.removeAt(idx);
                                  if (_photoDataUris.isEmpty) {
                                    _stage = 0;
                                  } else if (_previewPageIdx >= _photoDataUris.length) {
                                    _previewPageIdx = _photoDataUris.length - 1;
                                  }
                                });
                              },
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: const BoxDecoration(
                                  color: Colors.black87,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.close_rounded, color: Colors.white, size: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

            // Bottom Bar: Retake + Edit (opens dedicated Full Studio Editor) + Next
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      _videoPreviewCtrl?.dispose();
                      _videoPreviewCtrl = null;
                      setState(() {
                        _photoDataUris.clear();
                        _videoPath = null;
                        _videoPreviewReady = false;
                        _stage = 0;
                      });
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Retake'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    onPressed: () => _openFullStudioEditor(
                      initialTab: hasVideo ? 'trim' : 'filter',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 18, color: EnnvoColors.skyAccent),
                    label: const Text('Edit', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                  ),
                  const Spacer(),
                  ElevatedButton(
                    onPressed: () {
                      _videoPreviewCtrl?.pause();
                      setState(() => _stage = 2);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: EnnvoColors.primaryBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Next', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        SizedBox(width: 6),
                        Icon(Icons.arrow_forward_rounded, size: 18),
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
    final isFront = _cameras.isNotEmpty &&
        _cameras[_cameraIdx].lensDirection == CameraLensDirection.front;
    if (_mirrorFront && isFront) {
      preview = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
        child: preview,
      );
    }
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
      final ratio = _videoPreviewCtrl!.value.aspectRatio > 0
          ? _videoPreviewCtrl!.value.aspectRatio
          : 9 / 16;
      Widget video = ColoredBox(
        color: Colors.black,
        child: Center(
          child: AspectRatio(
            aspectRatio: ratio,
            child: VideoPlayer(_videoPreviewCtrl!),
          ),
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
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              minScale: 1.0,
              maxScale: 3.0,
              child: video,
            ),
            if (!_videoPreviewCtrl!.value.isPlaying)
              const Center(
                child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 64),
              ),
          ],
        ),
      );
    }

    if (_photoDataUris.isNotEmpty) {
      return PageView.builder(
        controller: _previewPageCtrl,
        itemCount: _photoDataUris.length,
        onPageChanged: (i) => setState(() => _previewPageIdx = i),
        itemBuilder: (_, idx) {
          Widget img = ColoredBox(
            color: Colors.black,
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 3.0,
              child: Center(
                child: EnnvoMediaImage(
                  source: _photoDataUris[idx],
                  fit: BoxFit.contain,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),
          );
          if (matrix != null) {
            img = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: img);
          }
          return img;
        },
      );
    }

    return const Center(child: CircularProgressIndicator(color: EnnvoColors.skyAccent));
  }

  /// Stage 2: Upload & Publish Page
  Widget _buildUploadStage() {
    final coverSource = _coverDataUri.isNotEmpty
        ? _coverDataUri
        : (_photoDataUris.isNotEmpty ? _photoDataUris.first : '');
    final mentionSummary = _allMentionHandles();

    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0F1A),
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          onPressed: () {
            if (_hasMedia) {
              setState(() => _stage = 1);
            } else {
              setState(() => _stage = 0);
            }
          },
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        ),
        title: Text(
          _targetKind == 'Story' ? 'Share Story' : 'Post Reel',
          style: const TextStyle(color: Colors.white, fontSize: 17.5, fontWeight: FontWeight.w600),
        ),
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
                        const Text(
                          'Uploading to Ennvo...',
                          style: TextStyle(color: EnnvoColors.skyAccent, fontSize: 12),
                        ),
                        const Spacer(),
                        Text(
                          '${(_uploadProgress * 100).round()}%',
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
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
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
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
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 13),
                        ),
                      ),

                    // Cover + Title & #Hashtags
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
                                    child: Icon(
                                      Icons.movie_creation_outlined,
                                      color: EnnvoColors.skyAccent,
                                      size: 30,
                                    ),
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
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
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
                              child: Text(
                                tag,
                                style: const TextStyle(color: EnnvoColors.skyAccent, fontSize: 12),
                              ),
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
                            title: const Text('Add Song', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                            subtitle: Text(
                              _songTitle.isEmpty ? 'Original audio' : '$_songTitle · $_songArtist',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            onTap: _openSongSheet,
                          ),
                          const Divider(height: 1, color: Colors.white12),
                          ListTile(
                            leading: const Icon(Icons.alternate_email_rounded, color: Color(0xFF34D399)),
                            title: const Text('@Mention Friends', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                            subtitle: Text(
                              mentionSummary.isEmpty
                                  ? 'Tag friends in this $_targetKind'
                                  : mentionSummary.join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            onTap: _openMentionsSheet,
                          ),
                          const Divider(height: 1, color: Colors.white12),
                          ListTile(
                            leading: const Icon(Icons.location_on_rounded, color: Color(0xFFF59E0B)),
                            title: const Text('Add Location', style: TextStyle(color: Colors.white, fontSize: 14.5)),
                            subtitle: Text(
                              _location ?? 'Add city or place',
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            onTap: _openLocationSheet,
                          ),
                        ],
                      ),
                    ),

                    if (_targetKind != 'Story') ...[
                      const SizedBox(height: 18),
                      const Text(
                        'Privacy',
                        style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final p in [('public', 'Public'), ('friends', 'Friends'), ('private', 'Only Me')])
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
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.5,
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
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          children: [
                            ListTile(
                              leading: const Icon(Icons.tune_rounded, color: Colors.white70),
                              title: const Text(
                                'More Options',
                                style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w500),
                              ),
                              subtitle: const Text(
                                'Comments, reposts, like count & category',
                                style: TextStyle(color: Colors.white54, fontSize: 12),
                              ),
                              trailing: Icon(
                                _showMoreOptions
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: Colors.white54,
                              ),
                              onTap: () => setState(() => _showMoreOptions = !_showMoreOptions),
                            ),
                            if (_showMoreOptions) ...[
                              const Divider(height: 1, color: Colors.white12),
                              SwitchListTile(
                                title: const Text('Allow Comments', style: TextStyle(color: Colors.white, fontSize: 14)),
                                value: _allowComments,
                                activeColor: EnnvoColors.primaryBlue,
                                onChanged: (v) => setState(() => _allowComments = v),
                              ),
                              SwitchListTile(
                                title: const Text('Allow Repost', style: TextStyle(color: Colors.white, fontSize: 14)),
                                value: _allowReposts,
                                activeColor: EnnvoColors.primaryBlue,
                                onChanged: (v) => setState(() => _allowReposts = v),
                              ),
                              SwitchListTile(
                                title: const Text('Show Like Count', style: TextStyle(color: Colors.white, fontSize: 14)),
                                value: !_hideLikeCount,
                                activeColor: EnnvoColors.primaryBlue,
                                onChanged: (v) => setState(() => _hideLikeCount = !v),
                              ),
                              SwitchListTile(
                                title: const Text('Allow Song Remix', style: TextStyle(color: Colors.white, fontSize: 14)),
                                subtitle: const Text(
                                  'Allow others to reuse this original audio in Song Lab',
                                  style: TextStyle(color: Colors.white54, fontSize: 11.5),
                                ),
                                value: _allowRemix,
                                activeColor: EnnvoColors.primaryBlue,
                                onChanged: (v) => setState(() => _allowRemix = v),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: _categories.map((cat) {
                                    final active = _category == cat;
                                    return GestureDetector(
                                      onTap: () => setState(() => _category = cat),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                                        decoration: BoxDecoration(
                                          color: active ? EnnvoColors.primaryBlue : Colors.white10,
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(cat, style: const TextStyle(color: Colors.white, fontSize: 12)),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Bottom Dual Buttons: Drafts + Post
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _publishing ? null : () => _saveToDrafts(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.bookmark_border_rounded, size: 19),
                      label: const Text('Drafts', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: _publishing ? null : _publishStudioContent,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: const StadiumBorder(),
                      ),
                      child: _publishing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : Text(
                              _targetKind == 'Story' ? 'Share Story' : 'Post',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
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
    final tint = active ? EnnvoColors.skyAccent : Colors.white;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        children: [
          Icon(
            icon,
            color: tint,
            size: 24,
            shadows: const [Shadow(color: Colors.black87, blurRadius: 10)],
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              color: tint,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              shadows: const [Shadow(color: Colors.black87, blurRadius: 8)],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordingSweepPainter extends CustomPainter {
  final double progress;
  const _RecordingSweepPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..color = Colors.white24;
    canvas.drawOval(rect.deflate(3), trackPaint);

    final sweepPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        colors: [
          EnnvoColors.skyAccent,
          EnnvoColors.primaryBlue,
          Color(0xFFEC4899),
          Color(0xFFF59E0B),
          EnnvoColors.skyAccent,
        ],
      ).createShader(rect);
    canvas.drawArc(
      rect.deflate(3),
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.02, 1.0),
      false,
      sweepPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RecordingSweepPainter oldDelegate) =>
      oldDelegate.progress != progress;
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

class _VerticalDraggableFilterRail extends StatelessWidget {
  final List<_StudioFilterPreset> filters;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _VerticalDraggableFilterRail({
    required this.filters,
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const itemExtent = 46.0;
    return GestureDetector(
      onVerticalDragUpdate: (details) {
        final localY = details.localPosition.dy.clamp(0.0, filters.length * itemExtent - 1);
        final idx = (localY / itemExtent).floor().clamp(0, filters.length - 1);
        if (idx != selectedIndex) onChanged(idx);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.56),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < filters.length; i++)
              GestureDetector(
                onTap: () => onChanged(i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        width: selectedIndex == i ? 28 : 22,
                        height: selectedIndex == i ? 28 : 22,
                        decoration: BoxDecoration(
                          color: filters[i].previewColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selectedIndex == i ? Colors.white : Colors.white38,
                            width: selectedIndex == i ? 2.4 : 1.0,
                          ),
                        ),
                      ),
                      if (selectedIndex == i) ...[
                        const SizedBox(height: 2),
                        Text(
                          filters[i].name,
                          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w600),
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

class _CapCutTimelineTrack extends StatelessWidget {
  final VideoPlayerController controller;
  final double trimStart;
  final double trimEnd;
  final String songTitle;
  final ValueChanged<RangeValues> onTrimChanged;
  final VoidCallback onAudioTap;

  const _CapCutTimelineTrack({
    required this.controller,
    required this.trimStart,
    required this.trimEnd,
    required this.songTitle,
    required this.onTrimChanged,
    required this.onAudioTap,
  });

  String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${(s ~/ 60)}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (_, val, __) {
        final totalMs = math.max(1, val.duration.inMilliseconds);
        final posFrac = (val.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(_fmt(val.position), style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          height: 20,
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            activeTrackColor: EnnvoColors.skyAccent,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white,
                            rangeThumbShape: const RoundRangeSliderThumbShape(enabledThumbRadius: 7),
                          ),
                          child: RangeSlider(
                            values: RangeValues(trimStart, trimEnd),
                            min: 0.0,
                            max: 1.0,
                            onChanged: (rv) {
                              if (rv.end - rv.start >= 0.08) onTrimChanged(rv);
                            },
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Align(
                              alignment: Alignment(posFrac * 2 - 1, 0),
                              child: Container(
                                width: 2.2,
                                height: 22,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(_fmt(val.duration), style: const TextStyle(color: Colors.white54, fontSize: 10.5)),
                ],
              ),
              if (songTitle.isNotEmpty)
                GestureDetector(
                  onTap: onAudioTap,
                  child: Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: EnnvoColors.primaryBlue.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.music_note_rounded, size: 13, color: EnnvoColors.skyAccent),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            songTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CapCutDockTool extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _CapCutDockTool({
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
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? EnnvoColors.primaryBlue.withValues(alpha: 0.25) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: active ? EnnvoColors.skyAccent : Colors.white, size: 19),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: active ? EnnvoColors.skyAccent : Colors.white70,
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioEditorResult {
  final double trimStart;
  final double trimEnd;
  final double speed;
  final int filterIdx;
  final double brightness;
  final double contrast;
  final String overlayText;
  final Color overlayTextColor;
  final String overlaySticker;
  final List<String> photoDataUris;
  final String songTitle;
  final String songArtist;
  final String songUrl;

  const _StudioEditorResult({
    required this.trimStart,
    required this.trimEnd,
    required this.speed,
    required this.filterIdx,
    required this.brightness,
    required this.contrast,
    required this.overlayText,
    required this.overlayTextColor,
    required this.overlaySticker,
    required this.photoDataUris,
    required this.songTitle,
    required this.songArtist,
    required this.songUrl,
  });
}

class _StudioFullEditorPage extends StatefulWidget {
  final String currentUserId;
  final String targetKind;
  final VideoPlayerController? videoController;
  final bool videoReady;
  final List<String> photoDataUris;
  final int previewPageIndex;
  final double trimStart;
  final double trimEnd;
  final double speed;
  final int filterIdx;
  final double brightness;
  final double contrast;
  final String overlayText;
  final Color overlayTextColor;
  final String overlaySticker;
  final String songTitle;
  final String songArtist;
  final String songUrl;
  final List<_StudioFilterPreset> filters;
  final List<double> speeds;
  final String initialTool;

  const _StudioFullEditorPage({
    required this.currentUserId,
    required this.targetKind,
    required this.videoController,
    required this.videoReady,
    required this.photoDataUris,
    required this.previewPageIndex,
    required this.trimStart,
    required this.trimEnd,
    required this.speed,
    required this.filterIdx,
    required this.brightness,
    required this.contrast,
    required this.overlayText,
    required this.overlayTextColor,
    required this.overlaySticker,
    required this.songTitle,
    required this.songArtist,
    required this.songUrl,
    required this.filters,
    required this.speeds,
    required this.initialTool,
  });

  @override
  State<_StudioFullEditorPage> createState() => _StudioFullEditorPageState();
}

class _StudioFullEditorPageState extends State<_StudioFullEditorPage> {
  static const List<String> _stickers = ['', '🔥', '💙', '✨', '🎧', '🚀', '🎬', '💯'];
  static const List<Color> _textColors = [
    Colors.white,
    Color(0xFF38BDF8),
    Color(0xFFFACC15),
    Color(0xFFF43F5E),
    Colors.black,
  ];

  late double _trimStart;
  late double _trimEnd;
  late double _speed;
  late int _filterIdx;
  late double _brightness;
  late double _contrast;
  late String _overlayText;
  late Color _overlayTextColor;
  late String _overlaySticker;
  Offset _textOffset = const Offset(0, -40);
  Offset _stickerOffset = const Offset(0, 40);
  double _stickerScale = 1.0;
  late List<String> _photos;
  late int _photoIdx;
  late String _songTitle;
  late String _songArtist;
  late String _songUrl;
  late String _tool;
  late final TextEditingController _textCtrl;

  bool get _hasVideo => widget.videoController != null && widget.videoReady;
  bool get _hasPhotos => _photos.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _trimStart = widget.trimStart;
    _trimEnd = widget.trimEnd;
    _speed = widget.speed;
    _filterIdx = widget.filterIdx;
    _brightness = widget.brightness;
    _contrast = widget.contrast;
    _overlayText = widget.overlayText;
    _overlayTextColor = widget.overlayTextColor;
    _overlaySticker = widget.overlaySticker;
    _photos = List<String>.from(widget.photoDataUris);
    _photoIdx = _photos.isEmpty ? 0 : widget.previewPageIndex.clamp(0, _photos.length - 1);
    _songTitle = widget.songTitle;
    _songArtist = widget.songArtist;
    _songUrl = widget.songUrl;
    _textCtrl = TextEditingController(text: _overlayText);
    _tool = widget.initialTool.isNotEmpty
        ? widget.initialTool
        : (_hasVideo ? 'trim' : 'filter');
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  List<double>? _activeColorMatrix() {
    final preset = widget.filters[_filterIdx].matrix;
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

  Future<void> _pickAudio() async {
    final chosen = await showEnnvoSongPicker(
      context,
      currentUserId: widget.currentUserId,
      initialSelectedTitle: _songTitle.isNotEmpty ? _songTitle : null,
    );
    if (chosen == null || !mounted) return;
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
      unawaited(
        EnnvoAudioPlaybackService.instance.playUrl(url, loop: true, toggleIfSame: false),
      );
    }
  }

  Future<void> _cropPhoto() async {
    if (_photos.isEmpty) return;
    final uri = _photos[_photoIdx];
    final comma = uri.indexOf(',');
    if (comma == -1) return;
    try {
      final bytes = base64Decode(uri.substring(comma + 1));
      final edited = await openEnnvoImageCropEditor(
        context,
        imageBytes: bytes,
        aspectRatio: 9 / 16,
        title: 'Crop & Rotate Photo ${_photoIdx + 1}',
      );
      if (edited != null && mounted) {
        setState(() => _photos[_photoIdx] = edited);
      }
    } catch (_) {}
  }

  void _finishEditing() {
    Navigator.of(context).pop(
      _StudioEditorResult(
        trimStart: _trimStart,
        trimEnd: _trimEnd,
        speed: _speed,
        filterIdx: _filterIdx,
        brightness: _brightness,
        contrast: _contrast,
        overlayText: _overlayText,
        overlayTextColor: _overlayTextColor,
        overlaySticker: _overlaySticker,
        photoDataUris: _photos,
        songTitle: _songTitle,
        songArtist: _songArtist,
        songUrl: _songUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matrix = _activeColorMatrix();
    return Scaffold(
      backgroundColor: const Color(0xFF070B12),
      appBar: AppBar(
        backgroundColor: const Color(0xFF070B12),
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded, color: Colors.white),
        ),
        title: Text(
          'Edit ${widget.targetKind}',
          style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w600),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton(
              onPressed: _finishEditing,
              style: TextButton.styleFrom(
                backgroundColor: EnnvoColors.primaryBlue,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              ),
              child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: Colors.black,
                        child: _buildPreviewContent(matrix),
                      ),
                      if (_overlaySticker.isNotEmpty)
                        Center(
                          child: Transform.translate(
                            offset: _stickerOffset,
                            child: GestureDetector(
                              onPanUpdate: (d) => setState(() => _stickerOffset += d.delta),
                              onDoubleTap: () => setState(() => _stickerScale = _stickerScale > 1.4 ? 1.0 : _stickerScale + 0.25),
                              child: Transform.scale(
                                scale: _stickerScale,
                                child: Text(_overlaySticker, style: const TextStyle(fontSize: 48)),
                              ),
                            ),
                          ),
                        ),
                      if (_overlayText.trim().isNotEmpty)
                        Center(
                          child: Transform.translate(
                            offset: _textOffset,
                            child: GestureDetector(
                              onPanUpdate: (d) => setState(() => _textOffset += d.delta),
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 24),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.48),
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
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Active Tool Panel
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              child: _buildToolPanel(),
            ),

            // Horizontal Tool Selector Dock
            Container(
              height: 62,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
              ),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  if (_hasVideo) ...[
                    _CapCutDockTool(
                      icon: Icons.content_cut_rounded,
                      label: 'Trim',
                      active: _tool == 'trim',
                      onTap: () => setState(() => _tool = 'trim'),
                    ),
                    _CapCutDockTool(
                      icon: Icons.speed_rounded,
                      label: 'Speed',
                      active: _tool == 'speed',
                      onTap: () => setState(() => _tool = 'speed'),
                    ),
                  ],
                  _CapCutDockTool(
                    icon: Icons.music_note_rounded,
                    label: 'Audio',
                    active: _songTitle.isNotEmpty,
                    onTap: _pickAudio,
                  ),
                  _CapCutDockTool(
                    icon: Icons.auto_awesome_rounded,
                    label: 'Filter',
                    active: _tool == 'filter',
                    onTap: () => setState(() => _tool = 'filter'),
                  ),
                  _CapCutDockTool(
                    icon: Icons.title_rounded,
                    label: 'Text',
                    active: _tool == 'text',
                    onTap: () => setState(() => _tool = 'text'),
                  ),
                  if (_hasPhotos)
                    _CapCutDockTool(
                      icon: Icons.crop_rotate_rounded,
                      label: 'Crop',
                      active: false,
                      onTap: _cropPhoto,
                    ),
                  _CapCutDockTool(
                    icon: Icons.tune_rounded,
                    label: 'Adjust',
                    active: _tool == 'adjust',
                    onTap: () => setState(() => _tool = 'adjust'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewContent(List<double>? matrix) {
    Widget content;
    if (_hasVideo) {
      final ctrl = widget.videoController!;
      final ratio = ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : 9 / 16;
      content = GestureDetector(
        onTap: () {
          if (ctrl.value.isPlaying) {
            ctrl.pause();
          } else {
            ctrl.play();
          }
          setState(() {});
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: ratio,
                child: VideoPlayer(ctrl),
              ),
            ),
            if (!ctrl.value.isPlaying)
              const Center(
                child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 56),
              ),
          ],
        ),
      );
    } else if (_hasPhotos) {
      content = Center(
        child: EnnvoMediaImage(
          source: _photos[_photoIdx],
          fit: BoxFit.contain,
        ),
      );
    } else {
      content = const SizedBox.shrink();
    }

    final filtered = matrix != null
        ? ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: content)
        : content;
    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 3.5,
      clipBehavior: Clip.hardEdge,
      child: filtered,
    );
  }

  Widget _buildToolPanel() {
    switch (_tool) {
      case 'trim':
        if (!_hasVideo) return const SizedBox(height: 8);
        return Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: _CapCutTimelineTrack(
            controller: widget.videoController!,
            trimStart: _trimStart,
            trimEnd: _trimEnd,
            songTitle: _songTitle,
            onTrimChanged: (rv) {
              setState(() {
                _trimStart = rv.start;
                _trimEnd = rv.end;
              });
              final durMs = widget.videoController!.value.duration.inMilliseconds;
              if (durMs > 0) {
                widget.videoController!.seekTo(Duration(milliseconds: (rv.start * durMs).round()));
              }
            },
            onAudioTap: _pickAudio,
          ),
        );
      case 'speed':
        if (!_hasVideo) return const SizedBox(height: 8);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: widget.speeds.map((sp) {
              final active = _speed == sp;
              return GestureDetector(
                onTap: () {
                  setState(() => _speed = sp);
                  widget.videoController?.setPlaybackSpeed(sp);
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: active ? EnnvoColors.primaryBlue : Colors.white10,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${sp}x',
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      case 'filter':
        return SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            itemCount: widget.filters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, idx) {
              final f = widget.filters[idx];
              final active = _filterIdx == idx;
              return GestureDetector(
                onTap: () => setState(() => _filterIdx = idx),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: f.previewColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: active ? Colors.white : Colors.white24,
                          width: active ? 2.5 : 1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      f.name,
                      style: TextStyle(
                        color: active ? EnnvoColors.skyAccent : Colors.white70,
                        fontSize: 11,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      case 'text':
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _textCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                onChanged: (v) => setState(() => _overlayText = v),
                decoration: InputDecoration(
                  hintText: 'Add overlay text...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.08),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final c in _textColors)
                    GestureDetector(
                      onTap: () => setState(() => _overlayTextColor = c),
                      child: Container(
                        width: 22,
                        height: 22,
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
                  const Spacer(),
                  SizedBox(
                    height: 32,
                    child: ListView.separated(
                      shrinkWrap: true,
                      scrollDirection: Axis.horizontal,
                      itemCount: _stickers.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, idx) {
                        final s = _stickers[idx];
                        final active = _overlaySticker == s;
                        return GestureDetector(
                          onTap: () => setState(() => _overlaySticker = s),
                          child: Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: active ? EnnvoColors.primaryBlue.withValues(alpha: 0.35) : Colors.white10,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: s.isEmpty
                                ? const Icon(Icons.block_rounded, color: Colors.white54, size: 14)
                                : Text(s, style: const TextStyle(fontSize: 16)),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      case 'adjust':
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              const Text('Light', style: TextStyle(color: Colors.white70, fontSize: 12)),
              Expanded(
                child: Slider(
                  value: _brightness,
                  min: -0.3,
                  max: 0.3,
                  activeColor: EnnvoColors.skyAccent,
                  onChanged: (v) => setState(() => _brightness = v),
                ),
              ),
              const Text('Contrast', style: TextStyle(color: Colors.white70, fontSize: 12)),
              Expanded(
                child: Slider(
                  value: _contrast,
                  min: 0.75,
                  max: 1.4,
                  activeColor: EnnvoColors.primaryBlue,
                  onChanged: (v) => setState(() => _contrast = v),
                ),
              ),
            ],
          ),
        );
      default:
        return const SizedBox(height: 8);
    }
  }
}
