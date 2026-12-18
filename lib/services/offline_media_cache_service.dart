import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Disk cache for Reels & Feed videos/media so playback starts quickly and
/// previously watched items still play smoothly when offline.
class OfflineMediaCacheService {
  OfflineMediaCacheService._();
  static final OfflineMediaCacheService instance = OfflineMediaCacheService._();

  static const int _maxCachedFiles = 32;
  final Map<String, Future<File?>> _inFlight = {};
  Directory? _cacheDir;

  Future<Directory?> _ensureCacheDir() async {
    if (_cacheDir != null) return _cacheDir;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/ennvo_media_cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _hashKey(String url) {
    final bytes = utf8.encode(url.trim());
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final b in bytes) {
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 << 5) + h2 + b) & 0xFFFFFFFF;
    }
    final p1 = h1.toRadixString(16).padLeft(8, '0');
    final p2 = h2.toRadixString(16).padLeft(8, '0');
    return '$p1$p2';
  }

  String _inferExtension(String url) {
    final lower = url.split('?').first.toLowerCase();
    for (final ext in const ['.mp4', '.mov', '.webm', '.m4v', '.mp3', '.m4a', '.jpg', '.jpeg', '.png', '.webp']) {
      if (lower.endsWith(ext)) return ext;
    }
    return '.mp4';
  }

  Future<File?> getCachedFile(String url) async {
    final clean = url.trim();
    if (clean.isEmpty || (!clean.startsWith('http://') && !clean.startsWith('https://'))) {
      if (clean.isNotEmpty && !clean.startsWith('data:')) {
        final local = File(clean);
        if (await local.exists() && await local.length() > 0) return local;
      }
      return null;
    }
    final dir = await _ensureCacheDir();
    if (dir == null) return null;
    final file = File('${dir.path}/${_hashKey(clean)}${_inferExtension(clean)}');
    try {
      if (await file.exists() && await file.length() > 512) {
        return file;
      }
    } catch (_) {}
    return null;
  }

  Future<File?> precacheVideo(String url) {
    final clean = url.trim();
    if (clean.isEmpty || (!clean.startsWith('http://') && !clean.startsWith('https://'))) {
      return Future.value(null);
    }
    final existing = _inFlight[clean];
    if (existing != null) return existing;

    final future = _downloadToCache(clean).whenComplete(() {
      _inFlight.remove(clean);
    });
    _inFlight[clean] = future;
    return future;
  }

  void precacheBatch(Iterable<String> urls, {int maxCount = 2}) {
    var count = 0;
    for (final url in urls) {
      if (count >= maxCount) break;
      final clean = url.trim();
      if (clean.isEmpty) continue;
      count += 1;
      unawaited(precacheVideo(clean));
    }
  }

  Future<File?> _downloadToCache(String url) async {
    try {
      final cached = await getCachedFile(url);
      if (cached != null) return cached;

      final dir = await _ensureCacheDir();
      if (dir == null) return null;

      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 22));
      if (res.statusCode < 200 || res.statusCode >= 300 || res.bodyBytes.length < 512) {
        return null;
      }

      final target = File('${dir.path}/${_hashKey(url)}${_inferExtension(url)}');
      final tmp = File('${target.path}.part');
      await tmp.writeAsBytes(res.bodyBytes, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
      unawaited(_pruneCacheIfNeeded(dir));
      return target;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pruneCacheIfNeeded(Directory dir) async {
    try {
      final entries = dir.listSync().whereType<File>().where((f) => !f.path.endsWith('.part')).toList();
      if (entries.length <= _maxCachedFiles) return;
      entries.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      final excess = entries.length - _maxCachedFiles;
      for (var i = 0; i < excess; i++) {
        try {
          await entries[i].delete();
        } catch (_) {}
      }
    } catch (_) {}
  }
}
