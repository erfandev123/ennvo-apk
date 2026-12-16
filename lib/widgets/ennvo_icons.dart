import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// High-precision scalloped blue Verified badge matching Web Ennvo `VerifiedBadge.tsx`.
class EnnvoVerifiedBadge extends StatelessWidget {
  final double size;
  const EnnvoVerifiedBadge({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _VerifiedBadgePainter(),
    );
  }
}

class _VerifiedBadgePainter extends CustomPainter {
  const _VerifiedBadgePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final path = Path()
      ..moveTo(22.25 * s, 12 * s)
      ..cubicTo(22.25 * s, 10.57 * s, 21.37 * s, 9.33 * s, 20.06 * s, 8.66 * s)
      ..cubicTo(20.52 * s, 7.27 * s, 20.26 * s, 5.76 * s, 19.25 * s, 4.75 * s)
      ..cubicTo(18.24 * s, 3.74 * s, 16.73 * s, 3.48 * s, 15.34 * s, 3.94 * s)
      ..cubicTo(14.67 * s, 2.63 * s, 13.43 * s, 1.75 * s, 12 * s, 1.75 * s)
      ..cubicTo(10.57 * s, 1.75 * s, 9.33 * s, 2.63 * s, 8.66 * s, 3.94 * s)
      ..cubicTo(7.27 * s, 3.48 * s, 5.76 * s, 3.74 * s, 4.75 * s, 4.75 * s)
      ..cubicTo(3.74 * s, 5.76 * s, 3.48 * s, 7.27 * s, 3.94 * s, 8.66 * s)
      ..cubicTo(2.63 * s, 9.33 * s, 1.75 * s, 10.57 * s, 1.75 * s, 12 * s)
      ..cubicTo(1.75 * s, 13.43 * s, 2.63 * s, 14.67 * s, 3.94 * s, 15.34 * s)
      ..cubicTo(3.48 * s, 16.73 * s, 3.74 * s, 18.24 * s, 4.75 * s, 19.25 * s)
      ..cubicTo(5.76 * s, 20.26 * s, 7.27 * s, 20.52 * s, 8.66 * s, 20.06 * s)
      ..cubicTo(9.33 * s, 21.37 * s, 10.57 * s, 22.25 * s, 12 * s, 22.25 * s)
      ..cubicTo(13.43 * s, 22.25 * s, 14.67 * s, 21.37 * s, 15.34 * s, 20.06 * s)
      ..cubicTo(16.73 * s, 20.52 * s, 18.24 * s, 20.26 * s, 19.25 * s, 19.25 * s)
      ..cubicTo(20.26 * s, 18.24 * s, 20.52 * s, 16.73 * s, 20.06 * s, 15.34 * s)
      ..cubicTo(21.37 * s, 14.67 * s, 22.25 * s, 13.43 * s, 22.25 * s, 12 * s)
      ..close();

    final rect = Offset.zero & size;

