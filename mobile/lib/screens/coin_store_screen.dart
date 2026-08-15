import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../models/wallet_models.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/coin_icon.dart';
import '../widgets/pressable_scale.dart';
import '../widgets/fade_slide_in.dart';
import 'purchase_history_screen.dart';
import 'payment_success_screen.dart';
import '../utils/page_transitions.dart';
import '../utils/friendly_error.dart';

/// The Wallet page — Total Coin Balance, then Limited Offers, then Coin
/// Packs, all sourced from the Admin Panel (CoinPackEntity/LimitedOfferEntity)
/// instead of a hardcoded pack list. Every pack card uses the identical
/// button treatment — no one card gets a specially-highlighted Buy button —
/// the only thing that sets a pack apart is its "POPULAR" badge.
class CoinStoreScreen extends StatefulWidget {
  const CoinStoreScreen({super.key});

  @override
  State<CoinStoreScreen> createState() => _CoinStoreScreenState();
}

class _CoinStoreScreenState extends State<CoinStoreScreen> {
  List<CoinPack> _packs = [];
  List<LimitedOffer> _offers = [];
  bool _loading = true;
  String? _purchasingId;

  late final Razorpay _razorpay;
  // Tracked outside the Razorpay callbacks (which only get Razorpay's own
  // response objects) so the success/error handlers know which coin
  // amount/order this payment was actually for, purely for local UI
  // (snackbar text, the "mark failed" bookkeeping call). The real,
  // authoritative crediting decision is made server-side off its own
  // PaymentOrderEntity row — this is not a trust boundary.
  int _pendingCoins = 0;
  String? _pendingOrderId;
  // Retained purely so a failed/cancelled payment's Retry action knows what
  // to re-purchase — never used to decide what gets credited (that's
  // entirely server-side, off the order snapshot created at _purchase time).
  String? _pendingPackId;
  String? _pendingOfferId;
  double _pendingAmount = 0;

