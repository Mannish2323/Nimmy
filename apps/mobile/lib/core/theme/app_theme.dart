import 'package:flutter/material.dart';

abstract final class NimmyColors {
  // Ghibli Studio Twilight & Gouache Palette
  static const Color voidBlack = Color(0xFF070B14);
  static const Color background = Color(0xFF0B101D);
  static const Color surface = Color(0xFF131C2E);
  static const Color surfaceRaised = Color(0xFF1A253C);
  static const Color surfaceSoft = Color(0xFF222F4C);
  static const Color border = Color(0x33F59E0B);
  static const Color borderBright = Color(0x55FBBF24);

  // Ghibli Natural Color Accents
  static const Color amber = Color(0xFFF59E0B);
  static const Color amberLantern = Color(0xFFFBBF24);
  static const Color green = Color(0xFF10B981);
  static const Color meadow = Color(0xFF34D399);
  static const Color cyan = Color(0xFF38BDF8);
  static const Color sky = Color(0xFF0284C7);
  static const Color red = Color(0xFFF43F5E);
  static const Color terracotta = Color(0xFFEA580C);
  static const Color purple = Color(0xFF8B5CF6);
  static const Color purpleLight = Color(0xFFC084FC);
  static const Color purpleDark = Color(0xFF6366F1);
  static const Color indigo = Color(0xFF4F46E5);
  static const Color pink = Color(0xFFFB7185);

  static const Color parchment = Color(0xFFF7F4EE);
  static const Color ink = Color(0xFF1C1917);

  static const Color textPrimary = Color(0xFFFAF8F5);
  static const Color textSecondary = Color(0xFFCBD5E1);
  static const Color textMuted = Color(0xFF94A3B8);

  static const Color amberGlow = Color(0x55F59E0B);
  static const Color purpleGlow = Color(0x558B5CF6);

  static const LinearGradient primaryGradient = LinearGradient(
    colors: [amber, terracotta, purpleDark],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

abstract final class NimmySpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double hero = 48;
}

abstract final class NimmyRadius {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 24;
  static const double pill = 999;
}

abstract final class NimmyDurations {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration medium = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 520);
}

class NimmyTheme {
  static ThemeData get darkTheme {
    const scheme = ColorScheme.dark(
      primary: NimmyColors.purple,
      secondary: NimmyColors.cyan,
      surface: NimmyColors.surface,
      error: NimmyColors.red,
      onPrimary: Colors.white,
      onSecondary: NimmyColors.voidBlack,
      onSurface: NimmyColors.textPrimary,
      onError: Colors.white,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: NimmyColors.background,
      splashFactory: InkSparkle.splashFactory,
    );

    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        displayLarge: const TextStyle(
          fontSize: 36,
          height: 1.05,
          fontWeight: FontWeight.w700,
          letterSpacing: -1.2,
          color: NimmyColors.textPrimary,
        ),
        headlineLarge: const TextStyle(
          fontSize: 27,
          height: 1.15,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          color: NimmyColors.textPrimary,
        ),
        headlineMedium: const TextStyle(
          fontSize: 21,
          height: 1.2,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: NimmyColors.textPrimary,
        ),
        titleLarge: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: NimmyColors.textPrimary,
        ),
        titleMedium: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: NimmyColors.textPrimary,
        ),
        bodyLarge: const TextStyle(
          fontSize: 16,
          height: 1.45,
          color: NimmyColors.textPrimary,
        ),
        bodyMedium: const TextStyle(
          fontSize: 14,
          height: 1.45,
          color: NimmyColors.textSecondary,
        ),
        bodySmall: const TextStyle(
          fontSize: 12,
          height: 1.35,
          color: NimmyColors.textMuted,
        ),
        labelLarge: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: NimmyColors.textPrimary,
        ),
      ),
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: NimmyColors.textPrimary,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: NimmyColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NimmyRadius.lg),
          side: const BorderSide(color: NimmyColors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: NimmyColors.surfaceRaised,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: NimmySpacing.md,
          vertical: NimmySpacing.md,
        ),
        hintStyle: const TextStyle(color: NimmyColors.textMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NimmyRadius.md),
          borderSide: const BorderSide(color: NimmyColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NimmyRadius.md),
          borderSide: const BorderSide(color: NimmyColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NimmyRadius.md),
          borderSide: const BorderSide(color: NimmyColors.purple, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NimmyRadius.md),
          borderSide: const BorderSide(color: NimmyColors.red),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: NimmySpacing.lg),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NimmyRadius.md),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          foregroundColor: NimmyColors.textPrimary,
          side: const BorderSide(color: NimmyColors.borderBright),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NimmyRadius.md),
          ),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: NimmyColors.border,
        thickness: 1,
        space: 1,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: NimmyColors.surface,
        modalBackgroundColor: NimmyColors.surface,
        showDragHandle: true,
        dragHandleColor: NimmyColors.borderBright,
      ),
    );
  }
}
