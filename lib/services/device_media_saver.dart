import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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

  static Future<Directory> _resolveTargetDir({required bool isVideo}) async {
    final subfolder = isVideo ? 'Movies/Ennvo' : 'Pictures/Ennvo';
    if (Platform.isAndroid) {
      final publicDir = Directory('/storage/emulated/0/$subfolder');
      try {
        if (!await publicDir.exists()) {
          await publicDir.create(recursive: true);
        }
        // Probe write access safely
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
            data = base64Decode(cleanSource.substring(comma + 1));
          }
        } else if (cleanSource.startsWith('http://') || cleanSource.startsWith('https://')) {
          final lower = cleanSource.toLowerCase();
          if (lower.contains('.png')) ext = 'png';
          if (lower.contains('.webp')) ext = 'webp';
          if (lower.contains('.mp4') || isVideo) ext = 'mp4';
          final res = await http.get(Uri.parse(cleanSource)).timeout(const Duration(seconds: 20));
          if (res.statusCode >= 200 && res.statusCode < 300) {
            data = res.bodyBytes;
          }
        } else {
          final f = File(cleanSource);
          if (await f.exists()) {
            if (cleanSource.toLowerCase().endsWith('.png')) ext = 'png';
            if (cleanSource.toLowerCase().endsWith('.mp4')) ext = 'mp4';
            data = await f.readAsBytes();
          }
        }
      }

      if (data == null || data.isEmpty) {
        return const DeviceSaveResult(
          ok: false,
          savedPath: '',
          message: 'Could not read media to save',
        );
      }

      final dir = await _resolveTargetDir(isVideo: isVideo || ext == 'mp4');
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final prefix = (filenamePrefix ?? (isVideo ? 'Ennvo_Video' : 'Ennvo_Photo')).trim();
      final targetFile = File('${dir.path}/${prefix}_$stamp.$ext');
      await targetFile.writeAsBytes(data, flush: true);

      final locationLabel = targetFile.path.contains('/Pictures/Ennvo')
          ? 'Pictures/Ennvo'
          : targetFile.path.contains('/Movies/Ennvo')
              ? 'Movies/Ennvo'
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
    }
  }
}
