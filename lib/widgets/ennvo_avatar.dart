import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../theme/ennvo_theme.dart';

class EnnvoAvatar extends StatelessWidget {
  final String imageUrl;
  final String fallbackName;
  final double radius;
  final bool showOnlineDot;
  final bool isOnline;
  final Color? ringColor;
  final double ringWidth;

  const EnnvoAvatar({
    super.key,
    required this.imageUrl,
    this.fallbackName = 'E',
    this.radius = 20,
    this.showOnlineDot = false,
    this.isOnline = false,
    this.ringColor,
    this.ringWidth = 2,
  });

  @override
  Widget build(BuildContext context) {
    final initial = fallbackName.trim().isNotEmpty ? fallbackName.trim()[0].toUpperCase() : 'E';
    final cachePx = (radius * 4).clamp(72, 240).toInt();

    Widget circle = Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: EnnvoColors.softBlueWash,
        border: ringColor != null ? Border.all(color: ringColor!, width: ringWidth) : null,
      ),
      child: ClipOval(
        child: imageUrl.trim().isNotEmpty
            ? CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                memCacheWidth: cachePx,
                memCacheHeight: cachePx,
                placeholder: (_, __) => Center(
                  child: Text(
                    initial,
                    style: TextStyle(
                      color: EnnvoColors.royalBlue,
                      fontWeight: FontWeight.w600,
                      fontSize: radius * 0.72,
                    ),
                  ),
                ),
                errorWidget: (_, __, ___) => Center(
                  child: Text(
                    initial,
                    style: TextStyle(
                      color: EnnvoColors.royalBlue,
                      fontWeight: FontWeight.w600,
                      fontSize: radius * 0.72,
                    ),
                  ),
                ),
              )
            : Center(
                child: Text(
                  initial,
                  style: TextStyle(
                    color: EnnvoColors.royalBlue,
                    fontWeight: FontWeight.w600,
                    fontSize: radius * 0.72,
                  ),
                ),
              ),
      ),
    );

    if (!showOnlineDot || !isOnline) return circle;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        circle,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: radius * 0.56,
            height: radius * 0.56,
            decoration: BoxDecoration(
              color: EnnvoColors.success,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.8),
            ),
          ),
        ),
      ],
    );
  }
}
