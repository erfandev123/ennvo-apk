import 'dart:async';
import 'package:flutter/foundation.dart';

enum EnnvoUploadStatus {
  uploading,
  success,
  failed,
}

class EnnvoPendingUpload {
  final String id;
  final String kind; // 'post' | 'reel' | 'story'
  final String label;
  final double progress;
  final EnnvoUploadStatus status;
  final String? error;
  final VoidCallback? onRetry;

  const EnnvoPendingUpload({
    required this.id,
    required this.kind,
    required this.label,
    this.progress = 0.08,
    this.status = EnnvoUploadStatus.uploading,
    this.error,
    this.onRetry,
  });

  EnnvoPendingUpload copyWith({
    String? label,
    double? progress,
    EnnvoUploadStatus? status,
    String? error,
    VoidCallback? onRetry,
    bool clearRetry = false,
  }) {
    return EnnvoPendingUpload(
      id: id,
      kind: kind,
      label: label ?? this.label,
      progress: progress ?? this.progress,
      status: status ?? this.status,
      error: error ?? this.error,
      onRetry: clearRetry ? null : (onRetry ?? this.onRetry),
    );
  }
}

/// Tracks optimistic background post/reel/story uploads so creators return
/// immediately to Feed/Reels while a sleek compact progress pill runs live.
class UploadProgressService {
  UploadProgressService._();
  static final UploadProgressService instance = UploadProgressService._();

  final ValueNotifier<List<EnnvoPendingUpload>> uploads = ValueNotifier<List<EnnvoPendingUpload>>(const []);
  final Map<String, Timer> _dismissTimers = {};

  void enqueue({
    required String id,
    required String kind,
    required String label,
    double initialProgress = 0.12,
    VoidCallback? onRetry,
  }) {
    _dismissTimers.remove(id)?.cancel();
    final next = List<EnnvoPendingUpload>.from(uploads.value)
      ..removeWhere((u) => u.id == id)
      ..insert(
        0,
        EnnvoPendingUpload(
          id: id,
          kind: kind,
          label: label,
          progress: initialProgress.clamp(0.02, 0.99),
          status: EnnvoUploadStatus.uploading,
          onRetry: onRetry,
        ),
      );
    uploads.value = next;
  }

  void updateProgress(String id, double progress, {String? label}) {
    final next = uploads.value.map((u) {
      if (u.id != id) return u;
      return u.copyWith(
        progress: progress.clamp(0.02, 0.99),
        label: label,
        status: EnnvoUploadStatus.uploading,
      );
    }).toList();
    uploads.value = next;
  }

  void complete(String id, {String? label}) {
    _dismissTimers.remove(id)?.cancel();
    final next = uploads.value.map((u) {
      if (u.id != id) return u;
      return u.copyWith(
        progress: 1.0,
        label: label ?? 'Posted!',
        status: EnnvoUploadStatus.success,
        clearRetry: true,
      );
    }).toList();
    uploads.value = next;
    _dismissTimers[id] = Timer(const Duration(milliseconds: 2600), () => remove(id));
  }

  void fail(String id, String error, {VoidCallback? onRetry}) {
    _dismissTimers.remove(id)?.cancel();
    final next = uploads.value.map((u) {
      if (u.id != id) return u;
      return u.copyWith(
        label: 'Upload failed',
        status: EnnvoUploadStatus.failed,
        error: error,
        onRetry: onRetry ?? u.onRetry,
      );
    }).toList();
    uploads.value = next;
    _dismissTimers[id] = Timer(const Duration(seconds: 30), () => remove(id));
  }

  void retry(String id) {
    final idx = uploads.value.indexWhere((u) => u.id == id);
    if (idx < 0) return;
    final cb = uploads.value[idx].onRetry;
    if (cb == null) {
      remove(id);
      return;
    }
    _dismissTimers.remove(id)?.cancel();
    updateProgress(id, 0.08, label: 'Retrying...');
    cb();
  }

  void remove(String id) {
    _dismissTimers.remove(id)?.cancel();
    final filtered = uploads.value.where((u) => u.id != id).toList();
    if (filtered.length != uploads.value.length) {
      uploads.value = filtered;
    }
  }
}
