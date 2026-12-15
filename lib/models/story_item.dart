import 'package:cloud_firestore/cloud_firestore.dart';

class StoryItem {
  final String id;
  final String authorId;
  final String authorName;
  final String authorAvatar;
  final bool authorVerified;
  final String mediaUrl;
  final String mediaType;
  final String text;
  final String bgColor;
  final String? songTitle;
  final String? songArtist;
  final String? songUrl;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  const StoryItem({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    this.authorVerified = false,
    this.mediaUrl = '',
    this.mediaType = 'text',
    this.text = '',
    this.bgColor = '#2563EB',
    this.songTitle,
    this.songArtist,
    this.songUrl,
    this.createdAt,
    this.expiresAt,
  });

  static DateTime? _parseTs(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory StoryItem.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    final name = (map['authorName'] ?? 'Creator').toString();
    final avatar = (map['authorAvatar'] ?? '').toString();
    return StoryItem(
      id: (map['id'] ?? fallbackId ?? '').toString(),
      authorId: (map['authorId'] ?? '').toString(),
      authorName: name,
      authorAvatar: avatar.isNotEmpty
          ? avatar
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      authorVerified: map['authorVerified'] == true || map['isVerified'] == true,
      mediaUrl: (map['mediaUrl'] ?? '').toString(),
      mediaType: (map['mediaType'] ?? (map['mediaUrl'] != null && map['mediaUrl'].toString().isNotEmpty ? 'image' : 'text')).toString(),
      text: (map['text'] ?? '').toString(),
      bgColor: (map['bgColor'] ?? '#2563EB').toString(),
      songTitle: map['songTitle']?.toString(),
      songArtist: map['songArtist']?.toString(),
      songUrl: map['songUrl']?.toString(),
      createdAt: _parseTs(map['createdAt']),
      expiresAt: _parseTs(map['expiresAt']),
    );
  }

  factory StoryItem.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return StoryItem.fromMap(doc.data() ?? const {}, fallbackId: doc.id);
  }

  bool get isExpired {
    final exp = expiresAt;
    if (exp != null) return DateTime.now().isAfter(exp);
    final created = createdAt;
    if (created != null) {
      return DateTime.now().difference(created) > const Duration(hours: 24);
    }
    return false;
  }
}
