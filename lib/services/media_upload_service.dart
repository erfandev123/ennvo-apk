import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

/// High-resolution 4K media upload service for Ennvo Android.
/// Uploads original uncompressed photos, videos, audio voice notes, and documents
/// to Ennvo's Cloudflare R2 endpoint (matching Web Ennvo `src/services/githubStorage.ts`)
/// with a resilient public CDN fallback so media stays crisp and never hits Firestore's 1MB cap.
class EnnvoMediaUploadService {
  EnnvoMediaUploadService._();
  static final EnnvoMediaUploadService instance = EnnvoMediaUploadService._();

  static const String _r2UploadEndpoint = 'https://ennvo.vercel.app/api/upload-r2';
  static const String _publicFallbackHost = 'https://catbox.moe/user/api.php';

  Future<String> uploadFileBytes({
    required Uint8List bytes,
    required String filename,
    String pathPrefix = 'media',
    String mimeTypeHint = 'image/jpeg',
  }) async {
    if (bytes.isEmpty) {
      throw Exception('Empty media file');
    }

    // 1. Primary: Ennvo R2 upload endpoint
    try {
      final req = http.MultipartRequest('POST', Uri.parse(_r2UploadEndpoint));
      req.fields['pathPrefix'] = pathPrefix;
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename.isNotEmpty ? filename : '${pathPrefix}_${DateTime.now().millisecondsSinceEpoch}',
        ),
      );
      final streamed = await req.send().timeout(const Duration(seconds: 90));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        final decoded = jsonDecode(body);
        if (decoded is Map && decoded['url'] != null && decoded['url'].toString().startsWith('http')) {
          return decoded['url'].toString();
        }
      }
    } catch (_) {}

    // 2. Secondary: Public high-speed fallback (preserves original 4K image & HD video)
    try {
      final req = http.MultipartRequest('POST', Uri.parse(_publicFallbackHost));
      req.fields['reqtype'] = 'fileupload';
      req.files.add(
        http.MultipartFile.fromBytes(
          'fileToUpload',
          bytes,
          filename: filename.isNotEmpty ? filename : 'ennvo_${DateTime.now().millisecondsSinceEpoch}.bin',
        ),
      );
      final streamed = await req.send().timeout(const Duration(seconds: 120));
      final body = (await streamed.stream.bytesToString()).trim();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300 && body.startsWith('https://')) {
        return body;
      }
    } catch (_) {}

    // 3. Offline / tiny image safety fallback (never bloats > 450KB into Firestore)
    if (mimeTypeHint.startsWith('image/') && bytes.lengthInBytes <= 450 * 1024) {
      return 'data:$mimeTypeHint;base64,${base64Encode(bytes)}';
    }

    throw Exception('Could not upload media. Check your internet connection and try again.');
  }

  Future<String> uploadFilePath({
    required String filePath,
    required String filename,
    String pathPrefix = 'media',
    String mimeTypeHint = 'video/mp4',
  }) async {
    // 1. Primary: Ennvo R2 upload endpoint via streaming multipart file
    try {
      final req = http.MultipartRequest('POST', Uri.parse(_r2UploadEndpoint));
      req.fields['pathPrefix'] = pathPrefix;
      req.files.add(await http.MultipartFile.fromPath('file', filePath, filename: filename));
      final streamed = await req.send().timeout(const Duration(seconds: 150));
      final body = await streamed.stream.bytesToString();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        final decoded = jsonDecode(body);
        if (decoded is Map && decoded['url'] != null && decoded['url'].toString().startsWith('http')) {
          return decoded['url'].toString();
        }
      }
    } catch (_) {}

    // 2. Secondary: Public host streaming multipart
    try {
      final req = http.MultipartRequest('POST', Uri.parse(_publicFallbackHost));
      req.fields['reqtype'] = 'fileupload';
      req.files.add(await http.MultipartFile.fromPath('fileToUpload', filePath, filename: filename));
      final streamed = await req.send().timeout(const Duration(seconds: 180));
      final body = (await streamed.stream.bytesToString()).trim();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300 && body.startsWith('https://')) {
        return body;
      }
    } catch (_) {}

    throw Exception('Media upload failed. Check your network connection.');
  }
}
