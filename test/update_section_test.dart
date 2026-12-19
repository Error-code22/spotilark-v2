import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:spotilark/features/settings/data/settings_providers.dart';
import 'package:spotilark/features/updater/data/release_downloader.dart';
import 'package:spotilark/features/updater/data/update_installer.dart';
import 'package:spotilark/features/updater/data/update_models.dart';
import 'package:spotilark/features/updater/data/update_providers.dart';
import 'package:spotilark/features/updater/presentation/update_section.dart';

const _info = AppInfo(
  appName: 'Spotilark',
  version: '1.1.0',
  buildNumber: '2',
  packageName: 'com.spotilark.app',
);

const _version = ReleaseVersion(major: 1, minor: 2, patch: 0, build: 3);

AppRelease _release() => const AppRelease(
  tagName: 'v1.2.0+3',
  version: _version,
  title: 'Spotilark 1.2.0',
  notes: 'Bug fixes and a smoother updater.',
  releasePageUrl: 'https://github.com/Error-code22/spotilark-v2/releases',
  assets: [],
);

ReleaseAsset _asset() => const ReleaseAsset(
  name: 'Spotilark-arm64-v8a-release.apk',
  browserDownloadUrl: 'https://downloads.test/Spotilark.apk',
  apiUrl: 'https://api.github.test/assets/1',
  size: 48000000,
);

class _StubController extends UpdateController {
  _StubController(this.initial);

  final UpdateState initial;

  @override
  UpdateState build() => initial;
}

class _FakeStore implements UpdateCheckStore {
  DateTime? last;

  @override
  Future<DateTime?> lastCheckedAt() async => last;

  @override
  Future<void> recordCheck(DateTime at) async => last = at;
}

class _FakeDownloader extends ReleaseDownloader {
  _FakeDownloader()
    : super(client: MockClient((_) async => http.Response('', 200)));

  @override
  Future<DownloadedUpdate> download({
    required AppRelease release,
    required ReleaseAsset asset,
    required Directory targetDir,
    void Function(int received, int? total)? onProgress,
  }) async {
    onProgress?.call(50, 100);
    onProgress?.call(100, 100);
    return const DownloadedUpdate(
      filePath: r'C:\temp\updates\Spotilark.apk',
      bytes: 100,
      sha256: '',
    );
  }
}

class _FakeInstaller extends UpdateInstaller {
  _FakeInstaller(this.result)
    : super(platform: UpdatePlatform.android);

  UpdateInstallResult result;

  @override
  Future<UpdateInstallResult> install({
    required String filePath,
    required AppRelease release,
  }) async => result;
}

Widget _scaffold(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );
}

Widget _stubHost(UpdateState state, UpdatePlatform platform) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      appInfoProvider.overrideWith((ref) async => _info),
      updatePlatformProvider.overrideWithValue(platform),
      updateControllerProvider.overrideWith(() => _StubController(state)),
    ],
    child: _scaffold(const UpdateSection()),
  );
}

