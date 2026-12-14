import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../theme/ennvo_theme.dart';

class EnnvoVerifiedBadge extends StatelessWidget {
  final double size;
  const EnnvoVerifiedBadge({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.verified_rounded, size: size, color: EnnvoColors.primaryBlue);
  }
}

/// Core asset-backed SVG renderer for the 15 user-provided Ennvo SVGs in `assets/svg/`.
class EnnvoSvgIcon extends StatelessWidget {
  final String assetName;
  final double size;
  final Color color;

  const EnnvoSvgIcon(
    this.assetName, {
    super.key,
    this.size = 22,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/svg/$assetName',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}

class EnnvoBookmarkIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled;

  const EnnvoBookmarkIcon({
    super.key,
    this.size = 25,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return Icon(Icons.bookmark_rounded, size: size + 2, color: color);
    }
    return EnnvoSvgIcon('bookmark.svg', size: size, color: color);
  }
}

class EnnvoBrowseIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoBrowseIcon({super.key, this.size = 16, required this.color});

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon('browse.svg', size: size, color: color);
}

class EnnvoEyeToggleIcon extends StatelessWidget {
  final bool obscureText;
  final double size;
  final Color color;

  const EnnvoEyeToggleIcon({
    super.key,
    required this.obscureText,
    this.size = 20,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon(
        obscureText ? 'closed_eye.svg' : 'eye.svg',
        size: size,
        color: color,
      );
}

class EnnvoDeleteIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoDeleteIcon({super.key, this.size = 20, required this.color});

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon('delete.svg', size: size, color: color);
}

class EnnvoExportIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoExportIcon({super.key, this.size = 21, required this.color});

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon('export.svg', size: size, color: color);
}

class EnnvoHeartIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled;

  const EnnvoHeartIcon({
    super.key,
    this.size = 27,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return Icon(Icons.favorite_rounded, size: size + 2, color: color);
    }
    return EnnvoSvgIcon('heart.svg', size: size, color: color);
  }
}

class EnnvoMicIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoMicIcon({super.key, this.size = 20, required this.color});

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon('microphone.svg', size: size, color: color);
}

class EnnvoMutualFollowingIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoMutualFollowingIcon({super.key, this.size = 20, required this.color});

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon('mutual_following.svg', size: size, color: color);
}

class EnnvoSearchIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool bold;

  const EnnvoSearchIcon({
    super.key,
    this.size = 20,
    required this.color,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon(
        bold ? 'search_2.svg' : 'search_1.svg',
        size: size,
        color: color,
      );
}

class EnnvoSettingsIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoSettingsIcon({super.key, this.size = 21, required this.color});

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon('settings.svg', size: size, color: color);
}

class EnnvoSendIcon extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoSendIcon({super.key, this.size = 21, required this.color});

  @override
  Widget build(BuildContext context) => EnnvoSvgIcon('send.svg', size: size, color: color);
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
    final outer = Path()
      ..moveTo(10.87 * s, 2.65 * s)
      ..cubicTo(11.54 * s, 2.07 * s, 12.46 * s, 2.07 * s, 13.13 * s, 2.65 * s)
      ..lineTo(20.38 * s, 8.99 * s)
      ..cubicTo(21.15 * s, 9.67 * s, 21.50 * s, 10.69 * s, 21.30 * s, 11.69 * s)
      ..lineTo(20.00 * s, 18.20 * s)
      ..cubicTo(19.69 * s, 19.86 * s, 18.58 * s, 21.1 * s, 16.81 * s, 21.1 * s)
      ..lineTo(7.19 * s, 21.1 * s)
      ..cubicTo(5.42 * s, 21.1 * s, 4.31 * s, 19.86 * s, 4.00 * s, 18.20 * s)
      ..lineTo(2.70 * s, 11.69 * s)
      ..cubicTo(2.50 * s, 10.69 * s, 2.85 * s, 9.67 * s, 3.62 * s, 8.99 * s)
      ..close();

    if (filled) {
      final doorCutout = Path()
        ..addRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(9.7 * s, 13.4 * s, 4.6 * s, 7.8 * s),
            topLeft: Radius.circular(2.3 * s),
            topRight: Radius.circular(2.3 * s),
          ),
        );
      final combined = Path.combine(PathOperation.difference, outer, doorCutout);
      canvas.drawPath(
        combined,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    } else {
      final stroke = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.05 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(outer, stroke);
      canvas.drawLine(Offset(9.8 * s, 16.4 * s), Offset(14.2 * s, 16.4 * s), stroke);
    }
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
      ..strokeWidth = (filled ? 2.25 : 2.05) * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(3.5 * s, 2.8 * s, 17 * s, 18.4 * s), Radius.circular(5.2 * s)),
      stroke,
    );
    canvas.drawLine(Offset(7.5 * s, 7.1 * s), Offset(13.0 * s, 7.1 * s), stroke);

    final innerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(6.5 * s, 10.6 * s, 11 * s, 7.6 * s),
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
    return EnnvoSvgIcon('send.svg', size: size + (filled ? 1 : 0), color: color);
  }
}

class EnnvoIonChatIcon extends StatelessWidget {
  final double size;
  final Color color;
  const EnnvoIonChatIcon({super.key, this.size = 28, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    return EnnvoSvgIcon('chat_bubble.svg', size: size, color: color);
  }
}

class EnnvoIonShareIcon extends StatelessWidget {
  final double size;
  final Color color;
  const EnnvoIonShareIcon({super.key, this.size = 27, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    return EnnvoSvgIcon('share.svg', size: size, color: color);
  }
}
