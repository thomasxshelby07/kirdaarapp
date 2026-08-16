import 'package:flutter/foundation.dart';

/// Converts any error/exception this app might throw — a dropped socket, a
/// timed-out request, a 401 from an expired session, a malformed response,
/// or anything unanticipated — into a short, calm, user-facing sentence.
/// The real technical error (SocketException, stack trace, raw HTTP body,
/// whatever it is) is never returned to a caller for display; it's only
/// ever logged here via debugPrint, which is exactly the "log internally,
/// never expose to the user" split the app needs everywhere it talks to
/// the network — login, story/challenge chat, catalog, wallet, comments,
/// profile, all of it.
///
/// One nuance: ApiService already throws clean, short, backend-authored
/// messages for expected failures — `Exception('Invalid credentials')`,
/// `Exception('Not enough coins')`, etc. Those are exactly what the user
/// should see, so they pass through unchanged (after stripping the Dart
/// `Exception: ` prefix). Only text that actually looks technical — a raw
/// SocketException, a stack trace, connection internals — gets replaced.
String friendlyErrorMessage(Object error, {String action = 'that'}) {
  final raw = error.toString();
  debugPrint('[friendly_error] Handling error for "$action": $raw');

  final lower = raw.toLowerCase();

  // Firebase/SMS Phone Auth specific overrides to hide raw technical details
  if (lower.contains('operation-not-allowed') || lower.contains('operation_not_allowed') || lower.contains('region enabled')) {
    return 'SMS login is temporarily unavailable. Please try again later.';
  }
  if (lower.contains('blocked all requests') || lower.contains('too-many-requests') || lower.contains('unusual activity') || lower.contains('too many requests')) {
    return 'Too many verification attempts. Please wait a few minutes and try again.';
  }
  if (lower.contains('invalid-phone-number') || lower.contains('invalid phone number') || lower.contains('invalid-phone')) {
    return 'Please enter a valid 10-digit mobile number.';
  }
  if (lower.contains('invalid-verification-code') || lower.contains('session-expired') || lower.contains('session expired') || lower.contains('invalid-verification')) {
    if (action.toLowerCase().contains('otp') || action.toLowerCase().contains('phone') || action.toLowerCase().contains('verification')) {
      return 'Enter correct OTP';
    }
    return 'Try again later';
  }

  if (lower.contains('taking long time') || lower.contains('longer than expected') || lower.contains('watchdog') || lower.contains('timeout')) {
    return 'Connection timed out. Please tap to retry.';
  }

  // Any other Firebase Auth error code (e.g. [firebase_auth/internal-error],
  // [firebase_auth/quota-exceeded], [firebase_auth/network-request-failed])
  // that isn't one of the specific cases handled above. Without this, an
  // uncommon code fell through every check below and, being under 120
  // chars, got shown to the user nearly verbatim — a real (if rare) raw
  // technical-error leak on the login/OTP screens.
  if (RegExp(r'\[firebase_auth/[\w-]+\]').hasMatch(raw)) {
    return 'Something went wrong. Please try again.';
  }

  final looksTechnical = lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('handshakeexception') ||
      lower.contains('httpexception') ||
      lower.contains('formatexception') ||
      lower.contains('timeoutexception') ||
      lower.contains('stacktrace') ||
      lower.contains('os error') ||
      lower.contains('errno') ||
      lower.contains('address =') ||
      lower.contains('uri=') ||
      lower.contains('http://') ||
      lower.contains('https://') ||
      lower.contains('.dart') ||
      lower.contains('null check operator') ||
      lower.contains('type \'') ||
      lower.contains('is not a subtype');

  if (looksTechnical) {
    if (lower.contains('socketexception') ||
        lower.contains('connection refused') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('clientexception')) {
      return 'Try again later';
    }
    if (lower.contains('timeoutexception') || lower.contains('timed out')) {
      return 'Try again later';
    }
    return 'Try again later';
  }

  // Not technical-looking — likely one of our own clean, short,
  // backend-authored messages (e.g. "Invalid credentials", "Not enough
  // coins"). Strip Dart's "Exception: " wrapper and show it as-is, but only
  // if it's actually short; a long non-technical string is still safer
  // shown generically than risking an accidental info leak.
  final cleaned = raw.replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
  if (cleaned.isNotEmpty && cleaned.length <= 120) {
    return cleaned;
  }

  return 'Try again later';
}
