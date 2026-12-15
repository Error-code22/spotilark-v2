// M6a — equalizer controller: attach lifecycle, write-through edits,
// persistence round-trip, graceful degradation.
//
// Plain tests on purpose (see lyrics_resolution_test.dart for the IO rule):
// no widget tree, real drift db, mocked MethodChannel only.
//
// TRAP (Riverpod 3): a bare `read(provider.future)` on a STREAM provider does
// not count as an active listener — the element pauses the stream
// subscription before its first event and the future never completes (the
// element then dies with "disposed during loading state"). Every container
// here holds an explicit `listen()` for the life of the test. Proven with the
// c/d/e sanity matrix; recorded in PROGRESS S14.
import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/equalizer/data/eq_controller.dart';
import 'package:spotilark/features/equalizer/data/equalizer_channel.dart';

/// Fake `spotilark/equalizer` endpoint: records every call and reflects
/// mutations into a hardware snapshot, mirroring Kotlin's full re-read reply.
class FakeEq {
  final calls = <MethodCall>[];
  bool supported = true;
  bool enabled = false;
  List<int> levels = [0, 0, 0, 0, 0];
  int presetIndex = -1;
  int attachedSession = -1;
  int bb = 0;
  int vz = 0;
  int preamp = 0;
  bool failPreset = false;

  Map<String, Object?> info() => {
        'supported': supported,
        'enabled': enabled,
        'bandCount': levels.length,
        'levelRange': [-1500, 1500],
        'centerFreqs': [310, 630, 1250, 2500, 5000],
        'levels': levels,
        'presetIndex': presetIndex,
        'presets': ['Custom', 'Normal', 'Pop'],
        'bbSupported': true,
        'bbStrength': bb,
        'vzSupported': true,
        'vzStrength': vz,
        'preampSupported': true,
        'preampGain': preamp,
      };

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'attach':
        attachedSession = call.arguments as int;
        return info();
      case 'setEnabled':
        enabled = call.arguments as bool;
        return info();
      case 'setLevels':
        levels = List<int>.from(call.arguments as List);
        // Manual band edits invalidate the OEM preset (AOSP behaviour).
        presetIndex = -1;
        return info();
      case 'setPreset':
        if (failPreset) {
          throw PlatformException(code: 'eq_error', message: 'refused');
        }
        presetIndex = call.arguments as int;
        return info();
      case 'setBassBoost':
        bb = (call.arguments as num).toInt();
        return info();
      case 'setVirtualizer':
        vz = (call.arguments as num).toInt();
        return info();
      case 'setPreamp':
        preamp = (call.arguments as num).toInt();
        return info();
      case 'release':
        attachedSession = -1;
        return null;
      default:
        throw MissingPluginException(call.method);
    }
  }

  List<String> methods() => calls.map((c) => c.method).toList();

  void resetCalls() => calls.clear();
}

late FakeEq fake;
late AppDatabase db;

/// Session-observing container: holds an ACTIVE listener for the session
/// provider (see file header) and self-disposes at test end.
Future<ProviderContainer> _container({
  required Stream<int?> Function(Ref ref) session,
}) async {
  final container = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    eqPlatformSupportedProvider.overrideWithValue(true),
    eqSessionIdProvider.overrideWith(session),
  ]);
  final sub = container.listen(eqSessionIdProvider, (_, _) {});
  addTearDown(() {
    sub.close();
    container.dispose();
  });
  return container;
}

/// Awaits until the session provider holds exactly [want] (its `.future`
/// completes only for the FIRST emission, so later waits must listen).
Future<void> _awaitSession(ProviderContainer c, int? want) async {
  final current = c.read(eqSessionIdProvider);
  if (current.hasValue && current.value == want) return;
  final done = Completer<void>();
  final sub = c.listen(eqSessionIdProvider, (_, next) {
    if (next.hasValue && next.value == want && !done.isCompleted) {
      done.complete();
    }
  });
  await done.future.timeout(const Duration(seconds: 5));
  sub.close();
}

