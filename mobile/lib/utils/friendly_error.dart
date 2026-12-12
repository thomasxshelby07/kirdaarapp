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

  // Firebase/SMS Phone Auth specific overrides
  final fbMatch = RegExp(r'\[firebase_auth/([\w-]+)\]').firstMatch(raw);
  if (fbMatch != null) {
    final code = fbMatch.group(1);
    debugPrint('[friendly_error] Firebase Auth Code: $code');
    switch (code) {
      case 'too-many-requests':
        return 'Too many verification attempts. Please wait a few minutes and try again.';
      case 'quota-exceeded':
        return 'SMS quota exceeded for today. Please try again later or add a test number in Firebase Console.';
      case 'app-not-authorized':
      case 'invalid-app-credential':
      case 'missing-client-identifier':
        return 'App verification failed ($code). Please ensure SHA-256 is added in Firebase Console.';
      case 'invalid-phone-number':
        return 'Please enter a valid 10-digit mobile number.';
      case 'network-request-failed':
        return 'Network error. Please check your internet connection.';
      case 'user-disabled':
        return 'This account has been disabled in Firebase.';
      case 'session-expired':
        return 'Session expired. Please request a new OTP.';
      case 'invalid-verification-code':
        return 'Enter correct OTP';
      case 'invalid-verification-id':
        return 'OTP session expired. Please request a new OTP.';
      case 'unknown':
        final detail = raw.replaceFirst(RegExp(r'\[firebase_auth/[\w-]+\]\s*'), '').trim();
        if (detail.isNotEmpty && detail.length < 120 && !detail.toLowerCase().contains('internal error')) {
          return 'Verification failed: $detail';
        }
        return 'Verification failed (Play Integrity / SHA-256). Add SHA-256 in Firebase or use a test number.';
      default:
        return 'Verification failed ($code). Please try again.';
    }
  }

  if (lower.contains('operation-not-allowed') || lower.contains('operation_not_allowed') || lower.contains('region enabled')) {
    return 'SMS login is temporarily unavailable. Please try again later.';
  }
  if (lower.contains('blocked all requests') || lower.contains('too-many-requests') || lower.contains('unusual activity') || lower.contains('too many requests')) {
    return 'Too many verification attempts. Please wait a few minutes and try again.';
  }
  if (lower.contains('invalid-phone-number') || lower.contains('invalid phone number') || lower.contains('invalid-phone')) {
    return 'Please enter a valid 10-digit mobile number.';
  }
  if (lower.contains('network-request-failed')) {
    return 'Network error. Please check your internet connection and try again.';
  }
  if (lower.contains('quota-exceeded')) {
    return 'SMS quota exceeded. Please try again later.';
  }
  if (lower.contains('invalid-verification-id')) {
    return 'OTP session expired. Please request a new OTP.';
  }
  if (lower.contains('invalid-verification-code') || lower.contains('invalid-verification')) {
    return 'Enter correct OTP';
  }
  if (lower.contains('session-expired') || lower.contains('session expired')) {
    return 'Session expired. Please request a new OTP.';
  }
  if (lower.contains('captcha-check-failed') || lower.contains('app-not-authorized') || lower.contains('invalid-app-credential') || lower.contains('missing-client-identifier')) {
    return 'App verification failed. Please check Firebase Console SHA-256 configuration.';
  }
  if (lower.contains('user-disabled')) {
    return 'This account has been disabled. Please contact support.';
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