    // Subtle luminous sapphire outer aura for verified prestige
    final haloPaint = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.42)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.8 * s);
    canvas.drawPath(path, haloPaint);

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: [0.0, 0.34, 0.72, 1.0],
        colors: [
          Color(0xFF93C5FD),
          Color(0xFF38BDF8),
          Color(0xFF0A84FF),
          Color(0xFF1D4ED8),
        ],
      ).createShader(rect);
    canvas.drawPath(path, fillPaint);

    // Subtle upper glossy specular sheen inside badge
    canvas.save();
    canvas.clipPath(path);
    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.34),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.56));
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(10.5 * s, 6.2 * s),
        width: 17.5 * s,
        height: 9.5 * s,
      ),
      sheenPaint,
    );
    canvas.restore();

    // Crisp luminous inner edge highlight
    final rimPaint = Paint()
      ..color = const Color(0xFFE0F2FE).withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75 * s;
    canvas.drawPath(path, rimPaint);

    // Soft check drop shadow + crisp white checkmark
    final check = Path()
      ..moveTo(7.4 * s, 12.15 * s)
      ..lineTo(10.5 * s, 15.25 * s)
      ..lineTo(16.75 * s, 9.0 * s);

    canvas.drawPath(
      check.shift(Offset(0, 0.45 * s)),
      Paint()
        ..color = const Color(0xFF0F172A).withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.25 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final checkPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.15 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(check, checkPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Custom gold & deep-cobalt Founder/CEO crown badge.
class EnnvoCeoBadge extends StatelessWidget {
  final double size;
  final bool showLabel;
  const EnnvoCeoBadge({super.key, this.size = 16, this.showLabel = false});

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: const _CeoBadgePainter(),
    );
    if (!showLabel) return mark;
    return Tooltip(
      message: 'Ennvo CEO & Founder',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          const SizedBox(width: 4),
          const Text(
            'CEO',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF59E0B),
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _CeoBadgePainter extends CustomPainter {
  const _CeoBadgePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final shield = Path()
      ..moveTo(12 * s, 1.8 * s)
      ..lineTo(20.6 * s, 5.2 * s)
      ..cubicTo(21.1 * s, 12.4 * s, 18.2 * s, 18.6 * s, 12 * s, 22.2 * s)
      ..cubicTo(5.8 * s, 18.6 * s, 2.9 * s, 12.4 * s, 3.4 * s, 5.2 * s)
      ..close();

    canvas.drawPath(
      shield,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFDE047), Color(0xFFF59E0B), Color(0xFFD97706)],
        ).createShader(Offset.zero & size),
    );

    final crown = Path()
      ..moveTo(6.9 * s, 15.6 * s)
      ..lineTo(6.3 * s, 9.6 * s)
      ..lineTo(9.4 * s, 12.0 * s)
      ..lineTo(12.0 * s, 7.6 * s)
      ..lineTo(14.6 * s, 12.0 * s)
      ..lineTo(17.7 * s, 9.6 * s)
      ..lineTo(17.1 * s, 15.6 * s)
      ..close();
    canvas.drawPath(crown, Paint()..color = const Color(0xFF0F172A));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Custom violet-cyan Creator sparkle emblem badge.
class EnnvoCreatorBadge extends StatelessWidget {
  final double size;
  const EnnvoCreatorBadge({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Verified Creator',
      child: CustomPaint(
        size: Size.square(size),
        painter: const _CreatorBadgePainter(),
      ),
    );
  }
}

class _CreatorBadgePainter extends CustomPainter {
  const _CreatorBadgePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final hex = Path()
      ..moveTo(12 * s, 1.8 * s)
      ..lineTo(20.4 * s, 6.8 * s)
      ..lineTo(20.4 * s, 17.2 * s)
      ..lineTo(12 * s, 22.2 * s)
      ..lineTo(3.6 * s, 17.2 * s)
      ..lineTo(3.6 * s, 6.8 * s)
      ..close();

    canvas.drawPath(
      hex,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFA855F7), Color(0xFF6366F1), Color(0xFF06B6D4)],
        ).createShader(Offset.zero & size),
    );

    final star = Path()
      ..moveTo(12 * s, 6.3 * s)
      ..quadraticBezierTo(12.6 * s, 11.4 * s, 17.7 * s, 12 * s)
      ..quadraticBezierTo(12.6 * s, 12.6 * s, 12 * s, 17.7 * s)
      ..quadraticBezierTo(11.4 * s, 12.6 * s, 6.3 * s, 12 * s)
      ..quadraticBezierTo(11.4 * s, 11.4 * s, 12 * s, 6.3 * s)
      ..close();
    canvas.drawPath(star, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Renders all active badges (Verified, CEO, Creator) cleanly inline.
class EnnvoUserBadges extends StatelessWidget {
  final bool isVerified;
  final bool isCeo;
  final bool isCreator;
  final double size;

  const EnnvoUserBadges({
    super.key,
    this.isVerified = false,
    this.isCeo = false,
    this.isCreator = false,
    this.size = 15,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVerified && !isCeo && !isCreator) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isVerified) ...[
          const SizedBox(width: 4),
          EnnvoVerifiedBadge(size: size),
        ],
        if (isCeo) ...[
          const SizedBox(width: 3.5),
          EnnvoCeoBadge(size: size),
        ],
        if (isCreator) ...[
          const SizedBox(width: 3.5),
          EnnvoCreatorBadge(size: size),
        ],
      ],
    );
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
  final bool glow;

  const EnnvoBookmarkIcon({
    super.key,
    this.size = 27,
    required this.color,
    this.filled = false,
    this.glow = true,
  });

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return CustomPaint(
        size: Size.square(size),
        painter: _FilledBookmarkPainter(color: color, glow: glow),
      );
    }
    return EnnvoSvgIcon('bookmark.svg', size: size, color: color);
  }
}

