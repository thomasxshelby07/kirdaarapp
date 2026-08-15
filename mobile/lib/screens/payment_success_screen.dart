import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/coin_icon.dart';
import '../widgets/gradient_button.dart';

class _SparkleSpec {
  final double angleDeg;
  final double distance;
  final double size;
  const _SparkleSpec(this.angleDeg, this.distance, this.size);
}

const List<_SparkleSpec> _sparkles = [
  _SparkleSpec(0, 78, 4),
  _SparkleSpec(36, 62, 3),
  _SparkleSpec(72, 82, 3.5),
  _SparkleSpec(108, 60, 3),
  _SparkleSpec(144, 80, 4),
  _SparkleSpec(180, 64, 3),
  _SparkleSpec(216, 84, 3.5),
  _SparkleSpec(252, 60, 3),
  _SparkleSpec(288, 78, 4),
  _SparkleSpec(324, 62, 3),
];

/// Shown after a Razorpay payment has already been verified server-side and
/// coins have already been credited. Rendered as a premium bottom sheet modal.
class PaymentSuccessBottomSheet extends StatefulWidget {
  final double amountPaid;
  final int coinsAdded;
  final int newBalance;

  const PaymentSuccessBottomSheet({
    super.key,
    required this.amountPaid,
    required this.coinsAdded,
    required this.newBalance,
  });

  @override
  State<PaymentSuccessBottomSheet> createState() => _PaymentSuccessBottomSheetState();
}

class _PaymentSuccessBottomSheetState extends State<PaymentSuccessBottomSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _checkScale;
  late final Animation<double> _ringScale;

  @override
  void initState() {
    super.initState();
    // A slightly longer duration allows the staggered animations to play out fluidly.
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

    _checkScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.15).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 65),
      TweenSequenceItem(tween: Tween(begin: 1.15, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
    ]).animate(CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.45, curve: Curves.linear)));

    _ringScale = Tween<double>(begin: 0.6, end: 1.6).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.05, 0.55, curve: Curves.easeOut)),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _controller.forward());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildStaggeredItem({
    required Widget child,
    required double start,
    required double end,
  }) {
    final fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Interval(start, end, curve: Curves.easeOut),
      ),
    );
    final slide = Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Interval(start, end, curve: Curves.easeOutCubic),
      ),
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: slide,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(28),
          topRight: Radius.circular(28),
        ),
        border: Border(
          top: BorderSide(color: Colors.white10, width: 1),
        ),
      ),
      padding: EdgeInsets.fromLTRB(24, 16, 24, MediaQuery.of(context).padding.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top handle bar for bottom sheet
          Container(
            width: 44,
            height: 4,
            margin: const EdgeInsets.only(bottom: 24),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // ── Success checkmark, with a soft expanding glow ring ──────
          SizedBox(
            width: 140,
            height: 140,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final burstT = Interval(0.1, 0.6, curve: Curves.easeOut).transform(_controller.value.clamp(0.0, 1.0));
                final fadeT = Interval(0.4, 0.85, curve: Curves.easeIn).transform(_controller.value.clamp(0.0, 1.0));
                final sparkleOpacity = (1.0 - fadeT).clamp(0.0, 1.0) * (burstT > 0 ? 1.0 : 0.0);

                return Stack(
                  alignment: Alignment.center,
                  children: [
                    for (final spec in _sparkles)
                      if (burstT > 0)
                        Transform.translate(
                          offset: Offset(
                            math.cos(spec.angleDeg * math.pi / 180) * spec.distance * burstT,
                            math.sin(spec.angleDeg * math.pi / 180) * spec.distance * burstT,
                          ),
                          child: Opacity(
                            opacity: sparkleOpacity,
                            child: Container(
                              width: spec.size,
                              height: spec.size,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.primary,
                                boxShadow: [
                                  BoxShadow(color: AppTheme.primary.withOpacity(0.7), blurRadius: 4, spreadRadius: 0.5),
                                ],
                              ),
                            ),
                          ),
                        ),
                    Transform.scale(
                      scale: _ringScale.value,
                      child: Opacity(
                        opacity: (1.0 - _ringScale.value / 1.6).clamp(0.0, 1.0) * 0.4,
                        child: Container(
                          width: 140,
                          height: 140,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [AppTheme.success.withOpacity(0.35), AppTheme.success.withOpacity(0.0)],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Transform.scale(
                      scale: _checkScale.value,
                      child: Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.success.withOpacity(0.12),
                          border: Border.all(color: AppTheme.success, width: 2),
                          boxShadow: [
                            BoxShadow(color: AppTheme.success.withOpacity(0.25), blurRadius: 20, spreadRadius: 1),
                          ],
                        ),
                        child: const Icon(Icons.check_rounded, color: AppTheme.success, size: 44),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 20),

          // Title & Subtitle (Staggered)
          _buildStaggeredItem(
            start: 0.25,
            end: 0.65,
            child: Column(
              children: [
                const Text(
                  'Payment Successful',
                  style: TextStyle(color: AppTheme.textHigh, fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Your coins have been added to your wallet',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted.withOpacity(0.85), fontSize: 13),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Hero Coins Added Card (Staggered)
          _buildStaggeredItem(
            start: 0.40,
            end: 0.80,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withOpacity(0.04),
                    Colors.white.withOpacity(0.01),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: AppTheme.primary.withOpacity(0.18)),
              ),
              child: Column(
                children: [
                  const GlowCoin(size: 40),
                  const SizedBox(height: 8),
                  ShaderMask(
                    shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                    child: Text(
                      '+${widget.coinsAdded}',
                      style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900, height: 1.0),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('COINS ADDED', style: TextStyle(color: AppTheme.textMuted.withOpacity(0.7), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Receipt details card (Staggered)
          _buildStaggeredItem(
            start: 0.55,
            end: 0.90,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.01),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withOpacity(0.06)),
              ),
              child: Column(
                children: [
                  _receiptRow('Amount Paid', '₹${widget.amountPaid.toStringAsFixed(0)}'),
                  Divider(color: Colors.white.withOpacity(0.05), height: 1),
                  _receiptRow('New Balance', '${widget.newBalance} coins', highlight: true),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Done Button (Staggered)
          _buildStaggeredItem(
            start: 0.70,
            end: 1.0,
            child: GradientButton(
              text: 'Done',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _receiptRow(String label, String value, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: AppTheme.textMuted.withOpacity(0.85), fontSize: 13)),
          Text(
            value,
            style: TextStyle(
              color: highlight ? AppTheme.primary : AppTheme.textHigh,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
