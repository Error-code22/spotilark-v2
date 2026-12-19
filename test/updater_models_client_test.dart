import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:spotilark/features/updater/data/github_release_client.dart';
import 'package:spotilark/features/updater/data/update_models.dart';

Map<String, dynamic> _asset(
  String name, {
  String browserUrl = 'https://example.test/download',
  String? apiUrl,
  int size = 0,
  String? digest,
}) {
  return {
    'name': name,
    'browser_download_url': browserUrl,
    'url': apiUrl ?? 'https://api.github.test/assets/1',
    'size': size,
    'digest': digest,
  };
}

Map<String, dynamic> _release({
  String tag = 'v1.2.0+3',
  String name = 'Spotilark 1.2.0',
  String body = '## Changes\n- Faster streaming\n- Better updates',
  bool draft = false,
  bool prerelease = false,
  List<Map<String, dynamic>> assets = const [],
}) {
  return {
    'tag_name': tag,
    'name': name,
    'body': body,
    'draft': draft,
    'prerelease': prerelease,
    'html_url': 'https://github.com/Error-code22/spotilark-v2/releases',
    'published_at': '2026-12-01T10:00:00Z',
    'assets': assets,
  };
}

GithubReleaseClient _client(MockClient mock, {String token = ''}) =>
    GithubReleaseClient(client: mock, token: token);