class _FilledBookmarkPainter extends CustomPainter {
  final Color color;
  final bool glow;

  const _FilledBookmarkPainter({required this.color, required this.glow});

  @override
  void paint(Canvas canvas, Size size) {
    // Matches assets/svg/bookmark.svg outer rounded contour (1024x1024 viewBox)
    final s = size.width / 1024.0;
    final path = Path()
      ..moveTo(512 * s, 53.33 * s)
      ..cubicTo(645 * s, 53.33 * s, 705 * s, 56.32 * s, 751.36 * s, 80.09 * s)
      ..cubicTo(797 * s, 103 * s, 835 * s, 141 * s, 858.58 * s, 187.31 * s)
      ..cubicTo(882.3 * s, 234 * s, 885.33 * s, 294 * s, 885.33 * s, 425.22 * s)
      ..lineTo(885.33 * s, 938.67 * s)
      ..cubicTo(885.33 * s, 962.5 * s, 860.0 * s, 978.0 * s, 839.04 * s, 967.25 * s)
      ..lineTo(741.93 * s, 918.74 * s)
      ..cubicTo(650.71 * s, 873.13 * s, 610.56 * s, 853.38 * s, 569.05 * s, 845.61 * s)
      ..cubicTo(531.0 * s, 838.5 * s, 493.0 * s, 838.5 * s, 454.95 * s, 845.61 * s)
      ..cubicTo(413.44 * s, 853.38 * s, 373.29 * s, 873.13 * s, 282.07 * s, 918.74 * s)
      ..lineTo(184.96 * s, 967.30 * s)
      ..cubicTo(164.0 * s, 978.0 * s, 138.67 * s, 962.5 * s, 138.67 * s, 938.67 * s)
      ..lineTo(138.67 * s, 425.22 * s)
      ..cubicTo(138.67 * s, 294 * s, 141.7 * s, 234 * s, 165.42 * s, 187.31 * s)
      ..cubicTo(189 * s, 141 * s, 227 * s, 103 * s, 272.64 * s, 80.09 * s)
      ..cubicTo(319 * s, 56.32 * s, 379 * s, 53.33 * s, 512 * s, 53.33 * s)
      ..close();

    if (glow) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.42)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.5),
      );
    }
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant _FilledBookmarkPainter old) =>
      old.color != color || old.glow != glow;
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
  final bool glow;

  const EnnvoHeartIcon({
    super.key,
    this.size = 29,
    required this.color,
    this.filled = false,
    this.glow = true,
  });

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return CustomPaint(
        size: Size.square(size),
        painter: _FilledHeartPainter(color: color, glow: glow),
      );
    }
    return EnnvoSvgIcon('heart.svg', size: size, color: color);
  }
}

class _FilledHeartPainter extends CustomPainter {
  final Color color;
  final bool glow;

  const _FilledHeartPainter({required this.color, required this.glow});

