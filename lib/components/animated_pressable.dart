import 'package:flutter/material.dart';

/// AnimatedPressable provides subtle scale on hover (web/desktop)
/// and press without splash effects. Use it to wrap tappable cards.
class AnimatedPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final Duration duration;
  final double hoverScale;
  final double pressScale;

  const AnimatedPressable({
    super.key,
    required this.child,
    required this.onTap,
    this.duration = const Duration(milliseconds: 140),
    this.hoverScale = 1.02,
    this.pressScale = 0.98,
  });

  @override
  State<AnimatedPressable> createState() => _AnimatedPressableState();
}

class _AnimatedPressableState extends State<AnimatedPressable> {
  bool _hovering = false;
  bool _pressing = false;

  double get _scale => _pressing ? widget.pressScale : (_hovering ? widget.hoverScale : 1.0);

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressing = true),
        onTapCancel: () => setState(() => _pressing = false),
        onTapUp: (_) => setState(() => _pressing = false),
        onTap: widget.onTap,
        // Defer hit testing to children so embedded buttons (e.g., favorite heart)
        // can win the gesture arena and handle their own taps without triggering
        // the parent card onTap.
        behavior: HitTestBehavior.deferToChild,
        child: AnimatedScale(
          scale: _scale,
          duration: widget.duration,
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}
