/// Models and pure helpers for the in-app updater (GitHub Releases).
///
/// Nothing here touches Flutter or the file system, so version comparison,
/// asset selection and digest parsing have direct unit tests.
library;

import 'dart:io' show Platform;

/// Platforms the updater can fetch and hand to an installer automatically.
enum UpdatePlatform { windows, android, unsupported }

UpdatePlatform detectUpdatePlatform() {
  if (Platform.isWindows) return UpdatePlatform.windows;
  if (Platform.isAndroid) return UpdatePlatform.android;
  return UpdatePlatform.unsupported;
}

const String defaultUpdateRepository = 'Error-code22/spotilark-v2';

/// A semantic version plus the optional `+build` number used by pubspec tags.
class ReleaseVersion implements Comparable<ReleaseVersion> {
  const ReleaseVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.build = 0,
  });

  final int major;
  final int minor;
  final int patch;
  final int build;

  static final RegExp _pattern = RegExp(
    r'^[vV]?(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?$',
  );

  /// Accepts `1.2.3`, `v1.2.3`, `1.2.3+7` and `v1.2.3+7`.
  ///
  /// Prerelease suffixes (`-beta.1`) and anything else return null; the
  /// updater only offers stable releases on the simple numeric scheme.
  static ReleaseVersion? tryParse(String raw) {
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    return ReleaseVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      build: match.group(4) == null ? 0 : int.parse(match.group(4)!),
    );
  }

  String get versionText => '$major.$minor.$patch';

  /// `1.2.0` or `1.2.0+7` when the tag carries a build number.
  String get display => build > 0 ? '$versionText+$build' : versionText;

  bool isNewerThan(ReleaseVersion other) => compareTo(other) > 0;

  @override
  int compareTo(ReleaseVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    return build.compareTo(other.build);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReleaseVersion &&
          major == other.major &&
          minor == other.minor &&
          patch == other.patch &&
          build == other.build;

  @override
  int get hashCode => Object.hash(major, minor, patch, build);

  @override
  String toString() => display;
}

/// One downloadable file attached to a GitHub release.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.browserDownloadUrl,
    required this.apiUrl,
    this.size = 0,
    this.sha256,
  });

  final String name;

  /// Public download URL (works when the repository and release are public).
  final String browserDownloadUrl;

  /// GitHub API asset URL; used with `Accept: application/octet-stream` and a
  /// bearer token for private repositories.
  final String apiUrl;

  /// Expected size in bytes, or 0 when GitHub did not report one.
  final int size;

  /// Lower-case hex SHA-256 parsed from GitHub's `digest` field, when present.
  final String? sha256;

  bool get hasDigest => sha256 != null && sha256!.isNotEmpty;
}

/// A published, non-draft, non-prerelease GitHub release.
class AppRelease {
  const AppRelease({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.releasePageUrl,
    required this.assets,
    this.publishedAt,
  });

  final String tagName;
  final ReleaseVersion version;
  final String title;
  final String notes;
  final String releasePageUrl;
  final List<ReleaseAsset> assets;
  final DateTime? publishedAt;

  String get displayVersion => version.display;

