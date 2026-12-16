import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/ennvo_theme.dart';
import '../utils/discovery_logic.dart';

/// Opens an interactive finger-draggable crop, aspect preset, rotate, flip,
/// light & contrast editor returning a crisp base64 PNG data URI.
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

enum _CropDragMode {
  none,
  move,
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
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
  State<_EnnvoImageCropEditorPage> createState() =>
      _EnnvoImageCropEditorPageState();
}

class _EnnvoImageCropEditorPageState extends State<_EnnvoImageCropEditorPage> {
  static const List<({String label, double? ratio})> _presets = [
    (label: 'Free', ratio: null),
    (label: '1:1', ratio: 1.0),
    (label: '4:5', ratio: 4 / 5),
    (label: '9:16', ratio: 9 / 16),
    (label: '16:9', ratio: 16 / 9),
  ];

  ui.Image? _decodedImage;
  Rect _cropRect = const Rect.fromLTWH(0.08, 0.08, 0.84, 0.84);
  double? _lockedAspect;
  int _quarterTurns = 0;
  bool _flipX = false;
  double _brightness = 0.0; // -0.35 .. +0.35
  double _contrast = 1.0; // 0.7 .. 1.45
  bool _saving = false;

  _CropDragMode _dragMode = _CropDragMode.none;

  @override
  void initState() {
    super.initState();
    _lockedAspect = widget.isCircle ? 1.0 : widget.aspectRatio;
    _decodeSource();
  }

  Future<void> _decodeSource() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() {
        _decodedImage = frame.image;
        _applyAspectPreset(_lockedAspect, recenter: true);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _decodedImage?.dispose();
    super.dispose();
  }

  Size _orientedImageSize() {
    final img = _decodedImage;
    if (img == null) return const Size(1000, 1000);
    final w = img.width.toDouble();
    final h = img.height.toDouble();
    return _quarterTurns.isOdd ? Size(h, w) : Size(w, h);
  }

  double? _normalizedAspect(Size imgSize) {
    if (_lockedAspect == null || imgSize.width <= 0 || imgSize.height <= 0) {
      return null;
    }
    return _lockedAspect! * (imgSize.height / imgSize.width);
  }

  void _applyAspectPreset(double? ratio, {bool recenter = false}) {
    final nextRatio = widget.isCircle ? 1.0 : ratio;
    _lockedAspect = nextRatio;
    final imgSize = _orientedImageSize();
    final normAspect = _normalizedAspect(imgSize);

    if (normAspect == null) {
      if (recenter) {
        _cropRect = const Rect.fromLTWH(0.08, 0.08, 0.84, 0.84);
      }
      setState(() {});
      return;
    }

    var w = 0.84;
    var h = w / normAspect;
    if (h > 0.88) {
      h = 0.88;
      w = h * normAspect;
    }
    if (w > 0.88) {
      w = 0.88;
      h = w / normAspect;
    }
    final cx = recenter ? 0.5 : _cropRect.center.dx;
    final cy = recenter ? 0.5 : _cropRect.center.dy;
    var left = (cx - w / 2).clamp(0.0, 1.0 - w);
    var top = (cy - h / 2).clamp(0.0, 1.0 - h);
    _cropRect = clampNormalizedCropRect(
      Rect.fromLTWH(left, top, w, h),
      aspectRatio: normAspect,
      minSize: 0.16,
    );
    setState(() {});
  }

