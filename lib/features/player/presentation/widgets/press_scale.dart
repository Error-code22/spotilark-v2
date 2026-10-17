import 'package:flutter/material.dart';

/// Button press feedback: scale to 0.80 over 150 ms on touch, spring back on
/// release — the `press_anim` ViewTransition from Lark's player scene
/// (Screen-Spec §5.1: "scale 0.80 press-down, 150 ms, all transport buttons").
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.scaleDown = 0.80,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Target scale while pressed (Lark: 0.80).
  final double scaleDown;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    reverseDuration: const Duration(milliseconds: 150),
    // 0 = resting (scale 1.0), 1 = fully pressed (scaleDown). Starting at 1
    // would render every button shrunken at rest.
    value: 0,
  );

  // Ease-out going down, gentle spring-ish ease back up.
  late final Animation<double> _a = Tween<double>(begin: 1, end: widget.scaleDown)
      .animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _c.animateTo(1, curve: Curves.easeOut),
      onTapUp: (_) => _c.animateTo(0, curve: Curves.easeOut),
      onTapCancel: () => _c.animateTo(0, curve: Curves.easeOut),
      onTap: widget.onTap,
      child: ScaleTransition(scale: _a, child: widget.child),
    );
  }
}
