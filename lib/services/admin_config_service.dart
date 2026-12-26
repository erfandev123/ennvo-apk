import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AdminNoticeItem {
  final String id;
  final String title;
  final String message;
  final String type;
  final bool dismissible;
  final bool active;

  const AdminNoticeItem({
    required this.id,
    required this.title,
    required this.message,
    this.type = 'info',
    this.dismissible = true,
    this.active = true,
  });

  factory AdminNoticeItem.fromMap(Map<String, dynamic> map, {String fallbackId = ''}) {
    return AdminNoticeItem(
      id: (map['id'] ?? fallbackId).toString(),
      title: (map['title'] ?? 'Ennvo Notice').toString(),
      message: (map['message'] ?? map['body'] ?? '').toString(),
      type: (map['type'] ?? 'info').toString(),
      dismissible: map['dismissible'] != false,
      active: map['active'] != false && map['enabled'] != false,
    );
  }
}

class AdminCuratedMedia {
  final String id;
  final String title;
  final String imageUrl;
  final String videoUrl;
  final bool isVideo;
  final String authorName;
  final String category;

  const AdminCuratedMedia({
    required this.id,
    required this.title,
    required this.imageUrl,
    this.videoUrl = '',
    this.isVideo = false,
    this.authorName = 'Ennvo Curated',
    this.category = 'aesthetic',
  });

  factory AdminCuratedMedia.fromMap(Map<String, dynamic> map, int index) {
    final vid = (map['videoUrl'] ?? '').toString().trim();
    final img = (map['imageUrl'] ?? map['thumbnailUrl'] ?? map['coverUrl'] ?? '').toString().trim();
    final isVid = map['isVideo'] == true || map['mediaType'] == 'video' || vid.isNotEmpty;
    return AdminCuratedMedia(
      id: (map['id'] ?? 'curated_$index').toString(),
      title: (map['title'] ?? map['caption'] ?? 'Aesthetic pick').toString(),
      imageUrl: img,
      videoUrl: vid,
      isVideo: isVid,
      authorName: (map['authorName'] ?? 'Ennvo Picks').toString(),
      category: (map['category'] ?? 'aesthetic').toString(),
    );
  }
}

class AdminAppConfig {
  final bool maintenanceMode;
  final String maintenanceMessage;
  final bool feedPaused;
  final bool reelsPaused;
  final bool chatPaused;
  final bool songLabPaused;
  final bool photoLabPaused;
  final bool uploadsPaused;
  final List<AdminNoticeItem> notices;
  final List<AdminCuratedMedia> curatedFeedPosts;
  final List<AdminCuratedMedia> curatedStories;
  final List<Map<String, dynamic>> approvedApiSongs;

  const AdminAppConfig({
    this.maintenanceMode = false,
    this.maintenanceMessage = '',
    this.feedPaused = false,
    this.reelsPaused = false,
    this.chatPaused = false,
    this.songLabPaused = false,
    this.photoLabPaused = false,
    this.uploadsPaused = false,
    this.notices = const <AdminNoticeItem>[],
    this.curatedFeedPosts = const <AdminCuratedMedia>[],
    this.curatedStories = const <AdminCuratedMedia>[],
    this.approvedApiSongs = const <Map<String, dynamic>>[],
  });

  AdminAppConfig copyWith({
    bool? maintenanceMode,
    String? maintenanceMessage,
    bool? feedPaused,
    bool? reelsPaused,
    bool? chatPaused,
    bool? songLabPaused,
    bool? photoLabPaused,
    bool? uploadsPaused,
    List<AdminNoticeItem>? notices,
    List<AdminCuratedMedia>? curatedFeedPosts,
    List<AdminCuratedMedia>? curatedStories,
    List<Map<String, dynamic>>? approvedApiSongs,
  }) {
    return AdminAppConfig(
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      maintenanceMessage: maintenanceMessage ?? this.maintenanceMessage,
      feedPaused: feedPaused ?? this.feedPaused,
      reelsPaused: reelsPaused ?? this.reelsPaused,
      chatPaused: chatPaused ?? this.chatPaused,
      songLabPaused: songLabPaused ?? this.songLabPaused,
      photoLabPaused: photoLabPaused ?? this.photoLabPaused,
      uploadsPaused: uploadsPaused ?? this.uploadsPaused,
      notices: notices ?? this.notices,
      curatedFeedPosts: curatedFeedPosts ?? this.curatedFeedPosts,
      curatedStories: curatedStories ?? this.curatedStories,
      approvedApiSongs: approvedApiSongs ?? this.approvedApiSongs,
    );
  }
}

/// Live connection to Ennvo Admin Panel remote controls in Firestore (`appConfig/*`).
class AdminConfigService {
  AdminConfigService._();
  static final AdminConfigService instance = AdminConfigService._();

  static const String _kDismissedNoticesKey = 'ennvo_dismissed_admin_notices_v1';

