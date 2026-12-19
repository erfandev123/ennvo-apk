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
  final String link;
  final List<String> highlights;
  final String location;
  final String locationCity;
  final String locationCountry;
  final double? locationLat;
  final double? locationLng;
  final bool isVerified;
  final bool isCeo;
  final bool isCreator;
  final String role;
  final String verificationStatus;
  final bool isPrivate;
  final bool isOnline;
  final String privacyMode;
  final String statusNote;
  final int followersCount;
  final int followingCount;
  final int postsCount;
  final bool hasPassword;
  final String authProvider;
  final List<String> blockedUserIds;
  final bool isDeactivated;
  final bool isEmailVerified;
  final bool isPhoneVerified;
  final String phone;
  final String whoCanMessage;
  final String whoCanComment;
  final bool isDemo;

  const EnnvoUser({
    required this.uid,
    required this.name,
    required this.username,
    required this.email,
    required this.avatar,
    this.banner = '',
    this.bio = '',
    this.link = '',
    this.highlights = const [],
    this.location = 'Dhaka, Bangladesh',
    this.locationCity = 'Dhaka',
    this.locationCountry = 'Bangladesh',
    this.locationLat,
    this.locationLng,
    this.isVerified = false,
    this.isCeo = false,
    this.isCreator = false,
    this.role = 'member',
    this.verificationStatus = 'none',
    this.isPrivate = false,
    this.isOnline = false,
    this.privacyMode = 'public',
    this.statusNote = '',
    this.followersCount = 0,
    this.followingCount = 0,
    this.postsCount = 0,
    this.hasPassword = true,
    this.authProvider = 'password',
    this.blockedUserIds = const [],
    this.isDeactivated = false,
    this.isEmailVerified = false,
    this.isPhoneVerified = false,
    this.phone = '',
    this.whoCanMessage = 'Everyone',
    this.whoCanComment = 'Everyone',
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
    final username = (map['username'] ?? 'ennvo_user').toString().toLowerCase();
    final role = (map['role'] ?? '').toString().toLowerCase();
    final badge = (map['badge'] ?? '').toString().toLowerCase();
    final isCeo = map['isCeo'] == true ||
        map['isCEO'] == true ||
        role == 'ceo' ||
        badge == 'ceo' ||
        (username == 'erfan' && map['isCeo'] != false);
    final isCreator = map['isCreator'] == true ||
        role == 'creator' ||
        badge == 'creator';
    final isVerified = map['isVerified'] == true ||
        map['verificationStatus'] == 'verified' ||
        isCeo;

    final rawHighlights = map['highlights'];
    final highlights = rawHighlights is List
        ? rawHighlights.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    final rawBlocked = map['blockedUserIds'] ?? map['blockedUsers'];
    final blockedUserIds = rawBlocked is List
        ? rawBlocked.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    return EnnvoUser(
      uid: uid,
      name: name,
      username: username,
      email: (map['email'] ?? '').toString(),
      avatar: (map['avatar'] ?? '').toString().isNotEmpty
          ? map['avatar'].toString()
          : 'https://api.dicebear.com/7.x/bottts-neutral/png?seed=${Uri.encodeComponent(name)}',
      banner: (map['bannerUrl'] ?? map['banner'] ?? '').toString(),
      bio: (map['bio'] ?? '').toString(),
      link: (map['link'] ?? '').toString(),
      highlights: highlights,
      location: (map['location'] ?? 'Dhaka, Bangladesh').toString(),
      locationCity: (map['locationCity'] ?? 'Dhaka').toString(),
      locationCountry: (map['locationCountry'] ?? 'Bangladesh').toString(),
      locationLat: lat,
      locationLng: lng,
      isVerified: isVerified,
      isCeo: isCeo,
      isCreator: isCreator,
      role: role.isNotEmpty ? role : (isCeo ? 'ceo' : (isCreator ? 'creator' : 'member')),
      verificationStatus: (map['verificationStatus'] ?? (isVerified ? 'verified' : 'none')).toString(),
      isPrivate: map['isPrivate'] == true,
      isOnline: map['isOnline'] == true,
      privacyMode: (map['privacyMode'] ?? 'public').toString(),
      statusNote: (map['statusNote'] ?? '').toString(),
      followersCount: (map['followersCount'] as num?)?.toInt() ?? 0,
      followingCount: (map['followingCount'] as num?)?.toInt() ?? 0,
      postsCount: (map['postsCount'] as num?)?.toInt() ?? 0,
      hasPassword: map['hasPassword'] != false,
      authProvider: (map['authProvider'] ?? 'password').toString(),
      blockedUserIds: blockedUserIds,
      isDeactivated: map['deactivated'] == true || map['isDeactivated'] == true,
      isEmailVerified: map['isEmailVerified'] == true || map['emailVerified'] == true,
      isPhoneVerified: map['isPhoneVerified'] == true || map['phoneVerified'] == true,
      phone: (map['phone'] ?? '').toString(),
      whoCanMessage: (map['ennvo_who_message_v1'] ?? map['whoCanMessage'] ?? 'Everyone').toString(),
      whoCanComment: (map['ennvo_who_comment_v1'] ?? map['whoCanComment'] ?? 'Everyone').toString(),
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
      if (banner.isNotEmpty) 'bannerUrl': banner,
      'bio': bio,
      if (link.isNotEmpty) 'link': link,
      if (highlights.isNotEmpty) 'highlights': highlights,
      'location': location,
      'locationCity': locationCity,
      'locationCountry': locationCountry,
      if (locationLat != null && locationLng != null)
        'locationCoords': {'lat': locationLat, 'lng': locationLng},
      'isVerified': isVerified,
      'isCeo': isCeo,
      'isCreator': isCreator,
      'role': role,
      'verificationStatus': verificationStatus,
      'isPrivate': isPrivate,
      'isOnline': isOnline,
      'privacyMode': privacyMode,
      if (statusNote.isNotEmpty) 'statusNote': statusNote,
      'followersCount': followersCount,
      'followingCount': followingCount,
      'postsCount': postsCount,
      'hasPassword': hasPassword,
      'authProvider': authProvider,
      if (blockedUserIds.isNotEmpty) 'blockedUserIds': blockedUserIds,
      if (isDeactivated) 'deactivated': true,
      if (isEmailVerified) 'isEmailVerified': true,
      if (isPhoneVerified) 'isPhoneVerified': true,
      if (phone.isNotEmpty) 'phone': phone,
      if (whoCanMessage != 'Everyone') 'ennvo_who_message_v1': whoCanMessage,
      if (whoCanComment != 'Everyone') 'ennvo_who_comment_v1': whoCanComment,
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
    String? link,
    List<String>? highlights,
    String? location,
    String? locationCity,
    String? locationCountry,
    double? locationLat,
    double? locationLng,
    bool? isVerified,
    bool? isCeo,
    bool? isCreator,
    String? role,
    String? verificationStatus,
    bool? isPrivate,
    bool? isOnline,
    String? privacyMode,
    String? statusNote,
    int? followersCount,
    int? followingCount,
    int? postsCount,
    List<String>? blockedUserIds,
    bool? isDeactivated,
    bool? isEmailVerified,
    bool? isPhoneVerified,
    String? phone,
    String? whoCanMessage,
    String? whoCanComment,
  }) {
    return EnnvoUser(
      uid: uid,
      name: name ?? this.name,
      username: username ?? this.username,
      email: email,
      avatar: avatar ?? this.avatar,
      banner: banner ?? this.banner,
      bio: bio ?? this.bio,
      link: link ?? this.link,
      highlights: highlights ?? this.highlights,
      location: location ?? this.location,
      locationCity: locationCity ?? this.locationCity,
      locationCountry: locationCountry ?? this.locationCountry,
      locationLat: locationLat ?? this.locationLat,
      locationLng: locationLng ?? this.locationLng,
      isVerified: isVerified ?? this.isVerified,
      isCeo: isCeo ?? this.isCeo,
      isCreator: isCreator ?? this.isCreator,
      role: role ?? this.role,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      isPrivate: isPrivate ?? this.isPrivate,
      isOnline: isOnline ?? this.isOnline,
      privacyMode: privacyMode ?? this.privacyMode,
      statusNote: statusNote ?? this.statusNote,
      followersCount: followersCount ?? this.followersCount,
      followingCount: followingCount ?? this.followingCount,
      postsCount: postsCount ?? this.postsCount,
      hasPassword: hasPassword,
      authProvider: authProvider,
      blockedUserIds: blockedUserIds ?? this.blockedUserIds,
      isDeactivated: isDeactivated ?? this.isDeactivated,
      isEmailVerified: isEmailVerified ?? this.isEmailVerified,
      isPhoneVerified: isPhoneVerified ?? this.isPhoneVerified,
      phone: phone ?? this.phone,
      whoCanMessage: whoCanMessage ?? this.whoCanMessage,
      whoCanComment: whoCanComment ?? this.whoCanComment,
      isDemo: isDemo,
    );
  }
}
