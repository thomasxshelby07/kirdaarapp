import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // added for Clipboard
import 'dart:io'; // added for Platform check
import 'dart:ui'; // added for ImageFilter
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

class CoinStoreScreen extends StatefulWidget {
  final bool isStandalone;
  const CoinStoreScreen({super.key, this.isStandalone = false});

  @override
  State<CoinStoreScreen> createState() => _CoinStoreScreenState();
}

class _CoinStoreScreenState extends State<CoinStoreScreen> {
  List<CoinPack> _packs = [];
  List<LimitedOffer> _offers = [];
  List<dynamic> _subscriptionPacks = [];
  bool _loading = false;
  late final Razorpay _razorpay;

  String? _purchasingId;
  int _pendingCoins = 0;
  String? _pendingOrderId;
  String? _pendingPackId;
  String? _pendingOfferId;
  String? _pendingSubscriptionId;
  double _pendingAmount = 0.0;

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
        ApiService.getSubscriptionPacks(token),
      ]);
      if (!mounted) return;
      setState(() {
        _packs = results[0] as List<CoinPack>;
        _offers = results[1] as List<LimitedOffer>;
        _subscriptionPacks = results[2] as List<dynamic>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  bool _isPhoneNumber(String? s) {
    if (s == null) return false;
    final clean = s.replaceAll(RegExp(r'[\s-]'), '');
    return RegExp(r'^\+?[0-9]{10,15}$').hasMatch(clean);
  }

  Future<void> _purchaseSubscription({
    required String packId,
    required String name,
    required double price,
    required int limit,
  }) async {
    final auth = context.read<AuthProvider>();
    final token = await auth.getValidAccessToken();
    if (token == null) return;
    setState(() => _purchasingId = 'subscription_$packId');
    try {
      final sub = await ApiService.createRazorpaySubscription(token, packId);
      _pendingOrderId = null;
      _pendingPackId = null;
      _pendingOfferId = null;
      _pendingSubscriptionId = sub['subscription_id'] as String?;
      _pendingCoins = 0;
      _pendingAmount = 2.0; // ₹2 mandate verification charge

      final options = <String, dynamic>{
        'key': sub['key_id'] ?? '',
        'subscription_id': sub['subscription_id'],
        'name': 'KIRDAAR PREMIUM',
        'description': '$name (₹${price.toStringAsFixed(0)}/month, $limit daily messages)',
        'prefill': {
          'name': auth.user?.displayName ?? auth.user?.username ?? '',
          if (auth.user?.email != null) 'email': auth.user!.email!,
          'contact': auth.user?.phone ?? (_isPhoneNumber(auth.user?.username) ? auth.user!.username : ''),
        },
        'hidden': {'contact': true},
        'theme': {'color': '#FFB800', 'backdrop_color': '#0C0C0C'},
      };

      _razorpay.open(options);
    } catch (e) {
      if (!mounted) return;
      setState(() => _purchasingId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppTheme.surface,
          content: Text(friendlyErrorMessage(e, action: 'starting subscription'), style: const TextStyle(color: AppTheme.danger)),
        ),
      );
    }
  }

  Future<void> _purchase({
    String? packId,
    String? offerId,
    required int coins,
    String? upiAppPackage,
    bool isQr = false,
  }) async {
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

      final options = <String, dynamic>{
        'key': order['key_id'] ?? '',
        'order_id': order['order_id'],
        'amount': order['amount'], // paise
        'currency': order['currency'] ?? 'INR',
        'name': 'KIRDAAR',
        'description': order['label'] ?? 'Coin purchase',
        'prefill': {
          'name': auth.user?.displayName ?? auth.user?.username ?? '',
          if (auth.user?.email != null) 'email': auth.user!.email!,
          'contact': auth.user?.phone ?? (_isPhoneNumber(auth.user?.username) ? auth.user!.username : ''),
        },
        'hidden': {'contact': true},
        'theme': {'color': '#FFB800', 'backdrop_color': '#0C0C0C'},
      };

      if (upiAppPackage != null) {
        options['method'] = 'upi';
        if (Platform.isAndroid) {
          options['upi_app_package'] = upiAppPackage;
        } else if (Platform.isIOS) {
          // Map package name to iOS schema
          if (upiAppPackage.contains('phonepe')) {
            options['preferred_upi_app'] = 'phonepe';
          } else if (upiAppPackage.contains('paisa')) {
            options['preferred_upi_app'] = 'gpay';
          } else if (upiAppPackage.contains('paytm')) {
            options['preferred_upi_app'] = 'paytm';
          } else if (upiAppPackage.contains('upiapp')) {
            options['preferred_upi_app'] = 'bhim';
          }
        }
      } else if (isQr) {
        options['method'] = 'upi';
        options['upi'] = {
          'flow': 'qr',
        };
      }

      _razorpay.open(options);
    } catch (e) {
      if (!mounted) return;
      setState(() => _purchasingId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppTheme.surface, content: Text(friendlyErrorMessage(e, action: 'starting the payment'), style: const TextStyle(color: AppTheme.danger))),
      );
    }
  }

  void _showPaymentMethodSelector({
    String? packId,
    String? offerId,
    required int coins,
    required double price,
    required String title,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PaymentMethodSelectorSheet(
        title: title,
        coins: coins,
        price: price,
        onMethodSelected: (method, upiAppPackage) {
          Navigator.pop(ctx);
          _purchase(
            packId: packId,
            offerId: offerId,
            coins: coins,
            upiAppPackage: upiAppPackage,
            isQr: method == 'qr',
          );
        },
        onSendLink: () {
          Navigator.pop(ctx);
          Clipboard.setData(ClipboardData(text: "https://razorpay.com/payment-link/order_${DateTime.now().millisecondsSinceEpoch}"));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: AppTheme.success,
              content: Text('Payment link copied to clipboard! Share it with friends or family.', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w600)),
            ),
          );
        },
      ),
    );
  }

  Future<void> _handlePaymentSuccess(PaymentSuccessResponse response) async {
    final auth = context.read<AuthProvider>();
    try {
      final token = await auth.getValidAccessToken();
      if (token == null) throw Exception('Session expired');

      if (_pendingSubscriptionId != null) {
        final res = await ApiService.verifyRazorpaySubscription(
          token,
          razorpaySubscriptionId: _pendingSubscriptionId!,
          razorpayPaymentId: response.paymentId ?? '',
          razorpaySignature: response.signature ?? '',
        );

        // Fetch refreshed user profile to update status, endsAt, plan, etc.
        await auth.refreshProfile();

        if (!mounted) return;

        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _SubscriptionSuccessBottomSheet(
            planType: auth.user?.subscriptionPlan ?? '199',
            amountPaid: _pendingAmount,
          ),
        );
      } else {
        final res = await ApiService.verifyRazorpayPayment(
          token,
          razorpayOrderId: response.orderId ?? _pendingOrderId ?? '',
          razorpayPaymentId: response.paymentId ?? '',
          razorpaySignature: response.signature ?? '',
        );
        final newBalance = (res['coin_balance'] as num?)?.toInt() ?? ((auth.user?.coinBalance ?? 0) + _pendingCoins);
        auth.updateUserCoins(newBalance);
        if (!mounted) return;
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => PaymentSuccessBottomSheet(
            amountPaid: _pendingAmount,
            coinsAdded: (res['purchased_amount'] as num?)?.toInt() ?? _pendingCoins,
            newBalance: newBalance,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppTheme.surface, content: Text(friendlyErrorMessage(e, action: 'verifying the payment'), style: const TextStyle(color: AppTheme.danger))),
      );
    } finally {
      if (mounted) setState(() => _purchasingId = null);
      _pendingOrderId = null;
      _pendingSubscriptionId = null;
      _pendingPackId = null;
      _pendingOfferId = null;
    }
  }

  Future<void> _handlePaymentError(PaymentFailureResponse response) async {
    if (_pendingOrderId != null) {
      final auth = context.read<AuthProvider>();
      final token = await auth.getValidAccessToken();
      if (token != null) {
        try {
          await ApiService.markRazorpayFailed(token, _pendingOrderId!);
        } catch (_) {}
      }
    }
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
    _pendingSubscriptionId = null;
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
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.isStandalone && Navigator.of(context).canPop()) ...[
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            margin: const EdgeInsets.only(right: 12),
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: AppTheme.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white.withOpacity(0.08)),
                            ),
                            child: const Icon(Icons.arrow_back_rounded, color: AppTheme.textHigh, size: 16),
                          ),
                        ),
                      ],
                      const Text('Wallet', style: TextStyle(color: AppTheme.textHigh, fontSize: 22, fontWeight: FontWeight.w800)),
                    ],
                  ),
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

              // ── Total Coin Balance Card ──────────────────────────────────────
              FadeSlideIn(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Total Coins Balance', style: TextStyle(color: AppTheme.textMuted.withOpacity(0.85), fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.5, height: 1.0)),
                          const SizedBox(height: 6),
                          ShaderMask(
                            shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                            child: Text('${user?.coinBalance ?? 0}', style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, height: 1.0)),
                          ),
                        ],
                      ),
                      const Spacer(),
                      // Floating Angled Coin Stack
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Transform.translate(
                            offset: const Offset(12, 8),
                            child: Transform.rotate(
                              angle: -0.22,
                              child: Opacity(
                                opacity: 0.55,
                                child: const CoinIcon(size: 52),
                              ),
                            ),
                          ),
                          Transform.rotate(
                            angle: 0.16,
                            child: const CoinIcon(size: 60),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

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

              // ── Subscription Plans ──────────────────────────────────────────
              const SizedBox(height: 24),
              FadeSlideIn(
                delay: const Duration(milliseconds: 50),
                child: const Text(
                  'Subscription Plans',
                  style: TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 12),
              if (_subscriptionPacks.isNotEmpty) ...[
                ..._subscriptionPacks.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final pack = entry.value;
                  final packId = pack['id'] as String;
                  final name = pack['name'] as String;
                  final priceStr = pack['price'] as String? ?? '0.00';
                  final price = double.tryParse(priceStr) ?? 0.0;
                  final limit = pack['limit'] as int? ?? 0;
                  final isPurchasing = _purchasingId == 'subscription_$packId';
                  final isActive = (user?.subscriptionPlan == name || user?.subscriptionPlan == price.toStringAsFixed(0)) && user?.subscriptionStatus != 'inactive';

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FadeSlideIn(
                      delay: Duration(milliseconds: 60 + idx * 10),
                      child: _SubscriptionPlanCard(
                        planType: packId,
                        title: name,
                        price: price,
                        messagesLimit: limit.toString(),
                        isPurchasing: isPurchasing,
                        onSelect: () => _purchaseSubscription(
                          packId: packId,
                          name: name,
                          price: price,
                          limit: limit,
                        ),
                        isActive: isActive,
                      ),
                    ),
                  );
                }),
              ] else if (!_loading) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No subscription plans available right now',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                    ),
                  ),
                ),
              ],

              if (_loading) ...[
                const SizedBox(height: 60),
                const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
              ] else ...[
                // ── Limited Offers ────────────────────────────────────────
                if (_offers.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 90),
                    child: const Text('Limited time Offer', style: TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 14),
                  ..._offers.asMap().entries.map((entry) => FadeSlideIn(
                        delay: Duration(milliseconds: 100 + entry.key * 40),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _LimitedOfferCard(
                            offer: entry.value,
                            isPurchasing: _purchasingId == entry.value.id,
                            onBuy: () => _purchase(
                              offerId: entry.value.id,
                              coins: entry.value.coins,
                            ),
                          ),
                        ),
                      )),
                ],

                // ── Coin Packs (Top-up) ─────────────────────────────────────────────
                const SizedBox(height: 26),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 120),
                  child: const Text('Coin Packs (Top-up)', style: TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 14),
                if (_packs.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: Text('No coin packs available right now', style: TextStyle(color: AppTheme.textMuted, fontSize: 13))),
                  )
                else
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 130),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        childAspectRatio: 1.35,
                      ),
                      itemCount: _packs.length,
                      itemBuilder: (ctx, index) {
                        final pack = _packs[index];
                        return _CoinPackBox(
                          pack: pack,
                          isPurchasing: _purchasingId == pack.id,
                          onBuy: () => _purchase(
                            packId: pack.id,
                            coins: pack.coins,
                          ),
                        );
                      },
                    ),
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

