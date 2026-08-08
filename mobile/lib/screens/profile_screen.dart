import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/coin_icon.dart';
import 'auth_screen.dart';
import 'edit_profile_screen.dart';
import 'purchase_history_screen.dart';
import 'terms_screen.dart';
import 'privacy_screen.dart';
import 'account_settings_screen.dart';
import '../utils/page_transitions.dart';

/// Profile — name + coin balance up top, then the settings menu. Built
/// specifically for Kirdaar's username+password+JWT auth (no phone number
/// anywhere), inspired only by the layout/UX of the reference screenshots.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final user = authProvider.user;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textHigh),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Profile', style: TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: AppTheme.primary.withOpacity(0.15),
                child: Text(
                  (user?.displayName ?? user?.username ?? 'U').substring(0, 1).toUpperCase(),
                  style: const TextStyle(color: AppTheme.primary, fontSize: 26, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.displayName ?? user?.username ?? 'User',
                      style: const TextStyle(color: AppTheme.textHigh, fontSize: 19, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const CoinIcon(size: 14),
                        const SizedBox(width: 4),
                        Text('${user?.coinBalance ?? 0} coins', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),

          _menuGroup([
            _MenuItem(
              icon: Icons.person_outline_rounded,
              label: 'Profile Details',
              onTap: () => Navigator.push(context, fastRoute(const EditProfileScreen())),
            ),
            _MenuItem(
              icon: Icons.history_rounded,
              label: 'Purchase History',
              onTap: () => Navigator.push(context, fastRoute(const PurchaseHistoryScreen())),
            ),
          ]),
          const SizedBox(height: 16),
          _menuGroup([
            _MenuItem(
              icon: Icons.description_outlined,
              label: 'Terms & Conditions',
              onTap: () => Navigator.push(context, fastRoute(const TermsScreen())),
            ),
            _MenuItem(
              icon: Icons.privacy_tip_outlined,
              label: 'Privacy Policy',
              onTap: () => Navigator.push(context, fastRoute(const PrivacyScreen())),
            ),
            _MenuItem(
              icon: Icons.ios_share_rounded,
              label: 'Share App',
              onTap: () => Share.share('Step into living stories on Kirdaar — download the app and start your first story.'),
            ),
          ]),
          const SizedBox(height: 16),
          _menuGroup([
            _MenuItem(
              icon: Icons.manage_accounts_outlined,
              label: 'Account Settings',
              onTap: () => Navigator.push(context, fastRoute(const AccountSettingsScreen())),
            ),
          ]),

          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppTheme.danger),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.logout_rounded, color: AppTheme.danger),
              label: const Text('Log Out', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.bold)),
              onPressed: () async {
                await authProvider.logout();
                if (context.mounted) {
                  Navigator.pushAndRemoveUntil(
                    context,
                    fastRoute(const AuthScreen()),
                    (route) => false,
                  );
                }
              },
            ),
          ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _menuGroup(List<_MenuItem> items) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            ListTile(
              leading: Icon(items[i].icon, color: AppTheme.primary),
              title: Text(items[i].label, style: const TextStyle(color: AppTheme.textHigh, fontSize: 14.5)),
              trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
              onTap: items[i].onTap,
            ),
            if (i != items.length - 1) Divider(height: 1, color: Colors.white.withOpacity(0.05)),
          ],
        ],
      ),
    );
  }
}

class _MenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _MenuItem({required this.icon, required this.label, required this.onTap});
}
