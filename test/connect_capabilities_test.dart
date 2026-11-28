// The capability gate on the phone side. A connected host that advertises
// nothing must not look like it can do everything — that was masked by the
// old decoder defaulting a missing `capabilities` field to `all`.
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';

ConnectClientState _state(
  List<String> capabilities, {
  ConnectClientStatus status = ConnectClientStatus.connected,
}) => ConnectClientState(status: status, capabilities: capabilities);

void main() {
  group('ConnectClientState capability gate', () {
    test('connected host that advertises nothing supports nothing', () {
      final state = _state(const <String>[]);

      expect(state.canPlayOnHost, isFalse);
      expect(state.canResolve, isFalse);
    });

    test('a single advertised capability does not imply the others', () {
      final state = _state(const [ConnectCapabilities.playOnHost]);

      expect(state.canPlayOnHost, isTrue);
      expect(state.canResolve, isFalse);
    });

    test('an unreachable resolve capability hides delegation', () {
      final state = _state(const [ConnectCapabilities.remoteControl]);

      expect(state.canPlayOnHost, isFalse);
      expect(state.canResolve, isFalse);
    });

    test('before the welcome arrives the list is unknown, not empty', () {
      final state = _state(
        const <String>[],
        status: ConnectClientStatus.connecting,
      );

      expect(state.canPlayOnHost, isTrue);
      expect(state.canResolve, isTrue);
    });
  });
}
