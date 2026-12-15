import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../theme/ennvo_theme.dart';

/// Opens a full interactive crop, zoom, rotate, brightness & contrast editor
/// and returns a lightweight base64 PNG data URI ready for display & Firestore storage.
Future<String?> openEnnvoImageCropEditor(
  BuildContext context, {
  required Uint8List imageBytes,
  bool isCircle = false,
  double aspectRatio = 1.0,
  String title = 'Crop & Edit Photo',
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _EnnvoImageCropEditorPage(
        imageBytes: imageBytes,
        isCircle: isCircle,
        aspectRatio: isCircle ? 1.0 : aspectRatio,
        title: title,
      ),
    ),
  );
}

class _EnnvoImageCropEditorPage extends StatefulWidget {
  final Uint8List imageBytes;
  final bool isCircle;
  final double aspectRatio;
  final String title;

  const _EnnvoImageCropEditorPage({
    required this.imageBytes,
    required this.isCircle,
    required this.aspectRatio,
    required this.title,
  });

  @override
  State<_EnnvoImageCropEditorPage> createState() => _EnnvoImageCropEditorPageState();
}

class _EnnvoImageCropEditorPageState extends State<_EnnvoImageCropEditorPage> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();

  double _zoom = 1.0;
  int _quarterTurns = 0;
  double _brightness = 0.0; // -0.35 .. +0.35
  double _contrast = 1.0; // 0.7 .. 1.45
  bool _saving = false;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _setZoom(double nextZoom) {
    final clamped = nextZoom.clamp(1.0, 3.5);
    final current = _transformCtrl.value.clone();
    final tx = current.getTranslation().x;
    final ty = current.getTranslation().y;
    final m = Matrix4.identity()
      ..translate(tx, ty)
      ..scale(clamped);
    _transformCtrl.value = m;
    setState(() => _zoom = clamped);
  }

  void _resetEdits() {
    _transformCtrl.value = Matrix4.identity();
    setState(() {
      _zoom = 1.0;
      _quarterTurns = 0;
      _brightness = 0.0;
      _contrast = 1.0;
    });
  }

  List<double> _buildColorMatrix() {
    final c = _contrast;
    final b = (_brightness * 255.0) + (1.0 - c) * 128.0;
    return [
      c, 0, 0, 0, b,
      0, c, 0, 0, b,
      0, 0, c, 0, b,
      0, 0, 0, 1, 0,
    ];
  }

  Future<void> _exportCropped() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final boundary = _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final ratio = widget.isCircle ? 1.55 : 1.5;
      final ui.Image img = await boundary.toImage(pixelRatio: ratio);
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final pngBytes = byteData.buffer.asUint8List();
      final dataUri = 'data:image/png;base64,${base64Encode(pngBytes)}';
      if (mounted) Navigator.of(context).pop(dataUri);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not crop photo. Try again.'), behavior: SnackBarBehavior.floating),
        );
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final maxW = (size.width - 36).clamp(240.0, 340.0);
    final frameW = widget.isCircle ? math.min(maxW, 286.0) : maxW;
    final frameH = widget.isCircle ? frameW : (frameW / widget.aspectRatio).clamp(150.0, 340.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ennvoSystemOverlayStyle(isDarkSurface: true),
      child: Scaffold(
        backgroundColor: const Color(0xFF070A12),
        appBar: AppBar(
          backgroundColor: const Color(0xFF070A12),
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
          title: Text(
            widget.title,
            style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w600),
          ),
          actions: [
            TextButton(
              onPressed: _resetEdits,
              child: const Text('Reset', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13)),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ElevatedButton(
                onPressed: _saving ? null : _exportCropped,
                style: ElevatedButton.styleFrom(
                  backgroundColor: EnnvoColors.primaryBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Apply', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 8),
              const Text(
                'Pinch or drag to frame your photo perfectly',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
              ),
              Expanded(
                child: Center(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(widget.isCircle ? frameW / 2 : 22),
                        child: RepaintBoundary(
                          key: _cropKey,
                          child: Container(
                            width: frameW,
                            height: frameH,
                            color: Colors.black,
                            child: InteractiveViewer(
                              transformationController: _transformCtrl,
                              minScale: 1.0,
                              maxScale: 3.5,
                              boundaryMargin: const EdgeInsets.all(140),
                              onInteractionUpdate: (_) {
                                final s = _transformCtrl.value.getMaxScaleOnAxis().clamp(1.0, 3.5);
                                if ((s - _zoom).abs() > 0.03) {
                                  setState(() => _zoom = s);
                                }
                              },
                              child: SizedBox(
                                width: frameW,
                                height: frameH,
                                child: RotatedBox(
                                  quarterTurns: _quarterTurns,
                                  child: ColorFiltered(
                                    colorFilter: ColorFilter.matrix(_buildColorMatrix()),
                                    child: Image.memory(
                                      widget.imageBytes,
                                      fit: BoxFit.cover,
                                      width: frameW,
                                      height: frameH,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: Container(
                          width: frameW,
                          height: frameH,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(widget.isCircle ? frameW / 2 : 22),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.78),
                              width: 1.8,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1320),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.zoom_in_rounded, color: EnnvoColors.skyAccent, size: 18),
                        const SizedBox(width: 8),
                        const Text('Zoom', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                        Expanded(
                          child: Slider(
                            value: _zoom,
                            min: 1.0,
                            max: 3.5,
                            activeColor: EnnvoColors.primaryBlue,
                            inactiveColor: Colors.white12,
                            onChanged: _setZoom,
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() => _quarterTurns = (_quarterTurns + 1) % 4),
                          tooltip: 'Rotate 90°',
                          icon: const Icon(Icons.rotate_right_rounded, color: Colors.white, size: 22),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const Icon(Icons.wb_sunny_outlined, color: Color(0xFFFBBF24), size: 17),
                        const SizedBox(width: 8),
                        const Text('Light', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                        Expanded(
                          child: Slider(
                            value: _brightness,
                            min: -0.35,
                            max: 0.35,
                            activeColor: EnnvoColors.skyAccent,
                            inactiveColor: Colors.white12,
                            onChanged: (v) => setState(() => _brightness = v),
                          ),
                        ),
                        const Icon(Icons.contrast_rounded, color: Color(0xFF38BDF8), size: 17),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 112,
                          child: Slider(
                            value: _contrast,
                            min: 0.7,
                            max: 1.45,
                            activeColor: EnnvoColors.primaryBlue,
                            inactiveColor: Colors.white12,
                            onChanged: (v) => setState(() => _contrast = v),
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
      ),
    );
  }
}
