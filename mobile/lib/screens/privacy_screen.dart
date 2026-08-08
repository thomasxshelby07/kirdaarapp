import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  static const _sections = [
    (
      'Overview',
      'This Privacy Policy explains what information Kirdaar collects, how it is used, and the choices you have. By using Kirdaar, you agree to the practices described here.',
    ),
    (
      'Information We Collect',
      'Account details you provide at signup (name, username, age, gender), your coin balance and purchase history, and the messages you send within Stories and Challenges so the experience can continue where you left off.',
    ),
    (
      'How We Use Your Information',
      'To run your account and keep your conversations and progress saved, to process coin purchases, to improve Stories and Challenges over time, and to personalize what is shown to you on the Home page.',
    ),
    (
      'Age and Gender',
      'Age and gender are collected at signup and are never shown to other users or displayed anywhere in the app. They are used only internally, for content recommendations and eligibility checks.',
    ),
    (
      'Data Security',
      'Your password is stored using industry-standard hashing and is never stored in plain text. Access to your account is protected using secure tokens (JWT) rather than long-lived sessions.',
    ),
    (
      'Your Choices',
      'You can edit your profile details at any time from the Profile screen. If you would like your account or data removed, please contact support.',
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
        title: const Text('Privacy Policy', style: TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.w700)),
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
