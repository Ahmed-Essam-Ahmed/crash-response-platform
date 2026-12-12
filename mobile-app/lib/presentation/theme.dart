// SafeDrive look — direction A "Emergency bold" (brand/tokens.json):
// red for brand and urgency, ink (near-black) for the main action, green for
// "done"; Archivo for titles, Inter for text; 10 px corners.

import 'package:flutter/material.dart';

class AppColors {
  static const brand = Color(0xFFE5322D); // SafeDrive red
  static const brandDark = Color(0xFFB8231F);
  static const ink = Color(0xFF141414);
  static const ok = Color(0xFF19B37A);
  static const warn = Color(0xFFE0960C);
  static const danger = Color(0xFFE5322D);
  static const grey50 = Color(0xFFF6F6F5);
  static const grey100 = Color(0xFFEDEDEB);
  static const grey200 = Color(0xFFDEDEDB);
  static const grey600 = Color(0xFF5F5F5C);
}

const double kRadius = 10;
const _display = 'Archivo';
const _text = 'Inter';

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: AppColors.brand, brightness: brightness);
  final scheme = base.copyWith(
    primary: dark ? Colors.white : AppColors.ink,
    onPrimary: dark ? AppColors.ink : Colors.white,
    secondary: AppColors.brand,
    onSecondary: Colors.white,
    tertiary: AppColors.ok,
    error: AppColors.danger,
    onError: Colors.white,
    surface: dark ? const Color(0xFF121212) : Colors.white,
    onSurface: dark ? const Color(0xFFF5F5F4) : AppColors.ink,
    onSurfaceVariant: dark ? const Color(0xFFA3A3A0) : AppColors.grey600,
    surfaceContainerLowest: dark ? const Color(0xFF0E0E0E) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF181818) : AppColors.grey50,
    surfaceContainer: dark ? const Color(0xFF1C1C1C) : AppColors.grey50,
    surfaceContainerHigh: dark ? const Color(0xFF202020) : AppColors.grey50,
    surfaceContainerHighest: dark ? const Color(0xFF2A2A28) : AppColors.grey100,
    secondaryContainer: dark ? const Color(0xFF3A1715) : const Color(0xFFFDECEB),
    onSecondaryContainer: dark ? const Color(0xFFFF8A84) : AppColors.brandDark,
    outline: dark ? const Color(0xFF42423F) : AppColors.grey200,
    outlineVariant: dark ? const Color(0xFF2E2E2C) : const Color(0xFFE9E9E6),
  );

  final typography = Typography.material2021(platform: TargetPlatform.android);
  final baseText = (dark ? typography.white : typography.black).apply(
    fontFamily: _text,
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );
  TextStyle? title(TextStyle? s, {double spacing = -0.4}) =>
      s?.copyWith(fontFamily: _display, fontWeight: FontWeight.w800, letterSpacing: spacing);
  final textTheme = baseText.copyWith(
    displayLarge: title(baseText.displayLarge, spacing: -1.2),
    displayMedium: title(baseText.displayMedium, spacing: -1),
    displaySmall: title(baseText.displaySmall, spacing: -0.8),
    headlineLarge: title(baseText.headlineLarge),
    headlineMedium: title(baseText.headlineMedium),
    headlineSmall: title(baseText.headlineSmall),
    titleLarge: title(baseText.titleLarge, spacing: -0.2),
    titleMedium: baseText.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    labelLarge: baseText.labelLarge?.copyWith(fontWeight: FontWeight.w700),
  );

  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadius));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: _text,
    textTheme: textTheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF0E0E0E) : AppColors.grey50,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: dark ? const Color(0xFF0E0E0E) : AppColors.grey50,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kRadius),
        side: BorderSide(color: scheme.outline),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        textStyle: const TextStyle(fontFamily: _text, fontSize: 16, fontWeight: FontWeight.w700),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        foregroundColor: scheme.onSurface,
        backgroundColor: scheme.surface,
        side: BorderSide(color: scheme.outline),
        textStyle: const TextStyle(fontFamily: _text, fontSize: 15, fontWeight: FontWeight.w600),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.onSurface,
        textStyle: const TextStyle(fontFamily: _text, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadius)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(kRadius),
        borderSide: BorderSide(color: scheme.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(kRadius),
        borderSide: BorderSide(color: scheme.onSurface, width: 1.6),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.ok : null),
    ),
    chipTheme: ChipThemeData(shape: shape),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: const TextStyle(fontFamily: _text, color: Colors.white),
      shape: shape,
    ),
  );
}
