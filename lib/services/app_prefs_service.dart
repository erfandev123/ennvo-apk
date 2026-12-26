import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ennvo_user.dart';

/// Reactive, low-overhead cache of the active user's Settings & Privacy preferences.
class AppPrefsService {
  AppPrefsService._();
  static final AppPrefsService instance = AppPrefsService._();

  static const String prefReadReceipts = 'ennvo_read_receipts_v1';
  static const String prefTypingIndicators = 'ennvo_typing_indicators_v1';
  static const String prefAutoplay = 'ennvo_autoplay_v1';
  static const String prefHighQualityUploads = 'ennvo_hq_uploads_v1';
  static const String prefWhoMessage = 'ennvo_who_message_v1';
  static const String prefWhoComment = 'ennvo_who_comment_v1';
  static const String prefNotifMessages = 'ennvo_notif_messages_v1';
  static const String prefNotifCalls = 'ennvo_notif_calls_v1';
  static const String prefNotifSocial = 'ennvo_notif_social_v1';
  static const String prefNotifInApp = 'ennvo_notif_inapp_v1';
  static const String prefNotifSound = 'ennvo_notif_sound_v1';
  static const String prefLanguage = 'ennvo_language_v1';
  static const String prefReduceMotion = 'ennvo_reduce_motion_v1';
  static const String prefSensitiveFilter = 'ennvo_sensitive_filter_v1';
  static const String prefReelStyle = 'ennvo_reel_style_v1';
  static const String prefBackgroundSongPlay = 'ennvo_bg_song_play_v1';

  final ValueNotifier<int> version = ValueNotifier<int>(0);

  String _activeUid = '';
  bool readReceipts = true;
  bool typingIndicators = true;
  bool autoplayMedia = true;
  bool highQualityUploads = true;
  String whoCanMessage = 'Everyone';
  String whoCanComment = 'Everyone';
  bool notifMessages = true;
  bool notifCalls = true;
  bool notifSocial = true;
  bool notifInApp = true;
  bool notifSound = true;
  String language = 'English';
  bool reduceMotion = false;
  bool sensitiveFilter = true;
  String reelStyle = 'classic'; // 'classic' | 'tiktok'
  bool backgroundSongPlay = true;

  void _resetDefaults() {
    readReceipts = true;
    typingIndicators = true;
    autoplayMedia = true;
    highQualityUploads = true;
    whoCanMessage = 'Everyone';
    whoCanComment = 'Everyone';
    notifMessages = true;
    notifCalls = true;
    notifSocial = true;
    notifInApp = true;
    notifSound = true;
    language = 'English';
    reduceMotion = false;
    sensitiveFilter = true;
    reelStyle = 'classic';
    backgroundSongPlay = true;
  }

  bool _prefsLoaded = false;

