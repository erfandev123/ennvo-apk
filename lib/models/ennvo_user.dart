import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';

class EnnvoUser {
  final String uid;
  final String name;
  final String username;
  final String email;
  final String avatar;
  final String banner;
  final String bio;
  final String location;
  final String locationCity;
  final String locationCountry;
  final double? locationLat;
  final double? locationLng;
  final bool isVerified;
  final bool isPrivate;
  final bool isOnline;
  final String privacyMode;
  final String statusNote;
  final int followersCount;
  final int followingCount;
  final int postsCount;
  final bool hasPassword;
  final String authProvider;
  final bool isDemo;

  const EnnvoUser({
    required this.uid,
    required this.name,
    required this.username,
    required this.email,
    required this.avatar,
    this.banner = '',
    this.bio = '',
    this.location = 'Dhaka, Bangladesh',
    this.locationCity = 'Dhaka',
    this.locationCountry = 'Bangladesh',
    this.locationLat,
    this.locationLng,
    this.isVerified = false,
    this.isPrivate = false,
    this.isOnline = false,
    this.privacyMode = 'public',
    this.statusNote = '',
    this.followersCount = 0,
    this.followingCount = 0,
    this.postsCount = 0,
    this.hasPassword = true,
    this.authProvider = 'password',
    this.isDemo = false,
  });

  factory EnnvoUser.fromMap(Map<String, dynamic> map, {String? fallbackUid}) {
    final coords = map['locationCoords'];
    double? lat = (map['locationLat'] as num?)?.toDouble();
    double? lng = (map['locationLng'] as num?)?.toDouble();
    if (coords is Map) {
      lat ??= (coords['lat'] as num?)?.toDouble();
      lng ??= (coords['lng'] as num?)?.toDouble();
    }
    final uid = (map['uid'] ?? fallbackUid ?? '').toString();
    final name = (map['name'] ?? 'Ennvo User').toString();
    return EnnvoUser(
      uid: uid,
      name: name,
      username: (map['username'] ?? 'ennvo_user').toString().toLowerCase(),
      email: (map['email'] ?? '').toString(),
      avatar: (map['avatar'] ?? '').toString().isNotEmpty
          ? map['avatar'].toString()
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      banner: (map['banner'] ?? '').toString(),
      bio: (map['bio'] ?? '').toString(),
      location: (map['location'] ?? 'Dhaka, Bangladesh').toString(),
      locationCity: (map['locationCity'] ?? 'Dhaka').toString(),
      locationCountry: (map['locationCountry'] ?? 'Bangladesh').toString(),
      locationLat: lat,
      locationLng: lng,
      isVerified: map['isVerified'] == true || map['verificationStatus'] == 'verified',
      isPrivate: map['isPrivate'] == true,
      isOnline: map['isOnline'] == true,
      privacyMode: (map['privacyMode'] ?? 'public').toString(),
      statusNote: (map['statusNote'] ?? '').toString(),
      followersCount: (map['followersCount'] as num?)?.toInt() ?? 0,
      followingCount: (map['followingCount'] as num?)?.toInt() ?? 0,
      postsCount: (map['postsCount'] as num?)?.toInt() ?? 0,
      hasPassword: map['hasPassword'] != false,
      authProvider: (map['authProvider'] ?? 'password').toString(),
      isDemo: map['isDemo'] == true || uid.startsWith('demo-'),
    );
  }

  factory EnnvoUser.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return EnnvoUser.fromMap(doc.data() ?? const {}, fallbackUid: doc.id);
  }

  Map<String, dynamic> toCacheMap() {
    return {
      'uid': uid,
      'name': name,
      'username': username,
      'email': email,
      'avatar': avatar,
      if (banner.isNotEmpty) 'banner': banner,
      'bio': bio,
      'location': location,
      'locationCity': locationCity,
      'locationCountry': locationCountry,
      if (locationLat != null && locationLng != null)
        'locationCoords': {'lat': locationLat, 'lng': locationLng},
      'isVerified': isVerified,
      'isPrivate': isPrivate,
      'isOnline': isOnline,
      'privacyMode': privacyMode,
      if (statusNote.isNotEmpty) 'statusNote': statusNote,
      'followersCount': followersCount,
      'followingCount': followingCount,
      'postsCount': postsCount,
      'hasPassword': hasPassword,
      'authProvider': authProvider,
      'isDemo': isDemo,
    };
  }

  String toJsonString() => jsonEncode(toCacheMap());

  static EnnvoUser? fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return EnnvoUser.fromMap(decoded);
      }
    } catch (_) {}
    return null;
  }

  EnnvoUser copyWith({
    String? name,
    String? username,
    String? avatar,
    String? banner,
    String? bio,
    String? location,
    String? locationCity,
    String? locationCountry,
    double? locationLat,
    double? locationLng,
    bool? isVerified,
    bool? isPrivate,
    bool? isOnline,
    String? privacyMode,
    String? statusNote,
    int? followersCount,
    int? followingCount,
    int? postsCount,
  }) {
    return EnnvoUser(
      uid: uid,
      name: name ?? this.name,
      username: username ?? this.username,
      email: email,
      avatar: avatar ?? this.avatar,
      banner: banner ?? this.banner,
      bio: bio ?? this.bio,
      location: location ?? this.location,
      locationCity: locationCity ?? this.locationCity,
      locationCountry: locationCountry ?? this.locationCountry,
      locationLat: locationLat ?? this.locationLat,
      locationLng: locationLng ?? this.locationLng,
      isVerified: isVerified ?? this.isVerified,
      isPrivate: isPrivate ?? this.isPrivate,
      isOnline: isOnline ?? this.isOnline,
      privacyMode: privacyMode ?? this.privacyMode,
      statusNote: statusNote ?? this.statusNote,
      followersCount: followersCount ?? this.followersCount,
      followingCount: followingCount ?? this.followingCount,
      postsCount: postsCount ?? this.postsCount,
      hasPassword: hasPassword,
      authProvider: authProvider,
      isDemo: isDemo,
    );
  }
}
