import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// The one "something went wrong" view used everywhere a screen needs to
/// show a failed load/action instead of silently doing nothing or — worse
/// — a raw exception string. Always a friendly message (see
/// utils/friendly_error.dart, which is what should produce the `message`
/// passed in here) plus a clear action, never a stack trace.
class ErrorStateView extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;
  final IconData icon;
  // Compact renders inline (for a card/section that failed to load inside
  // an otherwise-fine screen); non-compact fills the available space (for
  // a screen whose entire content failed to load).
  final bool compact;

  const ErrorStateView({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'Retry',
    this.icon = Icons.wifi_off_rounded,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: compact ? 30 : 42, color: AppTheme.textFaint),
        SizedBox(height: compact ? 10 : 14),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.textMuted, fontSize: compact ? 12.5 : 14, height: 1.4),
        ),
        if (onRetry != null) ...[
          SizedBox(height: compact ? 12 : 18),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: Text(retryLabel),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.primary,
              side: BorderSide(color: AppTheme.primary.withOpacity(0.4)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ],
    );

    if (compact) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16), child: content);
    }
    return Center(
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 32), child: content),
    );
  }
}
