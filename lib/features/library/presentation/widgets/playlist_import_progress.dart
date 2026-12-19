/// Shared progress model and blocking dialog for playlist imports.
///
/// Both the link importer and the CSV/JSON file importer show this dialog
/// while matching tracks against YouTube, then dismiss it before navigating to
/// the newly saved playlist.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Snapshot of an in-flight playlist import, for progress UI.
class PlaylistImportProgress {
  const PlaylistImportProgress({
    this.stage = 'Importing playlist…',
    this.done = 0,
    this.total = 0,
  });

  /// What the importer is doing right now (e.g. matching tracks).
  final String stage;

  /// Completed steps out of [total]; `total == 0` means indeterminate.
  final int done;
  final int total;

  double? get fraction {
    if (total <= 0) return null;
    return (done / total).clamp(0.0, 1.0);
  }

  String get label {
    if (total <= 0) return stage;
    final shown = done > total ? total : (done < 0 ? 0 : done);
    return '$stage ($shown / $total)';
  }
}

/// Handle to the blocking progress dialog opened by
/// [showPlaylistImportProgress].
class PlaylistImportProgressHandle {
  PlaylistImportProgressHandle._(this._navigator, String stage)
    : progress = ValueNotifier<PlaylistImportProgress>(
        PlaylistImportProgress(stage: stage),
      );

  final ValueNotifier<PlaylistImportProgress> progress;
  final NavigatorState _navigator;
  bool _open = true;

  void update(PlaylistImportProgress value) => progress.value = value;

  /// Closes the dialog if it is still open. Safe to call repeatedly; returns
  /// early when the route was already popped or the navigator unmounted.
  void dismiss() {
    if (!_open) return;
    _open = false;
    if (_navigator.mounted) _navigator.pop();
  }
}

/// Opens the non-dismissible import progress dialog. The caller must call
/// [PlaylistImportProgressHandle.dismiss] before pushing another route.
PlaylistImportProgressHandle showPlaylistImportProgress(
  BuildContext context, {
  String stage = 'Reading playlist…',
}) {
  final handle = PlaylistImportProgressHandle._(Navigator.of(context), stage);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PlaylistImportProgressDialog(progress: handle.progress),
    ).whenComplete(() => handle._open = false),
  );
  return handle;
}

class PlaylistImportProgressDialog extends StatelessWidget {
  const PlaylistImportProgressDialog({super.key, required this.progress});

  final ValueListenable<PlaylistImportProgress> progress;

  @override
  Widget build(BuildContext context) {
    // Non-dismissible: the import keeps running and finishes into a playlist,
    // and closing the dialog must not orphan that work.
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Importing playlist'),
        content: ValueListenableBuilder<PlaylistImportProgress>(
          valueListenable: progress,
          builder: (context, value, _) => SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: value.fraction),
                const SizedBox(height: 12),
                Text(value.label, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
