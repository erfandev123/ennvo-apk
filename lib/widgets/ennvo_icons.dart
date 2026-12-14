import 'package:flutter/material.dart';
import '../theme/ennvo_theme.dart';

class EnnvoVerifiedBadge extends StatelessWidget {
  final double size;
  const EnnvoVerifiedBadge({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.verified_rounded, size: size, color: EnnvoColors.primaryBlue);
  }
}

class EnnvoNavHomeIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled;

  const EnnvoNavHomeIcon({
    super.key,
    this.size = 23,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _NavHomePainter(color: color, filled: filled),
    );
  }
}

class _NavHomePainter extends CustomPainter {
  final Color color;
  final bool filled;
  const _NavHomePainter({required this.color, required this.filled});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final path = Path()
      ..moveTo(10.87 * s, 2.45 * s)
      ..cubicTo(11.54 * s, 1.87 * s, 12.46 * s, 1.87 * s, 13.13 * s, 2.45 * s)
      ..lineTo(20.38 * s, 8.79 * s)
      ..cubicTo(21.15 * s, 9.47 * s, 21.50 * s, 10.49 * s, 21.30 * s, 11.49 * s)
      ..lineTo(20.00 * s, 18.00 * s)
      ..cubicTo(19.69 * s, 19.74 * s, 18.58 * s, 21.0 * s, 16.81 * s, 21.0 * s)
      ..lineTo(14.50 * s, 21.0 * s)
      ..cubicTo(13.81 * s, 21.0 * s, 13.25 * s, 20.44 * s, 13.25 * s, 19.75 * s)
      ..lineTo(13.25 * s, 15.50 * s)
      ..cubicTo(13.25 * s, 14.81 * s, 12.69 * s, 14.25 * s, 12.00 * s, 14.25 * s)
      ..cubicTo(11.31 * s, 14.25 * s, 10.75 * s, 14.81 * s, 10.75 * s, 15.50 * s)
      ..lineTo(10.75 * s, 19.75 * s)
      ..cubicTo(10.75 * s, 20.44 * s, 10.19 * s, 21.0 * s, 9.50 * s, 21.0 * s)
      ..lineTo(7.19 * s, 21.0 * s)
      ..cubicTo(5.42 * s, 21.0 * s, 4.31 * s, 19.74 * s, 4.00 * s, 18.00 * s)
      ..lineTo(2.70 * s, 11.49 * s)
      ..cubicTo(2.50 * s, 10.49 * s, 2.85 * s, 9.47 * s, 3.62 * s, 8.79 * s)
      ..close();

    final paint = Paint()
      ..color = color
      ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = (filled ? 2.4 : 2.15) * s
      ..strokeCap = StrokeCap.round
      ..strokeLinejoin = StrokeLinejoin.round;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _NavHomePainter old) => old.color != color || old.filled != filled;
}

class EnnvoNavFeedIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled;

  const EnnvoNavFeedIcon({
    super.key,
    this.size = 23,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _NavFeedPainter(color: color, filled: filled),
    );
  }
}

class _NavFeedPainter extends CustomPainter {
  final Color color;
  final bool filled;
  const _NavFeedPainter({required this.color, required this.filled});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (filled ? 2.35 : 2.15) * s
      ..strokeCap = StrokeCap.round
      ..strokeLinejoin = StrokeLinejoin.round;

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(3.5 * s, 2.5 * s, 17 * s, 19 * s), Radius.circular(5.2 * s)),
      stroke,
    );
    canvas.drawLine(Offset(7.5 * s, 6.8 * s), Offset(13.0 * s, 6.8 * s), stroke);

    final innerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(6.5 * s, 10.5 * s, 11 * s, 8 * s),
      Radius.circular(2.8 * s),
    );
    if (filled) {
      canvas.drawRRect(innerRect, Paint()..color = color..style = PaintingStyle.fill);
    } else {
      canvas.drawRRect(innerRect, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _NavFeedPainter old) => old.color != color || old.filled != filled;
}

class EnnvoNavMessageIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled;

  const EnnvoNavMessageIcon({
    super.key,
    this.size = 23,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _NavMessagePainter(color: color, filled: filled),
    );
  }
}

