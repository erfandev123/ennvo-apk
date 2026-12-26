import 'package:flutter/material.dart';

/// Deterministic multi-color accents for Reel Like & Favorite buttons
/// so each reel feels lively instead of repeating a single blue tint.
const List<Color> _kLikePalette = <Color>[
  Color(0xFF0A84FF), // Blue
  Color(0xFFEC4899), // Pink
  Color(0xFFFF2D55), // Red
  Color(0xFFFACC15), // Yellow
  Color(0xFF8B5CF6), // Purple
  Color(0xFF10B981), // Emerald
  Color(0xFF06B6D4), // Cyan
  Color(0xFFF97316), // Orange
];

const List<Color> _kFavoritePalette = <Color>[
  Color(0xFFFACC15), // Gold
  Color(0xFFFB7185), // Rose
  Color(0xFFA78BFA), // Violet
  Color(0xFF2DD4BF), // Teal
  Color(0xFFF59E0B), // Amber
  Color(0xFF38BDF8), // Sky
];

int _stableIndex(String id, int length) {
  if (id.isEmpty || length <= 0) return 0;
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return hash % length;
}

Color reelLikeColor(String reelId) => _kLikePalette[_stableIndex(reelId, _kLikePalette.length)];

Color reelFavoriteColor(String reelId) =>
    _kFavoritePalette[_stableIndex('fav_$reelId', _kFavoritePalette.length)];