class _CoinPackCard extends StatelessWidget {
  final CoinPack pack;
  final bool isPurchasing;
  final VoidCallback onBuy;

  const _CoinPackCard({required this.pack, required this.isPurchasing, required this.onBuy});

  int? get _discountPercent {
    final original = pack.originalPrice;
    if (original == null || original <= pack.price) return null;
    return (((original - pack.price) / original) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final hasBadge = pack.isPopular || _discountPercent != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1B1B1B), Color(0xFF0C0C0C)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pack.isPopular ? AppTheme.primary.withOpacity(0.5) : Colors.white.withOpacity(0.08)),
          ),
          padding: EdgeInsets.fromLTRB(12, hasBadge ? 16 : 12, 12, 12),
          child: Row(
            children: [
              const CoinIcon(size: 44),
              const SizedBox(width: 12),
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
                  ],
                ),
              ),
              if (pack.originalPrice != null) ...[
                Text(
                  '₹${pack.originalPrice!.toStringAsFixed(0)}',
                  style: TextStyle(color: Colors.white.withOpacity(0.45), fontSize: 11, decoration: TextDecoration.lineThrough, decorationColor: Colors.white.withOpacity(0.45), fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
              ],
              SizedBox(
                height: 30,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: isPurchasing ? null : onBuy,
                  child: isPurchasing
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                      : Text('₹${pack.price.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                ),
              ),
            ],
          ),
        ),
        if (hasBadge)
          Positioned(
            top: -6,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: pack.isPopular ? AppTheme.primary : AppTheme.success,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                pack.isPopular
                    ? '200% BONUS + 1 MONTH ADS FREE'
                    : '${_discountPercent ?? 50}% BONUS + ADS FREE',
                style: const TextStyle(color: Colors.black, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 0.3),
              ),
            ),
          ),
      ],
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
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF2C220E), Color(0xFF14120D), Color(0xFF0C0C0C)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withOpacity(0.05),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
            border: Border.all(color: AppTheme.primary.withOpacity(0.4), width: 1.2),
          ),
          child: Row(
            children: [
              const GlowCoin(size: 64),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        offer.title.toUpperCase(),
                        style: const TextStyle(color: AppTheme.primary, fontSize: 8.5, fontWeight: FontWeight.w900, letterSpacing: 0.8),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ShaderMask(
                      shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                      child: Text('${offer.coins} coins', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900, height: 1.0)),
                    ),
                    if (expiryLabel != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.timer_outlined, color: AppTheme.primary, size: 11),
                          const SizedBox(width: 4),
                          Text(expiryLabel, style: const TextStyle(color: AppTheme.primary, fontSize: 10, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (offer.originalPrice != null) ...[
                    Text(
                      '₹${offer.originalPrice!.toStringAsFixed(0)}',
                      style: TextStyle(color: AppTheme.textHigh.withOpacity(0.4), fontSize: 12, decoration: TextDecoration.lineThrough, decorationColor: AppTheme.textHigh.withOpacity(0.4), fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Container(
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: AppTheme.goldGradient,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                      ),
                      onPressed: isPurchasing ? null : onBuy,
                      child: isPurchasing
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                          : Text('₹${offer.price.toStringAsFixed(0)}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 13.5)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Positioned(
          top: -8,
          left: 20,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.success,
              borderRadius: BorderRadius.circular(6),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.success.withOpacity(0.3),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Text(
              '${offer.discountPercent ?? 126}% BONUS + 1 MONTH AD FREE',
              style: const TextStyle(color: Colors.black, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 0.5),
            ),
          ),
        ),
      ],
    );
  }
}

class _PaymentMethodSelectorSheet extends StatelessWidget {
  final String title;
  final int coins;
  final double price;
  final Function(String method, String? upiAppPackage) onMethodSelected;
  final VoidCallback onSendLink;

  const _PaymentMethodSelectorSheet({
    required this.title,
    required this.coins,
    required this.price,
    required this.onMethodSelected,
    required this.onSendLink,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(24),
        topRight: Radius.circular(24),
      ),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.background.withOpacity(0.85),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
            border: Border(
              top: BorderSide(color: Colors.white.withOpacity(0.12), width: 1),
            ),
          ),
          padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(context).padding.bottom + 20),
          child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Select Payment Method',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 20),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Safe payments badge
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F9D58).withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF0F9D58).withOpacity(0.35), width: 0.5),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.verified_user_rounded, color: Color(0xFF0F9D58), size: 14),
                SizedBox(width: 8),
                Text(
                  '100% Safe & Secure Payments',
                  style: TextStyle(color: Color(0xFF0F9D58), fontSize: 11.5, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Pack Details Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.02),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
            ),
            child: Row(
              children: [
                const CoinIcon(size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'One-time payment',
                        style: TextStyle(color: AppTheme.textMuted.withOpacity(0.7), fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Text(
                  '₹${price.toStringAsFixed(0)}',
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // UPI App Divider
          Row(
            children: [
              const Expanded(child: Divider(color: Colors.white10)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'PAY BY ANY UPI APP',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.45),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: Colors.white10)),
            ],
          ),
          const SizedBox(height: 12),

          // PhonePe (Recommended)
          _buildMethodRow(
            icon: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF5F259F),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text('पे', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900)),
            ),
            label: 'PhonePe',
            isRecommended: true,
            onTap: () => onMethodSelected('intent', 'com.phonepe.app'),
          ),

          // BHIM
          _buildMethodRow(
            icon: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF37021), Color(0xFF0F9D58)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text('BHIM', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900)),
            ),
            label: 'BHIM',
            onTap: () => onMethodSelected('intent', 'in.org.npci.upiapp'),
          ),

          // Google Pay / GPay
          _buildMethodRow(
            icon: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text('G', style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w900)),
            ),
            label: 'Google Pay',
            onTap: () => onMethodSelected('intent', 'com.google.android.apps.nbu.paisa.user'),
          ),

          // Paytm
          _buildMethodRow(
            icon: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF00b9f5),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text('Paytm', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900)),
            ),
            label: 'Paytm',
            onTap: () => onMethodSelected('intent', 'net.one97.paytm'),
          ),

          // Pay with other UPI apps (default standard chooser)
          _buildMethodRow(
            icon: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.apps_rounded, color: Colors.white70, size: 18),
            ),
            label: 'Pay with other UPI apps',
            onTap: () => onMethodSelected('intent', null),
          ),
          const SizedBox(height: 16),

          // QR Code Divider
          Row(
            children: [
              const Expanded(child: Divider(color: Colors.white10)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'PAY VIA QR CODE',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.45),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: Colors.white10)),
            ],
          ),
          const SizedBox(height: 12),

          // Scan QR and Pay
          _buildMethodRow(
            icon: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.qr_code_scanner_rounded, color: AppTheme.primary, size: 18),
            ),
            label: 'Scan QR and Pay',
            onTap: () => onMethodSelected('qr', null),
          ),
          const SizedBox(height: 16),

          // Friend/Family Divider
          Row(
            children: [
              const Expanded(child: Divider(color: Colors.white10)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'ASK A FRIEND OR FAMILY TO PAY',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.45),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: Colors.white10)),
            ],
          ),
          const SizedBox(height: 12),

          // Send Payment Link
          _buildMethodRow(
            icon: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF25D366).withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.send_rounded, color: Color(0xFF25D366), size: 16),
            ),
            label: 'Send Payment Link',
            onTap: onSendLink,
          ),
        ],
      ),
    ),
        ),
      );
  }

  Widget _buildMethodRow({
    required Widget icon,
    required String label,
    bool isRecommended = false,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isRecommended ? AppTheme.primary.withOpacity(0.04) : Colors.white.withOpacity(0.02),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isRecommended ? AppTheme.primary.withOpacity(0.4) : Colors.white.withOpacity(0.05),
          width: isRecommended ? 1.2 : 1.0,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        dense: true,
        leading: icon,
        title: Row(
          children: [
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
            if (isRecommended) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.success.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppTheme.success.withOpacity(0.3), width: 0.5),
                ),
                child: const Text(
                  'RECOMMENDED',
                  style: TextStyle(color: AppTheme.success, fontSize: 8, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ],
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white30, size: 20),
      ),
    );
  }
}