class _NavMessagePainter extends CustomPainter {
  final Color color;
  final bool filled;
  const _NavMessagePainter({required this.color, required this.filled});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (filled ? 2.5 : 2.1) * s
      ..strokeCap = StrokeCap.round
      ..strokeLinejoin = StrokeLinejoin.round;

    final plane = Path()
      ..moveTo(7.4 * s, 6.32 * s)
      ..lineTo(15.89 * s, 2.47 * s)
      ..cubicTo(19.70 * s, 0.75 * s, 21.77 * s, 2.83 * s, 20.06 * s, 6.64 * s)
      ..lineTo(16.21 * s, 15.13 * s)
      ..cubicTo(14.31 * s, 19.34 * s, 11.20 * s, 19.34 * s, 9.30 * s, 15.13 * s)
      ..lineTo(8.15 * s, 12.59 * s)
      ..lineTo(5.61 * s, 11.44 * s)
      ..cubicTo(1.41 * s, 9.54 * s, 1.41 * s, 6.44 * s, 5.61 * s, 4.54 * s)
      ..lineTo(7.4 * s, 6.32 * s)
      ..close();

    canvas.drawPath(plane, paint);
    canvas.drawLine(Offset(8.33 * s, 12.18 * s), Offset(12.07 * s, 8.43 * s), paint);
  }

  @override
  bool shouldRepaint(covariant _NavMessagePainter old) => old.color != color || old.filled != filled;
}

class EnnvoIonChatIcon extends StatelessWidget {
  final double size;
  final Color color;
  const EnnvoIonChatIcon({super.key, this.size = 28, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _IonChatPainter(color: color),
    );
  }
}

class _IonChatPainter extends CustomPainter {
  final Color color;
  const _IonChatPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * s
      ..strokeCap = StrokeCap.round
      ..strokeLinejoin = StrokeLinejoin.round;

    final bubble = Path()
      ..moveTo(21 * s, 11.5 * s)
      ..cubicTo(21 * s, 6.80558 * s, 16.9706 * s, 3.0 * s, 12 * s, 3.0 * s)
      ..cubicTo(7.02944 * s, 3.0 * s, 3.0 * s, 6.80558 * s, 3.0 * s, 11.5 * s)
      ..cubicTo(3.0 * s, 13.73 * s, 3.92 * s, 15.75 * s, 5.42 * s, 17.25 * s)
      ..lineTo(4.0 * s, 21.0 * s)
      ..lineTo(8.35 * s, 19.72 * s)
      ..cubicTo(9.49 * s, 20.16 * s, 10.72 * s, 20.4 * s, 12.0 * s, 20.4 * s)
      ..cubicTo(16.9706 * s, 20.4 * s, 21 * s, 16.1944 * s, 21 * s, 11.5 * s)
      ..close();

    canvas.drawPath(bubble, outline);
    canvas.drawLine(Offset(8.2 * s, 10.2 * s), Offset(15.8 * s, 10.2 * s), outline);
    canvas.drawLine(Offset(8.2 * s, 13.6 * s), Offset(13.2 * s, 13.6 * s), outline);
  }

  @override
  bool shouldRepaint(covariant _IonChatPainter old) => old.color != color;
}

class EnnvoIonShareIcon extends StatelessWidget {
  final double size;
  final Color color;
  const EnnvoIonShareIcon({super.key, this.size = 28, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _IonSharePainter(color: color),
    );
  }
}

class _IonSharePainter extends CustomPainter {
  final Color color;
  const _IonSharePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * s
      ..strokeCap = StrokeCap.round
      ..strokeLinejoin = StrokeLinejoin.round;

    final path = Path()
      ..moveTo(14.5 * s, 3.8 * s)
      ..lineTo(21.2 * s, 10.5 * s)
      ..lineTo(14.5 * s, 17.2 * s)
      ..lineTo(14.5 * s, 13.3 * s)
      ..cubicTo(9.2 * s, 13.3 * s, 5.2 * s, 15.1 * s, 2.8 * s, 19.6 * s)
      ..cubicTo(3.8 * s, 12.9 * s, 7.6 * s, 8.2 * s, 14.5 * s, 7.7 * s)
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _IonSharePainter old) => old.color != color;
}
