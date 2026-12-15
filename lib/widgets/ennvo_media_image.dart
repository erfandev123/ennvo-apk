import 'dart:convert';
import 'dart:typed_data';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Unified image renderer supporting HTTP(S) network images (via CachedNetworkImage)
/// and compressed `data:image/...;base64,...` URIs uploaded directly from Android devices.
class EnnvoMediaImage extends StatelessWidget {
  static final Map<String, Uint8List> _decodedCache = {};

  final String source;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final WidgetBuilder? placeholder;
  final WidgetBuilder? errorWidget;

  const EnnvoMediaImage({
    super.key,
    required this.source,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.memCacheWidth,
    this.memCacheHeight,
    this.placeholder,
    this.errorWidget,
  });

  static Uint8List? _decodeDataUri(String uri) {
    final existing = _decodedCache[uri];
    if (existing != null) return existing;
    try {
      final commaIdx = uri.indexOf(',');
      if (commaIdx == -1) return null;
      final bytes = base64Decode(uri.substring(commaIdx + 1));
      if (_decodedCache.length > 48) {
        _decodedCache.remove(_decodedCache.keys.first);
      }
      _decodedCache[uri] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      return errorWidget?.call(context) ?? const SizedBox.shrink();
    }

    if (trimmed.startsWith('data:image')) {
      final bytes = _decodeDataUri(trimmed);
      if (bytes == null || bytes.isEmpty) {
        return errorWidget?.call(context) ?? const SizedBox.shrink();
      }
      return Image.memory(
        bytes,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        cacheWidth: memCacheWidth,
        cacheHeight: memCacheHeight,
        errorBuilder: (ctx, _, __) => errorWidget?.call(ctx) ?? const SizedBox.shrink(),
      );
    }

    return CachedNetworkImage(
      imageUrl: trimmed,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      memCacheWidth: memCacheWidth,
      memCacheHeight: memCacheHeight,
      placeholder: placeholder != null ? (ctx, _) => placeholder!(ctx) : null,
      errorWidget: errorWidget != null ? (ctx, _, __) => errorWidget!(ctx) : null,
    );
  }
}