void main() {
  group('ReleaseVersion', () {
    test('parses v-prefixed and +build tags and compares them', () {
      final plain = ReleaseVersion.tryParse('v1.2.3')!;
      expect(plain.versionText, '1.2.3');
      expect(plain.build, 0);
      expect(plain.display, '1.2.3');

      final built = ReleaseVersion.tryParse('1.2.3+7')!;
      expect(built.build, 7);
      expect(built.display, '1.2.3+7');
      expect(built.isNewerThan(plain), isTrue);
      expect(ReleaseVersion.tryParse('v2.0.0')!.isNewerThan(built), isTrue);
      expect(ReleaseVersion.tryParse('v1.10.0')!.isNewerThan(plain), isTrue);
      expect(ReleaseVersion.tryParse('v1.2.3+7'), built);
    });

    test('rejects invalid or prerelease tags', () {
      expect(ReleaseVersion.tryParse('nightly'), isNull);
      expect(ReleaseVersion.tryParse('v1.2'), isNull);
      expect(ReleaseVersion.tryParse('v1.2.3-beta.1'), isNull);
      expect(ReleaseVersion.tryParse('v1.2.3+'), isNull);
      expect(ReleaseVersion.tryParse(''), isNull);
    });

    test('parses sha256 digests only in the expected format', () {
      final hex = 'a' * 64;
      expect(parseSha256Digest('sha256:$hex'), hex);
      expect(parseSha256Digest('SHA256:${hex.toUpperCase()}'), hex);
      expect(parseSha256Digest('md5:$hex'), isNull);
      expect(parseSha256Digest('sha256:short'), isNull);
      expect(parseSha256Digest(null), isNull);
    });

    test('notes excerpt trims and truncates release notes', () {
      final release = AppRelease(
        tagName: 'v1.0.0',
        version: const ReleaseVersion(major: 1, minor: 0, patch: 0),
        title: 'One',
        notes: '  Line one\r\n\r\n\r\n\r\nLine two  ',
        releasePageUrl: '',
        assets: const [],
      );
      expect(release.notesExcerpt(), 'Line one\n\nLine two');
      expect(release.notesExcerpt(maxChars: 4), 'Line...');
    });
  });

  group('normalizeInstalledBuild', () {
    test('strips split APK ABI offsets on Android only', () {
      expect(normalizeInstalledBuild(1003, UpdatePlatform.android), 3);
      expect(normalizeInstalledBuild(2003, UpdatePlatform.android), 3);
      expect(normalizeInstalledBuild(4003, UpdatePlatform.android), 3);
      expect(normalizeInstalledBuild(3, UpdatePlatform.android), 3);
      expect(normalizeInstalledBuild(2003, UpdatePlatform.windows), 2003);
      expect(normalizeInstalledBuild(2003, UpdatePlatform.unsupported), 2003);
    });
  });

  group('selectReleaseAsset', () {
    ReleaseAsset asset(String name) => ReleaseAsset(
      name: name,
      browserDownloadUrl: 'https://example.test/$name',
      apiUrl: 'https://api.github.test/$name',
    );

    test('Windows picks the Spotilark setup exe', () {
      final picked = selectReleaseAsset([
        asset('Spotilark-1.2.0.zip'),
        asset('Spotilark-1.2.0-debug-setup.exe'),
        asset('helper-setup.exe'),
        asset('Spotilark-1.2.0-setup.exe'),
      ], UpdatePlatform.windows);
      expect(picked?.name, 'Spotilark-1.2.0-setup.exe');
    });

    test('Android excludes debug APKs and prefers arm64 release builds', () {
      final picked = selectReleaseAsset([
        asset('app-debug.apk'),
        asset('app-release.apk'),
        asset('Spotilark-arm64-v8a-release.apk'),
        asset('Spotilark-x86-release.apk'),
      ], UpdatePlatform.android);
      expect(picked?.name, 'Spotilark-arm64-v8a-release.apk');

      expect(
        selectReleaseAsset([asset('app-debug.apk')], UpdatePlatform.android),
        isNull,
      );
    });

    test('unsupported platform selects nothing', () {
      expect(
        selectReleaseAsset([
          asset('Spotilark-1.2.0-setup.exe'),
        ], UpdatePlatform.unsupported),
        isNull,
      );
    });
  });

  group('GithubReleaseClient', () {
    test('returns the newest valid release and sends GitHub headers', () async {
      String? seenAuth;
      final mock = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.github.com/repos/Error-code22/spotilark-v2/'
          'releases?per_page=20',
        );
        expect(request.headers['Accept'], 'application/vnd.github+json');
        expect(request.headers['User-Agent'], 'Spotilark');
        seenAuth = request.headers['Authorization'];
        return http.Response(
          jsonEncode([
            _release(
              assets: [
                _asset(
                  'Spotilark-1.2.0-setup.exe',
                  size: 48000000,
                  digest: 'sha256:${'b' * 64}',
                ),
              ],
            ),
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final release = await _client(mock, token: 'secret').fetchLatestUpdate(
        installedVersion: '1.1.0',
        installedBuild: '2',
        platform: UpdatePlatform.windows,
      );
      expect(seenAuth, 'Bearer secret');
      expect(release, isNotNull);
      expect(release!.displayVersion, '1.2.0+3');
      expect(release.title, 'Spotilark 1.2.0');
      expect(release.notes, contains('Faster streaming'));
      expect(release.assets.single.size, 48000000);
      expect(release.assets.single.sha256, 'b' * 64);
    });

    test('omits Authorization when no token is configured', () async {
      String? seenAuth;
      final mock = MockClient((request) async {
        seenAuth = request.headers['Authorization'];
        return http.Response(
          jsonEncode([
            _release(
              tag: 'v1.2.0',
              assets: [_asset('Spotilark-1.2.0-setup.exe')],
            ),
          ]),
          200,
        );
      });
      final release = await _client(mock).fetchLatestUpdate(
        installedVersion: '1.1.0',
        installedBuild: '2',
        platform: UpdatePlatform.windows,
      );
      expect(seenAuth, isNull);
      expect(release?.displayVersion, '1.2.0');
    });

    test(
      'returns null when newer releases are drafts or prereleases',
      () async {
        final mock = MockClient((request) async {
          return http.Response(
            jsonEncode([
              _release(
                tag: 'v9.0.0',
                draft: true,
                assets: [_asset('Spotilark-9.0.0-setup.exe')],
              ),
              _release(
                tag: 'v8.0.0',
                prerelease: true,
                assets: [_asset('Spotilark-8.0.0-setup.exe')],
              ),
              _release(
                tag: 'nightly',
                assets: [_asset('Spotilark-nightly-setup.exe')],
              ),
              _release(
                tag: 'v1.1.0+2',
                assets: [_asset('Spotilark-1.1.0-setup.exe')],
              ),
            ]),
            200,
          );
        });
        final release = await _client(mock).fetchLatestUpdate(
          installedVersion: '1.1.0',
          installedBuild: '2',
          platform: UpdatePlatform.windows,
        );
        expect(release, isNull);
      },
    );

    test('old split APK detects a newer semantic version release', () async {
      final mock = MockClient((_) async {
        return http.Response(
          jsonEncode([
            _release(
              tag: 'v1.1.1+3',
              assets: [_asset('Spotilark-1.1.1-arm64-v8a-release.apk')],
            ),
          ]),
          200,
        );
      });
      final release = await _client(mock).fetchLatestUpdate(
        installedVersion: '1.1.0',
        installedBuild: '2002',
        platform: UpdatePlatform.android,
      );
      expect(release?.displayVersion, '1.1.1+3');
    });

    test(
      'new split APK is up to date on its tag and sees the next build',
      () async {
        Future<AppRelease?> fetch(String tag) {
          final mock = MockClient((_) async {
            return http.Response(
              jsonEncode([
                _release(
                  tag: tag,
                  assets: [_asset('Spotilark-1.1.1-arm64-v8a-release.apk')],
                ),
              ]),
              200,
            );
          });
          return _client(mock).fetchLatestUpdate(
            installedVersion: '1.1.1',
            installedBuild: '2003',
            platform: UpdatePlatform.android,
          );
        }

        expect(await fetch('v1.1.1+3'), isNull);
        expect((await fetch('v1.1.1+4'))?.displayVersion, '1.1.1+4');
      },
    );

    test('maps 404, auth failures, server errors and bad JSON', () async {
      Future<Object?> errorFor(int status, String body) async {
        final mock = MockClient((_) async => http.Response(body, status));
        try {
          await _client(mock).fetchLatestUpdate(
            installedVersion: '1.1.0',
            installedBuild: '2',
            platform: UpdatePlatform.windows,
          );
          return null;
        } catch (error) {
          return error;
        }
      }

      final notFound = await errorFor(404, '{}') as UpdateException;
      expect(notFound.message, contains('private'));
      final forbidden = await errorFor(403, '{}') as UpdateException;
      expect(forbidden.message, contains('GITHUB_TOKEN'));
      final server = await errorFor(500, '{}') as UpdateException;
      expect(server.message, contains('HTTP 500'));
      final badJson = await errorFor(200, 'not json') as UpdateException;
      expect(badJson.message, contains('unreadable'));
      final notList = await errorFor(200, '{}') as UpdateException;
      expect(notList.message, contains('unexpected'));
    });

    test('maps network failures to a friendly UpdateException', () async {
      final mock = MockClient(
        (_) async => throw http.ClientException('offline'),
      );
      await expectLater(
        _client(mock).fetchLatestUpdate(
          installedVersion: '1.1.0',
          installedBuild: '2',
          platform: UpdatePlatform.windows,
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('Could not reach GitHub'),
          ),
        ),
      );
    });

    test(
      'explains when the newer release has no asset for the platform',
      () async {
        final mock = MockClient((_) async {
          return http.Response(
            jsonEncode([
              _release(assets: [_asset('Spotilark.apk')]),
            ]),
            200,
          );
        });
        await expectLater(
          _client(mock).fetchLatestUpdate(
            installedVersion: '1.1.0',
            installedBuild: '2',
            platform: UpdatePlatform.windows,
          ),
          throwsA(
            isA<UpdateException>().having(
              (e) => e.message,
              'message',
              contains('no Windows installer'),
            ),
          ),
        );
      },
    );
  });

  group('resolveGithubToken', () {
    test('prefers explicit override, then environment', () {
      expect(
        resolveGithubToken(
          override: ' override ',
          environment: {'GITHUB_TOKEN': 'env'},
        ),
        'override',
      );
      expect(resolveGithubToken(environment: {'GITHUB_TOKEN': ' env '}), 'env');
      expect(resolveGithubToken(environment: const {}), '');
    });
  });
}