  void _resetEdits() {
    setState(() {
      _quarterTurns = 0;
      _flipX = false;
      _brightness = 0.0;
      _contrast = 1.0;
      _lockedAspect = widget.isCircle ? 1.0 : widget.aspectRatio;
    });
    _applyAspectPreset(_lockedAspect, recenter: true);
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

  _CropDragMode _hitTestHandle(Offset localPos, Rect box) {
    const cornerHit = 28.0;
    if ((localPos - box.topLeft).distance <= cornerHit) {
      return _CropDragMode.topLeft;
    }
    if ((localPos - box.topRight).distance <= cornerHit) {
      return _CropDragMode.topRight;
    }
    if ((localPos - box.bottomLeft).distance <= cornerHit) {
      return _CropDragMode.bottomLeft;
    }
    if ((localPos - box.bottomRight).distance <= cornerHit) {
      return _CropDragMode.bottomRight;
    }

    const edgeHit = 20.0;
    if ((localPos.dy - box.top).abs() <= edgeHit &&
        localPos.dx >= box.left &&
        localPos.dx <= box.right) {
      return _CropDragMode.top;
    }
    if ((localPos.dy - box.bottom).abs() <= edgeHit &&
        localPos.dx >= box.left &&
        localPos.dx <= box.right) {
      return _CropDragMode.bottom;
    }
    if ((localPos.dx - box.left).abs() <= edgeHit &&
        localPos.dy >= box.top &&
        localPos.dy <= box.bottom) {
      return _CropDragMode.left;
    }
    if ((localPos.dx - box.right).abs() <= edgeHit &&
        localPos.dy >= box.top &&
        localPos.dy <= box.bottom) {
      return _CropDragMode.right;
    }

    if (box.inflate(8).contains(localPos)) {
      return _CropDragMode.move;
    }
    return _CropDragMode.none;
  }

  void _handlePanUpdate(DragUpdateDetails details, Size stageSize) {
    if (_dragMode == _CropDragMode.none ||
        stageSize.width <= 0 ||
        stageSize.height <= 0) {
      return;
    }

    final dx = details.delta.dx / stageSize.width;
    final dy = details.delta.dy / stageSize.height;
    final imgSize = _orientedImageSize();
    final normAspect = _normalizedAspect(imgSize);
    const minSide = 0.16;

    if (_dragMode == _CropDragMode.move) {
      final nextLeft = (_cropRect.left + dx).clamp(0.0, 1.0 - _cropRect.width);
      final nextTop = (_cropRect.top + dy).clamp(0.0, 1.0 - _cropRect.height);
      setState(() {
        _cropRect = Rect.fromLTWH(
          nextLeft,
          nextTop,
          _cropRect.width,
          _cropRect.height,
        );
      });
      return;
    }

    var left = _cropRect.left;
    var top = _cropRect.top;
    var right = _cropRect.right;
    var bottom = _cropRect.bottom;

    switch (_dragMode) {
      case _CropDragMode.topLeft:
        left = (left + dx).clamp(0.0, right - minSide);
        top = (top + dy).clamp(0.0, bottom - minSide);
        break;
      case _CropDragMode.top:
        top = (top + dy).clamp(0.0, bottom - minSide);
        break;
      case _CropDragMode.topRight:
        right = (right + dx).clamp(left + minSide, 1.0);
        top = (top + dy).clamp(0.0, bottom - minSide);
        break;
      case _CropDragMode.right:
        right = (right + dx).clamp(left + minSide, 1.0);
        break;
      case _CropDragMode.bottomRight:
        right = (right + dx).clamp(left + minSide, 1.0);
        bottom = (bottom + dy).clamp(top + minSide, 1.0);
        break;
      case _CropDragMode.bottom:
        bottom = (bottom + dy).clamp(top + minSide, 1.0);
        break;
      case _CropDragMode.bottomLeft:
        left = (left + dx).clamp(0.0, right - minSide);
        bottom = (bottom + dy).clamp(top + minSide, 1.0);
        break;
      case _CropDragMode.left:
        left = (left + dx).clamp(0.0, right - minSide);
        break;
      case _CropDragMode.move:
      case _CropDragMode.none:
        break;
    }

    if (normAspect != null) {
      if (_dragMode == _CropDragMode.top || _dragMode == _CropDragMode.bottom) {
        final targetH = (bottom - top).clamp(minSide, 1.0);
        final targetW = (targetH * normAspect).clamp(minSide, 1.0);
        final cx = (left + right) / 2;
        left = (cx - targetW / 2).clamp(0.0, 1.0 - targetW);
        right = left + targetW;
      } else if (_dragMode == _CropDragMode.left ||
          _dragMode == _CropDragMode.right) {
        final targetW = (right - left).clamp(minSide, 1.0);
        final targetH = (targetW / normAspect).clamp(minSide, 1.0);
        final cy = (top + bottom) / 2;
        top = (cy - targetH / 2).clamp(0.0, 1.0 - targetH);
        bottom = top + targetH;
      } else if (_dragMode == _CropDragMode.topLeft) {
        final w = (right - left).clamp(minSide, right);
        final h = w / normAspect;
        top = (bottom - h).clamp(0.0, bottom - minSide);
      } else if (_dragMode == _CropDragMode.topRight) {
        final w = (right - left).clamp(minSide, 1.0 - left);
        final h = w / normAspect;
        top = (bottom - h).clamp(0.0, bottom - minSide);
      } else if (_dragMode == _CropDragMode.bottomLeft) {
        final w = (right - left).clamp(minSide, right);
        final h = w / normAspect;
        bottom = (top + h).clamp(top + minSide, 1.0);
      }
    }

    setState(() {
      _cropRect = clampNormalizedCropRect(
        Rect.fromLTRB(left, top, right, bottom),
        aspectRatio: normAspect,
        minSize: minSide,
      );
    });
  }

  Future<void> _exportCropped() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final src = _decodedImage;
      if (src == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }

      final srcW = src.width.toDouble();
      final srcH = src.height.toDouble();
      final orientedSize = _orientedImageSize();
      final maxSide = math.max(orientedSize.width, orientedSize.height);
      final scale = maxSide > 1600 ? (1600.0 / maxSide) : 1.0;

      final fullW = math.max(1, (orientedSize.width * scale).round());
      final fullH = math.max(1, (orientedSize.height * scale).round());

      final orientRecorder = ui.PictureRecorder();
      final orientCanvas = Canvas(
        orientRecorder,
        Rect.fromLTWH(0, 0, fullW.toDouble(), fullH.toDouble()),
      );
      orientCanvas.translate(fullW / 2, fullH / 2);
      if (_flipX) orientCanvas.scale(-1.0, 1.0);
      orientCanvas.rotate(_quarterTurns * math.pi / 2);

      final paint = Paint()
        ..filterQuality = FilterQuality.high
        ..colorFilter = ColorFilter.matrix(_buildColorMatrix());

      orientCanvas.drawImageRect(
        src,
        Rect.fromLTWH(0, 0, srcW, srcH),
        Rect.fromCenter(
          center: Offset.zero,
          width: srcW * scale,
          height: srcH * scale,
        ),
        paint,
      );

      final orientedImg =
          await orientRecorder.endRecording().toImage(fullW, fullH);

      final cropLeft = (_cropRect.left * fullW).clamp(0.0, fullW - 2.0);
      final cropTop = (_cropRect.top * fullH).clamp(0.0, fullH - 2.0);
      final cropW =
          math.max(1, (_cropRect.width * fullW).round().clamp(1, fullW));
      final cropH =
          math.max(1, (_cropRect.height * fullH).round().clamp(1, fullH));

      final cropRecorder = ui.PictureRecorder();
      final cropCanvas = Canvas(
        cropRecorder,
        Rect.fromLTWH(0, 0, cropW.toDouble(), cropH.toDouble()),
      );
      if (widget.isCircle) {
        final path = Path()
          ..addOval(Rect.fromLTWH(0, 0, cropW.toDouble(), cropH.toDouble()));
        cropCanvas.clipPath(path);
      }
      cropCanvas.drawImageRect(
        orientedImg,
        Rect.fromLTWH(cropLeft, cropTop, cropW.toDouble(), cropH.toDouble()),
        Rect.fromLTWH(0, 0, cropW.toDouble(), cropH.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );

      final croppedImg =
          await cropRecorder.endRecording().toImage(cropW, cropH);
      final byteData =
          await croppedImg.toByteData(format: ui.ImageByteFormat.png);

      orientedImg.dispose();
      croppedImg.dispose();

      if (byteData == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final pngBytes = byteData.buffer.asUint8List();
      final dataUri = encodeImageDataUri(pngBytes, filename: 'cropped.png');
      if (mounted) Navigator.of(context).pop(dataUri);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not crop photo. Try again.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final orientedSize = _orientedImageSize();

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
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          actions: [
            TextButton(
              onPressed: _resetEdits,
              child: const Text(
                'Reset',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
              ),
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
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Apply',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 6),
              const Text(
                'Drag corners or edges to frame cleanly',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(
                    builder: (_, constraints) {
                      final availW = constraints.maxWidth;
                      final availH = constraints.maxHeight;
                      final imgAspect = orientedSize.width /
                          math.max(1.0, orientedSize.height);
                      double stageW = availW;
                      double stageH = stageW / imgAspect;
                      if (stageH > availH) {
                        stageH = availH;
                        stageW = stageH * imgAspect;
                      }
                      final stageSize = Size(stageW, stageH);
                      final cropPx = Rect.fromLTWH(
                        _cropRect.left * stageW,
                        _cropRect.top * stageH,
                        _cropRect.width * stageW,
                        _cropRect.height * stageH,
                      );

                      return Center(
                        child: GestureDetector(
                          onPanStart: (d) =>
                              _dragMode = _hitTestHandle(d.localPosition, cropPx),
                          onPanUpdate: (d) => _handlePanUpdate(d, stageSize),
                          onPanEnd: (_) => _dragMode = _CropDragMode.none,
                          child: SizedBox(
                            width: stageW,
                            height: stageH,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned.fill(
                                  child: Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.diagonal3Values(
                                      _flipX ? -1.0 : 1.0,
                                      1.0,
                                      1.0,
                                    ),
                                    child: RotatedBox(
                                      quarterTurns: _quarterTurns,
                                      child: ColorFiltered(
                                        colorFilter: ColorFilter.matrix(
                                          _buildColorMatrix(),
                                        ),
                                        child: Image.memory(
                                          widget.imageBytes,
                                          fit: BoxFit.fill,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _CropOverlayPainter(
                                      cropRect: cropPx,
                                      isCircle: widget.isCircle,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E1320),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(
                    top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!widget.isCircle) ...[
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _presets.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final p = _presets[idx];
                            final active = (_lockedAspect == null &&
                                    p.ratio == null) ||
                                (_lockedAspect != null &&
                                    p.ratio != null &&
                                    (_lockedAspect! - p.ratio!).abs() < 0.02);
                            return GestureDetector(
                              onTap: () => _applyAspectPreset(p.ratio),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? EnnvoColors.primaryBlue
                                      : Colors.white10,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  p.label,
                                  style: TextStyle(
                                    color: active
                                        ? Colors.white
                                        : const Color(0xFFCBD5E1),
                                    fontSize: 12,
                                    fontWeight: active
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        const Icon(
                          Icons.wb_sunny_outlined,
                          color: Color(0xFFFBBF24),
                          size: 17,
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Light',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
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
                        const Icon(
                          Icons.contrast_rounded,
                          color: Color(0xFF38BDF8),
                          size: 17,
                        ),
                        Expanded(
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _quarterTurns = (_quarterTurns + 1) % 4;
                            });
                            _applyAspectPreset(_lockedAspect, recenter: true);
                          },
                          icon: const Icon(
                            Icons.rotate_right_rounded,
                            color: Colors.white,
                            size: 19,
                          ),
                          label: const Text(
                            'Rotate 90°',
                            style: TextStyle(color: Colors.white, fontSize: 12.5),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => setState(() => _flipX = !_flipX),
                          icon: Icon(
                            Icons.flip_rounded,
                            color:
                                _flipX ? EnnvoColors.skyAccent : Colors.white,
                            size: 19,
                          ),
                          label: Text(
                            'Flip',
                            style: TextStyle(
                              color:
                                  _flipX ? EnnvoColors.skyAccent : Colors.white,
                              fontSize: 12.5,
                            ),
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

class _CropOverlayPainter extends CustomPainter {
  final Rect cropRect;
  final bool isCircle;

  const _CropOverlayPainter({
    required this.cropRect,
    required this.isCircle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fullPath = Path()..addRect(Offset.zero & size);
    final holePath = Path();
    if (isCircle) {
      holePath.addOval(cropRect);
    } else {
      holePath.addRect(cropRect);
    }
    final mask = Path.combine(PathOperation.difference, fullPath, holePath);
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.58),
    );

    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    if (isCircle) {
      canvas.drawOval(cropRect, borderPaint);
    } else {
      canvas.drawRect(cropRect, borderPaint);
    }

    // Rule of thirds grid
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.34)
      ..strokeWidth = 0.8;
    final thirdW = cropRect.width / 3;
    final thirdH = cropRect.height / 3;
    canvas.drawLine(
      Offset(cropRect.left + thirdW, cropRect.top),
      Offset(cropRect.left + thirdW, cropRect.bottom),
      gridPaint,
    );
    canvas.drawLine(
      Offset(cropRect.left + thirdW * 2, cropRect.top),
      Offset(cropRect.left + thirdW * 2, cropRect.bottom),
      gridPaint,
    );
    canvas.drawLine(
      Offset(cropRect.left, cropRect.top + thirdH),
      Offset(cropRect.right, cropRect.top + thirdH),
      gridPaint,
    );
    canvas.drawLine(
      Offset(cropRect.left, cropRect.top + thirdH * 2),
      Offset(cropRect.right, cropRect.top + thirdH * 2),
      gridPaint,
    );

    // Bold corner L-handles
    final handlePaint = Paint()
      ..color = EnnvoColors.skyAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    const arm = 18.0;
    // Top-left
    canvas.drawLine(
      cropRect.topLeft,
      cropRect.topLeft + const Offset(arm, 0),
      handlePaint,
    );
    canvas.drawLine(
      cropRect.topLeft,
      cropRect.topLeft + const Offset(0, arm),
      handlePaint,
    );
    // Top-right
    canvas.drawLine(
      cropRect.topRight,
      cropRect.topRight - const Offset(arm, 0),
      handlePaint,
    );
    canvas.drawLine(
      cropRect.topRight,
      cropRect.topRight + const Offset(0, arm),
      handlePaint,
    );
    // Bottom-left
    canvas.drawLine(
      cropRect.bottomLeft,
      cropRect.bottomLeft + const Offset(arm, 0),
      handlePaint,
    );
    canvas.drawLine(
      cropRect.bottomLeft,
      cropRect.bottomLeft - const Offset(0, arm),
      handlePaint,
    );
    // Bottom-right
    canvas.drawLine(
      cropRect.bottomRight,
      cropRect.bottomRight - const Offset(arm, 0),
      handlePaint,
    );
    canvas.drawLine(
      cropRect.bottomRight,
      cropRect.bottomRight - const Offset(0, arm),
      handlePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) =>
      oldDelegate.cropRect != cropRect || oldDelegate.isCircle != isCircle;
}
