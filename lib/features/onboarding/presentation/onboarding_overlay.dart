import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/onboarding_providers.dart';

/// Multi-card first-run guide. It sits above the library route, not in the
/// router, so it can appear after the asynchronous "seen" flag is restored
/// without changing deep links or the back stack.
class OnboardingOverlay extends ConsumerStatefulWidget {
  const OnboardingOverlay({super.key});

  @override
  ConsumerState<OnboardingOverlay> createState() => _OnboardingOverlayState();
}

class _OnboardingOverlayState extends ConsumerState<OnboardingOverlay> {
  final _pages = PageController();
  int _index = 0;

  static const _cards = [
    (
      icon: Icons.library_music_outlined,
      title: 'Your music is already here',
      body:
          'Spotilark scans the songs and videos on this device. '
          'No account, no upload, no waiting for a network.',
    ),
    (
      icon: Icons.touch_app_outlined,
      title: 'One swipe to the player',
      body:
          'Swipe up on the mini player for artwork, lyrics, the queue and '
          'the equalizer. Swipe down or press back to return to your library.',
    ),
    (
      icon: Icons.tune,
      title: 'Make it sound like yours',
      body:
          'Pick an accent, add a player wallpaper, change the font size and '
          'shape the sound with the real Android equalizer.',
    ),
    (
      icon: Icons.public,
      title: 'Stream it or save it',
      body:
          'Search YouTube and stream songs or videos right away, or download '
          'them for offline listening. Playlist imports from Spotify, YouTube '
          'and CSV or JSON exports are built in.',
    ),
    (
      icon: Icons.lyrics_outlined,
      title: 'Lyrics that keep up',
      body:
          'Synced lyrics scroll with the track and tap-to-seek jumps straight '
          'to a line. Fetch missing lyrics online or fine-tune the timing in '
          'the built-in editor.',
    ),
    (
      icon: Icons.videocam_outlined,
      title: 'Videos, fully loaded',
      body:
          'Open local videos in portrait or landscape, switch to '
          'picture-in-picture, change speed, lock the controls and double-tap '
          'to skip 10 seconds.',
    ),
    (
      icon: Icons.devices_outlined,
      title: 'Phone and PC, together',
      body:
          'Pair Spotilark Connect to browse and play your PC library from your '
          'phone, cast a phone track to the PC, or start a live room and '
          'listen with friends.',
    ),
    (
      icon: Icons.shield_outlined,
      title: 'Yours, backed up',
      body:
          'No account is required and your library stays on your devices. Back '
          'up and restore your data, hide songs behind a Vault PIN, edit tags '
          'and set ringtones.',
    ),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await ref.read(onboardingSeenProvider.notifier).complete();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final last = _index == _cards.length - 1;

    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: _finish, child: const Text('Skip')),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: _cards.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) {
                  final card = _cards[i];
                  // Portrait centers the card; a short landscape viewport
                  // scrolls instead of overflowing above the fixed pager.
                  return LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(32, 24, 32, 16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight > 40
                              ? constraints.maxHeight - 40
                              : 0,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 132,
                              height: 132,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(36),
                              ),
                              child: Icon(card.icon, size: 64, color: accent),
                            ),
                            const SizedBox(height: 36),
                            Text(
                              card.title,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              card.body,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                height: 1.45,
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.68,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _cards.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: i == _index ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _index
                          ? accent
                          : theme.colorScheme.onSurface.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: last
                      ? _finish
                      : () => _pages.nextPage(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                        ),
                  child: Text(last ? 'Start listening' : 'Next'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
