import 'dart:math' as math;

class CityPreset {
  final String label;
  final String city;
  final String country;
  final double lat;
  final double lng;

  const CityPreset({
    required this.label,
    required this.city,
    required this.country,
    required this.lat,
    required this.lng,
  });
}

const List<CityPreset> kEnnvoCityPresets = [
  CityPreset(label: 'Dhaka, Bangladesh', city: 'Dhaka', country: 'Bangladesh', lat: 23.8103, lng: 90.4125),
  CityPreset(label: 'Chattogram, Bangladesh', city: 'Chattogram', country: 'Bangladesh', lat: 22.3569, lng: 91.7832),
  CityPreset(label: 'Sylhet, Bangladesh', city: 'Sylhet', country: 'Bangladesh', lat: 24.8949, lng: 91.8687),
  CityPreset(label: 'Cumilla, Bangladesh', city: 'Cumilla', country: 'Bangladesh', lat: 23.4607, lng: 91.1809),
  CityPreset(label: 'Brahmanbaria, Bangladesh', city: 'Brahmanbaria', country: 'Bangladesh', lat: 23.9571, lng: 91.1115),
  CityPreset(label: 'Kolkata, India', city: 'Kolkata', country: 'India', lat: 22.5726, lng: 88.3639),
  CityPreset(label: 'London, UK', city: 'London', country: 'UK', lat: 51.5072, lng: -0.1276),
  CityPreset(label: 'New York, USA', city: 'New York', country: 'USA', lat: 40.7128, lng: -74.0060),
];

class ResolvedLocation {
  final String location;
  final String city;
  final String country;
  final double? lat;
  final double? lng;

  const ResolvedLocation({
    required this.location,
    required this.city,
    required this.country,
    this.lat,
    this.lng,
  });
}

ResolvedLocation resolveLocationMeta(String rawLocation, {double? lat, double? lng}) {
  final trimmed = rawLocation.trim();
  if (trimmed.isEmpty) {
    return const ResolvedLocation(
      location: 'Dhaka, Bangladesh',
      city: 'Dhaka',
      country: 'Bangladesh',
      lat: 23.8103,
      lng: 90.4125,
    );
  }
  final lower = trimmed.toLowerCase();
  for (final preset in kEnnvoCityPresets) {
    if (lower.contains(preset.city.toLowerCase())) {
      return ResolvedLocation(
        location: trimmed,
        city: preset.city,
        country: preset.country,
        lat: lat ?? preset.lat,
        lng: lng ?? preset.lng,
      );
    }
  }
  final parts = trimmed.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  return ResolvedLocation(
    location: trimmed,
    city: parts.isNotEmpty ? parts.first : trimmed,
    country: parts.length > 1 ? parts.last : '',
    lat: lat,
    lng: lng,
  );
}

String sanitizeUsername(String input, {String fallbackSeed = ''}) {
  final base = input.contains('@') ? input.split('@').first : input;
  final cleaned = base.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
  if (cleaned.length >= 3) {
    return cleaned.length > 18 ? cleaned.substring(0, 18) : cleaned;
  }
  final suffix = fallbackSeed.isNotEmpty
      ? fallbackSeed.replaceAll(RegExp(r'[^a-z0-9]'), '')
      : DateTime.now().millisecondsSinceEpoch.toString().substring(8);
  return 'user_$suffix';
}

String formatCompactCount(int count) {
  final safe = count < 0 ? 0 : count;
  if (safe >= 1000000) {
    final v = safe / 1000000.0;
    return '${v >= 10 ? v.floor().toString() : v.toStringAsFixed(1)}M';
  }
  if (safe >= 1000) {
    final v = safe / 1000.0;
    return '${v >= 10 ? v.floor().toString() : v.toStringAsFixed(1)}K';
  }
  return safe.toString();
}

String formatRelativeTime(DateTime? dateTime, {DateTime? now}) {
  if (dateTime == null) return 'just now';
  final ref = now ?? DateTime.now();
  final diff = ref.difference(dateTime);
  if (diff.inSeconds < 45) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 7) return '${diff.inDays}d';
  return '${(diff.inDays / 7).floor()}w';
}

List<String> extractHashtags(String text) {
  final matches = RegExp(r'#([A-Za-z0-9_]+)').allMatches(text);
  return matches.map((m) => '#${m.group(1)}').toSet().toList();
}

String inferReelCategory(String? explicitCategory, String text) {
  if (explicitCategory != null && explicitCategory.trim().isNotEmpty) {
    return explicitCategory.trim();
  }
  final lower = text.toLowerCase();
  if (lower.contains('music') || lower.contains('song') || lower.contains('beat')) return 'Music';
  if (lower.contains('funny') || lower.contains('comedy') || lower.contains('meme')) return 'Comedy';
  if (lower.contains('game') || lower.contains('gaming')) return 'Gaming';
  if (lower.contains('tech') || lower.contains('code') || lower.contains('ai')) return 'Tech';
  if (lower.contains('life') || lower.contains('vlog') || lower.contains('travel')) return 'Lifestyle';
  return 'Trending';
}

({bool active, int count}) applyOptimisticToggle({
  required bool currentActive,
  required int currentCount,
}) {
  final nextActive = !currentActive;
  final nextCount = nextActive ? currentCount + 1 : (currentCount > 0 ? currentCount - 1 : 0);
  return (active: nextActive, count: nextCount);
}

double haversineDistanceKm(double lat1, double lng1, double lat2, double lng2) {
  const double earthRadiusKm = 6371.0;
  final dLat = _degToRad(lat2 - lat1);
  final dLng = _degToRad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_degToRad(lat1)) * math.cos(_degToRad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusKm * c;
}

double _degToRad(double deg) => deg * (math.pi / 180.0);

String formatDistanceLabel(double km) {
  if (km < 1.0) return '< 1 km away';
  if (km < 10.0) return '${km.toStringAsFixed(1)} km away';
  return '${km.round()} km away';
}

bool isVideoUrl(String url) {
  final lower = url.toLowerCase();
  return lower.contains('.mp4') ||
      lower.contains('.mov') ||
      lower.contains('.webm') ||
      lower.contains('.m4v') ||
      lower.contains('/video/');
}
