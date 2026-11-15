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
import 'package:flutter/material.dart';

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

Future<void> showVideoMoreSheet(
  BuildContext context, {
  required BoxFit fit,
  required ValueChanged<BoxFit> onFit,
  VoidCallback? onPlayAsAudio,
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
                if (onPlayAsAudio != null) ...[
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
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    },
  );
}
