content = open('lib/features/player/presentation/player_shell.dart').read()

# Step 1: Close the spread after the background IgnorePointer (line 475 area)
# Find the pattern: background IgnorePointer close, then blank line, then minibar comment
old1 = '''                ),

                // ── minibar strip: background + right-side button cluster ──
                // Inert once expanded so its (invisible) buttons can't be
                // ghost-tapped under the full player.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: PlayerShell.miniBarHeight + bottomInset,
                  child: IgnorePointer(
                    ignoring: t >= 0.5,
                    child: Opacity(
                      opacity: (1 - 2 * t).clamp(0.0, 1.0),
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        // Tap empty strip area → expand (Lark top_click_mask).
                        // Taps on the child buttons are claimed by them first.
                        onTap: () => _setExpanded(true),
                        onVerticalDragUpdate: _onDragUpdate,
                        onVerticalDragEnd: _onDragEnd,
                        child: Container(
                          padding: EdgeInsets.only(bottom: bottomInset),
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainer,
                            // Lark's collapsed bar is a rounded sheet flush
                            // with the bottom edge — only the top corners are
                            // visible (device screenshot, session 26).
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(16),
                            ),
                            border: Border(
                              top: BorderSide(
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.08,
                                ),
                              ),
                            ),
                          ),
                        ),
                        child: MiniPlayer(),
                      ),
                    ),
                  ),
                ),
              ),'''

new1 = '''                ),
              ],

              // ── minibar strip: background + pill-shaped player ──
              // ALWAYS visible — shows skeleton shimmer when no track is
              // loaded, real cover + controls when playing.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: PlayerShell.miniBarHeight + bottomInset,
                child: IgnorePointer(
                  ignoring: t >= 0.5,
                  child: Opacity(
                    opacity: (1 - 2 * t).clamp(0.0, 1.0),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      // Tap empty strip area → expand (Lark top_click_mask).
                      // Taps on the child buttons are claimed by them first.
                      onTap: () => _setExpanded(true),
                      onVerticalDragUpdate: _onDragUpdate,
                      onVerticalDragEnd: _onDragEnd,
                      child: Container(
                        padding: EdgeInsets.only(bottom: bottomInset),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainer,
                          // Lark's collapsed bar is a rounded sheet flush
                          // with the bottom edge — only the top corners are
                          // visible (device screenshot, session 26).
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(16),
                          ),
                          border: Border(
                            top: BorderSide(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.08,
                              ),
                            ),
                          ),
                        ),
                        child: MiniPlayer(),
                      ),
                    ),
                  ),
                ),
              ),'''

if old1 not in content:
    print("ERROR: Could not find old1 pattern!")
    print("Looking for minibar Positioned block...")
else:
    content = content.replace(old1, new1, 1)
    print("Replaced minibar block")

# Step 2: Remove the orphaned closing parens after the morph layer
# The morph layer section currently ends with:
#                   ),
                  ),
                ),
                // ── full-player controls (late chrome, fades in 0.35→0.75) ─
old2 = '''                    ),
                  ),
                ),

                // ── full-player controls (late chrome, fades in 0.35→0.75) ─'''
new2 = '''                  ),
                ],

                // ── full-player controls (late chrome, fades in 0.35→0.75) ─'''

if old2 not in content:
    print("ERROR: Could not find old2 pattern!")
else:
    content = content.replace(old2, new2, 1)
    print("Replaced morph layer closing")

open('lib/features/player/presentation/player_shell.dart', 'w').write(content)
print('Done')
