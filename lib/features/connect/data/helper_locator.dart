/// Locates the shazamio helper script shipped with the app.
///
/// Checks, in order:
/// 1. `<exeDir>/tools/shazamio_helper.py`
/// 2. Up to 4 parent directories of the working directory: `<wd>/tools/...`, `<wd>/../tools/...`, etc.
/// 3. `<cwd>/tools/shazamio_helper.py`
/// Returns the first existing file, or null if none found. Pure and testable with temp dirs.
library;

import 'dart:io';
import 'package:path/path.dart' as p;

/// Resolves the path to `tools/shazamio_helper.py` using the search order
/// described above. [executablePath] defaults to the current executable;
/// [workingDirectory] defaults to the current working directory.
String? resolveHelperScript({
  String? executablePath,
  String? workingDirectory,
}) {
  final exePath = executablePath ?? Platform.resolvedExecutable;
  final exeDir = File(exePath).parent.path;
  final wd = workingDirectory ?? Directory.current.path;

  // 1. Check alongside the executable
  final exeTools = p.join(exeDir, 'tools', 'shazamio_helper.py');
  if (File(exeTools).existsSync()) return exeTools;

  // 2. Walk up to 4 parents of the working directory (not including wd itself)
  var current = p.dirname(wd);
  for (var i = 0; i < 4; i++) {
    final candidate = p.join(current, 'tools', 'shazamio_helper.py');
    if (File(candidate).existsSync()) return candidate;
    final parent = p.dirname(current);
    if (parent == current) break;
    current = parent;
  }

  // 3. Check CWD directly (in case it wasn't covered by the walk)
  final cwdTools = p.join(wd, 'tools', 'shazamio_helper.py');
  if (File(cwdTools).existsSync()) return cwdTools;

  return null;
}
