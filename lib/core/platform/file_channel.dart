import 'package:flutter/services.dart';

/// SAF-backed file access for the two operations Android scoped storage makes
/// awkward without a plugin: exporting/importing a JSON backup and choosing a
/// playlist cover. The user grants exactly one URI at a time; Spotilark never
/// asks for broad storage permission.
class FileChannel {
  const FileChannel([this._channel = const MethodChannel('spotilark/files')]);

  final MethodChannel _channel;

  /// Opens Android's "Save as" sheet. Returns false when the user cancelled or
  /// the write failed, so the caller never claims a backup exists on a cancel.
  Future<bool> exportText({
    required String fileName,
    required String text,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('exportText', {
            'fileName': fileName,
            'text': text,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the document picker and returns the selected file's UTF-8 text.
  Future<String?> importText() async {
    try {
      return await _channel.invokeMethod<String>('importText');
    } catch (_) {
      return null;
    }
  }

  /// Lets the user pick an image; the native side copies it into app-private
  /// storage and returns the copied path (stable across URI permission expiry).
  Future<String?> pickImageCopy() async {
    try {
      return await _channel.invokeMethod<String>('pickImageCopy');
    } catch (_) {
      return null;
    }
  }

  /// Picks a screenshot for a bug report/feature request and copies it into
  /// the app-private `feedback/` folder. Returns null on cancel or when the
  /// current platform has no picker.
  Future<String?> pickFeedbackImageCopy() async {
    try {
      return await _channel.invokeMethod<String>('pickFeedbackImageCopy');
    } catch (_) {
      return null;
    }
  }

  Future<void> openEmail({
    required String to,
    required String subject,
    required String body,
  }) async {
    try {
      await _channel.invokeMethod<void>('openEmail', {
        'to': to,
        'subject': subject,
        'body': body,
      });
    } catch (_) {
      // No mail client: the Settings row remains useful as documentation.
    }
  }

  Future<void> openUrl(String url) async {
    try {
      await _channel.invokeMethod<void>('openUrl', url);
    } catch (_) {
      // Best effort.
    }
  }

  Future<void> shareText({
    required String subject,
    required String text,
  }) async {
    try {
      await _channel.invokeMethod<void>('shareText', {
        'subject': subject,
        'text': text,
      });
    } catch (_) {
      // Callers offer clipboard as the fallback.
    }
  }
}
