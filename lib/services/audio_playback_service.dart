import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// App-wide singleton audio manager for Feed songs, Story songs,
/// Studio song previews, Profile Saved Songs, Chat & Comment voice notes.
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

  final AudioPlayer _player = AudioPlayer();
  final ValueNotifier<String?> activeUrl = ValueNotifier<String?>(null);
  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isMuted = ValueNotifier<bool>(false);
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> duration = ValueNotifier<Duration>(Duration.zero);

  String? _activeOwnerId;
  bool? _lastLoopMode;
  double? _lastVolume;
  int _playSeq = 0;

  String? get activeOwnerId => _activeOwnerId;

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
        await _player.play(UrlSource(clean), mode: PlayerMode.mediaPlayer);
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