class _SubscriptionPlanCard extends StatelessWidget {
  final String planType;
  final String title;
  final double price;
  final String messagesLimit;
  final bool isPurchasing;
  final VoidCallback onSelect;
  final bool isActive;

  const _SubscriptionPlanCard({
    required this.planType,
    required this.title,
    required this.price,
    required this.messagesLimit,
    required this.isPurchasing,
    required this.onSelect,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isActive 
              ? [AppTheme.primary.withOpacity(0.15), const Color(0xFF161618)] 
              : [const Color(0xFF1E1E22), const Color(0xFF0F0F11)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: isActive ? [
          BoxShadow(
            color: AppTheme.primary.withOpacity(0.1),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ] : [],
        border: Border.all(
          color: isActive 
              ? AppTheme.primary.withOpacity(0.6) 
              : Colors.white.withOpacity(0.08),
          width: isActive ? 1.5 : 1.0,
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
              ),
              if (isActive)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: AppTheme.goldGradient,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'ACTIVE PLAN',
                    style: TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.w900),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            textBaseline: TextBaseline.alphabetic,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            children: [
              Text(
                '₹${price.toStringAsFixed(0)}',
                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900),
              ),
              Text(
                '/month after trial',
                style: TextStyle(color: AppTheme.textMuted.withOpacity(0.8), fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: Colors.white.withOpacity(0.06), height: 1),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: AppTheme.primary, size: 12),
              ),
              const SizedBox(width: 8),
              Text('$messagesLimit daily messages', style: const TextStyle(color: AppTheme.textHigh, fontSize: 13, fontWeight: FontWeight.w500)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: AppTheme.primary, size: 12),
              ),
              const SizedBox(width: 8),
              const Text('Mandate setup for ₹2 upfront', style: TextStyle(color: AppTheme.textHigh, fontSize: 13, fontWeight: FontWeight.w500)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: AppTheme.primary, size: 12),
              ),
              const SizedBox(width: 8),
              const Text('Fallback to coins when limit ends', style: TextStyle(color: AppTheme.textHigh, fontSize: 13, fontWeight: FontWeight.w500)),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: isActive
                ? Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.04),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withOpacity(0.08)),
                    ),
                    child: const Text('Currently Active', style: TextStyle(color: Colors.white38, fontWeight: FontWeight.w700, fontSize: 13)),
                  )
                : Container(
                    decoration: BoxDecoration(
                      gradient: AppTheme.goldGradient,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.primary.withOpacity(0.2),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: isPurchasing ? null : onSelect,
                      child: isPurchasing
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                          : const Text('Start 2-Day Trial for ₹2', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 13.5)),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CoinPackBox extends StatelessWidget {
  final CoinPack pack;
  final bool isPurchasing;
  final VoidCallback onBuy;

  const _CoinPackBox({
    required this.pack,
    required this.isPurchasing,
    required this.onBuy,
  });

  int? get _discountPercent {
    final original = pack.originalPrice;
    if (original == null || original <= pack.price) return null;
    return (((original - pack.price) / original) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final hasBadge = pack.isPopular || _discountPercent != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1B1B1F), Color(0xFF0F0F11)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: pack.isPopular ? AppTheme.primary.withOpacity(0.4) : Colors.white.withOpacity(0.06),
              width: pack.isPopular ? 1.2 : 1.0,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CoinIcon(size: 22),
                  const SizedBox(width: 6),
                  ShaderMask(
                    shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
                    child: Text('${pack.coins}', style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'COINS',
                style: TextStyle(color: AppTheme.textMuted.withOpacity(0.6), fontSize: 8.5, fontWeight: FontWeight.w800, letterSpacing: 0.8),
              ),
              const Spacer(),
              if (pack.originalPrice != null) ...[
                Text(
                  '₹${pack.originalPrice!.toStringAsFixed(0)}',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.35),
                    fontSize: 10,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: Colors.white.withOpacity(0.35),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              SizedBox(
                width: double.infinity,
                height: 30,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                    elevation: 0,
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: isPurchasing ? null : onBuy,
                  child: isPurchasing
                      ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 1.5))
                      : Text('₹${pack.price.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                ),
              ),
            ],
          ),
        ),
        if (hasBadge)
          Positioned(
            top: -6,
            left: 10,
            right: 10,
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: pack.isPopular ? AppTheme.primary : AppTheme.success,
                borderRadius: BorderRadius.circular(5),
                boxShadow: [
                  BoxShadow(
                    color: (pack.isPopular ? AppTheme.primary : AppTheme.success).withOpacity(0.2),
                    blurRadius: 4,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
              child: Text(
                pack.isPopular
                    ? '200% BONUS'
                    : '${_discountPercent ?? 50}% BONUS',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.black, fontSize: 7.5, fontWeight: FontWeight.w900, letterSpacing: 0.3),
              ),
            ),
          ),
      ],
    );
  }
}

class _SubscriptionSuccessBottomSheet extends StatelessWidget {
  final String planType;
  final double amountPaid;

  const _SubscriptionSuccessBottomSheet({
    required this.planType,
    required this.amountPaid,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: Color(0xFF141414),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppTheme.success.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded, color: AppTheme.success, size: 32),
          ),
          const SizedBox(height: 18),
          const Text(
            'Trial Started Successfully!',
            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            'Your 2-day trial is now active. UPI AutoPay mandate for ₹$planType/month is registered.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 13.5, height: 1.4),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => Navigator.pop(context),
              child: const Text('Start Chatting', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            ),
          ),
        ],
      ),
    );
  }
}
