import 'package:flutter/material.dart';

/// Wraps any tappable widget with a small, fast scale-down-on-press
/// micro-interaction — the single most reusable "this app feels alive"
/// touch across Wallet, cards, and buttons. Deliberately subtle (0.96, not
/// a dramatic squash) and fast (100ms) so it reads as tactile feedback, not
/// a distracting bounce, matching the "smooth, fast, subtle, premium,
/// performance-friendly, avoid excessive effects" brief. Uses AnimationController
/// directly rather than a package so there's no new pubspec dependency.
class PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  const PressableScale({
    super.key,
    required this.child,
    required this.onTap,
    this.pressedScale = 0.96,
  });

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 100),
    lowerBound: 0.0,
    upperBound: 1.0,
    value: 0.0,
  );
  late final Animation<double> _scale = Tween<double>(begin: 1.0, end: widget.pressedScale)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap == null ? null : (_) => _controller.forward(),
      onTapUp: widget.onTap == null ? null : (_) => _controller.reverse(),
      onTapCancel: widget.onTap == null ? null : () => _controller.reverse(),
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, child) => Transform.scale(scale: _scale.value, child: child),
        child: widget.child,
      ),
    );
  }
}