  /// Release body trimmed to a short card-friendly excerpt.
  String notesExcerpt({int maxChars = 420}) {
    final normalized = notes
        .replaceAll(RegExp(r'\r\n?'), '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (normalized.length <= maxChars) return normalized;
    return '${normalized.substring(0, maxChars).trimRight()}...';
  }
}

/// Strips Flutter's `--split-per-abi` ABI offset from an Android versionCode.
///
/// Flutter sets each split APK's `versionCode` to `ABI * 1000 + pubspecBuild`
/// (arm32 1000, arm64 2000, x86_64 4000), and package_info_plus reports that
/// versionCode as `buildNumber`. GitHub release tags carry the plain pubspec
/// build number, so without this an installed split APK compares its own
/// release as newer forever (e.g. installed 2003 vs tag `+3`). Windows and
/// non-split builds pass through unchanged.
int normalizeInstalledBuild(int build, UpdatePlatform platform) {
  if (platform != UpdatePlatform.android) return build;
  if (build < 1000) return build;
  final abi = build ~/ 1000;
  if (abi == 1 || abi == 2 || abi == 4) return build % 1000;
  return build;
}

/// Parses GitHub's asset `digest` (`sha256:<64 hex>`) into lower-case hex.
String? parseSha256Digest(Object? raw) {
  if (raw is! String) return null;
  final value = raw.trim().toLowerCase();
  if (!value.startsWith('sha256:')) return null;
  final hex = value.substring('sha256:'.length);
  return RegExp(r'^[0-9a-f]{64}$').hasMatch(hex) ? hex : null;
}

/// Picks the best installable asset for [platform], or null when none matches.
///
/// Windows expects an Inno Setup installer (`*setup*.exe`). Android expects a
/// non-debug `.apk`, preferring Spotilark/arm64/release names. Debug builds
/// are never offered as an update.
ReleaseAsset? selectReleaseAsset(
  Iterable<ReleaseAsset> assets,
  UpdatePlatform platform,
) {
  final list = assets.toList();
  switch (platform) {
    case UpdatePlatform.windows:
      final candidates = list.where((asset) {
        final name = asset.name.toLowerCase();
        return name.endsWith('.exe') &&
            name.contains('setup') &&
            !name.contains('debug');
      }).toList();
      if (candidates.isEmpty) return null;
      candidates.sort((a, b) {
        final byScore = _windowsScore(b).compareTo(_windowsScore(a));
        if (byScore != 0) return byScore;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return candidates.first;
    case UpdatePlatform.android:
      final candidates = list.where((asset) {
        final name = asset.name.toLowerCase();
        return name.endsWith('.apk') && !name.contains('debug');
      }).toList();
      if (candidates.isEmpty) return null;
      candidates.sort((a, b) {
        final byScore = _androidScore(b).compareTo(_androidScore(a));
        if (byScore != 0) return byScore;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return candidates.first;
    case UpdatePlatform.unsupported:
      return null;
  }
}

int _windowsScore(ReleaseAsset asset) {
  final name = asset.name.toLowerCase();
  var score = 0;
  if (name.contains('spotilark')) score += 4;
  if (name.contains('x64') || name.contains('amd64')) score += 1;
  return score;
}

int _androidScore(ReleaseAsset asset) {
  final name = asset.name.toLowerCase();
  var score = 0;
  if (name.contains('spotilark')) score += 4;
  if (name.contains('arm64') || name.contains('aarch64')) score += 2;
  if (name.contains('release')) score += 2;
  if (name.contains('universal')) score += 1;
  return score;
}

/// Lifecycle of the updater in the UI.
enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  installing,
  failed,
}

/// Immutable state exposed by the update controller.
class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.release,
    this.asset,
    this.progress,
    this.receivedBytes = 0,
    this.totalBytes,
    this.filePath,
    this.error,
  });

  final UpdatePhase phase;
  final AppRelease? release;
  final ReleaseAsset? asset;

  /// 0..1 while downloading when the total size is known.
  final double? progress;
  final int receivedBytes;
  final int? totalBytes;
  final String? filePath;
  final String? error;

  static const Object _unset = Object();

  UpdateState copyWith({
    UpdatePhase? phase,
    Object? release = _unset,
    Object? asset = _unset,
    Object? progress = _unset,
    int? receivedBytes,
    Object? totalBytes = _unset,
    Object? filePath = _unset,
    Object? error = _unset,
  }) {
    return UpdateState(
      phase: phase ?? this.phase,
      release: identical(release, _unset)
          ? this.release
          : release as AppRelease?,
      asset: identical(asset, _unset) ? this.asset : asset as ReleaseAsset?,
      progress: identical(progress, _unset)
          ? this.progress
          : (progress as num?)?.toDouble(),
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: identical(totalBytes, _unset)
          ? this.totalBytes
          : totalBytes as int?,
      filePath: identical(filePath, _unset)
          ? this.filePath
          : filePath as String?,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

/// Error with a user-presentable message for the update UI.
class UpdateException implements Exception {
  const UpdateException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'UpdateException: $message';
}
