import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  // ─── True-Black & Refined Gold Palette (v3 — premium/immersive pass) ───────
  // Neutral, zero-blue-tint blacks/grays. Every "surface" step is a pure
  // luminance step up from `background`, never a hue shift, so the whole
  // app reads as one consistent black-and-gold material instead of the
  // old navy-tinted dark theme.
  static const Color background = Color(0xFF050506);       // Near-black base canvas (avoids OLED smear of pure #000)
  static const Color surface = Color(0xFF121212);          // Neutral elevated surface (cards, bars)
  static const Color surfaceElevated = Color(0xFF1A1A1A);  // One step up (sheets, overlays, inputs)
  static const Color cardBg = Color(0xFF151515);           // Sleek neutral card background
  static const Color divider = Color(0x14FFFFFF);          // Hairline border, ~8% white

  static const Color primary = Color(0xFFFFB800);          // Rich premium gold accent
  static const Color primaryLight = Color(0xFFFFD666);     // Light gold (highlights)
  static const Color secondary = Color(0xFFC98A00);        // Deep amber (gradients, pressed states)
  static const Color accentCyan = Color(0xFF38BDF8);       // Reserved secondary accent (rare use)

  static const Color textHigh = Color(0xFFFFFFFF);         // Primary text — pure white
  static const Color textMuted = Color(0xFF9A9A9A);        // Neutral gray secondary text
  static const Color textFaint = Color(0xFF636363);        // Tertiary/disabled text
  static const Color narrationText = Color(0xFFB9B9B9);    // Italic narration — neutral gray

  static const Color userBubble = Color(0xFF1C1C1C);       // Neutral dark user bubble
  static const Color aiBubble = Color(0xFF121212);         // Neutral dark AI/story card

  static const Color success = Color(0xFF22C55E);
  static const Color danger = Color(0xFFEF4444);

  static ThemeData get darkTheme {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      primaryColor: primary,
      splashColor: primary.withOpacity(0.08),
      highlightColor: Colors.transparent,
      colorScheme: const ColorScheme.dark(
        primary: primary,
        secondary: secondary,
        surface: surface,
        error: danger,
      ),
      textTheme: GoogleFonts.outfitTextTheme(ThemeData.dark().textTheme).copyWith(
        displayLarge: GoogleFonts.outfit(color: textHigh, fontWeight: FontWeight.bold, fontSize: 32),
        titleLarge: GoogleFonts.outfit(color: textHigh, fontWeight: FontWeight.w600, fontSize: 20),
        bodyLarge: GoogleFonts.outfit(color: textHigh, fontSize: 16),
        bodyMedium: GoogleFonts.outfit(color: textMuted, fontSize: 14),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        elevation: 0,
        centerTitle: false,
      ),
      dividerColor: divider,
    );
  }

  /// Premium gold gradient reused across primary CTAs/badges for consistency.
  static const LinearGradient goldGradient = LinearGradient(
    colors: [primaryLight, primary, secondary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
