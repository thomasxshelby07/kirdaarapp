import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/coin_icon.dart';
import '../widgets/gradient_button.dart';

/// Shown after a Razorpay payment has already been verified server-side and
/// coins have already been credited (see coin_store_screen.dart's
/// _handlePaymentSuccess) — this screen never does any crediting itself, it
/// only DISPLAYS what already genuinely happened. All three numbers it shows
/// (amount paid, coins added, new balance) are passed in from the verified
/// backend response, never recomputed or guessed client-side.
class PaymentSuccessScreen extends StatefulWidget {
  final double amountPaid;
  final int coinsAdded;
  final int newBalance;

  const PaymentSuccessScreen({
    super.key,
    required this.amountPaid,
    required this.coinsAdded,
    required this.newBalance,
  });

  @override
  State<PaymentSuccessScreen> createState() => _PaymentSuccessScreenState();
}

class _PaymentSuccessScreenState extends State<PaymentSuccessScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _checkScale;
  late final Animation<double> _ringScale;
  late final Animation<double> _contentFade;
  late final Animation<Offset> _contentSlide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

    // Checkmark pops in with a slight overshoot ("back out") — reads as a
    // satisfying, deliberate confirmation rather than a flat fade-in.
    _checkScale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.15).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 65),
      TweenSequenceItem(tween: Tween(begin: 1.15, end: 1.0).chain(CurveTween(curve: Curves.easeOut)), weight: 35),
    ]).animate(CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.55, curve: Curves.linear)));

    // The glow ring behind the check expands and fades outward — a single
    // soft "pulse" rather than a looping effect, so it settles into a clean
    // static state instead of drawing attention away from the numbers below.
    _ringScale = Tween<double>(begin: 0.6, end: 1.6).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.05, 0.65, curve: Curves.easeOut)),
    );

    _contentFade = CurvedAnimation(parent: _controller, curve: const Interval(0.45, 1.0, curve: Curves.easeOut));
    _contentSlide = Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(
      CurvedAnimation(parent: _controller, curve: const Interval(0.45, 1.0, curve: Curves.easeOutCubic)),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _controller.forward());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            children: [
              const Spacer(flex: 2),

              // ── Success checkmark, with a soft expanding glow ring ──────
              SizedBox(
                width: 140,
                height: 140,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.scale(
                          scale: _ringScale.value,
                          child: Opacity(
                            opacity: (1.0 - _ringScale.value / 1.6).clamp(0.0, 1.0) * 0.5,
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
                            width: 92,
                            height: 92,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppTheme.success.withOpacity(0.14),
                              border: Border.all(color: AppTheme.success, width: 2),
                              boxShadow: [
                                BoxShadow(color: AppTheme.success.withOpacity(0.35), blurRadius: 24, spreadRadius: 2),
                              ],
                            ),
                            child: const Icon(Icons.check_rounded, color: AppTheme.success, size: 48),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),

              const SizedBox(height: 26),

              FadeTransition(
                opacity: _contentFade,
                child: SlideTransition(
                  position: _contentSlide,
                  child: Column(
                    children: [
                      const Text(
                        'Payment Successful',
                        style: TextStyle(color: AppTheme.textHigh, fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Your coins have been added to your wallet',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textMuted.withOpacity(0.85), fontSize: 13.5),
                      ),

                      const SizedBox(height: 28),

                      // ── Coins added — the hero number on this screen ─────
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 20),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF1B1B1B), Color(0xFF0C0C0C)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          border: Border.all(color: AppTheme.primary.withOpacity(0.3)),
                        ),
                        child: Column(
                          children: [
                            const GlowCoin(size: 46),
                            const SizedBox(height: 8),
                            ShaderMask(
                              shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                              child: Text(
                                '+${widget.coinsAdded}',
                                style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900, height: 1.0),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text('COINS ADDED', style: TextStyle(color: AppTheme.textMuted.withOpacity(0.8), fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // ── Amount paid + new balance — plain receipt-style rows ─
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white.withOpacity(0.07)),
                        ),
                        child: Column(
                          children: [
                            _receiptRow('Amount Paid', '₹${widget.amountPaid.toStringAsFixed(0)}'),
                            Divider(color: Colors.white.withOpacity(0.06), height: 1),
                            _receiptRow('Updated Wallet Balance', '${widget.newBalance} coins', highlight: true),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const Spacer(flex: 3),

              FadeTransition(
                opacity: _contentFade,
                child: GradientButton(
                  text: 'Done',
                  onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst || route.settings.name == '/wallet'),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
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
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