Future<Map<String, Object?>?> _readConfig() async {
  final row = await (db.select(db.appSettings)
        ..where((s) => s.key.equals(eqConfigSettingsKey)))
      .getSingleOrNull();
  if (row == null) return null;
  return jsonDecode(row.value) as Map<String, Object?>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestDefaultBinaryMessenger messenger;

  setUp(() {
    fake = FakeEq();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(EqualizerChannel.channel, fake.handle);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(EqualizerChannel.channel, null);
    await db.close();
  });

  test('no session yet → null state, channel untouched', () async {
    final container =
        await _container(session: (ref) => Stream<int?>.value(null));
    await container.read(eqSessionIdProvider.future);

    final info = await container.read(eqControllerProvider.future);
    expect(info, isNull);
    expect(fake.methods(), isEmpty);
  });

  test('session exists → attach on first build with the session id', () async {
    final container =
        await _container(session: (ref) => Stream<int?>.value(42));
    expect(await container.read(eqSessionIdProvider.future), 42);

    final info = await container.read(eqControllerProvider.future);
    expect(info, isNotNull);
    expect(info!.supported, isTrue);
    expect(info.bandCount, 5);
    expect(info.presets, ['Custom', 'Normal', 'Pop']);
    expect(fake.attachedSession, 42);
  });

  test('session loss → release + null state', () async {
    final sessions = StreamController<int?>();
    addTearDown(sessions.close);
    sessions.add(42); // buffered until the container listens

    final container = await _container(session: (ref) => sessions.stream);
    await container.read(eqSessionIdProvider.future);
    await container.read(eqControllerProvider.future);
    expect(fake.attachedSession, 42);

    sessions.add(null);
    await _awaitSession(container, null);
    final info = await container.read(eqControllerProvider.future);

    expect(info, isNull);
    expect(fake.methods(), contains('release'));
    expect(fake.attachedSession, -1);
  });

  test('edits write through the channel and persist the config row',
      () async {
    final container =
        await _container(session: (ref) => Stream<int?>.value(7));
    await container.read(eqSessionIdProvider.future);
    final notifier = container.read(eqControllerProvider.notifier);
    await container.read(eqControllerProvider.future);

    await notifier.setEnabled(true);
    expect(fake.enabled, isTrue);
    expect(container.read(eqControllerProvider).value?.enabled, isTrue);

    await notifier.setBandLevel(2, 300);
    expect(fake.levels, [0, 0, 300, 0, 0]);
    // Manual edit → custom (preset invalidated).
    expect(container.read(eqControllerProvider).value?.presetIndex, -1);

    await notifier.setBassBoost(700);
    await notifier.setPreamp(150);

    final persisted = await _readConfig();
    expect(persisted, isNotNull);
    expect(persisted!['enabled'], isTrue);
    expect(persisted['levels'], [0, 0, 300, 0, 0]);
    expect(persisted['presetIndex'], -1);
    expect(persisted['bbStrength'], 700);
    expect(persisted['preampGain'], 150);
  });

  test('persisted config re-applies on the next attach (fresh session)',
      () async {
    // Session 7: user enables + boosts a band. Manually managed container —
    // it must die mid-test so the next attach is genuinely fresh.
    final first = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      eqPlatformSupportedProvider.overrideWithValue(true),
      eqSessionIdProvider.overrideWith((ref) => Stream<int?>.value(7)),
    ]);
    final firstSub = first.listen(eqSessionIdProvider, (_, _) {});
    await first.read(eqSessionIdProvider.future);
    final notifier = first.read(eqControllerProvider.notifier);
    await first.read(eqControllerProvider.future);
    await notifier.setEnabled(true);
    await notifier.setBandLevel(0, 250);
    firstSub.close();
    first.dispose();

    // Fresh audio session: hardware comes up flat/disabled (player restart).
    fake.enabled = false;
    fake.levels = [0, 0, 0, 0, 0];
    fake.resetCalls();

    final second =
        await _container(session: (ref) => Stream<int?>.value(99));
    await second.read(eqSessionIdProvider.future);
    final info = await second.read(eqControllerProvider.future);

    expect(fake.attachedSession, 99, reason: 're-attached to the new session');
    expect(info!.enabled, isTrue);
    expect(info.levels, [250, 0, 0, 0, 0]);
    expect(fake.methods(), contains('setEnabled'));
    expect(fake.methods(), contains('setLevels'));
    expect(
      fake.methods(),
      isNot(contains('setBassBoost')),
      reason: 'defaults need no writes',
    );
  });

  test('refused mutation keeps the previous snapshot (no exception leaks)',
      () async {
    fake.failPreset = true;
    final container =
        await _container(session: (ref) => Stream<int?>.value(5));
    await container.read(eqSessionIdProvider.future);
    final notifier = container.read(eqControllerProvider.notifier);
    final info = await container.read(eqControllerProvider.future);

    await notifier.setPreset(1); // channel throws PlatformException

    final after = container.read(eqControllerProvider).value;
    expect(after?.presetIndex, info?.presetIndex);
    expect(after?.supported, isTrue);
    expect(await _readConfig(), isNull, reason: 'no config written on failure');
  });

  test('unsupported equalizer degrades to the raw snapshot', () async {
    fake.supported = false;
    final container =
        await _container(session: (ref) => Stream<int?>.value(3));
    await container.read(eqSessionIdProvider.future);

    final info = await container.read(eqControllerProvider.future);
    expect(info, isNotNull);
    expect(info!.supported, isFalse);
    expect(fake.attachedSession, 3);
  });

  test('EqConfig.decode: corrupt row falls back to defaults', () {
    const defaults = EqConfig();
    final corrupt = EqConfig.decode('not json {');
    expect(corrupt.enabled, defaults.enabled);
    expect(corrupt.levels, isEmpty);
    expect(corrupt.presetIndex, -1);

    final valid = EqConfig.decode(
      jsonEncode({
        'enabled': true,
        'levels': [100, -200],
        'presetIndex': 2,
        'bbStrength': 500,
      }),
    );
    expect(valid.enabled, isTrue);
    expect(valid.levels, [100, -200]);
    expect(valid.presetIndex, 2);
    expect(valid.bbStrength, 500);
    expect(valid.vzStrength, 0);

    final wrongShape = EqConfig.decode('[1,2,3]');
    expect(wrongShape.enabled, isFalse);
  });
}
