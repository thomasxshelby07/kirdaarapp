import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../theme/app_theme.dart';
import 'fade_slide_in.dart';

// Local-only state for now — this app has no push-notification plugin
// wired up yet (no firebase_messaging in pubspec.yaml).
// "Enable Notifications" here records the user's intent, requests native
// OS permission via permission_handler, and dismisses the prompt.
const String _kPromptShownKey = 'notification_prompt_shown';
const String _kNotificationsEnabledKey = 'notifications_enabled';

/// Shows the bottom-sheet notification prompt once per install (not once
/// per app open) if the user hasn't already enabled notifications or
/// already dismissed this prompt before. Silent no-op otherwise — this is
/// a soft nudge, never something that should interrupt a returning user
/// repeatedly.
Future<void> maybeShowNotificationPrompt(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  final alreadyShown = prefs.getBool(_kPromptShownKey) ?? false;
  final alreadyEnabled = prefs.getBool(_kNotificationsEnabledKey) ?? false;
  if (alreadyShown || alreadyEnabled || !context.mounted) return;

  await prefs.setBool(_kPromptShownKey, true);

  await showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isDismissible: true,
    builder: (_) => const _NotificationPromptSheet(),
  );
}

class _NotificationPromptSheet extends StatelessWidget {
  const _NotificationPromptSheet();

  Future<void> _enable(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kNotificationsEnabledKey, true);
    
    try {
      await Permission.notification.request();
    } catch (_) {}

    if (context.mounted) Navigator.pop(context);
  }

  static const List<Map<String, dynamic>> _benefits = [
    {'icon': Icons.chat_bubble_rounded, 'text': 'Know the moment a character replies'},
    {'icon': Icons.card_giftcard_rounded, 'text': 'Never miss your daily free coins'},
    {'icon': Icons.auto_stories_rounded, 'text': 'Hear about new stories first'},
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppTheme.primary.withOpacity(0.16)),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 24, offset: const Offset(0, -6)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle — the standard "this is a sheet, swipe it away"
            // affordance, centered above everything else.
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.16), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            FadeSlideIn(
              child: Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [AppTheme.primary.withOpacity(0.28), AppTheme.primary.withOpacity(0.05)],
                    ),
                  ),
                  child: Center(
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(color: AppTheme.primary.withOpacity(0.14), shape: BoxShape.circle),
                      child: const Icon(Icons.notifications_rounded, color: AppTheme.primary, size: 24),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FadeSlideIn(
              delay: const Duration(milliseconds: 40),
              child: Text(
                'Stay in the story',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textHigh, fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 4),
            FadeSlideIn(
              delay: const Duration(milliseconds: 60),
              child: Text(
                'Turn on notifications so you never miss what happens next.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5, height: 1.4),
              ),
            ),
            const SizedBox(height: 20),
            ..._benefits.asMap().entries.map((entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FadeSlideIn(
                    delay: Duration(milliseconds: 80 + entry.key * 40),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(color: AppTheme.primary.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
                          child: Icon(entry.value['icon'] as IconData, color: AppTheme.primary, size: 15),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            entry.value['text'] as String,
                            style: const TextStyle(color: AppTheme.textHigh, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                )),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                onPressed: () => _enable(context),
                child: const Text('Enable Notifications', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('Not now', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
