import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/player/presentation/widgets/track_waveform.dart';

void main() {
  group('waveformForTrack', () {
    test('returns const [] for count <= 0', () {
      expect(waveformForTrack('track-001', count: 0), isEmpty);
      expect(waveformForTrack('track-001', count: 0), same(const <double>[]));
      expect(waveformForTrack('track-001', count: -5), isEmpty);
      expect(waveformForTrack('', count: 0), isEmpty);
    });

    test('same id and count returns identical lists', () {
      final first = waveformForTrack('track-001', count: 24);
      final second = waveformForTrack('track-001', count: 24);
      expect(second, equals(first));
      expect(second, same(first));
    });

    test('different ids give different waveforms', () {
      final ids = <Object>[
        'track-001',
        'track-002',
        'track-003',
        'a',
        'b',
        '',
        ' ',
        'track-001 ',
        42,
      ];
      final waves = [for (final id in ids) waveformForTrack(id, count: 32)];
      for (var i = 0; i < waves.length; i++) {
        for (var j = i + 1; j < waves.length; j++) {
          expect(
            waves[i],
            isNot(equals(waves[j])),
            reason: 'ids "${ids[i]}" and "${ids[j]}" collided',
          );
        }
      }
    });

    test('values are finite and within 0.05..1.0', () {
      final ids = <Object>['', 'a', 'track-001', 'ünïcode-🎵', 7, -1];
      for (final id in ids) {
        for (final count in [1, 2, 7, 96, 181]) {
          final wave = waveformForTrack(id, count: count);
          expect(wave, hasLength(count));
          for (final value in wave) {
            expect(value.isFinite, isTrue);
            expect(value, inInclusiveRange(0.05, 1.0));
          }
        }
      }
    });

    test('honors count, including single bar and default', () {
      expect(waveformForTrack('track-001', count: 1), hasLength(1));
      expect(waveformForTrack('track-001', count: 8), hasLength(8));
      expect(waveformForTrack('track-001', count: 96), hasLength(96));
      expect(waveformForTrack('track-001', count: 257), hasLength(257));
      expect(waveformForTrack('track-001'), hasLength(96));
      expect(
        waveformForTrack('track-001'),
        equals(waveformForTrack('track-001', count: 96)),
      );
    });

    test('waveform varies rather than being flat', () {
      final wave = waveformForTrack('track-001');
      final min = wave.reduce((a, b) => a < b ? a : b);
      final max = wave.reduce((a, b) => a > b ? a : b);
      expect(max - min, greaterThan(0.2));
    });

    test('has lively peaks and valleys across the default length', () {
      final wave = waveformForTrack('track-001');
      final min = wave.reduce((a, b) => a < b ? a : b);
      final max = wave.reduce((a, b) => a > b ? a : b);
      final low = wave.where((value) => value < 0.35).length;
      final high = wave.where((value) => value > 0.8).length;
      // Uses the full height, with plenty of troughs and tall peaks instead
      // of sitting in a narrow band around the middle.
      expect(max - min, greaterThan(0.7));
      expect(low, greaterThan(wave.length ~/ 5));
      expect(high, greaterThan(wave.length ~/ 10));
    });

    test('matches locked known values for a fixed id', () {
      // Guards cross-device/cross-run determinism: FNV-1a + xorshift32 must
      // produce this exact shape for 'track-001' with 8 bars.
      final wave = waveformForTrack('track-001', count: 8);
      const expected = <double>[
        0.178196529570107,
        0.7051412668500417,
        0.6996237735937378,
        1.0,
        0.7974058936938441,
        0.504257901810139,
        0.4363745371644892,
        0.08,
      ];
      expect(wave, hasLength(expected.length));
      for (var i = 0; i < expected.length; i++) {
        expect(wave[i], closeTo(expected[i], 1e-9), reason: 'bar $i');
      }
    });
  });

  group('trackWaveformProvider', () {
    test(
      'returns same cached list for same id and distinct ones for others',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final a = container.read(trackWaveformProvider('track-001'));
        final aAgain = container.read(trackWaveformProvider('track-001'));
        final b = container.read(trackWaveformProvider('track-002'));

        expect(a, same(aAgain));
        expect(a, equals(waveformForTrack('track-001')));
        expect(b, equals(waveformForTrack('track-002')));
        expect(a, isNot(equals(b)));
      },
    );
  });
}
