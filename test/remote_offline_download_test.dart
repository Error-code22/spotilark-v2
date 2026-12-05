// M12 P4 — Save offline for remote library.
// Tests the RemoteDownloadEngine: Range headers, resume offset, completion,
// index persistence, and 403/404 handling.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:spotilark/features/connect/data/remote_download_engine.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/downloads/data/download_repository.dart';
import 'package:spotilark/features/downloads/data/download_models.dart';

ConnectLibraryItem _item(int id, {String mimeType = 'audio/mpeg'}) => ConnectLibraryItem(
  id: id,
  title: 'Song $id',
  artist: 'Artist $id',
  album: 'Album $id',
  durationMs: 180000,
  sizeBytes: 5000000,
  mimeType: mimeType,
);

// A simple in-memory HTTP handler for testing
class _MockHttpHandler {
  _MockHttpHandler(this._handler);

  final Future<Object> Function(_MockRequest) _handler;

  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = <int>[];
    await for (final chunk in request.finalize()) {
      body.addAll(chunk);
    }

    final mockRequest = _MockRequest(
      method: request.method,
      uri: request.url,
      headers: request.headers,
      body: body,
    );

    final mockResponse = await _handler(mockRequest);

    // Create a StreamedResponse from our mock response
    late Stream<List<int>> stream;
    int statusCode;
    Map<String, String> headers;

    if (mockResponse is _MockResponse) {
      stream = Stream.fromIterable([mockResponse.body]);
      statusCode = mockResponse.statusCode;
      headers = mockResponse.headers;
    } else if (mockResponse is _MockStreamedResponse) {
      stream = mockResponse.stream;
      statusCode = mockResponse.statusCode;
      headers = mockResponse.headers;
    } else {
      throw StateError('Unexpected mock response type: ${mockResponse.runtimeType}');
    }

    return http.StreamedResponse(
      stream,
      statusCode,
      headers: headers,
    );
  }
}

class _MockRequest {
  _MockRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final List<int> body;
}

class _MockResponse {
  _MockResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final Map<String, String> headers;
  final List<int> body;
}

// Helper to create a mock response
_MockResponse _mockResponse({
  required List<int> body,
  required int statusCode,
  Map<String, String> headers = const {},
}) {
  return _MockResponse(
    statusCode: statusCode,
    headers: headers,
    body: body,
  );
}

// A mock streamed response that emits chunks from a stream
class _MockStreamedResponse {
  _MockStreamedResponse({
    required this.stream,
    required this.statusCode,
    required this.headers,
  });

  final Stream<List<int>> stream;
  final int statusCode;
  final Map<String, String> headers;
}