void main() {
  testWidgets('idle shows installed version and check button', (tester) async {
    await tester.pumpWidget(
      _stubHost(const UpdateState(), UpdatePlatform.android),
    );
    await tester.pumpAndSettle();

    expect(find.text('App update'), findsOneWidget);
    expect(
      find.text('Checks GitHub Releases for a newer Spotilark build.'),
      findsOneWidget,
    );
    expect(find.text('Installed version 1.1.0 (2)'), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
  });

  testWidgets('up to date state offers check again', (tester) async {
    await tester.pumpWidget(
      _stubHost(
        const UpdateState(phase: UpdatePhase.upToDate),
        UpdatePlatform.android,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("You're on the latest version."), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
  });

  testWidgets('available state shows version, notes and actions', (tester) async {
    await tester.pumpWidget(
      _stubHost(
        UpdateState(
          phase: UpdatePhase.available,
          release: _release(),
          asset: _asset(),
        ),
        UpdatePlatform.android,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update available'), findsOneWidget);
    expect(find.textContaining('Spotilark 1.2.0+3'), findsOneWidget);
    expect(find.text('Bug fixes and a smoother updater.'), findsOneWidget);
    expect(find.text('Download update'), findsOneWidget);
    expect(find.text('Release page'), findsOneWidget);
  });

  testWidgets('downloading shows progress bar and byte counts', (tester) async {
    await tester.pumpWidget(
      _stubHost(
        UpdateState(
          phase: UpdatePhase.downloading,
          release: _release(),
          asset: _asset(),
          progress: 0.5,
          receivedBytes: 500,
          totalBytes: 1000,
        ),
        UpdatePlatform.android,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Downloading Spotilark 1.2.0+3...'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.5);
    expect(find.textContaining('50%'), findsOneWidget);
    expect(find.textContaining('500 B of 1000 B'), findsOneWidget);
  });

  testWidgets('ready state uses the right install label per platform', (
    tester,
  ) async {
    final state = UpdateState(
      phase: UpdatePhase.readyToInstall,
      release: _release(),
      asset: _asset(),
      filePath: '/tmp/update.bin',
    );

    await tester.pumpWidget(_stubHost(state, UpdatePlatform.android));
    await tester.pumpAndSettle();
    expect(find.text('Spotilark 1.2.0+3 is ready to install.'), findsOneWidget);
    expect(find.text('Install update'), findsOneWidget);
    expect(
      find.text('Android will ask you to confirm the installation.'),
      findsOneWidget,
    );

    await tester.pumpWidget(_stubHost(state, UpdatePlatform.windows));
    await tester.pumpAndSettle();
    expect(find.text('Restart & install'), findsOneWidget);
    expect(
      find.text('Spotilark will close and the installer will open.'),
      findsOneWidget,
    );
  });

  testWidgets('installing and failed states render their messages', (
    tester,
  ) async {
    await tester.pumpWidget(
      _stubHost(
        UpdateState(phase: UpdatePhase.installing, release: _release()),
        UpdatePlatform.windows,
      ),
    );
    await tester.pump();
    expect(find.text('Restarting to install...'), findsOneWidget);

    await tester.pumpWidget(
      _stubHost(
        UpdateState(
          phase: UpdatePhase.failed,
          release: _release(),
          asset: _asset(),
          filePath: '/tmp/update.bin',
          error: 'Allow installs in Settings.',
        ),
        UpdatePlatform.android,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Allow installs in Settings.'), findsOneWidget);
    expect(find.text('Install update'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);

    await tester.pumpWidget(
      _stubHost(
        UpdateState(
          phase: UpdatePhase.failed,
          release: _release(),
          asset: _asset(),
          error: 'Download failed.',
        ),
        UpdatePlatform.android,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Try download again'), findsOneWidget);
  });

  testWidgets('check, download and install flow updates the section', (
    tester,
  ) async {
    final json = jsonEncode([
      {
        'tag_name': 'v1.2.0+3',
        'name': 'Spotilark 1.2.0',
        'body': 'Bug fixes and a smoother updater.',
        'draft': false,
        'prerelease': false,
        'html_url': 'https://github.com/Error-code22/spotilark-v2/releases',
        'assets': [
          {
            'name': _asset().name,
            'browser_download_url': _asset().browserDownloadUrl,
            'url': _asset().apiUrl,
            'size': _asset().size,
          },
        ],
      },
    ]);
    final client = MockClient((_) async => http.Response(json, 200));
    final installer = _FakeInstaller(
      const UpdateInstallResult.permissionRequired('Allow installs in Settings.'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appInfoProvider.overrideWith((ref) async => _info),
          updatePlatformProvider.overrideWithValue(UpdatePlatform.android),
          updateTokenProvider.overrideWithValue(''),
          updateHttpClientProvider.overrideWithValue(client),
          updateCheckStoreProvider.overrideWithValue(_FakeStore()),
          updateDownloaderProvider.overrideWithValue(_FakeDownloader()),
          updateInstallerProvider.overrideWithValue(installer),
          updateDirectoryProvider.overrideWith(
            (ref) async => Directory.systemTemp,
          ),
        ],
        child: _scaffold(const UpdateSection()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Check for updates'), findsOneWidget);

    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);
    expect(find.textContaining('Spotilark 1.2.0+3'), findsOneWidget);

    await tester.tap(find.text('Download update'));
    await tester.pumpAndSettle();
    expect(find.text('Spotilark 1.2.0+3 is ready to install.'), findsOneWidget);
    expect(find.text('Install update'), findsOneWidget);

    await tester.tap(find.text('Install update'));
    await tester.pumpAndSettle();
    expect(find.text('Allow installs in Settings.'), findsOneWidget);
    expect(find.text('Install update'), findsOneWidget);
  });
}
