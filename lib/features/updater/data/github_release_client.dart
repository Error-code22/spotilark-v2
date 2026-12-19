/// GitHub Releases API client for the in-app updater.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, SocketException;

import 'package:http/http.dart' as http;

import 'update_models.dart';

const String _compiledGithubToken = String.fromEnvironment('GITHUB_TOKEN');

/// Resolves the optional GitHub token used for private repositories.
///
/// Order: explicit test override, `--dart-define=GITHUB_TOKEN=...`, then the
/// process environment. The token is deliberately never read from `.env` or
/// `assets/env.txt`, which are bundled into the app.
String resolveGithubToken({
  String? override,
  Map<String, String>? environment,
}) {
  final explicit = (override ?? '').trim();
  if (explicit.isNotEmpty) return explicit;
  final compiled = _compiledGithubToken.trim();
  if (compiled.isNotEmpty) return compiled;
  final env = environment ?? Platform.environment;
  return (env['GITHUB_TOKEN'] ?? '').trim();
}

/// Shared GitHub REST headers; the downloader reuses this for asset requests.
Map<String, String> githubHeaders({
  String accept = 'application/vnd.github+json',
  String token = '',
}) {
  final trimmed = token.trim();
  return {
    'Accept': accept,
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'Spotilark',
    if (trimmed.isNotEmpty) 'Authorization': 'Bearer $trimmed',
  };
}

class GithubReleaseClient {
  GithubReleaseClient({
    required this.client,
    String token = '',
    this.repository = defaultUpdateRepository,
    this.timeout = const Duration(seconds: 20),
  }) : _token = token.trim();

  final http.Client client;
  final String _token;
  final String repository;
  final Duration timeout;

  Uri get releasesUri => Uri.parse(
    'https://api.github.com/repos/$repository/releases?per_page=20',
  );

  /// Returns the newest installable release newer than the installed build,
  /// or null when the app is already up to date.
  Future<AppRelease?> fetchLatestUpdate({
    required String installedVersion,
    required String installedBuild,
    required UpdatePlatform platform,
  }) async {
    final parsedInstalled = ReleaseVersion.tryParse(installedVersion);
    if (parsedInstalled == null) {
      throw const UpdateException('Could not read the installed app version.');
    }
    final parsedBuild = int.tryParse(installedBuild.trim());
    final installed = ReleaseVersion(
      major: parsedInstalled.major,
      minor: parsedInstalled.minor,
      patch: parsedInstalled.patch,
      build: normalizeInstalledBuild(
        parsedBuild ?? parsedInstalled.build,
        platform,
      ),
    );

    final http.Response response;
    try {
      response = await client
          .get(releasesUri, headers: githubHeaders(token: _token))
          .timeout(timeout);
    } on TimeoutException catch (error) {
      throw UpdateException(
        'GitHub took too long to respond. Check your connection and try again.',
        error,
      );
    } on SocketException catch (error) {
      throw UpdateException(
        'Could not reach GitHub. Check your connection and try again.',
        error,
      );
    } on http.ClientException catch (error) {
      throw UpdateException(
        'Could not reach GitHub. Check your connection and try again.',
        error,
      );
    } catch (error) {
      throw UpdateException(
        'Could not reach GitHub. Check your connection and try again.',
        error,
      );
    }

    if (response.statusCode == 404) {
      throw UpdateException(
        'No releases are available for $repository. The repository may be '
        'private or have no published releases yet.',
      );
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw UpdateException(
        'GitHub refused the update check (HTTP ${response.statusCode}). '
        'Check the GITHUB_TOKEN or try again later.',
      );
    }
    if (response.statusCode != 200) {
      throw UpdateException(
        'GitHub returned HTTP ${response.statusCode} while checking for updates.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (error) {
      throw UpdateException('GitHub sent an unreadable release list.', error);
    }
    if (decoded is! List) {
      throw const UpdateException('GitHub sent an unexpected release list.');
    }

    final candidates = <AppRelease>[];
    for (final raw in decoded) {
      final release = _parseRelease(raw);
      if (release != null && release.version.isNewerThan(installed)) {
        candidates.add(release);
      }
    }
    if (candidates.isEmpty) return null;

    candidates.sort((a, b) => b.version.compareTo(a.version));
    final latest = candidates.first;
    if (selectReleaseAsset(latest.assets, platform) == null) {
      throw UpdateException(_missingAssetMessage(latest, platform));
    }
    return latest;
  }

  AppRelease? _parseRelease(Object? raw) {
    if (raw is! Map) return null;
    if (raw['draft'] == true || raw['prerelease'] == true) return null;
    final tag = raw['tag_name'];
    if (tag is! String) return null;
    final version = ReleaseVersion.tryParse(tag);
    if (version == null) return null;

    final assets = <ReleaseAsset>[];
    final rawAssets = raw['assets'];
    if (rawAssets is List) {
      for (final item in rawAssets) {
        if (item is! Map) continue;
        final name = item['name'];
        final browserUrl = item['browser_download_url'];
        if (name is! String || name.isEmpty) continue;
        if (browserUrl is! String || browserUrl.isEmpty) continue;
        final apiUrl = item['url'];
        final size = item['size'];
        assets.add(
          ReleaseAsset(
            name: name,
            browserDownloadUrl: browserUrl,
            apiUrl: apiUrl is String && apiUrl.isNotEmpty ? apiUrl : browserUrl,
            size: size is num ? size.toInt() : 0,
            sha256: parseSha256Digest(item['digest']),
          ),
        );
      }
    }

    final rawName = raw['name'];
    final title = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim()
        : 'Spotilark ${version.display}';
    final body = raw['body'];
    final page = raw['html_url'];
    final publishedRaw = raw['published_at'];
    return AppRelease(
      tagName: tag,
      version: version,
      title: title,
      notes: body is String ? body : '',
      releasePageUrl: page is String && page.isNotEmpty
          ? page
          : 'https://github.com/$repository/releases',
      assets: assets,
      publishedAt: publishedRaw is String
          ? DateTime.tryParse(publishedRaw)
          : null,
    );
  }

  String _missingAssetMessage(AppRelease release, UpdatePlatform platform) {
    return switch (platform) {
      UpdatePlatform.windows =>
        'Release ${release.displayVersion} has no Windows installer '
            '(expected an .exe with "setup" in its name).',
      UpdatePlatform.android =>
        'Release ${release.displayVersion} has no Android APK '
            '(expected a non-debug .apk asset).',
      UpdatePlatform.unsupported =>
        'Automatic updates are available on Windows and Android only.',
    };
  }
}
