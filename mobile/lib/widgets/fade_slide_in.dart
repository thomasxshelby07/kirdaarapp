import 'package:flutter/material.dart';

/// A short fade + upward-slide entrance for a section of a page —
/// deliberately tiny (12px travel, 260ms) so a screen full of these still
/// feels fast, not like everything is queued up waiting to animate in.
/// `delay` lets a caller stagger several of these (balance card, then
/// offers, then packs) so the page reveals top-to-bottom instead of
/// everything popping in at once — the "smooth, premium, next-level"
/// texture the Wallet redesign asked for, at negligible runtime cost since
/// it's just an AnimationController per section, not a physics simulation.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final Duration delay;

  const FadeSlideIn({super.key, required this.child, this.delay = Duration.zero});

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
  late final Animation<Offset> _offset = Tween<Offset>(begin: const Offset(0, 0.03), end: Offset.zero)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _offset, child: widget.child),
    );
  }
}
