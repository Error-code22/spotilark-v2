/// One-time consent dialog for YouTube audio downloads.
///
/// Shared by the Downloads page gate and the search result action sheet so the
/// wording and the choice stay identical wherever the download starts.
library;

import 'package:flutter/material.dart';

/// Shows the consent dialog and returns true when the user enables downloads.
Future<bool> showYouTubeDownloadOptInDialog(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Download YouTube audio?'),
      content: const Text(
        'Downloading YouTube audio may violate YouTube\'s Terms of Service. '
        'Spotilark doesn\'t host anything; files stay on your device. '
        'Continue?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Enable downloads'),
        ),
      ],
    ),
  );
  return confirmed == true;
}
