import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/settings/data/settings_providers.dart';
import 'package:spotilark/features/updater/data/update_installer.dart';
import 'package:spotilark/features/updater/data/update_models.dart';
import 'package:spotilark/features/updater/data/update_providers.dart';

const _info = AppInfo(
  appName: 'Spotilark',
  version: '1.1.0',
  buildNumber: '2',
  packageName: 'com.spotilark.app',
);

class _FakeStore implements UpdateCheckStore {
  DateTime? last;
  final recorded = <DateTime>[];

  @override
  Future<DateTime?> lastCheckedAt() async => last;

  @override
  Future<void> recordCheck(DateTime at) async {
    recorded.add(at);
    last = at;
  }
}

class _FakeInstaller extends UpdateInstaller {
  _FakeInstaller(
    this.result, {
    UpdatePlatform platform = UpdatePlatform.android,
  }) : super(platform: platform);

  UpdateInstallResult result;
  int calls = 0;

  @override
  Future<UpdateInstallResult> install({
    required String filePath,
    required AppRelease release,
  }) async {
    calls++;
    return result;
  }
}

Map<String, dynamic> _asset(String name, {int size = 0}) => {
  'name': name,
  'browser_download_url': 'https://downloads.test/$name',
  'url': 'https://api.github.test/assets/1',
  'size': size,
};

String _releasesJson({String tag = 'v1.2.0+3', String? assetName}) {
  final name = assetName ?? 'Spotilark-arm64-v8a-release.apk';
  return jsonEncode([
    {
      'tag_name': tag,
      'name': 'Spotilark 1.2.0',
      'body': 'Bug fixes',
      'draft': false,
      'prerelease': false,
      'html_url': 'https://github.com/Error-code22/spotilark-v2/releases',
      'published_at': '2026-12-01T10:00:00Z',
      'assets': [_asset(name)],
    },
  ]);
}

MockClient _releaseClient({
  int status = 200,
  String? body,
  void Function()? onCall,
}) {
  return MockClient((request) async {
    onCall?.call();
    return http.Response(body ?? _releasesJson(), status);
  });
}

