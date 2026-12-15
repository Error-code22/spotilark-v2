import 'package:flutter/material.dart';

/// Wraps a panel so Escape dismisses it via [onDismiss].
///
/// Panels are shown through the shell's overlay. `FocusableActionDetector`
/// would need the panel to hold focus, which is unreliable here (focus is
/// stolen by the button that opened the panel). Escape is instead handled at
/// the shell level ([player_shell.dart]), so this widget only documents the
/// intent and keeps the panel's focus node available if needed later.
class DismissOnEscape extends StatelessWidget {
  const DismissOnEscape({
    super.key,
    required this.onDismiss,
    required this.child,
  });

  final VoidCallback onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