  final ValueNotifier<AdminAppConfig> config =
      ValueNotifier<AdminAppConfig>(const AdminAppConfig());
  final ValueNotifier<Set<String>> dismissedNoticeIds =
      ValueNotifier<Set<String>>(<String>{});

  bool _listening = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _flagsSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _noticesSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _curatedSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _songLabSub;

  Future<void> startListening() async {
    if (_listening) return;
    _listening = true;
    await _loadDismissedNotices();

    final db = FirebaseFirestore.instance;
    try {
      _flagsSub = db.collection('appConfig').doc('flags').snapshots().listen((snap) {
        final data = snap.data();
        if (data == null) return;
        config.value = config.value.copyWith(
          maintenanceMode: data['maintenanceMode'] == true,
          maintenanceMessage: (data['maintenanceMessage'] ?? '').toString(),
          feedPaused: data['feedPaused'] == true || data['pauseFeed'] == true,
          reelsPaused: data['reelsPaused'] == true || data['pauseReels'] == true,
          chatPaused: data['chatPaused'] == true || data['pauseChat'] == true,
          songLabPaused: data['songLabPaused'] == true || data['pauseSongLab'] == true,
          photoLabPaused: data['photoLabPaused'] == true || data['pausePhotoLab'] == true,
          uploadsPaused: data['uploadsPaused'] == true || data['pauseUploads'] == true,
        );
      }, onError: (_) {});

      _noticesSub = db.collection('appConfig').doc('notices').snapshots().listen((snap) {
        final data = snap.data();
        if (data == null) return;
        final list = <AdminNoticeItem>[];
        final rawItems = data['items'];
        if (rawItems is List) {
          for (var i = 0; i < rawItems.length; i++) {
            final row = rawItems[i];
            if (row is Map<String, dynamic>) {
              final item = AdminNoticeItem.fromMap(row, fallbackId: 'notice_$i');
              if (item.active && item.message.trim().isNotEmpty) list.add(item);
            } else if (row is Map) {
              final item = AdminNoticeItem.fromMap(
                Map<String, dynamic>.from(row),
                fallbackId: 'notice_$i',
              );
              if (item.active && item.message.trim().isNotEmpty) list.add(item);
            }
          }
        } else if (data['message'] is String && (data['message'] as String).trim().isNotEmpty) {
          final item = AdminNoticeItem.fromMap(data, fallbackId: (data['id'] ?? 'global').toString());
          if (item.active) list.add(item);
        }
        config.value = config.value.copyWith(notices: list);
      }, onError: (_) {});

      _curatedSub = db.collection('appConfig').doc('curatedFeed').snapshots().listen((snap) {
        final data = snap.data();
        if (data == null) return;
        final posts = <AdminCuratedMedia>[];
        final stories = <AdminCuratedMedia>[];
        final rawPosts = data['feedItems'] ?? data['posts'];
        if (rawPosts is List) {
          for (var i = 0; i < rawPosts.length; i++) {
            final row = rawPosts[i];
            if (row is Map) {
              final item = AdminCuratedMedia.fromMap(Map<String, dynamic>.from(row), i);
              if (item.imageUrl.isNotEmpty || item.videoUrl.isNotEmpty) posts.add(item);
            }
          }
        }
        final rawStories = data['stories'] ?? data['storyItems'];
        if (rawStories is List) {
          for (var i = 0; i < rawStories.length; i++) {
            final row = rawStories[i];
            if (row is Map) {
              final item = AdminCuratedMedia.fromMap(Map<String, dynamic>.from(row), i);
              if (item.imageUrl.isNotEmpty || item.videoUrl.isNotEmpty) stories.add(item);
            }
          }
        }
        config.value = config.value.copyWith(
          curatedFeedPosts: posts,
          curatedStories: stories,
        );
      }, onError: (_) {});
      _songLabSub = db.collection('appConfig').doc('songLab').snapshots().listen((snap) {
        final data = snap.data();
        if (data == null) return;
        final raw = data['approvedTracks'] ?? data['curatedTracks'] ?? data['tracks'];
        final out = <Map<String, dynamic>>[];
        if (raw is List) {
          for (final item in raw) {
            if (item is Map) {
              final map = Map<String, dynamic>.from(item);
              if (map['enabled'] != false && map['approved'] != false) {
                out.add(map);
              }
            }
          }
        }
        config.value = config.value.copyWith(approvedApiSongs: out);
      }, onError: (_) {});
    } catch (e) {
      debugPrint('[AdminConfig] Listener error: $e');
    }
  }

  Future<void> _loadDismissedNotices() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kDismissedNoticesKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        dismissedNoticeIds.value = decoded.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
  }

  Future<void> dismissNotice(String id) async {
    if (id.isEmpty) return;
    final next = <String>{...dismissedNoticeIds.value, id};
    dismissedNoticeIds.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDismissedNoticesKey, jsonEncode(next.toList()));
    } catch (_) {}
  }

  void dispose() {
    _flagsSub?.cancel();
    _noticesSub?.cancel();
    _curatedSub?.cancel();
    _songLabSub?.cancel();
    _listening = false;
  }
}
