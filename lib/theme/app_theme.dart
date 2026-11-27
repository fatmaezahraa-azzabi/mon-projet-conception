import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  // ── Ultra-light marine palette ──
  static const Color scaffoldBg    = Color(0xFFF0F8FF);  // Alice Blue
  static const Color surfaceLight  = Color(0xFFE8F4FD);  // very light sky
  static const Color surfaceMid   = Color(0xFFD6EEFB);  // light cerulean
  static const Color cardBg        = Color(0xFFFFFFFF);
  static const Color cardBorder   = Color(0xFFBDE0F5);  // soft blue border
  static const Color primary       = Color(0xFF0A8ED9);  // ocean blue
  static const Color primaryLight  = Color(0xFF5BC0F5);  // sky blue
  static const Color primaryDark   = Color(0xFF0870A8);  // deeper blue
  static const Color accent        = Color(0xFF00BCD4);  // teal accent
  static const Color cyan          = Color(0xFF00BCD4);  // keep compat
  static const Color teal          = Color(0xFF26A69A);
  static const Color greenAccent   = Color(0xFF4CAF50);
  static const Color pinkAccent    = Color(0xFFE91E63);
  static const Color orangeAccent  = Color(0xFFFF9800);
  static const Color textPrimary   = Color(0xFF1A3B5C);  // dark navy text
  static const Color textSecondary = Color(0xFF5A8BA8);  // muted blue text
  static const Color textMuted     = Color(0xFF90BDD6);
  static const Color textOnPrimary = Color(0xFFFFFFFF);

  // ── Backward-compatibility aliases for light theme ──
  static const Color midNavy       = surfaceLight;
  static const Color deepNavy      = surfaceLight;
  static const Color darkNavy      = surfaceLight;

  // ── Gradients ──
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF0A8ED9), Color(0xFF00BCD4)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient cyanGradient = LinearGradient(
    colors: [Color(0xFF0A8ED9), Color(0xFF00BCD4)],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  static const LinearGradient backgroundGradient = LinearGradient(
    colors: [Color(0xFFF0F8FF), Color(0xFFD6EEFB)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient headerGradient = LinearGradient(
    colors: [Color(0xFF0A8ED9), Color(0xFF5BC0F5)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient logoBadgeGradient = LinearGradient(
    colors: [Color(0xFF0A8ED9), Color(0xFF00BCD4)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // ── Theme Data ──
  static ThemeData get lightTheme {
    return ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: scaffoldBg,
      primaryColor: primary,
      colorScheme: const ColorScheme.light(
        primary: primary,
        secondary: accent,
        surface: cardBg,
        onPrimary: textOnPrimary,
        onSurface: textPrimary,
      ),
      textTheme: GoogleFonts.interTextTheme(
        ThemeData.light().textTheme,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
    );
  }

  // ── Card Decoration ──
  static BoxDecoration get glassCard => BoxDecoration(
    color: cardBg,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: cardBorder, width: 1),
    boxShadow: [
      BoxShadow(
        color: primary.withValues(alpha: 0.08),
        blurRadius: 20,
        offset: const Offset(0, 4),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.03),
        blurRadius: 8,
        offset: const Offset(0, 2),
      ),
    ],
  );

  static BoxDecoration get glassCardAccent => BoxDecoration(
    color: cardBg,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: primary.withValues(alpha: 0.2), width: 1),
    boxShadow: [
      BoxShadow(
        color: primary.withValues(alpha: 0.1),
        blurRadius: 24,
        offset: const Offset(0, 4),
      ),
    ],
  );

  // ── Input Decoration ──
  static InputDecoration inputDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: GoogleFonts.inter(
      color: textMuted,
      fontSize: 14,
    ),
    filled: true,
    fillColor: surfaceLight,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: cardBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: cardBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: primary, width: 1.5),
    ),
  );
}
