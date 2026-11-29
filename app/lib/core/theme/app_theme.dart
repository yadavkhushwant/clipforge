import 'package:flutter/material.dart';

ThemeMode parseThemeMode(String raw) {
  return switch (raw.trim().toLowerCase()) {
    'light' => ThemeMode.light,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };
}

@immutable
class StudioThemeColors extends ThemeExtension<StudioThemeColors> {
  const StudioThemeColors({
    required this.brandStart,
    required this.brandEnd,
    required this.aiStart,
    required this.aiEnd,
    required this.success,
    required this.warning,
    required this.glassFill,
    required this.glassBorder,
  });

  final Color brandStart;
  final Color brandEnd;
  final Color aiStart;
  final Color aiEnd;
  final Color success;
  final Color warning;
  final Color glassFill;
  final Color glassBorder;

  LinearGradient get brandGradient => LinearGradient(
    colors: [brandStart, brandEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  LinearGradient get aiGradient => LinearGradient(
    colors: [aiStart, aiEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const darkDefaults = StudioThemeColors(
    brandStart: Color(0xFFFF3B6B),
    brandEnd: Color(0xFFFF7A45),
    aiStart: Color(0xFF06B6D4),
    aiEnd: Color(0xFF3B82F6),
    success: Color(0xFF10B981),
    warning: Color(0xFFF59E0B),
    glassFill: Color(0x0FFFFFFF),
    glassBorder: Color(0x1AFFFFFF),
  );

  static const lightDefaults = StudioThemeColors(
    brandStart: Color(0xFFE11D48),
    brandEnd: Color(0xFFF97316),
    aiStart: Color(0xFF0284C7),
    aiEnd: Color(0xFF2563EB),
    success: Color(0xFF059669),
    warning: Color(0xFFD97706),
    glassFill: Color(0x0A000000),
    glassBorder: Color(0x16000000),
  );

  static StudioThemeColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<StudioThemeColors>() ??
        (theme.brightness == Brightness.dark ? darkDefaults : lightDefaults);
  }

  @override
  StudioThemeColors copyWith({
    Color? brandStart,
    Color? brandEnd,
    Color? aiStart,
    Color? aiEnd,
    Color? success,
    Color? warning,
    Color? glassFill,
    Color? glassBorder,
  }) {
    return StudioThemeColors(
      brandStart: brandStart ?? this.brandStart,
      brandEnd: brandEnd ?? this.brandEnd,
      aiStart: aiStart ?? this.aiStart,
      aiEnd: aiEnd ?? this.aiEnd,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      glassFill: glassFill ?? this.glassFill,
      glassBorder: glassBorder ?? this.glassBorder,
    );
  }

  @override
  StudioThemeColors lerp(ThemeExtension<StudioThemeColors>? other, double t) {
    if (other is! StudioThemeColors) {
      return this;
    }
    return StudioThemeColors(
      brandStart: Color.lerp(brandStart, other.brandStart, t)!,
      brandEnd: Color.lerp(brandEnd, other.brandEnd, t)!,
      aiStart: Color.lerp(aiStart, other.aiStart, t)!,
      aiEnd: Color.lerp(aiEnd, other.aiEnd, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
    );
  }
}

class AppTheme {
  // Graphite Studio (Dark)
  static const _darkCanvas = Color(0xFF0B0B10);
  static const _darkSurface = Color(0xFF13131A);
  static const _darkSurfaceHigh = Color(0xFF1C1C26);
  static const _darkBorder = Color(0x17FFFFFF);

  // Studio Light
  static const _lightCanvas = Color(0xFFF6F7FB);
  static const _lightSurface = Color(0xFFFFFFFF);
  static const _lightSurfaceHigh = Color(0xFFEEF0F6);
  static const _lightBorder = Color(0x14000000);

  static ThemeData get dark {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFFFF4D6D),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFF331823),
      onPrimaryContainer: Color(0xFFFFD8DF),
      secondary: Color(0xFF38BDF8),
      onSecondary: Color(0xFF041E2B),
      secondaryContainer: Color(0xFF132635),
      onSecondaryContainer: Color(0xFFBAE6FD),
      tertiary: Color(0xFF10B981),
      onTertiary: Color(0xFF042F1E),
      tertiaryContainer: Color(0xFF0D2B20),
      onTertiaryContainer: Color(0xFFA7F3D0),
      error: Color(0xFFF87171),
      onError: Color(0xFF2B0909),
      errorContainer: Color(0xFF3A161A),
      onErrorContainer: Color(0xFFFECACA),
      surface: _darkSurface,
      onSurface: Color(0xFFF5F6FA),
      onSurfaceVariant: Color(0xFFA0A5B8),
      outline: Color(0xFF393A4D),
      outlineVariant: Color(0xFF252634),
      surfaceContainerLowest: Color(0xFF08080C),
      surfaceContainerLow: Color(0xFF16161F),
      surfaceContainer: _darkSurface,
      surfaceContainerHigh: _darkSurfaceHigh,
      surfaceContainerHighest: Color(0xFF252636),
    );
    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _darkCanvas,
      borderColor: _darkBorder,
      studioColors: StudioThemeColors.darkDefaults,
    );
  }

  static ThemeData get light {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFFE11D48),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFFFE4EC),
      onPrimaryContainer: Color(0xFF6B0B24),
      secondary: Color(0xFF0284C7),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFE0F2FE),
      onSecondaryContainer: Color(0xFF083954),
      tertiary: Color(0xFF059669),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFD1FAE5),
      onTertiaryContainer: Color(0xFF064E3B),
      error: Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF7F1D1D),
      surface: _lightSurface,
      onSurface: Color(0xFF10121A),
      onSurfaceVariant: Color(0xFF64697B),
      outline: Color(0xFFBFC4D4),
      outlineVariant: Color(0xFFE2E5EE),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFFBFBFE),
      surfaceContainer: _lightSurface,
      surfaceContainerHigh: _lightSurfaceHigh,
      surfaceContainerHighest: Color(0xFFE4E7F0),
    );
    return _buildTheme(
      scheme: scheme,
      scaffoldBg: _lightCanvas,
      borderColor: _lightBorder,
      studioColors: StudioThemeColors.lightDefaults,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required Color borderColor,
    required StudioThemeColors studioColors,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      extensions: [studioColors],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: scaffoldBg,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 19,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.45,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF171720) : const Color(0xFFEFF1F7),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.secondary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(56, 44),
          foregroundColor: scheme.onSurface,
          backgroundColor: studioColors.glassFill,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          side: BorderSide(color: studioColors.glassBorder),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.secondary,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          side: WidgetStatePropertyAll(BorderSide(color: borderColor)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.primary;
            }
            return scheme.surfaceContainerHigh;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return scheme.onPrimary;
            }
            return scheme.onSurfaceVariant;
          }),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: studioColors.glassFill,
        selectedColor: scheme.primaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        shape: const StadiumBorder(),
        side: BorderSide(color: borderColor),
        labelStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return scheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return studioColors.brandStart;
          }
          return scheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStatePropertyAll(borderColor),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        side: BorderSide(color: scheme.outline, width: 1.5),
      ),
      dividerTheme: DividerThemeData(color: borderColor, thickness: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: studioColors.glassBorder),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? const Color(0xFF1F202D)
            : const Color(0xFF161822),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
