import 'package:flutter/material.dart';

ThemeMode parseThemeMode(String raw) {
  return switch (raw.trim().toLowerCase()) {
    'light' => ThemeMode.light,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };
}

class AppTheme {
  static const _darkCanvas = Color(0xFF0B0D14);
  static const _darkSurface = Color(0xFF141824);
  static const _darkSurfaceHigh = Color(0xFF1C2233);
  static const _darkBorder = Color(0xFF262E42);

  static const _lightCanvas = Color(0xFFF5F6FA);
  static const _lightSurface = Color(0xFFFFFFFF);
  static const _lightSurfaceHigh = Color(0xFFECEFF6);
  static const _lightBorder = Color(0xFFE0E4EE);

  static ThemeData get dark {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFF8B6EFF),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFF28204E),
      onPrimaryContainer: Color(0xFFE2DBFF),
      secondary: Color(0xFFFF5C7A),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFF3D1C2B),
      onSecondaryContainer: Color(0xFFFFD9DF),
      tertiary: Color(0xFFF59E0B),
      onTertiary: Color(0xFF1E1400),
      tertiaryContainer: Color(0xFF3A2A09),
      onTertiaryContainer: Color(0xFFFDE68A),
      error: Color(0xFFFF6B6B),
      onError: Color(0xFF2B0000),
      errorContainer: Color(0xFF4B161B),
      onErrorContainer: Color(0xFFFFDADA),
      surface: _darkSurface,
      onSurface: Color(0xFFF2F4F8),
      onSurfaceVariant: Color(0xFF9AA4BC),
      outline: Color(0xFF3A435C),
      outlineVariant: _darkBorder,
      surfaceContainerLowest: Color(0xFF080A10),
      surfaceContainerLow: Color(0xFF111520),
      surfaceContainer: _darkSurface,
      surfaceContainerHigh: _darkSurfaceHigh,
      surfaceContainerHighest: Color(0xFF242B40),
    );
    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _darkCanvas,
      borderColor: _darkBorder,
    );
  }

  static ThemeData get light {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFF6344F5),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFECE8FF),
      onPrimaryContainer: Color(0xFF23136B),
      secondary: Color(0xFFE11D48),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFFFE4EA),
      onSecondaryContainer: Color(0xFF6E0820),
      tertiary: Color(0xFFD97706),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFFEF3C7),
      onTertiaryContainer: Color(0xFF683300),
      error: Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF7F1D1D),
      surface: _lightSurface,
      onSurface: Color(0xFF111827),
      onSurfaceVariant: Color(0xFF5A647B),
      outline: Color(0xFFBDC5D6),
      outlineVariant: _lightBorder,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFF9FAFD),
      surfaceContainer: _lightSurface,
      surfaceContainerHigh: _lightSurfaceHigh,
      surfaceContainerHighest: Color(0xFFE3E7F2),
    );
    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _lightCanvas,
      borderColor: _lightBorder,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required Color borderColor,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scaffoldBg,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? _darkSurfaceHigh : _lightSurfaceHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(56, 44),
          side: BorderSide(color: borderColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: borderColor),
      ),
      dividerTheme: DividerThemeData(color: borderColor, thickness: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderColor),
        ),
      ),
    );
  }
}
