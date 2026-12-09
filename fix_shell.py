content = open('lib/features/player/presentation/player_shell.dart').read()
# Replace the spread [...] with regular [...]
content = content.replace('if (mediaItem != null) ...[', 'if (mediaItem != null) [')
# Close the spread after background and add minibar
old = '''                ),
                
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
new = '''                ),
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
content = content.replace(old, new)
open('lib/features/player/presentation/player_shell.dart', 'w').write(content)
print('Done')
