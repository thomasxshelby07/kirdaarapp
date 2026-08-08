import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

// Local-only state for now — this app has no push-notification plugin
// wired up yet (no firebase_messaging / permission_handler in pubspec.yaml,
// and adding one needs a `flutter pub get` + native project changes this
// workflow doesn't run). "Enable Notifications" here records the user's
// intent and dismisses the prompt so the UI/UX is complete and ready; the
// actual OS-level permission request and push wiring is a follow-up once a
// notifications plugin is added.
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
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.notifications_rounded, color: AppTheme.primary, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Turn on notifications', style: TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text('Enable notifications to stay updated.', style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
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
