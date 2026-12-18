import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../utils/discovery_logic.dart';

/// High-resolution 4K media upload service for Ennvo Android.
/// Uses Cloudflare R2 Direct Presigned PUT (`POST /api/r2-presign` -> `PUT uploadUrl`)
/// as primary so large 4K photos & HD videos bypass serverless payload caps,
/// followed by `/api/upload-r2` (<4MB), Firebase Storage REST, and resilient fallback.
class EnnvoMediaUploadService {
  EnnvoMediaUploadService._();
  static final EnnvoMediaUploadService instance = EnnvoMediaUploadService._();

  static const String _r2PresignEndpoint = 'https://ennvo.vercel.app/api/r2-presign';
  static const String _r2UploadEndpoint = 'https://ennvo.vercel.app/api/upload-r2';
  static const String _firebaseStorageBucket = 'ennvo-6c01c.firebasestorage.app';
  static const String _publicFallbackHost = 'https://catbox.moe/user/api.php';

  Future<({String uploadUrl, String publicUrl})?> _requestR2Presign({
    required String key,
    required String contentType,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse(_r2PresignEndpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'key': key,
              'contentType': contentType,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final uploadUrl = (decoded['uploadUrl'] ?? '').toString();
          final publicUrl = (decoded['publicUrl'] ?? '').toString();
          if (uploadUrl.startsWith('http') && publicUrl.startsWith('http')) {
            return (uploadUrl: uploadUrl, publicUrl: publicUrl);
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _uploadBytesToFirebaseStorage({
    required Uint8List bytes,
    required String objectPath,
    required String contentType,
  }) async {
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      final encodedName = Uri.encodeComponent(objectPath);
      final uri = Uri.parse(
        'https://firebasestorage.googleapis.com/v0/b/$_firebaseStorageBucket/o?uploadType=media&name=$encodedName',
      );
      final headers = <String, String>{
        'Content-Type': contentType,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      final res = await http
          .post(uri, headers: headers, body: bytes)
          .timeout(const Duration(seconds: 120));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final dlTokens = (decoded['downloadTokens'] ?? '').toString();
          final name = (decoded['name'] ?? objectPath).toString();
          final encoded = Uri.encodeComponent(name);
          if (dlTokens.isNotEmpty) {
            final firstTok = dlTokens.split(',').first.trim();
            return 'https://firebasestorage.googleapis.com/v0/b/$_firebaseStorageBucket/o/$encoded?alt=media&token=$firstTok';
          }
          return 'https://firebasestorage.googleapis.com/v0/b/$_firebaseStorageBucket/o/$encoded?alt=media';
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String> uploadFileBytes({
    required Uint8List bytes,
    required String filename,
    String pathPrefix = 'media',
    String mimeTypeHint = 'image/jpeg',
    void Function(double progress)? onProgress,
  }) async {
    if (bytes.isEmpty) {
      throw Exception('Empty media file');
    }

    final key = buildSanitizedR2Key(pathPrefix, filename);
    onProgress?.call(0.05);

    // 1. Primary: Presigned R2 direct PUT (with transient retry + backoff)
    for (var attempt = 0; attempt < 2; attempt++) {
      final presign = await _requestR2Presign(key: key, contentType: mimeTypeHint);
      if (presign != null) {
        try {
          onProgress?.call(0.25);
          final putRes = await http
              .put(
                Uri.parse(presign.uploadUrl),
                headers: {'Content-Type': mimeTypeHint},
                body: bytes,
              )
              .timeout(const Duration(seconds: 120));
          if (putRes.statusCode >= 200 && putRes.statusCode < 300) {
            onProgress?.call(1.0);
            return presign.publicUrl;
          }
        } catch (_) {}
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
    }

    // 2. Secondary: Ennvo R2 multipart endpoint (< 4MB files)
    if (bytes.lengthInBytes <= 3800 * 1024) {
      try {
        final req = http.MultipartRequest('POST', Uri.parse(_r2UploadEndpoint));
        req.fields['pathPrefix'] = pathPrefix;
        req.files.add(
          http.MultipartFile.fromBytes(
            'file',
            bytes,
            filename: filename.isNotEmpty
                ? filename
                : '${pathPrefix}_${DateTime.now().millisecondsSinceEpoch}',
          ),
        );
        final streamed = await req.send().timeout(const Duration(seconds: 90));
        final body = await streamed.stream.bytesToString();
        if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
          final decoded = jsonDecode(body);
          if (decoded is Map &&
              decoded['url'] != null &&
              decoded['url'].toString().startsWith('http')) {
            onProgress?.call(1.0);
            return decoded['url'].toString();
          }
        }
      } catch (_) {}
    }

    // 3. Tertiary: Firebase Storage REST upload
    final fbUrl = await _uploadBytesToFirebaseStorage(
      bytes: bytes,
      objectPath: key,
      contentType: mimeTypeHint,
    );
    if (fbUrl != null && fbUrl.startsWith('http')) {
      onProgress?.call(1.0);
      return fbUrl;
    }

    // 4. Quaternary: Public high-speed fallback (preserves original 4K image & HD video)
    try {
      final req = http.MultipartRequest('POST', Uri.parse(_publicFallbackHost));
      req.fields['reqtype'] = 'fileupload';
      req.files.add(
        http.MultipartFile.fromBytes(
          'fileToUpload',
          bytes,
          filename: filename.isNotEmpty
              ? filename
              : 'ennvo_${DateTime.now().millisecondsSinceEpoch}.bin',
        ),
      );
      final streamed = await req.send().timeout(const Duration(seconds: 120));
      final body = (await streamed.stream.bytesToString()).trim();
      if (streamed.statusCode >= 200 &&
          streamed.statusCode < 300 &&
          body.startsWith('https://')) {
        onProgress?.call(1.0);
        return body;
      }
    } catch (_) {}

    // 5. Offline / tiny image safety fallback (never bloats > 450KB into Firestore)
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
    void Function(double progress)? onProgress,
  }) async {
    final file = File(filePath);
    final fileLength = await file.length();
    final key = buildSanitizedR2Key(pathPrefix, filename);
    onProgress?.call(0.05);

    // 1. Primary: Presigned R2 direct streamed PUT (handles large 4K video/audio smoothly)
    for (var attempt = 0; attempt < 2; attempt++) {
      final presign = await _requestR2Presign(key: key, contentType: mimeTypeHint);
      if (presign != null) {
        final client = http.Client();
        try {
          final req = http.StreamedRequest('PUT', Uri.parse(presign.uploadUrl));
          req.headers['Content-Type'] = mimeTypeHint;
          req.contentLength = fileLength;

          var sent = 0;
          final stream = file.openRead();
          unawaited(
            stream.listen(
              (chunk) {
                req.sink.add(chunk);
                sent += chunk.length;
                if (fileLength > 0) {
                  onProgress?.call((sent / fileLength).clamp(0.05, 0.96));
                }
              },
              onError: (Object e, StackTrace st) {
                req.sink.addError(e, st);
                req.sink.close();
              },
              onDone: () => req.sink.close(),
            ).asFuture<void>(),
          );

          final streamed = await client.send(req).timeout(const Duration(seconds: 240));
          await streamed.stream.drain<void>();
          if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
            onProgress?.call(1.0);
            client.close();
            return presign.publicUrl;
          }
        } catch (_) {
        } finally {
          client.close();
        }
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    // 2. Secondary: Ennvo R2 multipart for smaller files (< 3.8MB)
    if (fileLength <= 3800 * 1024) {
      try {
        final req = http.MultipartRequest('POST', Uri.parse(_r2UploadEndpoint));
        req.fields['pathPrefix'] = pathPrefix;
        req.files.add(await http.MultipartFile.fromPath('file', filePath, filename: filename));
        final streamed = await req.send().timeout(const Duration(seconds: 150));
        final body = await streamed.stream.bytesToString();
        if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
          final decoded = jsonDecode(body);
          if (decoded is Map &&
              decoded['url'] != null &&
              decoded['url'].toString().startsWith('http')) {
            onProgress?.call(1.0);
            return decoded['url'].toString();
          }
        }
      } catch (_) {}
    }

    // 3. Tertiary: Firebase Storage REST upload for medium files
    if (fileLength <= 25 * 1024 * 1024) {
      final bytes = await file.readAsBytes();
      final fbUrl = await _uploadBytesToFirebaseStorage(
        bytes: bytes,
        objectPath: key,
        contentType: mimeTypeHint,
      );
      if (fbUrl != null && fbUrl.startsWith('http')) {
        onProgress?.call(1.0);
        return fbUrl;
      }
    }

    // 4. Quaternary: Public host streaming multipart
    try {
      final req = http.MultipartRequest('POST', Uri.parse(_publicFallbackHost));
      req.fields['reqtype'] = 'fileupload';
      req.files.add(await http.MultipartFile.fromPath('fileToUpload', filePath, filename: filename));
      final streamed = await req.send().timeout(const Duration(seconds: 210));
      final body = (await streamed.stream.bytesToString()).trim();
      if (streamed.statusCode >= 200 &&
          streamed.statusCode < 300 &&
          body.startsWith('https://')) {
        onProgress?.call(1.0);
        return body;
      }
    } catch (_) {}

    throw Exception('Media upload failed. Check your network connection.');
  }
}
