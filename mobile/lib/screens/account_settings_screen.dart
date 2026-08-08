import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../theme/app_theme.dart';
import '../utils/page_transitions.dart';
import 'auth_screen.dart';

/// Account Settings — Profile → Account Settings. Houses the two
/// account-scoped destructive actions, kept deliberately separate from each
/// other (not stacked as two buttons in the same danger zone the way Delete
/// Account used to sit on the Profile screen) because they do genuinely
/// different things and a rushed tap on the wrong one has very different
/// consequences: Delete Account is account+everything, gone, logged out.
/// Erase Data is chat history only — coins, purchases, and the account
/// itself are explicitly untouched.
class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  bool _erasing = false;
  bool _deleting = false;

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textHigh),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Account Settings', style: TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('ACTIONS', style: TextStyle(color: AppTheme.textFaint, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
          const SizedBox(height: 12),

          // Erase Data — listed first, deliberately the "lighter" of the two
          // both in ordering and in tone (amber, not red) since it's a
          // reversible-in-spirit reset (you can just keep playing — story
          // history resets to fresh, nothing else changes) rather than a
          // one-way account-ending action.
          _ActionCard(
            icon: Icons.restart_alt_rounded,
            iconColor: AppTheme.primary,
            borderColor: AppTheme.primary.withOpacity(0.3),
            title: 'Erase Data',
            subtitle: 'Clear all Story & Challenge chat history',
            busy: _erasing,
            onTap: () => _confirmEraseData(context, authProvider),
          ),
          const SizedBox(height: 14),

          _ActionCard(
            icon: Icons.delete_forever_rounded,
            iconColor: AppTheme.danger,
            borderColor: AppTheme.danger.withOpacity(0.35),
            title: 'Delete Account',
            subtitle: 'Permanently delete your account and all data',
            busy: _deleting,
            onTap: () => _confirmDeleteAccount(context, authProvider),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmEraseData(BuildContext context, AuthProvider authProvider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Erase Data?', style: TextStyle(color: AppTheme.textHigh, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This deletes all your Story and Challenge chat history. Every conversation resets to fresh — as if you were starting each one for the first time.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
            ),
            const SizedBox(height: 14),
            _willNotAffectRow('Your coin balance'),
            _willNotAffectRow('Your purchase history'),
            _willNotAffectRow('Your subscription'),
            _willNotAffectRow('Your account or other settings'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Erase Data', style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _erasing = true);
    try {
      final result = await authProvider.eraseData();
      await ChatProvider.clearAllLocalCaches();
      if (!mounted) return;
      final cleared = (result['storiesCleared'] ?? 0) + (result['challengesCleared'] ?? 0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(cleared > 0 ? 'Chat data erased ($cleared conversation${cleared == 1 ? '' : 's'})' : 'Chat data erased')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not erase data. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _erasing = false);
    }
  }

  Widget _willNotAffectRow(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.check_circle_rounded, color: AppTheme.success, size: 14),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5))),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteAccount(BuildContext context, AuthProvider authProvider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Delete Account?', style: TextStyle(color: AppTheme.textHigh, fontWeight: FontWeight.w800)),
        content: const Text(
          'This permanently deletes your account, coin balance, purchase history, and all story/challenge data. This cannot be undone.',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await authProvider.deleteAccount();
      if (mounted) {
        Navigator.pushAndRemoveUntil(context, fastRoute(const AuthScreen()), (route) => false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete account. Please try again.')),
        );
        setState(() => _deleting = false);
      }
    }
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color borderColor;
  final String title;
  final String subtitle;
  final bool busy;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.iconColor,
    required this.borderColor,
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: busy ? null : onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: iconColor.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(color: iconColor, fontSize: 14.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: AppTheme.textMuted, strokeWidth: 2))
              else
                const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
