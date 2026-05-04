import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  // Brand colors
  static const Color primary = Color(0xFF00D9FF);
  static const Color secondary = Color(0xFF7C3AED);
  static const Color accent = Color(0xFF06FFA5);
  static const Color danger = Color(0xFFFF4757);
  static const Color warning = Color(0xFFFFD32A);

  // Background
  static const Color bgDark = Color(0xFF050A13);
  static const Color bgCard = Color(0xFF0D1A2D);
  static const Color bgCardLight = Color(0xFF102040);
  static const Color bgSurface = Color(0xFF0A1628);

  // Text
  static const Color textPrimary = Color(0xFFE8F4FD);
  static const Color textSecondary = Color(0xFF8DAABF);
  static const Color textMuted = Color(0xFF4A6080);

  // Sensor colors
  static const Color colorCpm = Color(0xFFFF6B6B);
  static const Color colorPressure = Color(0xFF4ECDC4);
  static const Color colorTemp = Color(0xFFFFE66D);
  static const Color colorAngle = Color(0xFFA29BFE);
  static const Color colorGps = Color(0xFF55EFC4);

  static ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: bgDark,
    colorScheme: const ColorScheme.dark(
      primary: primary,
      secondary: secondary,
      surface: bgCard,
      onPrimary: bgDark,
      onSecondary: Colors.white,
    ),
    textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme).copyWith(
      displayLarge: GoogleFonts.orbitron(color: textPrimary, fontWeight: FontWeight.bold),
      displayMedium: GoogleFonts.orbitron(color: textPrimary, fontWeight: FontWeight.bold),
      headlineLarge: GoogleFonts.inter(color: textPrimary, fontWeight: FontWeight.w700),
      headlineMedium: GoogleFonts.inter(color: textPrimary, fontWeight: FontWeight.w600),
      bodyLarge: GoogleFonts.inter(color: textPrimary),
      bodyMedium: GoogleFonts.inter(color: textSecondary),
      labelLarge: GoogleFonts.inter(color: textPrimary, fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: GoogleFonts.orbitron(
        color: textPrimary,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      iconTheme: const IconThemeData(color: primary),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: bgDark,
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 16),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: bgCard,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF1E3A5F), width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF1E3A5F), width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: primary, width: 2),
      ),
      labelStyle: GoogleFonts.inter(color: textSecondary),
      hintStyle: GoogleFonts.inter(color: textMuted),
    ),
    cardTheme: CardThemeData(
      color: bgCard,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFF1A3050), width: 1),
      ),
    ),
  );

  // Gradient decorations
  static BoxDecoration glassCard({Color? borderColor}) => BoxDecoration(
        color: bgCard.withOpacity(0.8),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor ?? const Color(0xFF1E3A5F), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: primary.withOpacity(0.05),
            blurRadius: 20,
            spreadRadius: 1,
          ),
        ],
      );

  static BoxDecoration sensorCard(Color color) => BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            bgCard,
            color.withOpacity(0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.3), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.1),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      );

  static LinearGradient primaryGradient = const LinearGradient(
    colors: [primary, Color(0xFF0093B8)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static LinearGradient bgGradient = const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF070E1F), Color(0xFF050A13)],
  );

  static InputDecoration inputDecoration(String label, IconData icon) => InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: primary, size: 20),
      );
}
