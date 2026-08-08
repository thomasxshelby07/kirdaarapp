import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Shared win/loss reveal pieces for both Challenge result screens
/// (challenge_mode_result_screen.dart and the legacy challenge_result_screen
/// .dart) — built once here instead of duplicated in each, so the two
/// experiences never drift apart. Deliberately restrained: one badge
/// pop-in, one single-pulse ring on a win (never looping), a small
/// side-to-side shake on a loss, and a count-up score. No confetti, no
/// particle systems, no repeating glow — "premium and satisfying, not
/// flashy" per the brief, and cheap enough (a couple of AnimationControllers)
/// to stay smooth on low-end devices.
class ResultBadge extends StatefulWidget {
  final bool didWin;
  final Color accent;
  final IconData icon;
  final double size;

  const ResultBadge({
    super.key,
    required this.didWin,
    required this.accent,
    required this.icon,
    this.size = 44,
  });

  @override
  State<ResultBadge> createState() => _ResultBadgeState();
}

class _ResultBadgeState extends State<ResultBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  // Badge itself — fades and scales in with a small, deliberate overshoot.
  late final Animation<double> _badgeScale =
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.65, curve: Curves.easeOutBack));
  late final Animation<double> _badgeOpacity =
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.4, curve: Curves.easeOut));

  // Win only — a single ring expands out from the badge and fades, once.
  late final Animation<double> _ringScale =
      CurvedAnimation(parent: _controller, curve: const Interval(0.15, 0.85, curve: Curves.easeOut));
  late final Animation<double> _ringOpacity =
      CurvedAnimation(parent: _controller, curve: const Interval(0.15, 0.75, curve: Curves.easeOut));

  // Loss only — a brief, small shake, settled by ~60% of the timeline.
  late final Animation<double> _shake =
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.6, curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final shakeOffset = widget.didWin
            ? 0.0
            : math.sin(_shake.value * math.pi * 5) * (1 - _shake.value) * 6;

        return SizedBox(
          width: widget.size * 2.6,
          height: widget.size * 2.6,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.didWin)
                Opacity(
                  opacity: (1 - _ringOpacity.value).clamp(0.0, 1.0) * 0.55,
                  child: Transform.scale(
                    scale: 0.7 + (_ringScale.value * 0.9),
                    child: Container(
                      width: widget.size * 2.2,
                      height: widget.size * 2.2,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: widget.accent.withOpacity(0.6), width: 1.5),
                      ),
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(shakeOffset, 0),
                child: Opacity(
                  opacity: _badgeOpacity.value,
                  child: Transform.scale(
                    scale: _badgeScale.value,
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.accent.withOpacity(0.12),
                        border: Border.all(color: widget.accent.withOpacity(0.4), width: 1.5),
                      ),
                      child: Icon(widget.icon, color: widget.accent, size: widget.size),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Counts up from 0 to [value] once, in step with the rest of the reveal —
/// a small, cheap touch (just a TweenAnimationBuilder, no controller of its
/// own) that makes the final score feel earned rather than just printed.
class AnimatedScoreCount extends StatelessWidget {
  final int value;
  final TextStyle style;
  final Duration delay;

  const AnimatedScoreCount({
    super.key,
    required this.value,
    required this.style,
    this.delay = const Duration(milliseconds: 250),
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: Future.delayed(delay),
      builder: (context, snapshot) {
        final started = snapshot.connectionState == ConnectionState.done;
        return TweenAnimationBuilder<int>(
          tween: IntTween(begin: 0, end: started ? value : 0),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Text('$v', style: style),
        );
      },
    );
  }
}
