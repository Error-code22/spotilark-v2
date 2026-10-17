// M6c — EQ panel rendering against a fake hardware snapshot.
//
// Guards the two unit bugs that reached the device in session 15:
//   * mB → dB: band levels are milliBel (1000 mB = 10 dB → /100, not /10)
//   * centre frequencies arrive in Hz (Kotlin converts Android's mHz) and
//     render dump-style: 60 → "60", 3600 → "3.6K"
//
// Plain widget tests: the controller is overridden with a fake notifier, so
// no DB, no MethodChannel, no session stream is involved.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/equalizer/data/eq_controller.dart';
import 'package:spotilark/features/equalizer/data/equalizer_channel.dart';
import 'package:spotilark/features/player/presentation/widgets/eq_panel.dart';

/// Device-like snapshot (SM-A207F: 5 bands, ±15 dB range, Hz frequencies).
EqHardwareInfo _deviceInfo({
  bool supported = true,
  bool enabled = true,
}) =>
    EqHardwareInfo(
      supported: supported,
      enabled: enabled,
      bandCount: 5,
      levelRange: [-1500, 1500],
      centerFreqs: [60, 230, 910, 3600, 14000],
      levels: [300, 0, 0, 0, -100],
      presetIndex: 1,
      presets: ['Custom', 'Normal', 'Pop'],
      bbSupported: true,
      bbStrength: 0,
      vzSupported: false,
      vzStrength: 0,
      preampSupported: true,
      preampGain: 0,
    );

class _FakeEqController extends EqController {
  _FakeEqController(this.snapshot);

  final EqHardwareInfo? snapshot;

  @override
  Future<EqHardwareInfo?> build() async => snapshot;
}

Future<void> _pumpPanel(
  WidgetTester tester, {
  EqHardwareInfo? info,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        eqControllerProvider.overrideWith(() => _FakeEqController(info)),
      ],
      child: MaterialApp(
        home: Scaffold(body: EqPanel(onDismiss: () {})),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders bands, unit conversions and sections from the snapshot',
      (tester) async {
    await _pumpPanel(tester, info: _deviceInfo());

    // Header + master switch reflects `enabled`.
    expect(find.text('Equalizer'), findsOneWidget);
    expect(
      tester.widget<Switch>(find.byKey(const ValueKey('eq-master'))).value,
      isTrue,
    );

    // mB → dB readouts: 300 mB = +3.0 dB, -100 mB = -1.0 dB (the session-15
    // bug showed +30.0 / -10.0).
    expect(find.text('+3.0'), findsOneWidget);
    expect(find.text('-1.0'), findsOneWidget);
    expect(find.text('+30.0'), findsNothing);

    // Frequency labels: Hz in, dump-style out.
    expect(find.text('60'), findsOneWidget);
    expect(find.text('3.6K'), findsOneWidget);
    expect(find.text('14K'), findsOneWidget);
    // The session-15 bug: mHz treated as Hz ("60K").
    expect(find.text('60K'), findsNothing);

    // Sections: presets (live names) + only the supported strength rows.
    expect(find.text('Presets'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('Bass boost'), findsOneWidget);
    expect(find.text('Preamp'), findsOneWidget);
    expect(find.text('Virtualizer'), findsNothing); // vzSupported: false

    expect(tester.takeException(), isNull);
  });

  testWidgets('no session yet → the "start playing" empty state',
      (tester) async {
    await _pumpPanel(tester);

    expect(find.text('Start playing to use the equalizer'), findsOneWidget);
    expect(find.byKey(const ValueKey('eq-master')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unsupported equalizer → honest message, no controls',
      (tester) async {
    await _pumpPanel(tester, info: _deviceInfo(supported: false));

    expect(
      find.text("Equalizer isn't available on this device"),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('eq-master')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