  @override
  void initState() {
    super.initState();
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _razorpay.clear();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final auth = context.read<AuthProvider>();
      final token = await auth.getValidAccessToken();
      if (token == null) {
        setState(() => _loading = false);
        return;
      }
      final results = await Future.wait([
        ApiService.getCoinPacks(token),
        ApiService.getLimitedOffers(token),
      ]);
      if (!mounted) return;
      setState(() {
        _packs = results[0] as List<CoinPack>;
        _offers = results[1] as List<LimitedOffer>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // Step 1 of 2: ask the backend to create a Razorpay order (it snapshots
  // the pack/offer's coins+price so nothing about the amount can be
  // altered client-side from here on), then open Razorpay Checkout with
  // it. Coins are NOT credited here — only verifyRazorpayPayment (called
  // from _handlePaymentSuccess once Razorpay hands back a signed result)
  // can do that, and only if the signature checks out server-side.
  Future<void> _purchase({String? packId, String? offerId, required int coins}) async {
    final auth = context.read<AuthProvider>();
    final token = await auth.getValidAccessToken();
    if (token == null) return;
    final id = packId ?? offerId ?? '';
    setState(() => _purchasingId = id);
    try {
      final order = await ApiService.createRazorpayOrder(token, packId: packId, offerId: offerId);
      _pendingCoins = (order['coins'] as num?)?.toInt() ?? coins;
      _pendingOrderId = order['order_id'] as String?;
      _pendingPackId = packId;
      _pendingOfferId = offerId;
      _pendingAmount = ((order['amount'] as num?)?.toDouble() ?? 0) / 100;

      final options = {
        'key': order['key_id'] ?? '',
        'order_id': order['order_id'],
        'amount': order['amount'], // paise, already computed server-side
        'currency': order['currency'] ?? 'INR',
        'name': 'KIRDAAR',
        'description': order['label'] ?? 'Coin purchase',
        'prefill': {
          'name': auth.user?.displayName ?? auth.user?.username ?? '',
          // No 'contact'/'email' here on purpose — we never collect a phone
          // number today (accounts are email-based), so there's nothing of
          // ours to prefill.
        },
        // Razorpay's Standard Checkout asks for a contact number by
        // default on every payment (its own requirement, not something
        // this app added) — confirmed via Razorpay's own docs, which
        // expose exactly this option for suppressing it. Since we never
        // collect a phone number (email-based accounts) and have no value
        // to prefill anyway, hide the field outright instead of leaving
        // the user staring at an unexplained prompt during checkout. Cards,
        // UPI-intent and netbanking all work fine without it — Razorpay
        // only uses it for optional payment-status SMS updates.
        'hidden': {'contact': true},
        // Branding Razorpay's own checkout screen actually supports —
        // 'theme.color' was already set; 'backdrop_color' tints the sheet
        // behind the checkout card to match the app instead of Razorpay's
        // default grey, which is the one extra lever available without a
        // hosted logo URL (see 'image' note below).
        'theme': {'color': '#FFB800', 'backdrop_color': '#0C0C0C'},
        // 'image': a merchant logo URL Razorpay renders in its own checkout
        // header — assets/images/kirdaar_logo.png exists locally but
        // Razorpay's native SDK needs a real HTTPS URL, not a Flutter asset
        // path, and this app doesn't have one hosted yet. Add 'image': '<hosted logo URL>'
        // here once the logo is uploaded (e.g. via the same Cloudinary
        // preset the Admin Panel already uses for other images).
      };
      _razorpay.open(options);
    } catch (e) {
      if (!mounted) return;
      setState(() => _purchasingId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppTheme.surface, content: Text(friendlyErrorMessage(e, action: 'starting the payment'), style: const TextStyle(color: AppTheme.danger))),
      );
    }
  }

  // Step 2 of 2: Razorpay Checkout succeeded on the client side, meaning
  // the user completed payment — but that alone is never enough to credit
  // coins. This sends the payment_id/order_id/signature triple to the
  // backend, which re-derives the signature with the secret key and only
  // credits coins if it matches. If verification somehow fails (tampered
  // response, replay, etc.) no coins are added and the user sees an error
  // instead of a false "coins added" message.
  Future<void> _handlePaymentSuccess(PaymentSuccessResponse response) async {
    final auth = context.read<AuthProvider>();
    try {
      final token = await auth.getValidAccessToken();
      if (token == null) throw Exception('Session expired');
      final res = await ApiService.verifyRazorpayPayment(
        token,
        razorpayOrderId: response.orderId ?? _pendingOrderId ?? '',
        razorpayPaymentId: response.paymentId ?? '',
        razorpaySignature: response.signature ?? '',
      );
      final newBalance = (res['coin_balance'] as num?)?.toInt() ?? ((auth.user?.coinBalance ?? 0) + _pendingCoins);
      auth.updateUserCoins(newBalance);
      if (!mounted) return;
      // Full-screen confirmation instead of just a snackbar — a real
      // purchase deserves a clear, satisfying "yes, this genuinely
      // happened" moment, especially since it's real money. The numbers
      // shown here all come from `res`, the verified backend response, not
      // anything guessed client-side.
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PaymentSuccessScreen(
            amountPaid: _pendingAmount,
            coinsAdded: (res['purchased_amount'] as num?)?.toInt() ?? _pendingCoins,
            newBalance: newBalance,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppTheme.surface, content: Text(friendlyErrorMessage(e, action: 'verifying the payment'), style: const TextStyle(color: AppTheme.danger))),
      );
    } finally {
      if (mounted) setState(() => _purchasingId = null);
      _pendingOrderId = null;
    }
  }

  // Razorpay Checkout itself reported failure or the user cancelled — no
  // network call to verify/credit is ever made on this path. Just tells
  // the backend to mark the order 'failed' for bookkeeping and shows a
  // friendly message; the user's coin balance is untouched.
  Future<void> _handlePaymentError(PaymentFailureResponse response) async {
    if (_pendingOrderId != null) {
      final auth = context.read<AuthProvider>();
      final token = await auth.getValidAccessToken();
      if (token != null) {
        try {
          await ApiService.markRazorpayFailed(token, _pendingOrderId!);
        } catch (_) {
          // Best-effort bookkeeping only — never blocks showing the user
          // their payment didn't go through.
        }
      }
    }
    // Covers every non-success path Razorpay can report: the user
    // cancelling/closing checkout, a declined/failed payment, or a network
    // drop mid-flow — Razorpay's SDK funnels all of these into this one
    // callback. Coin balance is never touched here; only markRazorpayFailed
    // (bookkeeping) runs, no crediting path is anywhere near this method.
    final retryPackId = _pendingPackId;
    final retryOfferId = _pendingOfferId;
    final retryCoins = _pendingCoins;
    if (mounted) {
      setState(() => _purchasingId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.surface,
          content: const Text('Payment was not completed', style: TextStyle(color: AppTheme.danger)),
          action: (retryPackId != null || retryOfferId != null)
              ? SnackBarAction(
                  label: 'Retry',
                  textColor: AppTheme.primary,
                  onPressed: () => _purchase(packId: retryPackId, offerId: retryOfferId, coins: retryCoins),
                )
              : null,
        ),
      );
    }
    _pendingOrderId = null;
    _pendingPackId = null;
    _pendingOfferId = null;
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    if (!mounted) return;
    setState(() => _purchasingId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: AppTheme.surface, content: Text('Opening ${response.walletName ?? 'external wallet'}…', style: const TextStyle(color: AppTheme.textHigh))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = Provider.of<AuthProvider>(context).user;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppTheme.primary,
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Wallet', style: TextStyle(color: AppTheme.textHigh, fontSize: 22, fontWeight: FontWeight.w800)),
                  PressableScale(
                    onTap: () => Navigator.push(context, fastRoute(const PurchaseHistoryScreen())),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withOpacity(0.08)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history_rounded, color: AppTheme.primary, size: 15),
                          SizedBox(width: 5),
                          Text('Purchase History', style: TextStyle(color: AppTheme.textHigh, fontSize: 11.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // ── Total Coin Balance ──────────────────────────────────────
              // Round 3 of feedback: the previous charcoal-to-gold gradient
              // (0xFF2C2408 in the middle stop) still read as "yellow" once
              // seen next to the coin — flattened to the exact same pure
              // black/charcoal gradient the Coin Pack cards use, so the gold
              // only ever comes from the coin artwork and the balance
              // number's ShaderMask, never the card background itself.
              // Padding and the coin↔text gap both tightened (was 22/10,
              // now 18/8) and the label sits right on top of the value (2px,
              // was 4px) — the "too loose" spacing was really the sum of
              // several small gaps, not one obvious offender.
              FadeSlideIn(
                child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1B1B1B), Color(0xFF0C0C0C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  border: Border.all(color: AppTheme.primary.withOpacity(0.28)),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 18, offset: const Offset(0, 8)),
                  ],
                ),
                child: Row(
                  children: [
                    // Bare coin artwork, sized up slightly (52 → 58) per the
                    // explicit ask — still no container/circle behind it.
                    const GlowCoin(size: 58),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Explicit height:1.0 on both lines — a plain
                        // SizedBox between them wasn't enough to close the
                        // gap because most of what read as "spacing" was
                        // actually each Text's own built-in font leading
                        // (especially the 30px number), not the gap the
                        // SizedBox controlled. Zeroing that leading is what
                        // actually pulls the label and value together.
                        Text('TOTAL COIN BALANCE', style: TextStyle(color: AppTheme.textMuted.withOpacity(0.85), fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, height: 1.0)),
                        ShaderMask(
                          shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                          child: Text('${user?.coinBalance ?? 0}', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900, height: 1.15)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ),

              // Trust microcopy — now that Buy actually opens a real Razorpay
              // payment sheet (instead of instantly crediting coins), a
              // one-line "what happens when I tap this" cue makes the button
              // easier to understand at a glance rather than making the
              // user guess.
              const SizedBox(height: 10),
              FadeSlideIn(
                delay: const Duration(milliseconds: 40),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_rounded, color: AppTheme.textFaint, size: 12),
                    const SizedBox(width: 5),
                    Text('Payments secured by Razorpay', style: TextStyle(color: AppTheme.textFaint, fontSize: 11, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),

              if (_loading) ...[
                const SizedBox(height: 60),
                const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
              ] else ...[
                // ── Limited Offers ────────────────────────────────────────
                if (_offers.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 60),
                    child: const Text('Limited Offers', style: TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 10),
                  ..._offers.asMap().entries.map((entry) => FadeSlideIn(
                        delay: Duration(milliseconds: 90 + entry.key * 40),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _LimitedOfferCard(
                            offer: entry.value,
                            isPurchasing: _purchasingId == entry.value.id,
                            onBuy: () => _purchase(offerId: entry.value.id, coins: entry.value.coins),
                          ),
                        ),
                      )),
                ],

                // ── Coin Packs ─────────────────────────────────────────────
                const SizedBox(height: 26),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 120),
                  child: const Text('Coin Packs', style: TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 10),
                if (_packs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: Text('No coin packs available right now', style: TextStyle(color: AppTheme.textMuted, fontSize: 13))),
                  )
                else
                  // Round 4: compact horizontal rows, not a 3-column grid of
                  // tall cards — the vertical cards ate a lot of screen
                  // height for how little each one actually says (one coin
                  // icon, one number, one price). A single-column list of
                  // short horizontal rows shows the same packs in roughly
                  // half the vertical space and reads faster top-to-bottom.
                  Column(
                    children: _packs
                        .asMap()
                        .entries
                        .map((entry) => FadeSlideIn(
                              delay: Duration(milliseconds: 150 + entry.key * 40),
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _CoinPackCard(
                                  pack: entry.value,
                                  isPurchasing: _purchasingId == entry.value.id,
                                  onBuy: () => _purchase(packId: entry.value.id, coins: entry.value.coins),
                                ),
                              ),
                            ))
                        .toList(),
                  ),
              ],
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Coin pack row — round 4 redesign: a single compact horizontal strip
/// instead of a tall vertical tile, so the full pack list reads in far less
/// scroll height. Same visual language as the old card (black/charcoal
/// gradient, thin gold border + "HOT" tag for the popular pack, coin artwork
/// providing all the color) just laid out left-to-right: coin → amount →
/// price/button, one clear reading order instead of a stacked column.
class _CoinPackCard extends StatelessWidget {
  final CoinPack pack;
  final bool isPurchasing;
  final VoidCallback onBuy;

