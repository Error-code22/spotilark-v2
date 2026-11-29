/// Scripted [Recognizer] for tests and the R1 demo (canned result, no Python).
///
/// Returns a scripted [RecognitionResult], records every request it saw, and
/// can be told to throw instead of returning.
import '../domain/recognizer.dart';

class FakeRecognizer extends Recognizer {
  FakeRecognizer({this.result, this.shouldThrow});

  /// Scripted outcome. Defaults to a canned success when null.
  RecognitionResult? result;

  /// When set, [recognize] fails with this instead of returning [result].
  Object? shouldThrow;

  /// Every request handed to [recognize], in order.
  final List<RecognitionRequest> requests = <RecognitionRequest>[];

  /// Number of [recognize] calls so far.
  int get callCount => requests.length;

  @override
  Future<RecognitionResult> recognize(RecognitionRequest request) {
    requests.add(request);
    if (shouldThrow != null) {
      return Future.error(shouldThrow!);
    }
    return Future.value(
      result ??
          const RecognitionSuccess(
            key: 'canned-key',
            title: 'Canned title',
            artist: 'Canned artist',
            album: 'Canned album',
            score: 0.9,
          ),
    );
  }

  /// Script a successful match.
  void scriptSuccess({
    required String key,
    String title = '',
    String artist = '',
    String album = '',
    String? artworkUrl,
    double score = 0,
    int? matchedTrackId,
  }) {
    result = RecognitionSuccess(
      key: key,
      title: title,
      artist: artist,
      album: album,
      artworkUrl: artworkUrl,
      score: score,
      matchedTrackId: matchedTrackId,
    );
    shouldThrow = null;
  }

  /// Script a failure with the given protocol-mirroring code.
  void scriptFailure({
    String code = RecognitionFailure.upstream,
    String message = '',
  }) {
    result = RecognitionFailure(code: code, message: message);
    shouldThrow = null;
  }

  /// Tell [recognize] to throw [error] on the next call(s).
  void scriptThrow(Object error) {
    shouldThrow = error;
    result = null;
  }
}
