import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/asset_or_fallback.dart';
import 'auth_screen.dart';
import 'catalog_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  // One controller drives the whole intro — logo fades, scales, and settles
  // upward into place, then the tagline fades in right behind it. Just two
  // beats, both fast: the brief was "modern, smooth, fast, premium, clean —
  // nothing overly complicated, no excessive glow or flashy effects."
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  late final Animation<double> _markOpacity =
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.5, curve: Curves.easeOut));
  late final Animation<double> _markScale =
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.62, curve: Curves.easeOutCubic));
  late final Animation<double> _markSlide =
      CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.62, curve: Curves.easeOutCubic));
  late final Animation<double> _taglineOpacity =
      CurvedAnimation(parent: _controller, curve: const Interval(0.55, 1.0, curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _checkAuth();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _checkAuth() async {
    await Future.delayed(const Duration(seconds: 2));
    if (!mounted) return;

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    await authProvider.init();

    if (!mounted) return;

    if (authProvider.isAuthenticated) {
      // Start the socket handshake now, while the player is still looking
      // at the splash screen, instead of waiting for the moment they tap
      // Begin Story. By the time they've browsed to a story and tapped in,
      // the connection has had seconds (often the whole splash delay) to
      // finish, not milliseconds. chatProvider is captured synchronously
      // (before the route changes) so the .then() below never touches a
      // context that may no longer be mounted.
      final chatProvider = Provider.of<ChatProvider>(context, listen: false);
      authProvider.getValidAccessToken().then((token) {
        if (token != null) chatProvider.ensureConnected(token);
      });

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const CatalogScreen()),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AuthScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Custom background image once uploaded; a pure-black canvas
          // until then — never a generic gradient/stock look.
          AssetOrFallback(
            assetPath: KirdaarAssets.splashBackground,
            fit: BoxFit.cover,
            fallback: Container(color: Colors.black),
          ),
          // The uploaded background is a dense poster-grid collage. Per
          // updated direction, the background should read distinctly
          // subtle/dark rather than a background image with a light tint
          // over it — 0.55 still read as "too visible" in practice, so this
          // is a deliberately heavier veil (0.78) across the whole image,
          // with extra darkening concentrated behind the logo (the radial
          // gradient below) so it stands out clearly. The image itself is
          // never cropped or distorted, just dimmed — enough of it still
          // shows through at the edges to give the screen depth, it just no
          // longer competes with the logo/tagline for attention.
          Container(color: Colors.black.withOpacity(0.78)),
          Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 0.75,
                colors: [Colors.black87, Colors.transparent],
                stops: [0.0, 1.0],
              ),
            ),
          ),
          Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Opacity(
                      opacity: _markOpacity.value,
                      child: Transform.translate(
                        // Settles upward into place from a small offset
                        // rather than just fading/scaling flatly in place —
                        // the bit of motion is what reads as "premium
                        // animation" instead of a static logo appearing.
                        offset: Offset(0, 14 * (1 - _markSlide.value)),
                        child: Transform.scale(
                          scale: 0.9 + (0.1 * _markScale.value),
                          // The real logo image, sized up per updated
                          // direction so it reads clearly against the now-
                          // darker background. Same fade+scale+slide
                          // entrance animation whether the real asset or
                          // the text fallback renders, so nothing about the
                          // "smooth, premium animation" ask depends on the
                          // asset actually being bundled.
                          child: AssetOrFallback(
                            assetPath: KirdaarAssets.logo,
                            width: 268,
                            fit: BoxFit.contain,
                            fallback: ShaderMask(
                              shaderCallback: (bounds) => const LinearGradient(
                                colors: [Color(0xFF2A2A2A), AppTheme.primary, AppTheme.primaryLight],
                                stops: [0.0, 0.55, 1.0],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ).createShader(bounds),
                              blendMode: BlendMode.srcIn,
                              child: Text(
                                'KIRDAAR',
                                style: GoogleFonts.playfairDisplay(
                                  fontSize: 52,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 6,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Small, balanced gap straight to the tagline — no
                    // divider line between them anymore, per updated
                    // direction.
                    const SizedBox(height: 12),
                    Opacity(
                      opacity: _taglineOpacity.value,
                      child: const Text(
                        'STORIES THAT RESPOND TO YOU',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 2.2,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