  @override
  void paint(Canvas canvas, Size size) {
    // Matches assets/svg/heart.svg outer rounded contour (1024x1024 viewBox)
    final s = size.width / 1024.0;
    final path = Path()
      ..moveTo(511.91 * s, 162.56 * s)
      ..cubicTo(560.13 * s, 112.85 * s, 622.85 * s, 95.15 * s, 683.14 * s, 96.0 * s)
      ..cubicTo(826.28 * s, 98.13 * s, 970.67 * s, 215.0 * s, 970.67 * s, 384.0 * s)
      ..cubicTo(970.67 * s, 547.07 * s, 866.35 * s, 683.09 * s, 762.67 * s, 775.85 * s)
      ..cubicTo(715.0 * s, 818.5 * s, 664.0 * s, 855.6 * s, 612.91 * s, 885.59 * s)
      ..cubicTo(591.06 * s, 898.39 * s, 571.43 * s, 908.50 * s, 555.48 * s, 915.54 * s)
      ..cubicTo(547.50 * s, 919.04 * s, 540.12 * s, 921.94 * s, 533.50 * s, 924.07 * s)
      ..cubicTo(527.70 * s, 925.87 * s, 519.85 * s, 928.0 * s, 512.0 * s, 928.0 * s)
      ..cubicTo(504.19 * s, 928.0 * s, 496.30 * s, 925.87 * s, 490.50 * s, 924.03 * s)
      ..cubicTo(483.88 * s, 921.90 * s, 476.50 * s, 919.0 * s, 468.52 * s, 915.54 * s)
      ..cubicTo(452.57 * s, 908.50 * s, 432.94 * s, 898.39 * s, 411.14 * s, 885.59 * s)
      ..cubicTo(360.0 * s, 855.6 * s, 309.0 * s, 818.5 * s, 261.33 * s, 775.85 * s)
      ..cubicTo(157.65 * s, 683.09 * s, 53.33 * s, 547.07 * s, 53.33 * s, 384.0 * s)
      ..cubicTo(53.33 * s, 215.34 * s, 197.42 * s, 96.0 * s, 341.33 * s, 96.0 * s)
      ..cubicTo(400.0 * s, 96.0 * s, 463.36 * s, 112.94 * s, 511.91 * s, 162.56 * s)
      ..close();

    if (glow) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.44)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.5),
      );
    }
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant _FilledHeartPainter old) =>
      old.color != color || old.glow != glow;
}

class EnnvoRepostIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool active;

  const EnnvoRepostIcon({
    super.key,
    this.size = 27,
    required this.color,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _RoundedRepostPainter(color: color, active: active),
    );
  }
}

class _RoundedRepostPainter extends CustomPainter {
  final Color color;
  final bool active;

  const _RoundedRepostPainter({required this.color, required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (active ? 2.35 : 2.1) * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (active) {
      final glowPaint = Paint()
        ..color = color.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2 * s
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5);
      _drawArrows(canvas, s, glowPaint);
    }
    _drawArrows(canvas, s, paint);
  }

  void _drawArrows(Canvas canvas, double s, Paint paint) {
    // Top smooth loop going right + rounded arrowhead
    final top = Path()
      ..moveTo(4.2 * s, 11.4 * s)
      ..lineTo(4.2 * s, 9.6 * s)
      ..cubicTo(4.2 * s, 6.9 * s, 6.2 * s, 5.4 * s, 9.2 * s, 5.4 * s)
      ..lineTo(18.6 * s, 5.4 * s);
    canvas.drawPath(top, paint);

    final topHead = Path()
      ..moveTo(15.9 * s, 2.9 * s)
      ..lineTo(19.0 * s, 5.4 * s)
      ..lineTo(15.9 * s, 7.9 * s);
    canvas.drawPath(topHead, paint);

    // Bottom smooth loop going left + rounded arrowhead
    final bottom = Path()
      ..moveTo(19.8 * s, 12.6 * s)
      ..lineTo(19.8 * s, 14.4 * s)
      ..cubicTo(19.8 * s, 17.1 * s, 17.8 * s, 18.6 * s, 14.8 * s, 18.6 * s)
      ..lineTo(5.4 * s, 18.6 * s);
    canvas.drawPath(bottom, paint);

    final bottomHead = Path()
      ..moveTo(8.1 * s, 21.1 * s)
      ..lineTo(5.0 * s, 18.6 * s)
      ..lineTo(8.1 * s, 16.1 * s);
    canvas.drawPath(bottomHead, paint);
  }

