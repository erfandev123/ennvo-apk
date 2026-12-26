import 'package:flutter/material.dart';
import '../theme/ennvo_theme.dart';
import 'ennvo_auto_loop_video.dart';
import 'ennvo_media_image.dart';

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
    final diameter = radius * 2;
    final cachePx = (radius * 4).clamp(80, 260).toInt();

    Widget fallbackWidget(BuildContext _) => Container(
          width: diameter,
          height: diameter,
          color: EnnvoColors.softBlueWash,
          alignment: Alignment.center,
          child: Text(
            initial,
            style: TextStyle(
              color: EnnvoColors.royalBlue,
              fontWeight: FontWeight.w600,
              fontSize: radius * 0.72,
            ),
          ),
        );

    final Widget innerPhoto = SizedBox(
      width: diameter,
      height: diameter,
      child: ClipOval(
        child: imageUrl.trim().isNotEmpty
            ? (isEnnvoVideoMediaUrl(imageUrl)
                ? EnnvoAutoLoopVideo(
                    url: imageUrl,
                    fit: BoxFit.cover,
                    fallback: fallbackWidget(context),
                  )
                : Transform.scale(
                    scale: 1.04,
                    child: EnnvoMediaImage(
                      source: imageUrl,
                      width: diameter,
                      height: diameter,
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      memCacheWidth: cachePx,
                      placeholder: fallbackWidget,
                      errorWidget: fallbackWidget,
                    ),
                  ))
            : fallbackWidget(context),
      ),
    );

    final Widget circle = ringColor == null
        ? innerPhoto
        : SizedBox(
            width: diameter,
            height: diameter,
            child: Stack(
              fit: StackFit.expand,
              children: [
                innerPhoto,
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: ringColor!,
                        width: ringWidth,
                        strokeAlign: BorderSide.strokeAlignInside,
                      ),
                    ),
                  ),
                ),
              ],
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
            width: radius * 0.54,
            height: radius * 0.54,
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