ProviderContainer _container({
  required MockClient client,
  UpdateCheckStore? store,
  UpdateInstaller? installer,
  UpdatePlatform platform = UpdatePlatform.android,
  Directory? directory,
  AppInfo? info = _info,
}) {
  final container = ProviderContainer(
    overrides: [
      appInfoProvider.overrideWith((ref) async => info),
      updateHttpClientProvider.overrideWithValue(client),
      updateTokenProvider.overrideWithValue(''),
      updatePlatformProvider.overrideWithValue(platform),
      updateCheckStoreProvider.overrideWithValue(store ?? _FakeStore()),
      updateInstallerProvider.overrideWithValue(
        installer ?? UpdateInstaller(platform: platform),
      ),
      updateDirectoryProvider.overrideWith(
        (ref) async => directory ?? Directory.systemTemp,
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('check finds a newer release and records the check time', () async {
    final store = _FakeStore();
    final container = _container(client: _releaseClient(), store: store);
    final notifier = container.read(updateControllerProvider.notifier);

    await notifier.check();

    final state = container.read(updateControllerProvider);
    expect(state.phase, UpdatePhase.available);
    expect(state.release?.displayVersion, '1.2.0+3');
    expect(state.asset?.name, 'Spotilark-arm64-v8a-release.apk');
    expect(store.recorded, hasLength(1));
  });

  test(
    'check reports up to date when the latest release is not newer',
    () async {
      final container = _container(
        client: _releaseClient(body: _releasesJson(tag: 'v1.1.0+2')),
      );
      await container.read(updateControllerProvider.notifier).check();
      expect(
        container.read(updateControllerProvider).phase,
        UpdatePhase.upToDate,
      );
    },
  );

  test('manual failures show an error while silent checks stay idle', () async {
    final container = _container(
      client: _releaseClient(status: 404, body: '{}'),
    );
    final notifier = container.read(updateControllerProvider.notifier);

    await notifier.check();
    var state = container.read(updateControllerProvider);
    expect(state.phase, UpdatePhase.failed);
    expect(state.error, contains('private'));

    await notifier.check(silent: true);
    state = container.read(updateControllerProvider);
    expect(state.phase, UpdatePhase.idle);
    expect(state.error, isNull);
  });

  test('autoCheck throttles to once per hour', () async {
    var calls = 0;
    final store = _FakeStore();
    final container = _container(
      client: _releaseClient(onCall: () => calls++),
      store: store,
    );
    final notifier = container.read(updateControllerProvider.notifier);
    final base = DateTime.utc(2026, 12, 18, 12);

    await notifier.autoCheck(now: base);
    expect(calls, 1);
    expect(
      container.read(updateControllerProvider).phase,
      UpdatePhase.available,
    );

    await notifier.autoCheck(now: base.add(const Duration(minutes: 59)));
    expect(calls, 1);

    await notifier.autoCheck(
      now: base.add(const Duration(hours: 1, minutes: 1)),
    );
    expect(calls, 2);
    expect(store.recorded, hasLength(2));
  });

  test('autoCheck skips when a recent check is already persisted', () async {
    var calls = 0;
    final now = DateTime.utc(2026, 12, 18, 12);
    final store = _FakeStore()
      ..last = now.subtract(const Duration(minutes: 30));
    final container = _container(
      client: _releaseClient(onCall: () => calls++),
      store: store,
    );

    await container.read(updateControllerProvider.notifier).autoCheck(now: now);
    expect(calls, 0);
    expect(container.read(updateControllerProvider).phase, UpdatePhase.idle);
  });

  test(
    'unsupported platforms fail a manual check without hitting the network',
    () async {
      var calls = 0;
      final container = _container(
        client: _releaseClient(onCall: () => calls++),
        platform: UpdatePlatform.unsupported,
      );
      await container.read(updateControllerProvider.notifier).check();
      expect(calls, 0);
      final state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.failed);
      expect(state.error, contains('Windows and Android'));
    },
  );

  test(
    'download verifies the file, reports progress and reaches ready',
    () async {
      final dir = Directory.systemTemp.createTempSync('spotilark_ctrl_dl_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final payload = List<int>.generate(300 * 1024, (i) => i % 199);
      final client = MockClient((request) async {
        if (request.url.host == 'api.github.com') {
          final json = jsonDecode(_releasesJson()) as List;
          final assets = (json.first as Map)['assets'] as List;
          (assets.first as Map)['size'] = payload.length;
          return http.Response(jsonEncode(json), 200);
        }
        return http.Response.bytes(payload, 200);
      });
      final container = _container(client: client, directory: dir);
      final notifier = container.read(updateControllerProvider.notifier);

      await notifier.check();
      await notifier.download();

      final state = container.read(updateControllerProvider);
      expect(state.phase, UpdatePhase.readyToInstall);
      expect(state.progress, 1);
      expect(state.receivedBytes, payload.length);
      expect(
        state.filePath,
        p.join(dir.path, 'Spotilark-arm64-v8a-release.apk'),
      );
      expect(File(state.filePath!).readAsBytesSync(), payload);
    },
  );

  test('download failure keeps the release available for a retry', () async {
    final dir = Directory.systemTemp.createTempSync('spotilark_ctrl_retry_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    var failDownload = true;
    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        return http.Response(_releasesJson(), 200);
      }
      if (failDownload) return http.Response('down', 500);
      return http.Response('update-bytes', 200);
    });
    final container = _container(client: client, directory: dir);
    final notifier = container.read(updateControllerProvider.notifier);

    await notifier.check();
    await notifier.download();
    var state = container.read(updateControllerProvider);
    expect(state.phase, UpdatePhase.failed);
    expect(state.error, contains('HTTP 500'));
    expect(state.release, isNotNull);
    expect(state.filePath, isNull);

    failDownload = false;
    await notifier.download();
    state = container.read(updateControllerProvider);
    expect(state.phase, UpdatePhase.readyToInstall);
    expect(state.filePath, isNotNull);
  });

  test('install maps Android outcomes and keeps the file for retry', () async {
    final dir = Directory.systemTemp.createTempSync('spotilark_ctrl_install_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        final json = jsonDecode(_releasesJson()) as List;
        ((json.first as Map)['assets'] as List).first['size'] = 4;
        return http.Response(jsonEncode(json), 200);
      }
      return http.Response.bytes([1, 2, 3, 4], 200);
    });
    final installer = _FakeInstaller(
      const UpdateInstallResult.permissionRequired('Allow installs.'),
    );
    final container = _container(
      client: client,
      installer: installer,
      directory: dir,
    );
    final notifier = container.read(updateControllerProvider.notifier);
    await notifier.check();
    await notifier.download();

    await notifier.install();
    var state = container.read(updateControllerProvider);
    expect(installer.calls, 1);
    expect(state.phase, UpdatePhase.failed);
    expect(state.error, 'Allow installs.');
    expect(state.filePath, isNotNull);

    installer.result = const UpdateInstallResult.started();
    await notifier.install();
    state = container.read(updateControllerProvider);
    expect(state.phase, UpdatePhase.readyToInstall);
    expect(state.error, isNull);
  });

  test('install on Windows keeps the installing phase after launch', () async {
    final dir = Directory.systemTemp.createTempSync('spotilark_ctrl_win_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        final json =
            jsonDecode(_releasesJson(assetName: 'Spotilark-1.2.0-setup.exe'))
                as List;
        ((json.first as Map)['assets'] as List).first['size'] = 4;
        return http.Response(jsonEncode(json), 200);
      }
      return http.Response.bytes([1, 2, 3, 4], 200);
    });
    final installer = _FakeInstaller(
      const UpdateInstallResult.started(),
      platform: UpdatePlatform.windows,
    );
    final container = _container(
      client: client,
      installer: installer,
      platform: UpdatePlatform.windows,
      directory: dir,
    );
    final notifier = container.read(updateControllerProvider.notifier);
    await notifier.check();
    await notifier.download();
    await notifier.install();
    expect(
      container.read(updateControllerProvider).phase,
      UpdatePhase.installing,
    );
  });

  test('AppSettingsUpdateCheckStore persists the timestamp', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = AppSettingsUpdateCheckStore(db);
    expect(await store.lastCheckedAt(), isNull);

    final at = DateTime.utc(2026, 12, 18, 10, 30);
    await store.recordCheck(at);
    expect(await store.lastCheckedAt(), at);
    expect(
      await AppSettingsStore(db).get(AppSettingsUpdateCheckStore.storageKey),
      at.millisecondsSinceEpoch.toString(),
    );
  });
}
