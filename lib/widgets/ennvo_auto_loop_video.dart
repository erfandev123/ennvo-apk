import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

bool isEnnvoVideoMediaUrl(String url) {
  final clean = url.trim().toLowerCase().split('?').first;
  return clean.endsWith('.mp4') ||
      clean.endsWith('.mov') ||
      clean.endsWith('.webm') ||
      clean.endsWith('.m4v') ||
      clean.contains('/video/');
}

/// Lag-free, muted, auto-looping video surface used for Profile Video Banners (<=20s)
/// and Live Video Profile Pictures (<=5s). Gracefully shows fallback while loading.
class EnnvoAutoLoopVideo extends StatefulWidget {
  final String url;
  final BoxFit fit;
  final Widget? fallback;

  const EnnvoAutoLoopVideo({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.fallback,
  });

  @override
  State<EnnvoAutoLoopVideo> createState() => _EnnvoAutoLoopVideoState();
}

class _EnnvoAutoLoopVideoState extends State<EnnvoAutoLoopVideo> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _initVideo(widget.url);
  }

  @override
  void didUpdateWidget(covariant EnnvoAutoLoopVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _disposeController();
      _initVideo(widget.url);
    }
  }

  Future<void> _initVideo(String rawUrl) async {
    final clean = rawUrl.trim();
    if (clean.isEmpty) return;
    final uri = Uri.tryParse(clean);
    if (uri == null) return;
    try {
      final ctrl = VideoPlayerController.networkUrl(
        uri,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _controller = ctrl;
      await ctrl.initialize();
      if (!mounted || _controller != ctrl) {
        await ctrl.dispose();
        return;
      }
      await ctrl.setVolume(0);
      await ctrl.setLooping(true);
      await ctrl.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _ready = false);
    }
  }

  void _disposeController() {
    final ctrl = _controller;
    _controller = null;
    _ready = false;
    ctrl?.dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    if (!_ready || ctrl == null || !ctrl.value.isInitialized) {
      return widget.fallback ?? const SizedBox.shrink();
    }
    final size = ctrl.value.size;
    return FittedBox(
      fit: widget.fit,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: size.width > 0 ? size.width : 400,
        height: size.height > 0 ? size.height : 400,
        child: VideoPlayer(ctrl),
      ),
    );
  }
}