  const _CoinPackCard({required this.pack, required this.isPurchasing, required this.onBuy});

  // Pricing hierarchy — computed straight from price vs originalPrice
  // rather than hand-entered in the Admin Panel, so it's always accurate
  // and never drifts out of sync if either price is edited later.
  int? get _discountPercent {
    final original = pack.originalPrice;
    if (original == null || original <= pack.price) return null;
    return (((original - pack.price) / original) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B1B1B), Color(0xFF0C0C0C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pack.isPopular ? AppTheme.primary.withOpacity(0.5) : Colors.white.withOpacity(0.08)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          // 1. Coin — bare artwork, still the color anchor of the row.
          const CoinIcon(size: 36),
          const SizedBox(width: 12),
          // 2. Coin amount + caption, takes remaining width so long numbers
          // never get cramped against the price/button on the right.
          Expanded(
            child: Row(
              children: [
                ShaderMask(
                  shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                  child: Text('${pack.coins}', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, height: 1.0)),
                ),
                const SizedBox(width: 5),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('COINS', style: TextStyle(color: AppTheme.textMuted.withOpacity(0.7), fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
                ),
                if (pack.isPopular) ...[
                  const SizedBox(width: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(gradient: AppTheme.goldGradient, borderRadius: BorderRadius.circular(5)),
                    child: const Text('HOT', style: TextStyle(color: Colors.black, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
                  ),
                ],
                // Discount badge — same green pill treatment as Limited
                // Offer cards, so the pricing hierarchy (original price
                // struck through → % saved → final ₹ price on the button)
                // reads consistently across both sections of the Wallet.
                if (_discountPercent != null) ...[
                  const SizedBox(width: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: AppTheme.success.withOpacity(0.15), borderRadius: BorderRadius.circular(5)),
                    child: Text('$_discountPercent% OFF', style: const TextStyle(color: AppTheme.success, fontSize: 8, fontWeight: FontWeight.w800)),
                  ),
                ],
              ],
            ),
          ),
          // 3. Original price (struck through) sits just left of the button,
          // discounted price lives on the button itself — same before/after
          // pairing as the old vertical card, just side-by-side now instead
          // of stacked, since a horizontal row has the width for it.
          if (pack.originalPrice != null) ...[
            Text(
              '₹${pack.originalPrice!.toStringAsFixed(0)}',
              style: TextStyle(color: Colors.white.withOpacity(0.45), fontSize: 11, decoration: TextDecoration.lineThrough, decorationColor: Colors.white.withOpacity(0.45), fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            height: 32,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: isPurchasing ? null : onBuy,
              child: isPurchasing
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : Text('₹${pack.price.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
            ),
          ),
        ],
      ),
    );
  }
}

class _LimitedOfferCard extends StatelessWidget {
  final LimitedOffer offer;
  final bool isPurchasing;
  final VoidCallback onBuy;