void main() {
  group('RemoteDownloadEngine', () {
    late Directory tempDir;
    late DownloadRepository repository;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('remote_download_test');
      repository = DownloadRepository(tempDir);
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('saveRemoteTrackOffline returns error for invalid parameters', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      // Empty token
      var result = await engine.saveRemoteTrackOffline(
        item: _item(1),
        token: '',
        host: '192.168.1.1',
        port: 8787,
      );
      expect(result.success, isFalse);
      expect(result.error, contains('Invalid connection parameters'));

      // Invalid port
      result = await engine.saveRemoteTrackOffline(
        item: _item(1),
        token: 'token',
        host: '192.168.1.1',
        port: 0,
      );
      expect(result.success, isFalse);
      expect(result.error, contains('Invalid connection parameters'));

      engine.dispose();
    });

    test('saveRemoteTrackOffline downloads and saves track (no Range header for fresh download)', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      var receivedRange = '';
      var receivedUrl = '';
      final handler = _MockHttpHandler((request) async {
        receivedRange = request.headers['range'] ?? '';
        receivedUrl = request.uri.toString();
        
        final audioData = List<int>.filled(10240, 42); // 10KB
        return _mockResponse(
          body: audioData,
          statusCode: 200,
          headers: {
            'content-length': audioData.length.toString(),
            'content-type': 'audio/mpeg',
          },
        );
      });

      final engineWithMock = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(handler),
      );

      final result = await engineWithMock.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      expect(result.success, isTrue);
      expect(result.track, isNotNull);
      expect(result.track!.videoId, 'remote_1');
      expect(result.track!.title, 'Song 1');
      expect(result.track!.bytes, 10240);
      expect(result.track!.path, endsWith('remote_1.mp3'));
      // Fresh download should not have Range header (full content)
      expect(receivedRange, isEmpty);
      expect(receivedUrl, contains('/media/test-token/1'));

      // Verify file exists
      final file = File(result.track!.path);
      expect(await file.exists(), isTrue);
      expect(await file.length(), 10240);

      // Verify index was written
      final index = await repository.readIndex();
      expect(index.containsKey('remote_1'), isTrue);
      expect(index['remote_1']!.path, result.track!.path);

      engineWithMock.dispose();
    });

    test('saveRemoteTrackOffline resumes from .part file offset', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      // Create a partial file (simulating previous download of 5KB)
      await repository.ensureDirectory();
      final partPath = p.join(tempDir.path, 'remote_1.part');
      final partFile = File(partPath);
      await partFile.writeAsBytes(List<int>.filled(5120, 99));

      var receivedRange = '';
      final handler = _MockHttpHandler((request) async {
        // Only capture Range header for media request (not artwork)
        if (request.uri.path.contains('/media/') && !request.uri.path.contains('/artwork')) {
          receivedRange = request.headers['range'] ?? '';
        }
        
        final remainingData = List<int>.filled(5120, 42); // 5KB more
        return _mockResponse(
          body: remainingData,
          statusCode: 206,
          headers: {
            'content-length': remainingData.length.toString(),
            'content-type': 'audio/mpeg',
            'content-range': 'bytes 5120-10239/10240',
          },
        );
      });

      final engineWithMock = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(handler),
      );

      final result = await engineWithMock.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      expect(result.success, isTrue);
      expect(result.track!.bytes, 10240); // Total size
      expect(receivedRange, 'bytes=5120-');

      // Verify .part file was renamed to final file
      expect(await partFile.exists(), isFalse);
      expect(await File(result.track!.path).exists(), isTrue);

      engineWithMock.dispose();
    });

    test('saveRemoteTrackOffline handles 404 not found', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      final handler = _MockHttpHandler((request) async {
        return _mockResponse(
          body: [],
          statusCode: 404,
          headers: {},
        );
      });

      final engineWithMock = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(handler),
      );

      final result = await engineWithMock.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      expect(result.success, isFalse);
      expect(result.error, contains('404'));

      engineWithMock.dispose();
    });

    test('saveRemoteTrackOffline handles 403 forbidden', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      final handler = _MockHttpHandler((request) async {
        return _mockResponse(
          body: [],
          statusCode: 403,
          headers: {},
        );
      });

      final engineWithMock = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(handler),
      );

      final result = await engineWithMock.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      expect(result.success, isFalse);
      expect(result.error, contains('403'));

      engineWithMock.dispose();
    });

    test('saveRemoteTrackOffline handles 416 Range Not Satisfiable by retrying without range', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      // Create a .part file to trigger resume mode (resumeOffset > 0)
      await repository.ensureDirectory();
      final partPath = p.join(tempDir.path, 'remote_1.part');
      await File(partPath).writeAsBytes(List<int>.filled(5120, 99));

      var callCount = 0;
      var lastRange = '';
      final handler = _MockHttpHandler((request) async {
        callCount++;
        // Only check range for media request (not artwork)
        if (request.uri.path.contains('/media/') && !request.uri.path.contains('/artwork')) {
          lastRange = request.headers['range'] ?? '';
        }
        if (callCount == 1) {
          // First call with Range header (resume) - return 416
          expect(lastRange, 'bytes=5120-');
          return _mockResponse(
            body: [],
            statusCode: 416,
            headers: {'content-range': 'bytes */10240'},
          );
        } else if (callCount == 2) {
          // Second call (retry without Range header) - return 200
          expect(lastRange, isEmpty);
          final audioData = List<int>.filled(10240, 42);
          return _mockResponse(
            body: audioData,
            statusCode: 200,
            headers: {
              'content-length': audioData.length.toString(),
              'content-type': 'audio/mpeg',
            },
          );
        } else {
          // Artwork request
          return _mockResponse(body: [], statusCode: 200, headers: {});
        }
      });

      final engineWithMock = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(handler),
      );

      final result = await engineWithMock.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      expect(result.success, isTrue);
      expect(callCount, 3); // 2 media calls + 1 artwork
      expect(lastRange, isEmpty); // Second media call has no range

      engineWithMock.dispose();
    });

    test('saveRemoteTrackOffline returns existing track if already saved', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      // Pre-populate index with existing track
      await repository.ensureDirectory();
      final existingPath = p.join(tempDir.path, 'remote_1.mp3');
      await File(existingPath).writeAsBytes(List<int>.filled(1024, 1));

      final existingTrack = DownloadedTrack(
        videoId: 'remote_1',
        title: 'Song 1',
        uploader: 'Artist 1',
        duration: const Duration(milliseconds: 180000),
        path: existingPath,
        bytes: 1024,
        downloadedAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      await repository.writeIndex({'remote_1': existingTrack});

      // Handler that would fail if called
      var handlerCalled = false;
      final handler = _MockHttpHandler((request) async {
        handlerCalled = true;
        throw Exception('Should not be called');
      });

      final engineWithMock = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(handler),
      );

      final result = await engineWithMock.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      expect(result.success, isTrue);
      expect(result.track!.path, existingPath);
      expect(handlerCalled, isFalse); // Should not have made HTTP request

      engineWithMock.dispose();
    });

    test('saveRemoteTrackOffline determines extension from mimeType', () async {
      final testCases = [
        ('audio/mpeg', 'mp3'),
        ('audio/mp4', 'm4a'),
        ('audio/m4a', 'm4a'),
        ('audio/aac', 'm4a'),
        ('audio/webm', 'webm'),
        ('audio/ogg', 'ogg'),
        ('audio/flac', 'flac'),
        ('audio/wav', 'wav'),
        ('audio/x-ms-wma', 'm4a'), // default fallback
      ];

      for (final (mimeType, expectedExt) in testCases) {
        final testDir = Directory.systemTemp.createTempSync('remote_ext_test_$expectedExt');
        final testRepo = DownloadRepository(testDir);
        final engine = RemoteDownloadEngine(repository: testRepo);

        final handler = _MockHttpHandler((request) async {
          final audioData = List<int>.filled(1024, 42);
          return _mockResponse(
            body: audioData,
            statusCode: 200,
            headers: {
              'content-length': audioData.length.toString(),
              'content-type': mimeType,
            },
          );
        });

        final engineWithMock = RemoteDownloadEngine(
          repository: testRepo,
          httpClient: _DelegatingClient(handler),
        );

        final result = await engineWithMock.saveRemoteTrackOffline(
          item: _item(1, mimeType: mimeType),
          token: 'test-token',
          host: '192.168.1.1',
          port: 8787,
        );

        expect(result.success, isTrue);
        expect(result.track!.path, endsWith('remote_1.$expectedExt'));

        engineWithMock.dispose();
        if (testDir.existsSync()) testDir.deleteSync(recursive: true);
      }
    });

    test('delete removes saved track and index entry', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      // Pre-populate
      await repository.ensureDirectory();
      final existingPath = p.join(tempDir.path, 'remote_1.mp3');
      await File(existingPath).writeAsBytes(List<int>.filled(1024, 1));

      final existingTrack = DownloadedTrack(
        videoId: 'remote_1',
        title: 'Song 1',
        uploader: 'Artist 1',
        duration: const Duration(milliseconds: 180000),
        path: existingPath,
        bytes: 1024,
        downloadedAt: DateTime.now(),
      );
      await repository.writeIndex({'remote_1': existingTrack});

      await engine.delete(1);

      expect(await File(existingPath).exists(), isFalse);
      final index = await repository.readIndex();
      expect(index.containsKey('remote_1'), isFalse);

      engine.dispose();
    });

    test('isSaved returns true for existing track', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      await repository.ensureDirectory();
      final existingPath = p.join(tempDir.path, 'remote_1.mp3');
      await File(existingPath).writeAsBytes(List<int>.filled(1024, 1));

      final existingTrack = DownloadedTrack(
        videoId: 'remote_1',
        title: 'Song 1',
        uploader: 'Artist 1',
        duration: const Duration(milliseconds: 180000),
        path: existingPath,
        bytes: 1024,
        downloadedAt: DateTime.now(),
      );
      await repository.writeIndex({'remote_1': existingTrack});

      expect(await engine.isSaved(1), isTrue);
      expect(await engine.isSaved(2), isFalse);

      engine.dispose();
    });

    test('getLocalPath returns path for saved track', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      await repository.ensureDirectory();
      final existingPath = p.join(tempDir.path, 'remote_1.mp3');
      await File(existingPath).writeAsBytes(List<int>.filled(1024, 1));

      final existingTrack = DownloadedTrack(
        videoId: 'remote_1',
        title: 'Song 1',
        uploader: 'Artist 1',
        duration: const Duration(milliseconds: 180000),
        path: existingPath,
        bytes: 1024,
        downloadedAt: DateTime.now(),
      );
      await repository.writeIndex({'remote_1': existingTrack});

      final path = await engine.getLocalPath(1);
      expect(path, existingPath);

      expect(await engine.getLocalPath(2), isNull);

      engine.dispose();
    });

    test('progress callback is invoked during download', () async {
      final engine = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(_MockHttpHandler((request) async {
          final chunks = [
            List<int>.filled(4096, 1),
            List<int>.filled(4096, 2),
            List<int>.filled(2048, 3),
          ];
          final totalBytes = chunks.fold(0, (sum, c) => sum + c.length);
          final body = <int>[];
          for (final chunk in chunks) {
            body.addAll(chunk);
          }
          return _mockResponse(
            body: body,
            statusCode: 200,
            headers: {
              'content-length': totalBytes.toString(),
              'content-type': 'audio/mpeg',
            },
          );
        })),
      );

      final progressUpdates = <(double, int, int)>[];
      engine.onProgress = (trackId, progress, bytesWritten, totalBytes) {
        progressUpdates.add((progress, bytesWritten, totalBytes));
      };

      final result = await engine.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      expect(result.success, isTrue);
      expect(progressUpdates, isNotEmpty);
      // Last update should be 1.0 (complete)
      expect(progressUpdates.last.$1, closeTo(1.0, 0.01));
      // Total bytes should match
      expect(progressUpdates.last.$3, 10240);

      engine.dispose();
    });

    test('cancel stops in-progress download', () async {
      final engine = RemoteDownloadEngine(repository: repository);

      // Custom handler that streams chunks with delay to allow cancellation
      final chunks = List.generate(100, (_) => List<int>.filled(1024, 42));
      final totalBytes = chunks.fold(0, (sum, c) => sum + c.length);
      var chunkIndex = 0;
      
      final streamingHandler = _MockHttpHandler((request) async {
        // Return a stream that emits chunks one at a time
        final stream = Stream.fromIterable(chunks).asyncMap((chunk) async {
          chunkIndex++;
          if (chunkIndex > 1) {
            // Small delay between chunks to allow cancellation
            await Future.delayed(const Duration(milliseconds: 10));
          }
          return chunk;
        });
        
        return _MockStreamedResponse(
          stream: stream,
          statusCode: 200,
          headers: {
            'content-length': totalBytes.toString(),
            'content-type': 'audio/mpeg',
          },
        );
      });

      final engineWithMock = RemoteDownloadEngine(
        repository: repository,
        httpClient: _DelegatingClient(streamingHandler),
      );

      // Start download in background
      final downloadFuture = engineWithMock.saveRemoteTrackOffline(
        item: _item(1),
        token: 'test-token',
        host: '192.168.1.1',
        port: 8787,
      );

      // Give it a moment to start
      await Future.delayed(const Duration(milliseconds: 50));

      // Cancel
      await engineWithMock.cancel(1);

      final result = await downloadFuture;

      // Should fail with cancelled
      expect(result.success, isFalse);
      expect(result.error, contains('Cancelled'));

      engineWithMock.dispose();
    });
  });

  group('DownloadRepository integration for remote tracks', () {
    late Directory tempDir;
    late DownloadRepository repository;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('remote_repo_test');
      repository = DownloadRepository(tempDir);
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('index round-trip preserves remote track entries', () async {
      await repository.ensureDirectory();
      final audioFile = File(p.join(tempDir.path, 'remote_1.mp3'));
      await audioFile.writeAsBytes(List<int>.filled(1024, 1));

      final track = DownloadedTrack(
        videoId: 'remote_1',
        title: 'Remote Song',
        uploader: 'Remote Artist',
        duration: const Duration(minutes: 3),
        path: audioFile.path,
        bytes: 1024,
        downloadedAt: DateTime.now(),
      );

      await repository.writeIndex({'remote_1': track});
      final loaded = await repository.readIndex();

      expect(loaded.keys, ['remote_1']);
      expect(loaded['remote_1']!.title, 'Remote Song');
      expect(loaded['remote_1']!.bytes, 1024);
      expect(loaded['remote_1']!.videoId, 'remote_1');
    });

    test('findAudioFile works with remote_ prefix', () async {
      await repository.ensureDirectory();

      final file1 = File(p.join(tempDir.path, 'remote_1.mp3'));
      final file2 = File(p.join(tempDir.path, 'remote_1.webm'));
      await file1.writeAsBytes(List<int>.filled(100, 1));
      await file2.writeAsBytes(List<int>.filled(1000, 2));

      final found = await repository.findAudioFile('remote_1');
      expect(found, isNotNull);
      expect(found!.path, file2.path); // Larger file wins
    });

    test('deleteFiles removes all files for remote_ prefix', () async {
      await repository.ensureDirectory();

      final file1 = File(p.join(tempDir.path, 'remote_1.mp3'));
      final file2 = File(p.join(tempDir.path, 'remote_1.part'));
      await file1.writeAsBytes([1]);
      await file2.writeAsBytes([2]);

      await repository.deleteFiles('remote_1');

      expect(await file1.exists(), isFalse);
      expect(await file2.exists(), isFalse);
    });
  });
}

// A simple delegating client that uses our mock handler
class _DelegatingClient extends http.BaseClient {
  _DelegatingClient(this._handler);

  final _MockHttpHandler _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return _handler.send(request);
  }
}