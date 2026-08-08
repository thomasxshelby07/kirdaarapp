import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'providers/auth_provider.dart';
import 'providers/catalog_provider.dart';
import 'providers/chat_provider.dart';
import 'providers/challenge_provider.dart';
import 'theme/app_theme.dart';
import 'screens/splash_screen.dart';

void main() {
  // Last line of defense for the "no raw error ever visible to a user"
  // requirement — everything else (friendlyErrorMessage, per-screen
  // try/catch) handles expected failures, but a genuinely unexpected
  // exception (a bug, not a network hiccup) used to either crash the app
  // outright or render Flutter's default red error screen, which prints
  // the raw exception type and message straight onto the device. Both are
  // replaced here: ErrorWidget.builder swaps the red screen for an on-brand
  // fallback card, and runZonedGuarded catches anything that still slips
  // past a widget's own build method, logging it (debugPrint only — never
  // shown) instead of taking the whole app down.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('[FlutterError] ${details.exceptionAsString()}');
  };

  ErrorWidget.builder = (FlutterErrorDetails details) {
    debugPrint('[ErrorWidget] ${details.exceptionAsString()}');
    return Material(
      color: AppTheme.background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: AppTheme.textFaint, size: 36),
              const SizedBox(height: 12),
              const Text(
                'Something went wrong on this screen.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  };

  WidgetsFlutterBinding.ensureInitialized();

  runZonedGuarded(
    () {
      runApp(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => CatalogProvider()),
            ChangeNotifierProvider(create: (_) => ChatProvider()),
            ChangeNotifierProvider(create: (_) => ChallengeProvider()),
          ],
          child: const KirdarApp(),
        ),
      );
    },
    (error, stack) {
      debugPrint('[Uncaught] $error\n$stack');
    },
  );
}

class KirdarApp extends StatelessWidget {
  const KirdarApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kirdar',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const SplashScreen(),
    );
  }
}