  @override
  bool shouldRepaint(covariant _RoundedRepostPainter old) =>
      old.color != color || old.active != active;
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

/// Crisp vector Ennvo symbol mark matching the rounded cursive "E" + double eyebrow arches.
class EnnvoSymbolMark extends StatelessWidget {
  final double size;
  final Color color;

  const EnnvoSymbolMark({
    super.key,
    this.size = 86,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _EnnvoSymbolPainter(color: color),
    );
  }
}

class _EnnvoSymbolPainter extends CustomPainter {
  final Color color;

  const _EnnvoSymbolPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100.0;

    // Left eyebrow arch
    final browPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.4 * s
      ..strokeCap = StrokeCap.round;

    final leftBrow = Path()
      ..moveTo(36.0 * s, 21.5 * s)
      ..quadraticBezierTo(40.0 * s, 14.2 * s, 45.2 * s, 19.6 * s);
    canvas.drawPath(leftBrow, browPaint);

    // Right eyebrow arch
    final rightBrow = Path()
      ..moveTo(57.2 * s, 17.8 * s)
      ..quadraticBezierTo(62.2 * s, 11.4 * s, 67.2 * s, 17.4 * s);
    canvas.drawPath(rightBrow, browPaint);

    // Outer smooth curved E body
    final bodyPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final body = Path()
      // Top arm rounded cap right -> outer left curve -> bottom arm rounded cap right
      ..moveTo(71.5 * s, 25.0 * s)
      ..cubicTo(78.2 * s, 25.0 * s, 81.2 * s, 30.2 * s, 79.4 * s, 36.2 * s)
      ..cubicTo(77.6 * s, 41.2 * s, 72.5 * s, 42.6 * s, 63.0 * s, 42.4 * s)
      ..cubicTo(48.5 * s, 42.2 * s, 39.2 * s, 46.2 * s, 34.4 * s, 56.5 * s)
      // Inner sweep connecting middle bar
      ..cubicTo(39.0 * s, 49.0 * s, 47.0 * s, 46.2 * s, 59.5 * s, 46.4 * s)
      ..cubicTo(70.5 * s, 46.6 * s, 75.0 * s, 50.2 * s, 74.2 * s, 55.8 * s)
      ..cubicTo(73.4 * s, 61.2 * s, 67.8 * s, 63.0 * s, 56.8 * s, 62.5 * s)
      ..cubicTo(47.2 * s, 62.1 * s, 43.2 * s, 64.4 * s, 44.2 * s, 69.2 * s)
      ..cubicTo(45.4 * s, 74.6 * s, 53.0 * s, 76.2 * s, 67.2 * s, 74.2 * s)
      ..cubicTo(78.5 * s, 72.6 * s, 85.4 * s, 75.8 * s, 84.5 * s, 82.8 * s)
      ..cubicTo(83.6 * s, 89.2 * s, 74.0 * s, 93.2 * s, 58.2 * s, 93.2 * s)
      ..cubicTo(33.2 * s, 93.2 * s, 20.5 * s, 78.8 * s, 20.5 * s, 57.5 * s)
      ..cubicTo(20.5 * s, 35.8 * s, 36.8 * s, 25.0 * s, 62.0 * s, 25.0 * s)
      ..close();

    canvas.drawPath(body, bodyPaint);
  }

  @override
  bool shouldRepaint(covariant _EnnvoSymbolPainter old) => old.color != color;
}

