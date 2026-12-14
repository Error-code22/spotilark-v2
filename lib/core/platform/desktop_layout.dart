import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// True on a desktop OS when the window is wide enough for the sidebar.
///
/// Mirrors the gate in `MainScreen`: desktop platforms get the sidebar and
/// lose the phone tab strip above the list.
bool isDesktopLayout(BuildContext context) {
  final desktop = defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;
  return desktop && MediaQuery.sizeOf(context).width >= 900;
}
