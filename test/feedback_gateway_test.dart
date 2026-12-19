import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:supabase/supabase.dart';

import 'package:spotilark/features/feedback/data/feedback_gateway.dart';
import 'package:spotilark/features/feedback/data/feedback_models.dart';

const _clientId = '0123456789abcdef0123456789abcdef';

FeedbackReport _report({List<String> images = const []}) {
  return FeedbackReport(
    id: 1,
    clientId: _clientId,
    kind: FeedbackKind.bug,
    title: 'Crash',
    details: 'It crashed after tapping play.',
    contact: 'me@example.com',
    appVersion: '1.1.0',
    buildNumber: '2',
    platform: 'android',
    imagePaths: images,
    status: FeedbackReport.pendingStatus,
    createdAtMs: DateTime.utc(2026, 12, 18, 12).millisecondsSinceEpoch,
    syncedAtMs: null,
    lastError: null,
  );
}

http.Client _stubClient(
  Future<http.Response> Function(http.Request request) handler,
) {
  return _StubClient(handler);
}

/// Minimal [http.Client] that preserves `response.request`. The postgrest and
/// storage clients read the original request's method/headers from it, which
/// `MockClient` drops when converting to a streamed response.
class _StubClient extends http.BaseClient {
  _StubClient(this._handler);

  final Future<http.Response> Function(http.Request request) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    final copy = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = bytes;
    final response = await _handler(copy);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      contentLength: response.bodyBytes.length,
      headers: response.headers,
      reasonPhrase: response.reasonPhrase,
      request: request,
    );
  }
}

SupabaseFeedbackRemote _remote(http.Client client) {
  return SupabaseFeedbackRemote(
    supabaseUrl: 'https://example.supabase.co',
    anonKey: 'anon-key',
    client: SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: client,
    ),
    timeout: const Duration(seconds: 5),
  );
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('spotilark-feedback-gw-');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('DisabledFeedbackRemote reports unconfigured and throws clearly', () async {
    const remote = DisabledFeedbackRemote();
    expect(remote.isConfigured, isFalse);
    await expectLater(
      remote.submit(_report(), const []),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('not configured'),
        ),
      ),
    );
  });

  test('uploads screenshots then inserts the report row', () async {
    final image = File(p.join(tempDir.path, 'shot.png'));
    await image.writeAsBytes([137, 80, 78, 71]);
    final requests = <http.Request>[];

    final remote = _remote(
      _stubClient((request) async {
        requests.add(request);
        if (request.url.path.contains('/storage/v1/object/')) {
          return http.Response(
            jsonEncode({'Key': 'feedback-images/$_clientId/1.png'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/rest/v1/feedback_reports')) {
          return http.Response('', 201);
        }
        return http.Response('not found', 404);
      }),
    );
    addTearDown(remote.dispose);
    expect(remote.isConfigured, isTrue);

    await remote.submit(_report(images: [image.path]), [image]);

    expect(requests, hasLength(2));
    expect(requests[0].method, 'POST');
    expect(
      requests[0].url.path,
      '/storage/v1/object/feedback-images/$_clientId/1.png',
    );
    expect(requests[0].headers['apikey'], 'anon-key');

    expect(requests[1].method, 'POST');
    expect(requests[1].url.path, '/rest/v1/feedback_reports');
    final body = jsonDecode(requests[1].body) as Map<String, dynamic>;
    expect(body['client_id'], _clientId);
    expect(body['kind'], 'bug');
    expect(body['title'], 'Crash');
    expect(body['details'], 'It crashed after tapping play.');
    expect(body['contact'], 'me@example.com');
    expect(body['app_version'], '1.1.0');
    expect(body['build_number'], '2');
    expect(body['platform'], 'android');
    expect(body['image_paths'], ['$_clientId/1.png']);
    expect(body['status'], 'new');
    expect(
      body['created_at'],
      DateTime.utc(2026, 12, 18, 12).toIso8601String(),
    );
  });

  test('retrying after a partial upload is treated as success', () async {
    final image = File(p.join(tempDir.path, 'shot.jpg'));
    await image.writeAsBytes([1, 2, 3]);
    final remote = _remote(
      _stubClient((request) async {
        if (request.url.path.contains('/storage/v1/object/')) {
          return http.Response(
            jsonEncode({
              'statusCode': '409',
              'error': 'Duplicate',
              'message': 'The resource already exists',
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/rest/v1/feedback_reports')) {
          return http.Response(
            jsonEncode({
              'code': '23505',
              'message':
                  'duplicate key value violates unique constraint '
                  '"feedback_reports_client_id_key"',
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('not found', 404);
      }),
    );
    addTearDown(remote.dispose);

    await remote.submit(_report(images: [image.path]), [image]);
  });

  test('maps missing table and missing bucket errors to setup hints', () async {
    final noImage = _remote(
      _stubClient((request) async {
        return http.Response(
          jsonEncode({
            'code': 'PGRST205',
            'message':
                "Could not find the table 'public.feedback_reports' in the "
                'schema cache',
          }),
          404,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(noImage.dispose);
    await expectLater(
      noImage.submit(_report(), const []),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('migration'),
        ),
      ),
    );

    final image = File(p.join(tempDir.path, 'shot.png'));
    await image.writeAsBytes([1, 2, 3]);
    final withImage = _remote(
      _stubClient((request) async {
        return http.Response(
          jsonEncode({
            'statusCode': '404',
            'error': 'not_found',
            'message': 'Bucket not found',
          }),
          404,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(withImage.dispose);
    await expectLater(
      withImage.submit(_report(images: [image.path]), [image]),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('bucket is not set up'),
        ),
      ),
    );
  });

  test('maps RLS and permission errors to friendly messages', () async {
    final remote = _remote(
      _stubClient((request) async {
        return http.Response(
          jsonEncode({
            'code': '42501',
            'message':
                'new row violates row-level security policy for table '
                '"feedback_reports"',
          }),
          403,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(remote.dispose);
    await expectLater(
      remote.submit(_report(), const []),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('policies'),
        ),
      ),
    );
  });

  test('maps network failures to a connection message', () async {
    final remote = _remote(
      _stubClient((request) async {
        throw const SocketException('offline');
      }),
    );
    addTearDown(remote.dispose);
    await expectLater(
      remote.submit(_report(), const []),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('Could not reach'),
        ),
      ),
    );
  });

  test('validates attachment count, size and missing files locally', () async {
    final remote = _remote(
      _stubClient((request) async {
        fail('no network request expected: ${request.url}');
      }),
    );
    addTearDown(remote.dispose);

    final files = List<File>.generate(5, (i) {
      return File(p.join(tempDir.path, 'img_$i.png'))..writeAsBytesSync([1]);
    });
    await expectLater(
      remote.submit(_report(), files),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('Too many screenshots'),
        ),
      ),
    );

    final huge = File(p.join(tempDir.path, 'huge.png'));
    final raf = await huge.open(mode: FileMode.write);
    await raf.truncate(kMaxFeedbackImageBytes + 1);
    await raf.close();
    await expectLater(
      remote.submit(_report(), [huge]),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('10 MB'),
        ),
      ),
    );

    final missing = File(p.join(tempDir.path, 'missing.png'));
    await expectLater(
      remote.submit(_report(), [missing]),
      throwsA(
        isA<FeedbackException>().having(
          (e) => e.message,
          'message',
          contains('no longer on this device'),
        ),
      ),
    );
  });
}
