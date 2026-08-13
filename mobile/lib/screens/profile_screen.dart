import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/coin_icon.dart';
import '../widgets/user_avatar.dart';
import '../widgets/pressable_scale.dart';
import '../widgets/fade_slide_in.dart';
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
          FadeSlideIn(
            child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
            ),
            child: Row(
              children: [
                UserAvatar(
                  avatarIndex: user?.avatarIndex,
                  displayName: user?.displayName ?? user?.username,
                  size: 64,
                  borderWidth: 2,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.displayName ?? user?.username ?? 'User',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textHigh, fontSize: 19, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '@${user?.username ?? ''}',
                        style: const TextStyle(color: AppTheme.textFaint, fontSize: 12.5, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CoinIcon(size: 14),
                            const SizedBox(width: 5),
                            Text('${user?.coinBalance ?? 0} coins', style: const TextStyle(color: AppTheme.primary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ),
          const SizedBox(height: 24),

          FadeSlideIn(
            delay: const Duration(milliseconds: 60),
            child: _menuGroup([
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
          ),
          const SizedBox(height: 16),
          FadeSlideIn(
            delay: const Duration(milliseconds: 100),
            child: _menuGroup([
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
          ),
          const SizedBox(height: 16),
          FadeSlideIn(
            delay: const Duration(milliseconds: 140),
            child: _menuGroup([
              _MenuItem(
                icon: Icons.manage_accounts_outlined,
                label: 'Account Settings',
                onTap: () => Navigator.push(context, fastRoute(const AccountSettingsScreen())),
              ),
            ]),
          ),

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
            PressableScale(
              pressedScale: 0.98,
              onTap: items[i].onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(items[i].icon, color: AppTheme.primary, size: 18),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(items[i].label, style: const TextStyle(color: AppTheme.textHigh, fontSize: 14.5, fontWeight: FontWeight.w500)),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted, size: 20),
                  ],
                ),
              ),
            ),
            if (i != items.length - 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Divider(height: 1, color: Colors.white.withOpacity(0.05)),
              ),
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
