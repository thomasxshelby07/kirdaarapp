import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  static const _sections = [
    (
      'Welcome to Kirdaar',
      'These Terms of Service govern your use of the Kirdaar app. By creating an account and using Kirdaar, you agree to these terms. If you do not agree, please do not use the app.',
    ),
    (
      'Your Account',
      'You are responsible for keeping your username and password secure. You must be old enough to use this app under the laws of your country. One account per person — do not share your login with anyone else.',
    ),
    (
      'Coins and Purchases',
      'Coins are a virtual currency used to unlock messages in Stories and Challenges. Coin packs and any limited-time offers are priced as shown at the time of purchase. Coins have no cash value and cannot be exchanged for real money or transferred between accounts.',
    ),
    (
      'AI-Generated Content',
      'Stories and Challenges on Kirdaar are powered by AI and are works of fiction. Characters, dialogue, and outcomes are generated dynamically and do not reflect the views of Kirdaar or its creators. Content is intended for entertainment purposes only.',
    ),
    (
      'Acceptable Use',
      'Do not use Kirdaar to harass others, attempt to break or abuse the service, or use the app in any way that violates applicable law. We may suspend or terminate accounts that violate these terms.',
    ),
    (
      'Changes to These Terms',
      'We may update these Terms of Service from time to time. Continued use of the app after a change means you accept the updated terms.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textHigh), onPressed: () => Navigator.pop(context)),
        title: const Text('Terms of Service', style: TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.all(20),
        itemCount: _sections.length,
        separatorBuilder: (_, __) => const SizedBox(height: 22),
        itemBuilder: (context, index) {
          final (title, body) = _sections[index];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: AppTheme.textHigh, fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(body, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.55)),
            ],
          );
        },
      ),
    );
  }
}
