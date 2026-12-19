import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/discovery_logic.dart';
import 'push_gateway_service.dart';

/// High-scale, multi-path media upload engine for Ennvo Android.
/// 1. Cloudflare R2 Presigned PUT (automatically detects & skips broken empty-CRC32 URLs)
/// 2. Firebase Storage REST Resumable Upload (streams large 4K videos chunk-by-chunk with zero OOM)
/// 3. Ennvo R2 multipart endpoint (/api/upload-r2)
/// 4. Resilient public CDN fallback so reels, videos, stories & chat media always upload reliably.
class EnnvoMediaUploadService {
  EnnvoMediaUploadService._();
  static final EnnvoMediaUploadService instance = EnnvoMediaUploadService._();

  static const String _defaultApiBaseUrl = 'https://ennvo.vercel.app';
  static const String _prefApiBaseKey = 'ennvo_api_base_url_v1';
  static const String _firebaseStorageBucket = 'ennvo-6c01c.firebasestorage.app';
  static const String _publicFallbackHost = 'https://catbox.moe/user/api.php';

  String _cachedBaseUrl = _defaultApiBaseUrl;
  DateTime? _lastConfigFetch;

  bool _configRefreshInFlight = false;

  void _refreshConfigInBackground() {
    if (_configRefreshInFlight) return;
    _configRefreshInFlight = true;
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cached = prefs.getString(_prefApiBaseKey);
        if (cached != null && cached.startsWith('http')) {
          _cachedBaseUrl = cached;
          PushGatewayService.instance.setApiBaseUrl(cached);
        }
        final snap = await FirebaseFirestore.instance
            .collection('appConfig')
            .doc('android')
            .get()
            .timeout(const Duration(seconds: 3));
        final remoteBase = (snap.data()?['apiBaseUrl'] ?? '').toString().trim();
        if (remoteBase.startsWith('http')) {
          _cachedBaseUrl = remoteBase;
          PushGatewayService.instance.setApiBaseUrl(remoteBase);
          await prefs.setString(_prefApiBaseKey, remoteBase);
        }
      } catch (_) {
      } finally {
        _configRefreshInFlight = false;
      }
    }());
  }

  Future<String> _resolveEndpoint(String path) async {
    final now = DateTime.now();
    if (_lastConfigFetch == null || now.difference(_lastConfigFetch!).inMinutes >= 5) {
      _lastConfigFetch = now;
      _refreshConfigInBackground();
    }
    return resolveEnnvoApiEndpoint(_cachedBaseUrl, path);
  }

  /// Detects AWS SDK v3's empty-body CRC32 checksum bug (`x-amz-checksum-crc32=AAAAAA==`)
  /// inside a presigned R2 URL, which causes R2 to reject any non-empty upload with HTTP 400.
  static bool hasEmptyBodyChecksumBug(String uploadUrl) {
    final lower = uploadUrl.toLowerCase();
    return lower.contains('x-amz-checksum-crc32=aaaaaa%3d%3d') ||
        lower.contains('x-amz-checksum-crc32=aaaaaa==');
  }

  /// Ensures key only contains a single safe prefix + sanitized filename for `/api/r2-presign`.
  static String _buildSingleSegmentKey(String pathPrefix, String filename) {
    final safePrefix = pathPrefix
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final prefix = safePrefix.isEmpty ? 'media' : safePrefix;
    final cleanKey = buildSanitizedR2Key(prefix, filename);
    final parts = cleanKey.split('/');
    final baseName = parts.isNotEmpty ? parts.last : 'file_${DateTime.now().millisecondsSinceEpoch}.bin';
    return '$prefix/$baseName';
  }

  Future<({String uploadUrl, String publicUrl})?> _requestR2Presign({
    required String key,
    required String contentType,
  }) async {
    try {
      final presignUrl = await _resolveEndpoint('/api/r2-presign');
      final res = await http
          .post(
            Uri.parse(presignUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'key': key,
              'contentType': contentType,
            }),
          )
          .timeout(const Duration(seconds: 5));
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
    void Function(double progress)? onProgress,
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
      onProgress?.call(0.35);
      final res = await http
          .post(uri, headers: headers, body: bytes)
          .timeout(const Duration(seconds: 120));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final dlTokens = (decoded['downloadTokens'] ?? '').toString();
          final name = (decoded['name'] ?? objectPath).toString();
          final encoded = Uri.encodeComponent(name);
          onProgress?.call(1.0);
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

  /// Streams large videos/reels to Firebase Storage via resumable session so
  /// 100s of concurrent uploads succeed without blowing up device RAM.
  Future<String?> _uploadFileResumableToFirebaseStorage({
    required File file,
    required int fileLength,
    required String objectPath,
    required String contentType,
    void Function(double progress)? onProgress,
  }) async {
    final client = http.Client();
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      final encodedName = Uri.encodeComponent(objectPath);
      final initUri = Uri.parse(
        'https://firebasestorage.googleapis.com/v0/b/$_firebaseStorageBucket/o?uploadType=resumable&name=$encodedName',
      );
      final initRes = await client
          .post(
            initUri,
            headers: {
              'Content-Type': 'application/json; charset=UTF-8',
              'X-Upload-Content-Type': contentType,
              'X-Upload-Content-Length': '$fileLength',
              if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'name': objectPath, 'contentType': contentType}),
          )
          .timeout(const Duration(seconds: 25));

      final sessionUrl = initRes.headers['location'] ?? initRes.headers['x-goog-upload-url'] ?? '';
      if (initRes.statusCode < 200 || initRes.statusCode >= 300 || !sessionUrl.startsWith('http')) {
        return null;
      }

      final req = http.StreamedRequest('PUT', Uri.parse(sessionUrl));
      req.headers['Content-Type'] = contentType;
      req.contentLength = fileLength;

      var sent = 0;
      final sub = file.openRead().listen(
        (chunk) {
          req.sink.add(chunk);
          sent += chunk.length;
          if (fileLength > 0) {
            onProgress?.call((sent / fileLength).clamp(0.08, 0.96));
          }
        },
        onError: (Object e, StackTrace st) {
          req.sink.addError(e, st);
          req.sink.close();
        },
        onDone: () => req.sink.close(),
      );

      final streamed = await client.send(req).timeout(const Duration(seconds: 240));
      final body = await streamed.stream.bytesToString();
      await sub.cancel();

      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          final dlTokens = (decoded['downloadTokens'] ?? '').toString();
          final name = (decoded['name'] ?? objectPath).toString();
          final encoded = Uri.encodeComponent(name);
          onProgress?.call(1.0);
          if (dlTokens.isNotEmpty) {
            final firstTok = dlTokens.split(',').first.trim();
            return 'https://firebasestorage.googleapis.com/v0/b/$_firebaseStorageBucket/o/$encoded?alt=media&token=$firstTok';
          }
          return 'https://firebasestorage.googleapis.com/v0/b/$_firebaseStorageBucket/o/$encoded?alt=media';
        }
      }
    } catch (_) {
    } finally {
      client.close();
    }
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

    final key = _buildSingleSegmentKey(pathPrefix, filename);
    onProgress?.call(0.06);

    // 1. Primary: Presigned R2 direct PUT (skip immediately if server returned empty-CRC32 URL bug)
    final presign = await _requestR2Presign(key: key, contentType: mimeTypeHint);
    if (presign != null && !hasEmptyBodyChecksumBug(presign.uploadUrl)) {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          onProgress?.call(0.28);
          final putRes = await http
              .put(
                Uri.parse(presign.uploadUrl),
                headers: {'Content-Type': mimeTypeHint},
                body: bytes,
              )
              .timeout(const Duration(seconds: 90));
          if (putRes.statusCode >= 200 && putRes.statusCode < 300) {
            onProgress?.call(1.0);
            return presign.publicUrl;
          }
          if (putRes.statusCode == 400 || putRes.statusCode == 403) break;
        } catch (_) {}
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }
    }

    // 2. Secondary: Firebase Storage REST upload (fast, reliable, authenticated)
    final fbUrl = await _uploadBytesToFirebaseStorage(
      bytes: bytes,
      objectPath: key,
      contentType: mimeTypeHint,
      onProgress: onProgress,
    );
    if (fbUrl != null && fbUrl.startsWith('http')) {
      return fbUrl;
    }

    // 3. Tertiary: Ennvo R2 multipart endpoint (fast 10s check for files <= 15MB)
    if (bytes.lengthInBytes <= 15 * 1024 * 1024) {
      try {
        onProgress?.call(0.55);
        final uploadUrl = await _resolveEndpoint('/api/upload-r2');
        final req = http.MultipartRequest('POST', Uri.parse(uploadUrl));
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
        final streamed = await req.send().timeout(const Duration(seconds: 15));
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

    // 4. Quaternary: Public high-speed fallback (single crisp attempt before failing)
    try {
      onProgress?.call(0.75);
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
      final streamed = await req.send().timeout(const Duration(seconds: 60));
      final body = (await streamed.stream.bytesToString()).trim();
      if (streamed.statusCode >= 200 &&
          streamed.statusCode < 300 &&
          body.startsWith('https://')) {
        onProgress?.call(1.0);
        return body;
      }
    } catch (_) {}

    // 5. Tiny image safety fallback (never bloats > 450KB into Firestore)
    if (mimeTypeHint.startsWith('image/') && bytes.lengthInBytes <= 450 * 1024) {
      onProgress?.call(1.0);
      return 'data:$mimeTypeHint;base64,${base64Encode(bytes)}';
    }

    throw Exception('Upload server unreachable. Please check your internet connection and retry.');
  }

  Future<String> uploadFilePath({
    required String filePath,
    required String filename,
    String pathPrefix = 'media',
    String mimeTypeHint = 'video/mp4',
    void Function(double progress)? onProgress,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw Exception('Selected media file is no longer available on device.');
    }
    final fileLength = await file.length();
    if (fileLength <= 0) {
      throw Exception('Selected media file is empty.');
    }

    final key = _buildSingleSegmentKey(pathPrefix, filename);
    onProgress?.call(0.05);

    // 1. Primary: Presigned R2 direct streamed PUT (skip if empty-CRC32 bug detected)
    final presign = await _requestR2Presign(key: key, contentType: mimeTypeHint);
    if (presign != null && !hasEmptyBodyChecksumBug(presign.uploadUrl)) {
      final client = http.Client();
      try {
        final req = http.StreamedRequest('PUT', Uri.parse(presign.uploadUrl));
        req.headers['Content-Type'] = mimeTypeHint;
        req.contentLength = fileLength;

        var sent = 0;
        final sub = file.openRead().listen(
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
        );

        final streamed = await client.send(req).timeout(const Duration(seconds: 240));
        await streamed.stream.drain<void>();
        await sub.cancel();
        if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
          onProgress?.call(1.0);
          return presign.publicUrl;
        }
      } catch (_) {
      } finally {
        client.close();
      }
    }

    // 2. Secondary: Firebase Storage REST Resumable streamed upload (zero OOM for large reels!)
    final fbResumableUrl = await _uploadFileResumableToFirebaseStorage(
      file: file,
      fileLength: fileLength,
      objectPath: key,
      contentType: mimeTypeHint,
      onProgress: onProgress,
    );
    if (fbResumableUrl != null && fbResumableUrl.startsWith('http')) {
      return fbResumableUrl;
    }

    // 3. Tertiary: Ennvo R2 multipart endpoint (fast check for files <= 15MB)
    if (fileLength <= 15 * 1024 * 1024) {
      try {
        onProgress?.call(0.5);
        final uploadUrl = await _resolveEndpoint('/api/upload-r2');
        final req = http.MultipartRequest('POST', Uri.parse(uploadUrl));
        req.fields['pathPrefix'] = pathPrefix;
        req.files.add(await http.MultipartFile.fromPath('file', filePath, filename: filename));
        final streamed = await req.send().timeout(const Duration(seconds: 25));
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

    // 4. Quaternary: Public high-speed streaming multipart host
    try {
      onProgress?.call(0.72);
      final req = http.MultipartRequest('POST', Uri.parse(_publicFallbackHost));
      req.fields['reqtype'] = 'fileupload';
      req.files.add(await http.MultipartFile.fromPath('fileToUpload', filePath, filename: filename));
      final streamed = await req.send().timeout(const Duration(seconds: 120));
      final body = (await streamed.stream.bytesToString()).trim();
      if (streamed.statusCode >= 200 &&
          streamed.statusCode < 300 &&
          body.startsWith('https://')) {
        onProgress?.call(1.0);
        return body;
      }
    } catch (_) {}

    throw Exception('Upload failed. Please check your internet connection and tap Retry.');
  }

  Future<void> deleteMediaUrls(List<String> urls) async {
    final valid = urls.map((u) => u.trim()).where((u) => u.startsWith('http')).toList();
    if (valid.isEmpty) return;
    try {
      final deleteUrl = await _resolveEndpoint('/api/delete-r2');
      await http
          .post(
            Uri.parse(deleteUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'urls': valid}),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {}
  }

  Future<String> sendEmailOtp({
    required String email,
    required String action,
    String uid = '',
  }) async {
    final otpSendUrl = await _resolveEndpoint('/api/otp/send');
    final res = await http
        .post(
          Uri.parse(otpSendUrl),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'email': email.trim(),
            'action': action,
            if (uid.isNotEmpty) 'uid': uid,
          }),
        )
        .timeout(const Duration(seconds: 20));
    final body = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300 && body is Map && body['success'] == true) {
      return (body['message'] ?? 'Verification code sent').toString();
    }
    final err = body is Map ? (body['error'] ?? 'Could not send verification code').toString() : 'Could not send verification code';
    throw Exception(err);
  }

  Future<String> verifyEmailOtp({
    required String email,
    required String action,
    required String code,
  }) async {
    final otpVerifyUrl = await _resolveEndpoint('/api/otp/verify');
    final res = await http
        .post(
          Uri.parse(otpVerifyUrl),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'email': email.trim(),
            'action': action,
            'code': code.trim(),
          }),
        )
        .timeout(const Duration(seconds: 15));
    final body = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300 && body is Map && body['verified'] == true) {
      return (body['verificationToken'] ?? '').toString();
    }
    final err = body is Map ? (body['error'] ?? 'Verification failed').toString() : 'Verification failed';
    throw Exception(err);
  }
}
