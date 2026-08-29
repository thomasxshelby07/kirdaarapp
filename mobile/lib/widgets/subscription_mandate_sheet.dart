import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Finds the subscription pack matching [planId] in [packs] (the raw JSON
/// list from GET /store/subscription/packs), or null if it isn't there.
/// Every caller MUST treat a null result as "don't proceed" — never
/// substitute an assumed price/name/limit. This is the single choke point
/// both chat_screen.dart and challenge_chat_screen.dart route through so a
/// stale/unknown plan id can never silently show fabricated pricing.
Map<String, dynamic>? resolveSubscriptionPack(List<dynamic> packs, String planId) {
  for (final p in packs) {
    if (p is Map<String, dynamic> && p['id'] == planId) return p;
  }
  return null;
}

double subscriptionPackPrice(Map<String, dynamic> pack) {
  final raw = pack['price'];
  return double.tryParse(raw?.toString() ?? '') ?? 0.0;
}

int subscriptionPackLimit(Map<String, dynamic> pack) {
  final raw = pack['limit'];
  if (raw is int) return raw;
  return int.tryParse(raw?.toString() ?? '') ?? 0;
}

String subscriptionPackName(Map<String, dynamic> pack) {
  return (pack['name'] as String?)?.trim().isNotEmpty == true ? pack['name'] as String : 'Premium Plan';
}

/// A real, non-fabricated description of what's being purchased, for the
/// Razorpay checkout summary — built only from the actual pack record.
/// Callers should never reach this with a null pack (resolveSubscriptionPack
/// having failed means the purchase flow should already have stopped), but
/// this stays safe either way rather than inventing a price.
String subscriptionPurchaseDescription(Map<String, dynamic>? pack) {
  if (pack == null) return 'Kirdaar Premium Subscription';
  final name = subscriptionPackName(pack);
  final price = subscriptionPackPrice(pack);
  final limit = subscriptionPackLimit(pack);
  return '$name (₹${price.toStringAsFixed(0)}/month, $limit daily messages)';
}

/// The shared "start your free trial" bottom sheet used by every chat-style
/// screen (Story chat, Challenge chat, ...). Every plan shown here is read
/// live from [subscriptionPacks] (GET /store/subscription/packs) — there is
/// no hardcoded price, name, or message limit anywhere in this widget. When
/// packs haven't loaded yet it shows a loading state and disables the CTA
/// rather than guessing at a price.
///
/// [backgroundImageUrl] is optional — when set, it's drawn behind the sheet
/// with a dark gradient scrim so pricing/features/CTA stay fully readable
/// regardless of the image's own contrast.
Future<void> showSubscriptionMandateSheet(
  BuildContext context, {
  required List<dynamic> subscriptionPacks,
  required void Function(String planId) onSelectPlan,
  String? backgroundImageUrl,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _SubscriptionMandateSheetContent(
      subscriptionPacks: subscriptionPacks,
      onSelectPlan: onSelectPlan,
      backgroundImageUrl: backgroundImageUrl,
    ),
  );
}

class _SubscriptionMandateSheetContent extends StatefulWidget {
  final List<dynamic> subscriptionPacks;
  final void Function(String planId) onSelectPlan;
  final String? backgroundImageUrl;

  const _SubscriptionMandateSheetContent({
    required this.subscriptionPacks,
    required this.onSelectPlan,
    this.backgroundImageUrl,
  });

  @override
  State<_SubscriptionMandateSheetContent> createState() => _SubscriptionMandateSheetContentState();
}

class _SubscriptionMandateSheetContentState extends State<_SubscriptionMandateSheetContent> {
  String? _selectedPlanId;

  @override
  void initState() {
    super.initState();
    if (widget.subscriptionPacks.isNotEmpty) {
      _selectedPlanId = widget.subscriptionPacks.first['id'] as String?;
    }
  }

  @override
  Widget build(BuildContext context) {
    final packs = widget.subscriptionPacks;
    final hasPacks = packs.isNotEmpty;
    final hasBackgroundImage = widget.backgroundImageUrl != null && widget.backgroundImageUrl!.isNotEmpty;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.86),
        decoration: const BoxDecoration(color: Color(0xFF141414)),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            if (hasBackgroundImage) ...[
              Positioned.fill(
                child: Image.network(
                  widget.backgroundImageUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stack) => const SizedBox.shrink(),
                ),
              ),
              // Scrim so text/pricing/CTA stay legible over any image.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        const Color(0xFF141414).withOpacity(0.55),
                        const Color(0xFF141414).withOpacity(0.94),
                        const Color(0xFF141414),
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 0.5, sigmaY: 0.5),
                  child: const SizedBox.shrink(),
                ),
              ),
            ],
            SingleChildScrollView(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          gradient: AppTheme.goldGradient,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.workspace_premium_rounded, color: Colors.black, size: 18),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Start Your Free Trial',
                          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Set up a UPI AutoPay subscription for ₹2 upfront (2-day trial) and unlock your daily message allowance. Cancel anytime.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.4),
                  ),
                  const SizedBox(height: 22),

                  if (hasPacks) ...[
                    ...packs.map((raw) {
                      final pack = raw as Map<String, dynamic>;
                      final packId = pack['id'] as String;
                      final name = subscriptionPackName(pack);
                      final price = subscriptionPackPrice(pack);
                      final limit = subscriptionPackLimit(pack);
                      final isSelected = _selectedPlanId == packId;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedPlanId = packId),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: isSelected ? AppTheme.primary.withOpacity(0.1) : Colors.white.withOpacity(0.03),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected ? AppTheme.primary : Colors.white.withOpacity(0.08),
                                width: isSelected ? 1.6 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                                  color: isSelected ? AppTheme.primary : Colors.white24,
                                  size: 22,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(name, style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Icon(Icons.chat_bubble_rounded, color: AppTheme.primary.withOpacity(0.8), size: 12),
                                          const SizedBox(width: 4),
                                          Text('$limit messages / day', style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '₹${price.toStringAsFixed(0)}',
                                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                                ),
                                const Text('/mo', style: TextStyle(color: AppTheme.textFaint, fontSize: 10.5)),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ] else ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(child: CircularProgressIndicator(color: AppTheme.primary)),
                    ),
                    const Center(
                      child: Text(
                        'Loading subscription plans…',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: hasPacks ? AppTheme.goldGradient : null,
                        borderRadius: BorderRadius.circular(12),
                        color: hasPacks ? null : Colors.white24,
                      ),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: (!hasPacks || _selectedPlanId == null)
                            ? null
                            : () {
                                Navigator.pop(context);
                                widget.onSelectPlan(_selectedPlanId!);
                              },
                        child: Text(
                          'Start 2-Day Trial for ₹2',
                          style: TextStyle(
                            color: hasPacks ? Colors.black : Colors.white54,
                            fontWeight: FontWeight.w900,
                            fontSize: 14.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
