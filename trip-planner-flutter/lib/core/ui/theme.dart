import 'package:material_ui/material_ui.dart';

// Brand colours of the PWA (trip-planner-web/src/app/globals.css).
const brand = Color(0xFF0F766E);
const brandDark = Color(0xFF115E59);
const brandLight = Color(0xFFCCFBF1);
const canvas = Color(0xFFF8FAFC);
const ink = Color(0xFF111827);
const muted = Color(0xFF6B7280);
const line = Color(0xFFE5E7EB);
const danger = Color(0xFFB91C1C);
const warning = Color(0xFFB45309);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: brand).copyWith(
    primary: brand,
    onPrimary: Colors.white,
    primaryContainer: brandLight,
    onPrimaryContainer: brandDark,
    surface: Colors.white,
    error: danger,
  );
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: line));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: canvas,
    appBarTheme: const AppBarTheme(
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 1,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: line)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: const BorderSide(color: brand, width: 1.6)),
      errorBorder: border.copyWith(borderSide: const BorderSide(color: danger)),
      focusedErrorBorder: border.copyWith(borderSide: const BorderSide(color: danger, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        foregroundColor: ink,
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: brandLight,
      labelTextStyle: WidgetStatePropertyAll(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: line)),
      selectedColor: brand,
      secondarySelectedColor: brand,
      labelStyle: const TextStyle(fontSize: 13),
    ),
    dividerTheme: const DividerThemeData(color: line, space: 1),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}
