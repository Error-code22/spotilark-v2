content = open('lib/features/player/presentation/player_shell.dart').read()
old = '''                ),
                
                // ── the shared morph elements (cover/title/artist) ─────────'''
new = '''                ],

              // ── the shared morph elements (cover/title/artist) ─────────'''
content = content.replace(old, new)
open('lib/features/player/presentation/player_shell.dart', 'w').write(content)
print('Done')
