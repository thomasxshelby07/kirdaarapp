import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import '../theme/app_theme.dart';
import 'coin_icon.dart';

class PaymentMethodSelectorSheet extends StatelessWidget {
  final String title;
  final int coins;
  final double price;
  final bool isSubscription;
  final Function(String method, String? upiAppPackage) onMethodSelected;
  final VoidCallback onSendLink;

  const PaymentMethodSelectorSheet({
    super.key,
    required this.title,
    required this.coins,
    required this.price,
    this.isSubscription = false,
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
                    isSubscription
                        ? const Icon(Icons.star_rounded, color: AppTheme.primary, size: 32)
                        : const CoinIcon(size: 32),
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
                            isSubscription ? 'AutoPay Mandate Setup' : 'One-time payment',
                            style: TextStyle(color: AppTheme.textMuted.withOpacity(0.7), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      isSubscription ? '₹2' : '₹${price.toStringAsFixed(0)}',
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

              if (!isSubscription) ...[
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
