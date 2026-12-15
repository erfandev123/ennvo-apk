import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

class EnnvoStickerItem {
  final String id;
  final String title;
  final String url;
  final String category; // 'trending' | 'live' | 'love' | 'fun' | 'reactions'
  final String type; // 'image' | 'animated' | 'video' | 'emoji'
  final List<String> keywords;
  final String? fallbackEmoji;

  const EnnvoStickerItem({
    required this.id,
    required this.title,
    required this.url,
    this.category = 'trending',
    this.type = 'animated',
    this.keywords = const [],
    this.fallbackEmoji,
  });

  factory EnnvoStickerItem.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final kw = map['tags'] ?? map['keywords'];
    return EnnvoStickerItem(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      title: (map['title'] ?? 'Sticker').toString(),
      url: (map['url'] ?? '').toString(),
      category: (map['category'] ?? 'trending').toString(),
      type: (map['type'] ?? 'image').toString(),
      keywords: kw is List ? kw.map((e) => e.toString().toLowerCase()).toList() : const [],
      fallbackEmoji: map['fallbackEmoji']?.toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'url': url,
        'category': category,
        'type': type,
        'keywords': keywords,
        if (fallbackEmoji != null) 'fallbackEmoji': fallbackEmoji,
      };
}

class EnnvoStickerService {
  EnnvoStickerService._();
  static final EnnvoStickerService instance = EnnvoStickerService._();

  static const String _savedKeyPrefix = 'ennvo_saved_stickers_v1_';
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Curated animated/live stickers + reaction GIFs/WebPs used across Chat & Comments.
  static const List<EnnvoStickerItem> builtInStickers = [
    EnnvoStickerItem(
      id: 'stk-hi',
      title: 'Hi Wave',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f44b/512.webp',
      category: 'live',
      type: 'animated',
      keywords: ['hi', 'hello', 'hey', 'wave', 'hii', 'yo', 'salam'],
      fallbackEmoji: '👋',
    ),
    EnnvoStickerItem(
      id: 'stk-heart-eyes',
      title: 'Love Eyes',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f60d/512.webp',
      category: 'love',
      type: 'animated',
      keywords: ['love', 'cute', 'crush', 'heart', 'valobasha', 'sundor'],
      fallbackEmoji: '😍',
    ),
    EnnvoStickerItem(
      id: 'stk-blue-heart',
      title: 'Blue Heart',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1fa75/512.webp',
      category: 'love',
      type: 'animated',
      keywords: ['blue', 'heart', 'love', 'ennvo', 'like'],
      fallbackEmoji: '🩵',
    ),
    EnnvoStickerItem(
      id: 'stk-laugh',
      title: 'Haha Laugh',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f602/512.webp',
      category: 'fun',
      type: 'animated',
      keywords: ['haha', 'lol', 'funny', 'laugh', 'lmao', 'hasi'],
      fallbackEmoji: '😂',
    ),
    EnnvoStickerItem(
      id: 'stk-rofl',
      title: 'ROFL',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f923/512.webp',
      category: 'fun',
      type: 'animated',
      keywords: ['haha', 'rofl', 'funny', 'comedy', 'joke'],
      fallbackEmoji: '🤣',
    ),
    EnnvoStickerItem(
      id: 'stk-fire',
      title: 'Fire Lit',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f525/512.webp',
      category: 'trending',
      type: 'animated',
      keywords: ['fire', 'lit', 'hot', 'wow', 'op', 'osthir', 'cool'],
      fallbackEmoji: '🔥',
    ),
    EnnvoStickerItem(
      id: 'stk-party',
      title: 'Party Pop',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f973/512.webp',
      category: 'live',
      type: 'animated',
      keywords: ['party', 'congrats', 'happy', 'birthday', 'yay', 'celebrate'],
      fallbackEmoji: '🥳',
    ),
    EnnvoStickerItem(
      id: 'stk-cry',
      title: 'Sad Cry',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f62d/512.webp',
      category: 'reactions',
      type: 'animated',
      keywords: ['sad', 'cry', 'kanna', 'sorry', 'miss', 'tear'],
      fallbackEmoji: '😭',
    ),
    EnnvoStickerItem(
      id: 'stk-cool',
      title: 'Cool Shades',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f60e/512.webp',
      category: 'trending',
      type: 'animated',
      keywords: ['cool', 'boss', 'swag', 'chill', 'nice'],
      fallbackEmoji: '😎',
    ),
    EnnvoStickerItem(
      id: 'stk-hug',
      title: 'Warm Hug',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1fac2/512.webp',
      category: 'love',
      type: 'animated',
      keywords: ['hug', 'miss', 'friend', 'bhai', 'bro', 'care'],
      fallbackEmoji: '🫂',
    ),
    EnnvoStickerItem(
      id: 'stk-clap',
      title: 'Bravo Clap',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f44f/512.webp',
      category: 'reactions',
      type: 'animated',
      keywords: ['clap', 'nice', 'good', 'great', 'bravo', 'oky', 'ok'],
      fallbackEmoji: '👏',
    ),
    EnnvoStickerItem(
      id: 'stk-mindblown',
      title: 'Mind Blown',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f92f/512.webp',
      category: 'reactions',
      type: 'animated',
      keywords: ['wow', 'omg', 'mind', 'shock', 'amazing', 'crazy'],
      fallbackEmoji: '🤯',
    ),
    EnnvoStickerItem(
      id: 'stk-kiss',
      title: 'Kiss Blow',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f618/512.webp',
      category: 'love',
      type: 'animated',
      keywords: ['kiss', 'love', 'muah', 'sweet', 'bye'],
      fallbackEmoji: '😘',
    ),
    EnnvoStickerItem(
      id: 'stk-100',
      title: '100 Percent',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f4af/512.webp',
      category: 'trending',
      type: 'animated',
      keywords: ['100', 'real', 'true', 'yes', 'agree', 'facts'],
      fallbackEmoji: '💯',
    ),
    EnnvoStickerItem(
      id: 'stk-starstruck',
      title: 'Star Struck',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f929/512.webp',
      category: 'live',
      type: 'animated',
      keywords: ['star', 'amazing', 'super', 'sondor', 'beautiful', 'wow'],
      fallbackEmoji: '🤩',
    ),
    EnnvoStickerItem(
      id: 'stk-sleep',
      title: 'Good Night',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f634/512.webp',
      category: 'reactions',
      type: 'animated',
      keywords: ['sleep', 'night', 'gn', 'tired', 'ghum'],
      fallbackEmoji: '😴',
    ),
  ];

