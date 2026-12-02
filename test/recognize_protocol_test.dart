import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/domain/connect_protocol.dart';

void main() {
  group('Connect recognize protocol (M11 R1)', () {
    test('ConnectRecognize round-trips', () {
      const original = ConnectRecognize(
        id: 'r-7',
        format: 'pcm16',
        sampleRate: 16000,
        durationMs: 6200,
        audio: 'UklGRiQAAABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA=',
      );
      final decoded =
          ConnectMessage.decode(original.toJson()) as ConnectRecognize;
      expect(decoded, isA<ConnectRecognize>());
      expect(decoded.type, 'recognize');
      expect(decoded.id, 'r-7');
      expect(decoded.format, 'pcm16');
      expect(decoded.sampleRate, 16000);
      expect(decoded.durationMs, 6200);
      expect(
        decoded.audio,
        'UklGRiQAAABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA=',
      );
    });

    test('ConnectRecognized round-trips with all fields', () {
      const original = ConnectRecognized(
        id: 'r-7',
        key: '123456789',
        title: 'Song Title',
        artist: 'Artist Name',
        album: 'Album Name',
        artworkUrl: 'https://example.com/art.jpg',
        score: 0.94,
        matchedTrackId: 42,
        youtubeVideoId: 'L4jNLQLB3Oc',
      );
      final decoded =
          ConnectMessage.decode(original.toJson()) as ConnectRecognized;
      expect(decoded, isA<ConnectRecognized>());
      expect(decoded.type, 'recognized');
      expect(decoded.id, 'r-7');
      expect(decoded.key, '123456789');
      expect(decoded.title, 'Song Title');
      expect(decoded.artist, 'Artist Name');
      expect(decoded.album, 'Album Name');
      expect(decoded.artworkUrl, 'https://example.com/art.jpg');
      expect(decoded.score, 0.94);
      expect(decoded.matchedTrackId, 42);
      expect(decoded.youtubeVideoId, 'L4jNLQLB3Oc');
    });

    test('ConnectRecognizeFailed round-trips', () {
      const original = ConnectRecognizeFailed(
        id: 'r-7',
        code: ConnectRecognizeFailed.noMatch,
        message: 'Could not identify this.',
      );
      final decoded =
          ConnectMessage.decode(original.toJson()) as ConnectRecognizeFailed;
      expect(decoded, isA<ConnectRecognizeFailed>());
      expect(decoded.type, 'recognizeFailed');
      expect(decoded.id, 'r-7');
      expect(decoded.code, 'noMatch');
      expect(decoded.message, 'Could not identify this.');
    });

    test(
      'recognized reply missing every optional field decodes to safe defaults',
      () {
        final decoded =
            ConnectMessage.decode({
                  'v': connectProtocolVersion,
                  'type': 'recognized',
                  'payload': {'id': 'r-7'},
                })
                as ConnectRecognized;
        expect(decoded.id, 'r-7');
        expect(decoded.key, '');
        expect(decoded.title, '');
        expect(decoded.artist, '');
        expect(decoded.album, '');
        expect(decoded.artworkUrl, isNull);
        expect(decoded.score, 0);
        expect(decoded.matchedTrackId, isNull);
        expect(decoded.youtubeVideoId, isNull);
      },
    );

    test('numeric strings decode for score and matchedTrackId', () {
      final decoded =
          ConnectMessage.decode({
                'v': connectProtocolVersion,
                'type': 'recognized',
                'payload': {
                  'id': 'r-7',
                  'score': '0.94',
                  'matchedTrackId': '42',
                  'artworkUrl': 'https://example.com/art.jpg',
                },
              })
              as ConnectRecognized;
      expect(decoded.score, 0.94);
      expect(decoded.matchedTrackId, 42);
      expect(decoded.artworkUrl, 'https://example.com/art.jpg');
    });

    test(
      'wrong-typed score/matchedTrackId/artworkUrl never throw and fall back',
      () {
        final decoded =
            ConnectMessage.decode({
                  'v': connectProtocolVersion,
                  'type': 'recognized',
                  'payload': {
                    'id': 'r-7',
                    'score': [0.9], // wrong type
                    'matchedTrackId': {'key': 'value'}, // wrong type
                    'artworkUrl': 12345, // wrong type
                  },
                })
                as ConnectRecognized;
        expect(decoded.id, 'r-7');
        expect(decoded.score, 0);
        expect(decoded.matchedTrackId, isNull);
        expect(decoded.artworkUrl, isNull);
      },
    );

    test('missing id on recognized still never throws', () {
      final decoded =
          ConnectMessage.decode({
                'v': connectProtocolVersion,
                'type': 'recognized',
                'payload': {'key': 'k', 'score': 0.5},
              })
              as ConnectRecognized;
      expect(decoded.id, '');
      expect(decoded.key, 'k');
      expect(decoded.score, 0.5);
    });

    test('wrong-typed optional recognize fields fall back to defaults', () {
      final decoded =
          ConnectMessage.decode({
                'v': connectProtocolVersion,
                'type': 'recognize',
                'payload': {
                  'id': 'r-7',
                  'format': 42, // wrong type
                  'sampleRate': 'sixteen-thousand', // wrong type
                  'durationMs': [6200], // wrong type
                  'audio': {'bytes': 1}, // wrong type
                },
              })
              as ConnectRecognize;
      expect(decoded.id, 'r-7');
      expect(decoded.format, 'pcm16');
      expect(decoded.sampleRate, 16000);
      expect(decoded.durationMs, 0);
      expect(decoded.audio, '');
    });

    test(
      'ConnectRecognize with a missing id throws ConnectProtocolException',
      () {
        expect(
          () => ConnectMessage.decode({
            'v': connectProtocolVersion,
            'type': 'recognize',
            'payload': {'format': 'pcm16'},
          }),
          throwsA(isA<ConnectProtocolException>()),
        );
      },
    );

    test('ConnectRecognizeFailed never throws on a malformed payload', () {
      final decoded =
          ConnectMessage.decode({
                'v': connectProtocolVersion,
                'type': 'recognizeFailed',
                'payload': {
                  'id': 'r-7',
                  'code': 7,
                  'message': null,
                  'ignoredExtra': 'dropped',
                },
              })
              as ConnectRecognizeFailed;
      expect(decoded.id, 'r-7');
      expect(decoded.code, 'upstream'); // wrong type -> default
      expect(decoded.message, ''); // null -> default
    });

    test('unknown type still decodes to ConnectUnknown', () {
      final message = ConnectMessage.decode({
        'v': connectProtocolVersion,
        'type': 'recognizeV2',
        'payload': {'x': 1},
      });
      expect(message, isA<ConnectUnknown>());
      final unknown = message as ConnectUnknown;
      expect(unknown.type, 'recognizeV2');
      expect(unknown.payload['x'], 1);
    });

    test('unknown extra keys are ignored (forward compatibility)', () {
      final decoded =
          ConnectMessage.decode({
                'v': connectProtocolVersion,
                'type': 'recognized',
                'payload': {
                  'id': 'r-7',
                  'key': 'k',
                  'score': 0.5,
                  'futureField': 'ignored',
                  'anotherFuture': 123,
                },
              })
              as ConnectRecognized;
      expect(decoded.id, 'r-7');
      expect(decoded.key, 'k');
      expect(decoded.score, 0.5);
    });

    test('ConnectRecognizeFailed code constants match the doc strings', () {
      expect(ConnectRecognizeFailed.noMatch, 'noMatch');
      expect(ConnectRecognizeFailed.lowScore, 'lowScore');
      expect(ConnectRecognizeFailed.notAllowed, 'notAllowed');
      expect(ConnectRecognizeFailed.unavailable, 'unavailable');
      expect(ConnectRecognizeFailed.busy, 'busy');
      expect(ConnectRecognizeFailed.tooLarge, 'tooLarge');
      expect(ConnectRecognizeFailed.timeout, 'timeout');
      expect(ConnectRecognizeFailed.upstream, 'upstream');
      // Default code is upstream.
      expect(ConnectRecognizeFailed(id: 'r-7').code, 'upstream');
    });

    test('host can send each recognize reply type through decode', () {
      final success = ConnectMessage.decode({
        'v': connectProtocolVersion,
        'type': 'recognized',
        'payload': {'id': 'r-1', 'key': 'k', 'score': 1.0},
      });
      final failure = ConnectMessage.decode({
        'v': connectProtocolVersion,
        'type': 'recognizeFailed',
        'payload': {'id': 'r-1', 'code': 'timeout'},
      });
      expect(success, isA<ConnectRecognized>());
      expect(failure, isA<ConnectRecognizeFailed>());
      expect((failure as ConnectRecognizeFailed).code, 'timeout');
    });
  });
}
