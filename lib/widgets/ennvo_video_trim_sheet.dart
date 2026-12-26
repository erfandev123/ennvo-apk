import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../theme/ennvo_theme.dart';

class EnnvoTrimResult {
  final int startMs;
  final int endMs;
  const EnnvoTrimResult({required this.startMs, required this.endMs});

  String toMediaFragment() {
    final s = (startMs / 1000).toStringAsFixed(1);
    final e = (endMs / 1000).toStringAsFixed(1);
    return '#t=$s,$e';
  }
}

Future<EnnvoTrimResult?> showEnnvoVideoTrimSheet(
  BuildContext context, {
  required String filePath,
  required int maxSeconds,
  required bool isCircle,
  required String title,
}) {
  return showModalBottomSheet<EnnvoTrimResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _EnnvoVideoTrimSheet(
      filePath: filePath,
      maxSeconds: maxSeconds,
      isCircle: isCircle,
      title: title,
    ),
  );
}

class _EnnvoVideoTrimSheet extends StatefulWidget {
  final String filePath;
  final int maxSeconds;
  final bool isCircle;
  final String title;

  const _EnnvoVideoTrimSheet({
    required this.filePath,
    required this.maxSeconds,
    required this.isCircle,
    required this.title,
  });

  @override
  State<_EnnvoVideoTrimSheet> createState() => _EnnvoVideoTrimSheetState();
}

class _EnnvoVideoTrimSheetState extends State<_EnnvoVideoTrimSheet> {
  VideoPlayerController? _ctrl;
  Timer? _loopTimer;
  bool _loading = true;
  String? _error;
  double _totalSec = 1;
  double _startSec = 0;
  double _endSec = 1;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final ctrl = VideoPlayerController.file(
        File(widget.filePath),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _ctrl = ctrl;
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      final durSec = (ctrl.value.duration.inMilliseconds / 1000).clamp(0.5, 600.0);
      final initialEnd = durSec < widget.maxSeconds ? durSec : widget.maxSeconds.toDouble();
      await ctrl.setVolume(0);
      await ctrl.setLooping(false);
      await ctrl.play();
      _loopTimer = Timer.periodic(const Duration(milliseconds: 160), (_) {
        final c = _ctrl;
        if (c == null || !c.value.isInitialized) return;
        final posSec = c.value.position.inMilliseconds / 1000.0;
        if (posSec >= _endSec || posSec + 0.12 < _startSec) {
          unawaited(c.seekTo(Duration(milliseconds: (_startSec * 1000).round())));
        }
      });
      setState(() {
        _totalSec = durSec;
        _startSec = 0;
        _endSec = initialEnd;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not preview this video. Please choose another MP4 clip.';
        });
      }
    }
  }

  @override
  void dispose() {
    _loopTimer?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  String _fmt(double secs) {
    final total = secs.round().clamp(0, 3600);
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  void _onRangeChanged(RangeValues values) {
    var start = values.start.clamp(0.0, _totalSec);
    var end = values.end.clamp(0.0, _totalSec);
    final maxW = widget.maxSeconds.toDouble();
    const minW = 0.8;

    if (end - start < minW) {
      if (start + minW <= _totalSec) {
        end = start + minW;
      } else {
        start = (_totalSec - minW).clamp(0.0, _totalSec);
        end = _totalSec;
      }
    }
    if (end - start > maxW) {
      if ((start - _startSec).abs() > (end - _endSec).abs()) {
        end = (start + maxW).clamp(minW, _totalSec);
      } else {
        start = (end - maxW).clamp(0.0, _totalSec - minW);
      }
    }

    setState(() {
      _startSec = start;
      _endSec = end;
    });
    final c = _ctrl;
    if (c != null && c.value.isInitialized) {
      unawaited(c.seekTo(Duration(milliseconds: (start * 1000).round())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E131F) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final selectedDur = (_endSec - _startSec).clamp(0.0, widget.maxSeconds.toDouble());

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            Row(
              children: [
                Text(widget.title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: EnnvoColors.primaryBlue.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    'Max ${widget.maxSeconds}s',
                    style: const TextStyle(color: EnnvoColors.primaryBlue, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_loading)
              const SizedBox(
                height: 170,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: EnnvoColors.danger)),
              )
            else ...[
              Center(
                child: widget.isCircle
                    ? ClipOval(
                        child: SizedBox(
                          width: 150,
                          height: 150,
                          child: _buildVideoPreview(),
                        ),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(
                          aspectRatio: 16 / 7,
                          child: _buildVideoPreview(),
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Start ${_fmt(_startSec)}', style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600)),
                  Text(
                    'Selected ${selectedDur.toStringAsFixed(1)}s (Muted Loop)',
                    style: TextStyle(fontSize: 12.5, color: fg, fontWeight: FontWeight.w700),
                  ),
                  Text('End ${_fmt(_endSec)}', style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600)),
                ],
              ),
              RangeSlider(
                values: RangeValues(_startSec, _endSec),
                min: 0,
                max: _totalSec,
                activeColor: EnnvoColors.primaryBlue,
                inactiveColor: muted.withValues(alpha: 0.25),
                onChanged: _onRangeChanged,
              ),
              if (_totalSec > widget.maxSeconds)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Drag the timeline handles to pick up to ${widget.maxSeconds} seconds.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(
                        EnnvoTrimResult(
                          startMs: (_startSec * 1000).round(),
                          endMs: (_endSec * 1000).round(),
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Use Cut Video', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVideoPreview() {
    final c = _ctrl;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    final sz = c.value.size;
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: sz.width > 0 ? sz.width : 400,
        height: sz.height > 0 ? sz.height : 400,
        child: VideoPlayer(c),
      ),
    );
  }
}
