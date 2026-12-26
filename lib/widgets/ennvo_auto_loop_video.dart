import 'dart:async';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

bool isEnnvoVideoMediaUrl(String url) {
  final clean = url.trim().toLowerCase().split('#').first.split('?').first;
  return clean.endsWith('.mp4') ||
      clean.endsWith('.mov') ||
      clean.endsWith('.webm') ||
      clean.endsWith('.m4v') ||
      clean.contains('/video/');
}

({String cleanUrl, int startMs, int? endMs}) parseEnnvoVideoTrim(String rawUrl) {
  final trimmed = rawUrl.trim();
  final hashIdx = trimmed.indexOf('#t=');
  if (hashIdx == -1) {
    return (cleanUrl: trimmed, startMs: 0, endMs: null);
  }
  final cleanUrl = trimmed.substring(0, hashIdx);
  final frag = trimmed.substring(hashIdx + 3).split('&').first;
  final parts = frag.split(',');
  final startSec = parts.isNotEmpty ? (double.tryParse(parts[0]) ?? 0.0) : 0.0;
  final endSec = parts.length > 1 ? double.tryParse(parts[1]) : null;
  final startMs = (startSec * 1000).round().clamp(0, 600000);
  final endMs = (endSec != null && endSec > startSec) ? (endSec * 1000).round() : null;
  return (cleanUrl: cleanUrl, startMs: startMs, endMs: endMs);
}

/// Lag-free, muted, auto-looping video surface used for Profile Video Banners (<=20s)
/// and Live Video Profile Pictures (<=5s). Supports trimmed segments via `#t=start,end`.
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
  Timer? _loopGuardTimer;
  bool _ready = false;
  int _startMs = 0;
  int? _endMs;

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
    final parsed = parseEnnvoVideoTrim(rawUrl);
    if (parsed.cleanUrl.isEmpty) return;
    final uri = Uri.tryParse(parsed.cleanUrl);
    if (uri == null) return;
    _startMs = parsed.startMs;
    _endMs = parsed.endMs;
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
      await ctrl.setLooping(_endMs == null && _startMs == 0);
      if (_startMs > 0) {
        await ctrl.seekTo(Duration(milliseconds: _startMs));
      }
      await ctrl.play();
      if (_endMs != null || _startMs > 0) {
        _loopGuardTimer = Timer.periodic(const Duration(milliseconds: 180), (_) {
          final c = _controller;
          if (c == null || !c.value.isInitialized) return;
          final posMs = c.value.position.inMilliseconds;
          final maxEnd = _endMs ?? c.value.duration.inMilliseconds;
          if (maxEnd > _startMs && (posMs >= maxEnd || posMs + 120 < _startMs)) {
            unawaited(c.seekTo(Duration(milliseconds: _startMs)));
          }
        });
      }
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _ready = false);
    }
  }

  void _disposeController() {
    _loopGuardTimer?.cancel();
    _loopGuardTimer = null;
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
