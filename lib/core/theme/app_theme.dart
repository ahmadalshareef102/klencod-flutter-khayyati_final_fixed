import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../constants.dart';

/// هوية مركز تعز: عنابي وذهبي وأسود.
class Brand {
  static const burgundy = Color(0xFF7A1531);
  static const burgundyDeep = Color(0xFF4A0D1E);
  static const rose = Color(0xFF8A2A55);
  static const gold = Color(0xFFC9A24A);
  static const goldSoft = Color(0xFFE3C67B);
  static const ink = Color(0xFF0F0D0C);
  static const cream = Color(0xFFFAF6EF);
}

class AppColors {
  static const success = Color(0xFF2E7D32);
  static const warning = Color(0xFFEF6C00);
}

/// لون التطبيق حسب المحل: عنابي للرجالي والإجمالي، وردي عنابي للعبايات.
final accentSeedProvider = Provider<Color>((ref) {
  final shop = ref.watch(currentShopProvider);
  return shop?.type == ShopTypes.women ? Brand.rose : Brand.burgundy;
});

class AppTheme {
  static ThemeData light(Color seed) => _build(seed, Brightness.light);
  static ThemeData dark(Color seed) => _build(seed, Brightness.dark);

  static ThemeData _build(Color seed, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final ColorScheme scheme = dark
        ? const ColorScheme(
            brightness: Brightness.dark,
            primary: Brand.goldSoft,
            onPrimary: Brand.ink,
            primaryContainer: Color(0xFF4A1B2B),
            onPrimaryContainer: Color(0xFFF5D9E0),
            secondary: Color(0xFFD28A9C),
            onSecondary: Brand.ink,
            secondaryContainer: Color(0xFF3B2D12),
            onSecondaryContainer: Color(0xFFF1DEA8),
            error: Color(0xFFF2B8B5),
            onError: Color(0xFF601410),
            surface: Color(0xFF1B1716),
            onSurface: Color(0xFFF3ECE0),
            onSurfaceVariant: Color(0xFFCFC3B0),
            surfaceContainerHighest: Color(0xFF2A2321),
            outline: Color(0xFF6B5D4F),
            outlineVariant: Color(0xFF3A312B),
          )
        : ColorScheme(
            brightness: Brightness.light,
            primary: seed,
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFFF5E1E7),
            onPrimaryContainer: Brand.burgundyDeep,
            secondary: Brand.gold,
            onSecondary: Brand.ink,
            secondaryContainer: const Color(0xFFF6EBD3),
            onSecondaryContainer: const Color(0xFF3D2E08),
            error: const Color(0xFFB3261E),
            onError: Colors.white,
            surface: Colors.white,
            onSurface: Brand.ink,
            onSurfaceVariant: const Color(0xFF5E5448),
            surfaceContainerHighest: const Color(0xFFF1EADD),
            outline: const Color(0xFFCDBF9F),
            outlineVariant: const Color(0xFFE8DFCB),
          );

    final accent = dark ? Brand.goldSoft : seed;
    final radius14 = BorderRadius.circular(14);
    OutlineInputBorder border(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: radius14, borderSide: BorderSide(color: c, width: w));

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Tajawal',
      scaffoldBackgroundColor: dark ? Brand.ink : Brand.cream,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        foregroundColor: accent,
        titleTextStyle: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.symmetric(vertical: 5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 70,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: accent.withValues(alpha: dark ? 0.22 : 0.12),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Tajawal',
            fontSize: 12,
            fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
            color: sel ? accent : scheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final sel = states.contains(WidgetState.selected);
          return IconThemeData(color: sel ? accent : scheme.onSurfaceVariant);
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF231E1C) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: border(scheme.outlineVariant),
        enabledBorder: border(scheme.outlineVariant),
        focusedBorder: border(accent, 1.6),
        errorBorder: border(scheme.error),
        focusedErrorBorder: border(scheme.error, 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: radius14),
          textStyle: const TextStyle(
              fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          foregroundColor: accent,
          side: BorderSide(color: scheme.outline),
          shape: RoundedRectangleBorder(borderRadius: radius14),
          textStyle: const TextStyle(
              fontFamily: 'Tajawal', fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      chipTheme: ChipThemeData(
        shape: StadiumBorder(side: BorderSide(color: scheme.outlineVariant)),
        selectedColor: accent.withValues(alpha: 0.18),
        checkmarkColor: accent,
        labelStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w500),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: scheme.primary,
          selectedForegroundColor: scheme.onPrimary,
          side: BorderSide(color: scheme.outline),
          textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radius14),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 20),
      tabBarTheme: TabBarThemeData(
        labelColor: accent,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: accent,
        labelStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700),
      ),
    );
  }
}
