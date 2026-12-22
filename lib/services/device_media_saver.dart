import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class DeviceSaveResult {
  final bool ok;
  final String savedPath;
  final String message;

  const DeviceSaveResult({
    required this.ok,
    required this.savedPath,
    required this.message,
  });
}

class DeviceMediaSaver {
  DeviceMediaSaver._();

  static const MethodChannel _channel = MethodChannel('com.erfan.ennvoapp/media_saver');

  static String _mimeForExt(String ext, {required bool isVideo}) {
    switch (ext.toLowerCase()) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      default:
        return isVideo ? 'video/mp4' : 'image/jpeg';
    }
  }

  static Future<Directory> _resolveFallbackDir({required bool isVideo}) async {
    final subfolder = isVideo ? 'Movies/Ennvo' : 'Pictures/Ennvo';
    if (Platform.isAndroid) {
      final publicDir = Directory('/storage/emulated/0/$subfolder');
      try {
        if (!await publicDir.exists()) {
          await publicDir.create(recursive: true);
        }
        final probe = File('${publicDir.path}/.probe_${DateTime.now().microsecondsSinceEpoch}');
        await probe.writeAsString('ok');
        await probe.delete();
        return publicDir;
      } catch (_) {}
    }
    try {
      final extDir = await getExternalStorageDirectory();
      if (extDir != null) {
        final fallback = Directory('${extDir.path}/Ennvo');
        if (!await fallback.exists()) await fallback.create(recursive: true);
        return fallback;
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    final appDir = Directory('${docs.path}/EnnvoSaved');
    if (!await appDir.exists()) await appDir.create(recursive: true);
    return appDir;
  }

  static Future<DeviceSaveResult> saveMediaToDevice({
    String? source,
    Uint8List? bytes,
    bool isVideo = false,
    String? filenamePrefix,
  }) async {
    File? tempFile;
    try {
      Uint8List? data = bytes;
      var ext = isVideo ? 'mp4' : 'jpg';
      final cleanSource = (source ?? '').trim();

      if (data == null && cleanSource.isNotEmpty) {
        if (cleanSource.startsWith('data:image')) {
          final comma = cleanSource.indexOf(',');
          if (comma > 0) {
            final header = cleanSource.substring(0, comma).toLowerCase();
            if (header.contains('png')) ext = 'png';
            if (header.contains('webp')) ext = 'webp';
            if (header.contains('gif')) ext = 'gif';
            data = base64Decode(cleanSource.substring(comma + 1));
          }
        } else if (cleanSource.startsWith('http://') || cleanSource.startsWith('https://')) {
          final lower = cleanSource.toLowerCase();
          if (lower.contains('.png')) ext = 'png';
          if (lower.contains('.webp')) ext = 'webp';
          if (lower.contains('.gif')) ext = 'gif';
          if (lower.contains('.mp4') || isVideo) ext = 'mp4';
          final client = http.Client();
          try {
            final req = http.Request('GET', Uri.parse(cleanSource))
              ..followRedirects = true
              ..headers['User-Agent'] = 'Mozilla/5.0 (Linux; Android 13) Ennvo/2.19';
            final streamed = await client.send(req).timeout(const Duration(seconds: 35));
            if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
              final ct = (streamed.headers['content-type'] ?? '').toLowerCase();
              if (ct.contains('png')) ext = 'png';
              else if (ct.contains('webp')) ext = 'webp';
              else if (ct.contains('gif')) ext = 'gif';
              else if (ct.contains('mp4') || ct.contains('video/')) ext = 'mp4';
              else if (ct.contains('jpeg') || ct.contains('jpg')) ext = 'jpg';
              final collected = await streamed.stream.toBytes();
              if (collected.isNotEmpty) data = collected;
            }
          } finally {
            client.close();
          }
        } else {
          final f = File(cleanSource);
          if (await f.exists()) {
            final low = cleanSource.toLowerCase();
            if (low.endsWith('.png')) ext = 'png';
            else if (low.endsWith('.webp')) ext = 'webp';
            else if (low.endsWith('.gif')) ext = 'gif';
            else if (low.endsWith('.mp4')) ext = 'mp4';
            data = await f.readAsBytes();
          }
        }
      }

      if (data == null || data.isEmpty) {
        return const DeviceSaveResult(
          ok: false,
          savedPath: '',
          message: 'Could not download media. Please try again.',
        );
      }

      final videoFlag = isVideo || ext == 'mp4' || ext == 'mov' || ext == 'webm';
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final prefix = (filenamePrefix ?? (videoFlag ? 'Ennvo_Video' : 'Ennvo_Photo')).trim();
      final displayName = '${prefix}_$stamp.$ext';
      final mimeType = _mimeForExt(ext, isVideo: videoFlag);

      // Primary path on Android: native MediaStore (works cleanly on Android 8–15 & shows in Gallery instantly)
      if (Platform.isAndroid) {
        final cacheDir = await getTemporaryDirectory();
        tempFile = File('${cacheDir.path}/$displayName');
        await tempFile.writeAsBytes(data, flush: true);
        try {
          final res = await _channel.invokeMapMethod<String, dynamic>('saveMedia', {
            'filePath': tempFile.path,
            'fileName': displayName,
            'mimeType': mimeType,
            'isVideo': videoFlag,
          });
          if (res != null && res['ok'] == true) {
            final savedUri = (res['path'] ?? '').toString();
            final folderLabel = videoFlag ? 'Movies/Ennvo' : 'Pictures/Ennvo';
            return DeviceSaveResult(
              ok: true,
              savedPath: savedUri,
              message: 'Saved to Gallery ($folderLabel)',
            );
          }
        } catch (_) {
          // Fall through cleanly to direct file fallback
        }
      }

      final dir = await _resolveFallbackDir(isVideo: videoFlag);
      final targetFile = File('${dir.path}/$displayName');
      await targetFile.writeAsBytes(data, flush: true);
      final locationLabel = targetFile.path.contains('/Pictures/Ennvo')
          ? 'Gallery (Pictures/Ennvo)'
          : targetFile.path.contains('/Movies/Ennvo')
              ? 'Gallery (Movies/Ennvo)'
              : 'Device Storage';
      return DeviceSaveResult(
        ok: true,
        savedPath: targetFile.path,
        message: 'Saved to $locationLabel',
      );
    } catch (_) {
      return const DeviceSaveResult(
        ok: false,
        savedPath: '',
        message: 'Unable to save to device storage',
      );
    } finally {
      if (tempFile != null) {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      }
    }
  }
}
