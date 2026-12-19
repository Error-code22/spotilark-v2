/// Uploads feedback reports and their screenshots to Supabase.
///
/// The app does not require an account for feedback: requests use the public
/// anon key, and the migration's RLS policies allow INSERT only. Reading the
/// reports is done from the Supabase dashboard / service role.
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:supabase/supabase.dart';

import 'feedback_models.dart';

const String kFeedbackTable = 'feedback_reports';
const String kFeedbackImageBucket = 'feedback-images';
const int kMaxFeedbackImages = 4;
const int kMaxFeedbackImageBytes = 10 * 1024 * 1024;

abstract interface class FeedbackRemote {
  bool get isConfigured;

  /// Uploads [images] and inserts the report. Throws [FeedbackException] with
  /// a short message on failure. Retrying is safe.
  Future<void> submit(FeedbackReport report, List<File> images);
}

/// Used when the build has no Supabase URL/key (e.g. tests or a stripped env).
class DisabledFeedbackRemote implements FeedbackRemote {
  const DisabledFeedbackRemote();

  @override
  bool get isConfigured => false;

  @override
  Future<void> submit(FeedbackReport report, List<File> images) async {
    throw const FeedbackException(
      'Feedback upload is not configured in this build.',
    );
  }
}

class SupabaseFeedbackRemote implements FeedbackRemote {
  SupabaseFeedbackRemote({
    required String supabaseUrl,
    required String anonKey,
    SupabaseClient? client,
    this.timeout = const Duration(seconds: 25),
  }) : _configured =
           supabaseUrl.trim().startsWith('http') &&
           anonKey.trim().isNotEmpty,
       _client =
           client ??
           SupabaseClient(
             supabaseUrl.trim(),
             anonKey.trim(),
             authOptions: AuthClientOptions(autoRefreshToken: false),
           );

  final bool _configured;
  final SupabaseClient _client;
  final Duration timeout;

  @override
  bool get isConfigured => _configured;

  /// Releases the Supabase HTTP client. The provider owns this instance.
  void dispose() => _client.dispose();

  @override
  Future<void> submit(FeedbackReport report, List<File> images) async {
    if (!_configured) {
      throw const FeedbackException(
        'Feedback upload is not configured in this build.',
      );
    }
    if (images.length > kMaxFeedbackImages) {
      throw const FeedbackException('Too many screenshots were attached.');
    }

    try {
      final uploadedPaths = <String>[];
      for (var i = 0; i < images.length; i++) {
        final file = images[i];
        if (!await file.exists()) {
          throw const FeedbackException(
            'An attached screenshot is no longer on this device.',
          );
        }
        final length = await file.length();
        if (length > kMaxFeedbackImageBytes) {
          throw const FeedbackException(
            'A screenshot is larger than 10 MB. Remove it and add a smaller '
            'one.',
          );
        }
        final bytes = await file.readAsBytes();
        final ext = _extensionFor(file.path);
        final objectPath = '${report.clientId}/${i + 1}.$ext';
        try {
          await _client.storage
              .from(kFeedbackImageBucket)
              .uploadBinary(
                objectPath,
                bytes,
                fileOptions: FileOptions(
                  // Deterministic path per report+index: a retry after a
                  // partial upload simply reuses the existing object.
                  upsert: false,
                  contentType: _contentTypeFor(ext),
                  cacheControl: '3600',
                ),
              )
              .timeout(timeout);
        } on StorageException catch (error) {
          if (!_isDuplicateStorageError(error)) rethrow;
        }
        uploadedPaths.add(objectPath);
      }

      final createdAt = DateTime.fromMillisecondsSinceEpoch(
        report.createdAtMs,
        isUtc: true,
      ).toIso8601String();
      final contact = report.contact?.trim();
      await _client
          .from(kFeedbackTable)
          .insert({
            'client_id': report.clientId,
            'kind': report.kind.wireValue,
            'title': report.title,
            'details': report.details,
            'contact': (contact == null || contact.isEmpty) ? null : contact,
            'app_version': report.appVersion,
            'build_number': report.buildNumber,
            'platform': report.platform,
            'image_paths': uploadedPaths,
            'status': 'new',
            'created_at': createdAt,
          })
          .timeout(timeout);
    } on FeedbackException {
      rethrow;
    } on PostgrestException catch (error) {
      // 23505 = unique_violation on client_id. The row was already inserted
      // (e.g. the response was lost); treat the retry as success.
      if (error.code == '23505') return;
      throw FeedbackException(_friendlyError(error));
    } catch (error) {
      throw FeedbackException(_friendlyError(error));
    }
  }

  bool _isDuplicateStorageError(StorageException error) {
    final text = '${error.error ?? ''} ${error.message}'.toLowerCase();
    return error.statusCode == '409' ||
        text.contains('duplicate') ||
        text.contains('already exists');
  }

  String _extensionFor(String path) {
    final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
    return switch (ext) {
      'png' => 'png',
      'webp' => 'webp',
      'gif' => 'gif',
      'jpeg' => 'jpeg',
      _ => 'jpg',
    };
  }

  String _contentTypeFor(String ext) {
    return switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'jpeg' => 'image/jpeg',
      _ => 'image/jpeg',
    };
  }

  String _friendlyError(Object error) {
    if (error is FeedbackException) return error.message;
    if (error is TimeoutException) {
      return 'The feedback service took too long to respond.';
    }
    if (error is SocketException) {
      return 'Could not reach the feedback service. Check your connection.';
    }
    if (error is StorageException) {
      final code = error.statusCode ?? '';
      final text = '${error.error ?? ''} ${error.message}'.toLowerCase();
      if (code == '404' || text.contains('bucket')) {
        return 'The feedback-images bucket is not set up yet. Run the '
            'Supabase migration.';
      }
      if (code == '403' || code == '401' || text.contains('policy')) {
        return 'The feedback service refused the screenshot upload. Check '
            'the storage policies.';
      }
      return 'The feedback service could not store the screenshot'
          '${code.isEmpty ? '' : ' (HTTP $code)'}.';
    }
    if (error is PostgrestException) {
      final code = error.code ?? '';
      final text = error.message.toLowerCase();
      if (code == '42501' ||
          text.contains('row-level security') ||
          text.contains('permission denied')) {
        return 'The feedback service refused the report. Check the '
            'feedback_reports policies.';
      }
      if (code == '42P01' ||
          code == 'PGRST205' ||
          text.contains('feedback_reports') ||
          text.contains('does not exist')) {
        return 'The feedback_reports table is not set up yet. Run the '
            'Supabase migration.';
      }
      if (code == '23514') {
        return 'The feedback service rejected the report fields.';
      }
      return 'The feedback service returned an error'
          '${code.isEmpty ? '' : ' ($code)'}.';
    }
    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') ||
        text.contains('clientexception') ||
        text.contains('failed host lookup') ||
        text.contains('connection')) {
      return 'Could not reach the feedback service. Check your connection.';
    }
    return 'The feedback service returned an unexpected error.';
  }
}
