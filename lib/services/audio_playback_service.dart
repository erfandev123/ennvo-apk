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

  Future<void> playUrl(
    String url, {
    bool loop = false,
    bool toggleIfSame = true,
  }) async {
    final clean = url.trim();
    if (clean.isEmpty) return;

    if (toggleIfSame && activeUrl.value == clean) {
      if (isPlaying.value) {
        await pause();
      } else {
        await resume();
      }
      return;
    }

    try {
      await _player.stop();
      activeUrl.value = clean;
      position.value = Duration.zero;
      await _player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.release);
      await _player.setVolume(isMuted.value ? 0.0 : 1.0);
      if (clean.startsWith('http://') || clean.startsWith('https://')) {
        await _player.play(UrlSource(clean));
      } else {
        await _player.play(DeviceFileSource(clean));
      }
      isPlaying.value = true;
    } catch (_) {
      activeUrl.value = null;
      isPlaying.value = false;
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

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
    activeUrl.value = null;
    isPlaying.value = false;
    position.value = Duration.zero;
  }
}
