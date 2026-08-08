import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import 'coin_icon.dart';

/// Checks daily-bonus eligibility and, if the player has one waiting, shows
/// the claim popup — returning true if it did, so a caller sequencing
/// multiple "on app open" popups (see catalog_screen.dart) knows whether
/// this one already claimed the moment and can skip showing another one
/// right on top of it. Otherwise fire-and-forget: silently does nothing on
/// any failure (no eligibility, not logged in, network hiccup) rather than
/// surfacing an error for what's meant to be a small, low-stakes delight on
/// app open, not a load-bearing flow.
Future<bool> checkAndShowDailyBonus(BuildContext context) async {
  final authProvider = Provider.of<AuthProvider>(context, listen: false);
  final token = authProvider.accessToken;
  if (token == null) return false;

  try {
    final status = await ApiService.getDailyBonusStatus(token);
    if (status['eligible'] != true || !context.mounted) return false;

    await showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.7),
      builder: (_) => DailyBonusDialog(coins: status['coins'] ?? 10),
    );
    return true;
  } catch (_) {
    // Silent — see header comment.
    return false;
  }
}

class DailyBonusDialog extends StatefulWidget {
  final int coins;
  const DailyBonusDialog({super.key, required this.coins});

  @override
  State<DailyBonusDialog> createState() => _DailyBonusDialogState();
}

class _DailyBonusDialogState extends State<DailyBonusDialog> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  bool _claiming = false;
  bool _claimed = false;

  @override
  void initState() {
    super.initState();
    // Quick, premium pop-in — not a bouncy/cartoonish overshoot, just a
    // clean scale+fade so the coin reward feels satisfying without
    // reaching for excessive glow or motion the request explicitly asked
    // to avoid.
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
    _scale = CurvedAnimation(parent: _controller, curve: Curves.easeOutBack);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    if (_claiming || _claimed) return;
    setState(() => _claiming = true);

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = await authProvider.getValidAccessToken();
    if (token == null || !mounted) return;

    try {
      final result = await ApiService.claimDailyBonus(token);
      final newBalance = result['coinBalance'];
      if (newBalance != null) authProvider.updateUserCoins(newBalance);
      if (!mounted) return;
      setState(() {
        _claiming = false;
        _claimed = true;
      });
      await Future.delayed(const Duration(milliseconds: 650));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _claiming = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not claim right now. Try again later.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: FadeTransition(
        opacity: _controller,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 32),
          child: Container(
            padding: const EdgeInsets.fromLTRB(28, 32, 28, 24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1B1B1B), Color(0xFF0C0C0C)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppTheme.primary.withOpacity(0.35)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GlowCoin(size: 72),
                const SizedBox(height: 18),
                const Text('Daily Bonus', style: TextStyle(color: AppTheme.textHigh, fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                ShaderMask(
                  shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                  child: Text('+${widget.coins} Coins', style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Come back every day for a free top-up.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _claimed ? AppTheme.success : AppTheme.primary,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      elevation: 0,
                    ),
                    onPressed: _claimed ? null : _claim,
                    child: _claiming
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                        : Text(
                            _claimed ? 'Claimed ✓' : 'Claim',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
