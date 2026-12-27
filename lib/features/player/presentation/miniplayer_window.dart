/// Floating mini player overlay — Spotify-style always-on-top player.
///
/// Runs in a SEPARATE Flutter window (desktop_multi_window). This isolate
/// owns NO database, NO audio engine, and NO library scanner. It is a thin
/// display + remote control that talks to the main window over MethodChannel
/// IPC.

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/miniplayer_channel.dart';

/// The floating mini player overlay. Placed inside the secondary window's
/// widget tree.
class MiniplayerWindow extends ConsumerStatefulWidget {
  const MiniplayerWindow({super.key});

  @override
  ConsumerState<MiniplayerWindow> createState() => _MiniplayerWindowState();
}

class _MiniplayerWindowState extends ConsumerState<MiniplayerWindow> {
  WindowController? _controller;
  MiniplayerStateSnapshot _state = const MiniplayerStateSnapshot(
    trackId: '',
    title: '',
    artist: '',
    artUri: null,
    isPlaying: false,
    positionMs: 0,
    durationMs: null,
    volume: 1.0,
    shuffleEnabled: false,
    repeatMode: 'none',
  );

  double _dragStartX = 0;
  double _dragStartY = 0;

  @override
  void initState() {
    super.initState();
    _setupChannel();
  }

  void _setupChannel() {
    WindowController.fromCurrentEngine().then((controller) {
      _controller = controller;
      controller.setWindowMethodHandler((call) async {
        switch (call.method) {
          case MiniplayerChannel.setState:
            final args = call.arguments as Map<dynamic, dynamic>?;
            if (args != null) {
              setState(() {
                _state = MiniplayerStateSnapshot.fromMap(
                  args.map((k, v) => MapEntry(k.toString(), v)),
                );
              });
            }
            break;
          default:
            break;
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 320,
        height: 100,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: cs.outline.withValues(alpha: 0.2),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: GestureDetector(
            // Drag the window by the title bar area (top 30px).
            onPanStart: (details) {
              _dragStartX = details.globalPosition.dx;
              _dragStartY = details.globalPosition.dy;
            },
            onPanUpdate: (details) {
              if (_controller == null) return;
              final dx = details.globalPosition.dx - _dragStartX;
              final dy = details.globalPosition.dy - _dragStartY;
              _controller!.invokeMethod('moveWindow', <String, dynamic>{
                'dx': dx,
                'dy': dy,
              });
            },
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  // Cover art.
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _state.artUri != null && _state.artUri!.isNotEmpty
                        ? Image.network(
                            _state.artUri!.toString(),
                            width: 60,
                            height: 60,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _coverPlaceholder(cs),
                          )
                        : _coverPlaceholder(cs),
                  ),
                  const SizedBox(width: 10),
                  // Title + artist.
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _state.title ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _state.artist ?? 'Unknown Artist',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Controls.
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.skip_previous, size: 20),
                        onPressed: () =>
                            _controller?.invokeMethod(MiniplayerChannel.skipToNext),
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        icon: Icon(
                          _state.isPlaying ? Icons.pause : Icons.play_arrow,
                          size: 24,
                        ),
                        onPressed: () =>
                            _controller?.invokeMethod(MiniplayerChannel.togglePlay),
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_next, size: 20),
                        onPressed: () =>
                            _controller?.invokeMethod(MiniplayerChannel.skipToNext),
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => _controller
                            ?.invokeMethod(MiniplayerChannel.closeWindow),
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        color: cs.onSurface.withValues(alpha: 0.5),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _coverPlaceholder(ColorScheme cs) {
    return Container(
      width: 60,
      height: 60,
      color: cs.surfaceContainerHigh,
      child: const Icon(Icons.music_note, size: 32),
    );
  }
}
