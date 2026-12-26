import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// App-wide singleton audio manager for Feed songs, Story songs,
/// Studio song previews, Profile Saved Songs, Chat & Comment voice notes.
/// Includes automatic local disk caching for ultra-fast & offline replay.
class EnnvoAudioPlaybackService {
  EnnvoAudioPlaybackService._() {
    _player.onPlayerStateChanged.listen((state) {
      final playing = state == PlayerState.playing;
      if (isPlaying.value != playing) {
        isPlaying.value = playing;
      }
      if (state == PlayerState.completed) {
        isPlaying.value = false;
        activeUrl.value = null;
      }
    });
    _player.onPositionChanged.listen((pos) {
      position.value = pos;
    });
    _player.onDurationChanged.listen((dur) {
      duration.value = dur;
    });
  }

  static final EnnvoAudioPlaybackService instance = EnnvoAudioPlaybackService._();

  static const int _maxCachedTracks = 25;
  static const int _minValidAudioBytes = 4096;
  static const Duration _downloadTimeout = Duration(seconds: 25);

  final AudioPlayer _player = AudioPlayer();
  final ValueNotifier<String?> activeUrl = ValueNotifier<String?>(null);
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isMuted = ValueNotifier<bool>(false);
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> duration = ValueNotifier<Duration>(Duration.zero);

  final Set<String> _inFlightDownloads = <String>{};
  Directory? _cacheDir;
  String? _activeOwnerId;
  bool? _lastLoopMode;
  double? _lastVolume;
  int _playSeq = 0;

  String? get activeOwnerId => _activeOwnerId;