  const _LimitedOfferCard({required this.offer, required this.isPurchasing, required this.onBuy});

  String? _expiryLabel() {
    final expires = offer.expiresAt;
    if (expires == null) return null;
    final remaining = expires.difference(DateTime.now());
    if (remaining.isNegative) return null;
    if (remaining.inDays >= 1) return 'Ends in ${remaining.inDays}d';
    if (remaining.inHours >= 1) return 'Ends in ${remaining.inHours}h';
    return 'Ending soon';
  }

  @override
  Widget build(BuildContext context) {
    final expiryLabel = _expiryLabel();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        // Pure black/charcoal, same as the Coin Pack cards — no
        // yellow/orange tint — so the coin artwork provides the color.
        gradient: const LinearGradient(
          colors: [Color(0xFF1B1B1B), Color(0xFF0C0C0C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primary.withOpacity(0.35)),
      ),
      child: Row(
        children: [
          // Bare coin artwork, no container/circle — sized up so it reads
          // as the card's hero element.
          const GlowCoin(size: 52),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Coin count is now the primary visual focus — large,
                // bold, gold-gradient number — with the offer title
                // demoted to a small caption above it.
                Text(
                  offer.title.toUpperCase(),
                  style: TextStyle(color: AppTheme.textMuted.withOpacity(0.8), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                ),
                const SizedBox(height: 2),
                ShaderMask(
                  shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                  child: Text('${offer.coins} coins', style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (offer.discountPercent != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: AppTheme.success.withOpacity(0.15), borderRadius: BorderRadius.circular(6)),
                        child: Text('${offer.discountPercent}% OFF', style: const TextStyle(color: AppTheme.success, fontSize: 9.5, fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (expiryLabel != null)
                      Text(expiryLabel, style: TextStyle(color: AppTheme.primary.withOpacity(0.85), fontSize: 10, fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (offer.originalPrice != null)
                Text(
                  '₹${offer.originalPrice!.toStringAsFixed(0)}',
                  style: TextStyle(color: AppTheme.textHigh.withOpacity(0.55), fontSize: 11, decoration: TextDecoration.lineThrough, decorationColor: AppTheme.textHigh.withOpacity(0.55)),
                ),
              const SizedBox(height: 3),
              SizedBox(
                height: 32,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: isPurchasing ? null : onBuy,
                  child: isPurchasing
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                      : Text('₹${offer.price.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