  static const List<EnnvoStickerItem> builtInGifs = [
    EnnvoStickerItem(
      id: 'gif-rocket',
      title: 'Rocket Launch',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f680/512.webp',
      category: 'trending',
      type: 'gif',
      keywords: ['go', 'rocket', 'fast', 'ship', 'launch'],
      fallbackEmoji: '🚀',
    ),
    EnnvoStickerItem(
      id: 'gif-sparkles',
      title: 'Magic Sparkles',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/2728/512.webp',
      category: 'live',
      type: 'gif',
      keywords: ['magic', 'sparkle', 'shine', 'sondor', 'clean'],
      fallbackEmoji: '✨',
    ),
    EnnvoStickerItem(
      id: 'gif-music',
      title: 'Music Vibe',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f3b6/512.webp',
      category: 'live',
      type: 'gif',
      keywords: ['music', 'song', 'dance', 'vibe'],
      fallbackEmoji: '🎶',
    ),
    EnnvoStickerItem(
      id: 'gif-thumbsup',
      title: 'Thumbs Up',
      url: 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f44d/512.webp',
      category: 'reactions',
      type: 'gif',
      keywords: ['ok', 'oky', 'yes', 'good', 'done', 'like'],
      fallbackEmoji: '👍',
    ),
  ];

  Future<List<EnnvoStickerItem>> fetchAllStickers() async {
    final combined = <EnnvoStickerItem>[...builtInStickers, ...builtInGifs];
    try {
      final snap = await _db
          .collection('stickers')
          .orderBy('createdAt', descending: true)
          .limit(60)
          .get();
      for (final doc in snap.docs) {
        final item = EnnvoStickerItem.fromMap(doc.data(), fallbackId: doc.id);
        if (item.url.isNotEmpty) {
          combined.add(item);
        }
      }
    } catch (_) {}
    return combined;
  }

  Future<List<EnnvoStickerItem>> getSavedStickers(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_savedKeyPrefix$uid');
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => EnnvoStickerItem.fromMap(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<bool> toggleSaveSticker(String uid, EnnvoStickerItem sticker) async {
    final current = (await getSavedStickers(uid)).toList();
    final idx = current.indexWhere((s) => s.url == sticker.url || s.id == sticker.id);
    final bool saved;
    if (idx >= 0) {
      current.removeAt(idx);
      saved = false;
    } else {
      current.insert(0, sticker);
      saved = true;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_savedKeyPrefix$uid',
      jsonEncode(current.map((e) => e.toMap()).toList()),
    );
    return saved;
  }
}