  String _cacheFileName(String url) {
    var hash = 0x811c9dc5;
    for (final unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'trk_${hash.toRadixString(16)}_${url.length}.mp3';
  }

  Future<Directory?> _getCacheDir() async {
    if (kIsWeb) return null;
    final existing = _cacheDir;
    if (existing != null) return existing;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/ennvo_song_cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _getCachedFile(String url) async {
    final dir = await _getCacheDir();
    if (dir == null) return null;
    try {
      final file = File('${dir.path}/${_cacheFileName(url)}');
      if (await file.exists()) {
        final len = await file.length();
        if (len >= _minValidAudioBytes) {
          return file;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> isCached(String url) async {
    final clean = url.trim();
    if (clean.isEmpty || (!clean.startsWith('http://') && !clean.startsWith('https://'))) {
      return false;
    }
    return (await _getCachedFile(clean)) != null;
  }

  void preloadUrl(String url) {
    final clean = url.trim();
    if (clean.isEmpty || (!clean.startsWith('http://') && !clean.startsWith('https://'))) {
      return;
    }
    unawaited(_cacheInBackground(clean));
  }

  Future<void> _cacheInBackground(String url) async {
    if (kIsWeb || _inFlightDownloads.contains(url)) return;
    final dir = await _getCacheDir();
    if (dir == null) return;
    final target = File('${dir.path}/${_cacheFileName(url)}');
    try {
      if (await target.exists() && await target.length() >= _minValidAudioBytes) {
        return;
      }
    } catch (_) {}

    _inFlightDownloads.add(url);
    File? tmpFile;
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) return;
      final res = await http.get(uri).timeout(_downloadTimeout);
      if (res.statusCode >= 200 && res.statusCode < 300 && res.bodyBytes.length >= _minValidAudioBytes) {
        tmpFile = File('${target.path}.part');
        await tmpFile.writeAsBytes(res.bodyBytes, flush: true);
        if (await target.exists()) {
          await target.delete();
        }
        await tmpFile.rename(target.path);
        unawaited(_pruneCache(dir));
      }
    } catch (_) {
      if (tmpFile != null) {
        try {
          if (await tmpFile.exists()) await tmpFile.delete();
        } catch (_) {}
      }
    } finally {
      _inFlightDownloads.remove(url);
    }
  }

  Future<void> _pruneCache(Directory dir) async {
    try {
      final entries = <File>[];
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.mp3')) {
          entries.add(entity);
        }
      }
      if (entries.length <= _maxCachedTracks) return;
      final dated = <MapEntry<File, DateTime>>[];
      for (final file in entries) {
        try {
          dated.add(MapEntry(file, await file.lastModified()));
        } catch (_) {}
      }
      dated.sort((a, b) => a.value.compareTo(b.value));
      final removeCount = dated.length - _maxCachedTracks;
      for (var i = 0; i < removeCount; i++) {
        try {
          await dated[i].key.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> playUrl(
    String url, {
    bool loop = false,
    bool toggleIfSame = true,
    String? ownerId,
  }) async {
    final clean = url.trim();
    if (clean.isEmpty) return;

    if (toggleIfSame && activeUrl.value == clean) {
      if (isPlaying.value) {
        await pause();
      } else {
        _activeOwnerId = ownerId ?? _activeOwnerId;
        await resume();
      }
      return;
    }

    final seq = ++_playSeq;
    try {
      _activeOwnerId = ownerId;
      activeUrl.value = clean;
      position.value = Duration.zero;
      final targetVol = isMuted.value ? 0.0 : 1.0;
      if (_lastLoopMode != loop) {
        _lastLoopMode = loop;
        unawaited(_player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.release));
      }
      if (_lastVolume != targetVol) {
        _lastVolume = targetVol;
        unawaited(_player.setVolume(targetVol));
      }
      if (seq != _playSeq) return;

      if (clean.startsWith('http://') || clean.startsWith('https://')) {
        final cached = await _getCachedFile(clean);
        if (seq != _playSeq) return;
        if (cached != null) {
          await _player.play(DeviceFileSource(cached.path), mode: PlayerMode.mediaPlayer);
        } else {
          await _player.play(UrlSource(clean), mode: PlayerMode.mediaPlayer);
          unawaited(_cacheInBackground(clean));
        }
      } else {
        await _player.play(DeviceFileSource(clean), mode: PlayerMode.mediaPlayer);
      }

      if (seq != _playSeq) {
        await _player.stop();
        return;
      }
      isPlaying.value = true;
    } catch (_) {
      if (seq == _playSeq) {
        _activeOwnerId = null;
        activeUrl.value = null;
        isPlaying.value = false;
      }
    }
  }

  Future<void> toggleMute() async {
    final next = !isMuted.value;
    isMuted.value = next;
    try {
      await _player.setVolume(next ? 0.0 : 1.0);
    } catch (_) {}
  }

  Future<void> setMuted(bool muted) async {
    isMuted.value = muted;
    try {
      await _player.setVolume(muted ? 0.0 : 1.0);
    } catch (_) {}
  }

  Future<void> pause() async {
    try {
      await _player.pause();
      isPlaying.value = false;
    } catch (_) {}
  }

  Future<void> resume() async {
    try {
      await _player.resume();
      isPlaying.value = true;
    } catch (_) {}
  }

  Future<void> seek(Duration pos) async {
    try {
      final dur = duration.value;
      final maxMs = dur.inMilliseconds > 0 ? dur.inMilliseconds : pos.inMilliseconds;
      final clamped = Duration(milliseconds: pos.inMilliseconds.clamp(0, maxMs));
      await _player.seek(clamped);
      position.value = clamped;
    } catch (_) {}
  }

  Future<void> stopIfOwned(String ownerId) async {
    if (ownerId.isEmpty || _activeOwnerId != ownerId) return;
    await stop();
  }

  /// Automatically pauses background Song Lab audio when a Reel or Feed video plays.
  Future<void> pauseForVideoPlayback() async {
    if (!isPlaying.value) return;
    final owner = _activeOwnerId ?? '';
    if (owner.startsWith('song_lab_') || owner.startsWith('chat_song_') || owner.startsWith('listen_together_')) {
      await pause();
    }
  }

  Future<void> stopIfOwnerPrefix(String prefix) async {
    if (prefix.isEmpty || !(_activeOwnerId?.startsWith(prefix) ?? false)) return;
    await stop();
  }

  Future<void> stop() async {
    _playSeq++;
    _activeOwnerId = null;
    try {
      await _player.stop();
    } catch (_) {}
    activeUrl.value = null;
    isPlaying.value = false;
    position.value = Duration.zero;
  }
}