  /// Lightweight loader safe for background FCM isolates where no EnnvoUser is loaded.
  Future<void> ensureLoadedFromPrefs({bool forceReload = false}) async {
    if (_prefsLoaded && !forceReload) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (forceReload) {
        try {
          await prefs.reload();
        } catch (_) {}
      }
      readReceipts = prefs.getBool(prefReadReceipts) ?? true;
      typingIndicators = prefs.getBool(prefTypingIndicators) ?? true;
      autoplayMedia = prefs.getBool(prefAutoplay) ?? true;
      highQualityUploads = prefs.getBool(prefHighQualityUploads) ?? true;
      whoCanMessage = prefs.getString(prefWhoMessage) ?? 'Everyone';
      whoCanComment = prefs.getString(prefWhoComment) ?? 'Everyone';
      notifMessages = prefs.getBool(prefNotifMessages) ?? true;
      notifCalls = prefs.getBool(prefNotifCalls) ?? true;
      notifSocial = prefs.getBool(prefNotifSocial) ?? true;
      notifInApp = prefs.getBool(prefNotifInApp) ?? true;
      notifSound = prefs.getBool(prefNotifSound) ?? true;
      language = prefs.getString(prefLanguage) ?? 'English';
      reduceMotion = prefs.getBool(prefReduceMotion) ?? false;
      sensitiveFilter = prefs.getBool(prefSensitiveFilter) ?? true;
      reelStyle = prefs.getString(prefReelStyle) ?? 'classic';
      backgroundSongPlay = prefs.getBool(prefBackgroundSongPlay) ?? true;
      _prefsLoaded = true;
    } catch (_) {}
  }

  Future<void> loadForUser(EnnvoUser user) async {
    if (user.uid.isEmpty) {
      _activeUid = '';
      _resetDefaults();
      version.value++;
      return;
    }
    _activeUid = user.uid;
    final prefs = await SharedPreferences.getInstance();
    readReceipts = prefs.getBool(prefReadReceipts) ?? true;
    typingIndicators = prefs.getBool(prefTypingIndicators) ?? true;
    autoplayMedia = prefs.getBool(prefAutoplay) ?? true;
    highQualityUploads = prefs.getBool(prefHighQualityUploads) ?? true;
    whoCanMessage = prefs.getString(prefWhoMessage) ?? 'Everyone';
    whoCanComment = prefs.getString(prefWhoComment) ?? 'Everyone';
    notifMessages = prefs.getBool(prefNotifMessages) ?? true;
    notifCalls = prefs.getBool(prefNotifCalls) ?? true;
    notifSocial = prefs.getBool(prefNotifSocial) ?? true;
    notifInApp = prefs.getBool(prefNotifInApp) ?? true;
    notifSound = prefs.getBool(prefNotifSound) ?? true;
    language = prefs.getString(prefLanguage) ?? 'English';
    reduceMotion = prefs.getBool(prefReduceMotion) ?? false;
    sensitiveFilter = prefs.getBool(prefSensitiveFilter) ?? true;
    reelStyle = prefs.getString(prefReelStyle) ?? 'classic';
    backgroundSongPlay = prefs.getBool(prefBackgroundSongPlay) ?? true;
    version.value++;

    if (!user.isDemo) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get()
            .timeout(const Duration(seconds: 4));
        if (!doc.exists || _activeUid != user.uid) return;
        final m = doc.data() ?? const <String, dynamic>{};
        if (m[prefReadReceipts] is bool) readReceipts = m[prefReadReceipts] as bool;
        if (m[prefTypingIndicators] is bool) typingIndicators = m[prefTypingIndicators] as bool;
        if (m[prefAutoplay] is bool) autoplayMedia = m[prefAutoplay] as bool;
        if (m[prefHighQualityUploads] is bool) highQualityUploads = m[prefHighQualityUploads] as bool;
        if (m[prefWhoMessage] is String) whoCanMessage = m[prefWhoMessage] as String;
        if (m[prefWhoComment] is String) whoCanComment = m[prefWhoComment] as String;
        if (m[prefNotifMessages] is bool) notifMessages = m[prefNotifMessages] as bool;
        if (m[prefNotifCalls] is bool) notifCalls = m[prefNotifCalls] as bool;
        if (m[prefNotifSocial] is bool) notifSocial = m[prefNotifSocial] as bool;
        if (m[prefNotifInApp] is bool) notifInApp = m[prefNotifInApp] as bool;
        if (m[prefNotifSound] is bool) notifSound = m[prefNotifSound] as bool;
        if (m[prefLanguage] is String) language = m[prefLanguage] as String;
        if (m[prefReduceMotion] is bool) reduceMotion = m[prefReduceMotion] as bool;
        if (m[prefSensitiveFilter] is bool) sensitiveFilter = m[prefSensitiveFilter] as bool;
        if (m[prefReelStyle] is String) reelStyle = m[prefReelStyle] as String;
        if (m[prefBackgroundSongPlay] is bool) backgroundSongPlay = m[prefBackgroundSongPlay] as bool;
        version.value++;
      } catch (_) {}
    }
  }

  Future<void> setBool(String key, bool value, {String? uid}) async {
    switch (key) {
      case prefReadReceipts:
        readReceipts = value;
      case prefTypingIndicators:
        typingIndicators = value;
      case prefAutoplay:
        autoplayMedia = value;
      case prefHighQualityUploads:
        highQualityUploads = value;
      case prefNotifMessages:
        notifMessages = value;
      case prefNotifCalls:
        notifCalls = value;
      case prefNotifSocial:
        notifSocial = value;
      case prefNotifInApp:
        notifInApp = value;
      case prefNotifSound:
        notifSound = value;
      case prefReduceMotion:
        reduceMotion = value;
      case prefSensitiveFilter:
        sensitiveFilter = value;
      case prefBackgroundSongPlay:
        backgroundSongPlay = value;
    }
    version.value++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    final targetUid = uid ?? _activeUid;
    if (targetUid.isNotEmpty && !targetUid.startsWith('demo-')) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(targetUid)
          .set({key: value}, SetOptions(merge: true))
          .catchError((_) {});
    }
  }

  Future<void> setString(String key, String value, {String? uid}) async {
    switch (key) {
      case prefWhoMessage:
        whoCanMessage = value;
      case prefWhoComment:
        whoCanComment = value;
      case prefLanguage:
        language = value;
      case prefReelStyle:
        reelStyle = value;
    }
    version.value++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
    final targetUid = uid ?? _activeUid;
    if (targetUid.isNotEmpty && !targetUid.startsWith('demo-')) {
      FirebaseFirestore.instance
          .collection('users')
          .doc(targetUid)
          .set({key: value}, SetOptions(merge: true))
          .catchError((_) {});
    }
  }

  void clearSession() {
    _activeUid = '';
    _resetDefaults();
    version.value++;
  }
}
