import 'package:flutter/foundation.dart';

class EnnvoCategoryResult {
  final String category;
  final List<String> tags;
  const EnnvoCategoryResult({required this.category, required this.tags});
}

/// Centralized anti-crash, anti-spam/bot throttle, URL safety validator,
/// text sanitizer, and TikTok-style auto-categorization engine for Ennvo APK.
class EnnvoSecurityService {
  EnnvoSecurityService._();
  static final EnnvoSecurityService instance = EnnvoSecurityService._();

  static bool _crashShieldInstalled = false;
  final Map<String, DateTime> _lastActionAt = <String, DateTime>{};

  static void installCrashShield() {
    if (_crashShieldInstalled) return;
    _crashShieldInstalled = true;

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      debugPrint('[EnnvoShield] Caught framework error: ${details.exceptionAsString()}');
      if (kDebugMode && previousFlutterError != null) {
        previousFlutterError(details);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      debugPrint('[EnnvoShield] Caught async error: $error');
      return true;
    };
  }

  /// Lightweight anti-bot / anti-double-tap throttle.
  bool allowAction(String key, {Duration cooldown = const Duration(milliseconds: 450)}) {
    final now = DateTime.now();
    final prev = _lastActionAt[key];
    if (prev != null && now.difference(prev) < cooldown) {
      return false;
    }
    _lastActionAt[key] = now;
    if (_lastActionAt.length > 180) {
      final cutoff = now.subtract(const Duration(minutes: 2));
      _lastActionAt.removeWhere((_, ts) => ts.isBefore(cutoff));
    }
    return true;
  }

  /// Strips unsafe control chars and enforces a clean length limit.
  String sanitizeText(String input, {int maxLength = 1200}) {
    final cleaned = input
        .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '')
        .trim();
    if (cleaned.length <= maxLength) return cleaned;
    return cleaned.substring(0, maxLength);
  }

  /// Validates external media URLs and blocks dangerous schemes.
  bool isSafeNetworkUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('javascript:') ||
        lower.startsWith('vbscript:') ||
        lower.startsWith('file://')) {
      return false;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    return uri.scheme == 'https' || uri.scheme == 'http';
  }

  static const Map<String, List<String>> _categoryKeywords = {
    'music': ['song', 'music', 'track', 'beat', 'lofi', 'remix', 'audio', 'singer', 'lyrics', 'gan', 'gaan', 'album', 'cover', 'melody'],
    'anime': ['anime', 'manga', 'otaku', 'naruto', 'gojo', 'luffy', 'chibi', 'kawaii', 'waifu', 'cosplay', 'sakura', 'ghibli'],
    'aesthetic': ['aesthetic', 'vibe', 'minimal', 'pastel', 'mood', 'dreamy', 'soft', 'vintage', 'film', 'polaroid', 'sunset', 'sky', 'moon', 'rain', 'neon'],
    'nature': ['nature', 'mountain', 'ocean', 'beach', 'forest', 'flower', 'river', 'cloud', 'sunrise', 'travel', 'view'],
    'gaming': ['game', 'gaming', 'pubg', 'freefire', 'valorant', 'minecraft', 'esports', 'clutch', 'fps', 'gamer'],
    'comedy': ['funny', 'comedy', 'meme', 'lol', 'joke', 'prank', 'laugh', 'hasir', 'fun', 'roast'],
    'food': ['food', 'recipe', 'cook', 'biryani', 'coffee', 'tea', 'cafe', 'cake', 'dessert', 'khabar'],
    'fashion': ['fashion', 'outfit', 'style', 'drip', 'look', 'makeup', 'beauty', 'saree', 'hoodie', 'streetwear'],
    'tech': ['tech', 'coding', 'code', 'flutter', 'phone', 'android', 'app', 'ai', 'gadget', 'laptop', 'review'],
    'fitness': ['gym', 'workout', 'fitness', 'running', 'cricket', 'football', 'sport', 'health', 'training'],
    'art': ['art', 'draw', 'sketch', 'paint', 'design', 'wallpaper', 'edit', 'photo', 'photography', 'portrait'],
    'islamic': ['quran', 'islam', 'islamic', 'dua', 'nasheed', 'ramadan', 'jumma', 'allah', 'masjid', 'hadith'],
  };

  /// TikTok-style automatic category & hashtag extraction from title, caption, or filename.
  EnnvoCategoryResult autoCategorize({
    String title = '',
    String caption = '',
    String fileName = '',
    String mediaType = 'post',
  }) {
    final blob = '$title $caption $fileName'.toLowerCase();
    final tokens = blob
        .replaceAll(RegExp(r'[^a-z0-9#\s_-]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toList();

    var bestCategory = mediaType == 'song' ? 'music' : 'lifestyle';
    var bestScore = 0;
    final tags = <String>{};

    // Preserve explicit hashtags
    for (final raw in tokens) {
      if (raw.startsWith('#') && raw.length > 2) {
        tags.add(raw.substring(1));
      }
    }

    _categoryKeywords.forEach((category, keywords) {
      var score = 0;
      for (final kw in keywords) {
        if (blob.contains(kw)) {
          score += tokens.contains(kw) ? 2 : 1;
          if (tags.length < 6) tags.add(kw);
        }
      }
      if (score > bestScore) {
        bestScore = score;
        bestCategory = category;
      }
    });

    if (bestScore == 0 && mediaType == 'song') {
      bestCategory = 'music';
      tags.add('music');
    } else if (bestScore == 0 && mediaType == 'photo') {
      bestCategory = 'aesthetic';
      tags.add('aesthetic');
    } else if (bestScore == 0 && mediaType == 'reel') {
      bestCategory = 'trending';
      tags.add('trending');
    }

    tags.add(bestCategory);
    return EnnvoCategoryResult(
      category: bestCategory,
      tags: tags.take(6).toList(),
    );
  }
}
