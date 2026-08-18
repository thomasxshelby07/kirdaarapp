import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'providers/auth_provider.dart';
import 'providers/catalog_provider.dart';
import 'providers/chat_provider.dart';
import 'providers/challenge_provider.dart';
import 'providers/library_provider.dart';
import 'theme/app_theme.dart';
import 'screens/splash_screen.dart';
import 'services/deep_link_service.dart';
import 'services/socket_service.dart';
import 'services/challenge_socket_service.dart';
import 'package:firebase_core/firebase_core.dart';

Future<void> main() async {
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
  await Firebase.initializeApp();

  final authProvider = AuthProvider();
  SocketService().setTokenProvider(({bool force = false}) => authProvider.getValidAccessToken(force: force));
  ChallengeSocketService().setTokenProvider(({bool force = false}) => authProvider.getValidAccessToken(force: force));

  runZonedGuarded(
    () {
      runApp(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: authProvider),
            ChangeNotifierProvider(create: (_) => CatalogProvider()),
            ChangeNotifierProvider(create: (_) => ChatProvider()),
            ChangeNotifierProvider(create: (_) => ChallengeProvider()),
            ChangeNotifierProvider(create: (_) => LibraryProvider()),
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

class KirdarApp extends StatefulWidget {
  const KirdarApp({super.key});

  @override
  State<KirdarApp> createState() => _KirdarAppState();
}

class _KirdarAppState extends State<KirdarApp> {
  // A global navigator key so DeepLinkService (a plain Dart class with no
  // BuildContext of its own — it's driven by a link stream, not a widget)
  // can push a screen in response to a tapped Share link regardless of
  // whichever screen happens to be on top when the link arrives.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      DeepLinkService.instance.init(_navigatorKey);
    });
  }

  @override
  void dispose() {
    DeepLinkService.instance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Kirdar',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const SplashScreen(),
    );
  }
}
