// M8e — Lark's `iv_more` panel (Screen-Spec §7.1): the source-aspect picker.
//
// Lark lists Fit / Fill / Stretch; selecting one applies immediately and
// closes the panel (the video itself is the feedback). Deliberately no
// fake rows for trimming/audio tracks — v1 has neither.
//
// "Play as audio" (video background audio): feeds the video's content URI to
// just_audio so ExoPlayer decodes its audio track and audio_service keeps it
// playing behind the lock screen / notification while the video screen is
// popped. No MP3 conversion needed.
//
// "Quality" (online video only): re-resolves the stream at a different
// resolution so users on mobile data can pick 360p/480p instead of 1080p.
import 'package:flutter/material.dart';

import '../../../streaming/stream_models.dart';

/// One row of the picker. Order = Lark's.
const videoFitOptions = <({String label, String hint, BoxFit fit})>[
  (label: 'Fit', hint: 'Show the whole frame (letterbox)', fit: BoxFit.contain),
  (label: 'Fill', hint: 'Crop the edges to fill the screen', fit: BoxFit.cover),
  (
    label: 'Stretch',
    hint: 'Fill the screen, ignoring the ratio',
    fit: BoxFit.fill,
  ),
];

/// Video quality choices for online playback.
const videoQualityOptions = <(VideoQuality quality, String label)>[
  (VideoQuality.p360, '360p'),
  (VideoQuality.p480, '480p'),
  (VideoQuality.p720, '720p'),
  (VideoQuality.p1080, '1080p'),
  (VideoQuality.best, 'Best'),
];

Future<void> showVideoMoreSheet(
  BuildContext context, {
  required BoxFit fit,
  required ValueChanged<BoxFit> onFit,
  VoidCallback? onPlayAsAudio,
  VideoQuality? videoQuality,
  ValueChanged<VideoQuality>? onQualityChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1C1C1E),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 12),
                  child: Text(
                    'Aspect ratio',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (final option in videoFitOptions)
                  ListTile(
                    key: ValueKey('video-fit-${option.fit.name}'),
                    onTap: () {
                      onFit(option.fit);
                      Navigator.of(sheetContext).pop();
                    },
                    leading: Icon(switch (option.fit) {
                      BoxFit.contain => Icons.fit_screen_outlined,
                      BoxFit.cover => Icons.crop_free,
                      _ => Icons.open_in_full,
                    }, color: Colors.white70),
                    title: Text(
                      option.label,
                      style: const TextStyle(color: Colors.white),
                    ),
                    subtitle: Text(
                      option.hint,
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 12,
                      ),
                    ),
                    trailing: fit == option.fit
                        ? const Icon(Icons.check, color: Colors.white)
                        : null,
                  ),
                if (onPlayAsAudio != null || videoQuality != null) ...[
                  const SizedBox(height: 16),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 12),
                    child: Text(
                      'Playback',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (onPlayAsAudio != null) ...[
                    ListTile(
                      key: const ValueKey('video-play-as-audio'),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        onPlayAsAudio();
                      },
                      leading: const Icon(
                        Icons.audiotrack,
                        color: Colors.white70,
                      ),
                      title: const Text(
                        'Play as audio',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: const Text(
                        'Keep playing audio in the background',
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                    ),
                  ],
                  if (videoQuality != null) ...[
                    ListTile(
                      key: const ValueKey('video-quality'),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        showVideoQualityDialog(
                          context,
                          current: videoQuality,
                          onChanged: onQualityChanged!,
                        );
                      },
                      leading: const Icon(
                        Icons.high_quality,
                        color: Colors.white70,
                      ),
                      title: const Text(
                        'Video quality',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        videoQuality.label,
                        style: TextStyle(color: Colors.white38, fontSize: 12),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: Colors.white70,
                        size: 18,
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Picks a video quality for online playback.
Future<void> showVideoQualityDialog(
  BuildContext context, {
  required VideoQuality current,
  required ValueChanged<VideoQuality> onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Video quality'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (quality, label) in videoQualityOptions)
            ListTile(
              key: ValueKey('video-quality-${quality.name}'),
              title: Text(
                label,
                style: TextStyle(
                  color: Theme.of(dialogContext).colorScheme.onSurface,
                ),
              ),
              trailing: current == quality
                  ? Icon(
                      Icons.check,
                      color: Theme.of(dialogContext).colorScheme.primary,
                    )
                  : null,
              onTap: () {
                Navigator.of(dialogContext).pop();
                onChanged(quality);
              },
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(
            'Cancel',
            style: TextStyle(
              color: Theme.of(dialogContext).colorScheme.primary,
            ),
          ),
        ),
      ],
    ),
  );
}
