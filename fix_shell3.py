content = open('lib/features/player/presentation/player_shell.dart').read()
content = content.replace('if (mediaItem != null) [', 'if (mediaItem != null) ...[')
open('lib/features/player/presentation/player_shell.dart', 'w').write(content)
print('Done')
