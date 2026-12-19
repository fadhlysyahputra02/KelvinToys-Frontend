import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Material 3 luxury warm-white and orange theme configuration for Kelvin Toys.
///
/// Balances pure white elevated surfaces, warm alabaster canvas, rich burnt
/// orange primary accents, crisp stone hairline borders, and high-contrast ink.
class AppTheme {
  AppTheme._();

  static const Color primaryOrange = Color(0xFFEA580C);
  static const Color accentOrange = Color(0xFFF97316);
  static const Color deepOrange = Color(0xFFC2410C);
  static const Color orangeSoftTint = Color(0xFFFFF4EC);
  static const Color orangeSoftPill = Color(0xFFFFEDD5);
  static const Color orangeBorderTint = Color(0xFFFED7AA);

  static const Color canvasBackground = Color(0xFFFAF8F6);
  static const Color cardSurface = Color(0xFFFFFFFF);
  static const Color subtleSurface = Color(0xFFFDF8F4);
  static const Color subtleBorder = Color(0xFFECE5DE);
  static const Color inputBorder = Color(0xFFD6CEC6);
  static const Color inkText = Color(0xFF1C1917);
  static const Color mutedText = Color(0xFF645D57);

  static const Gradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[accentOrange, primaryOrange],
  );

  static const SystemUiOverlayStyle lightSystemUiOverlayStyle =
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: cardSurface,
        systemNavigationBarIconBrightness: Brightness.dark,
      );

  static ThemeData light() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: primaryOrange,
      brightness: Brightness.light,
    );
    final colorScheme = baseScheme.copyWith(
      primary: primaryOrange,
      onPrimary: Colors.white,
      primaryContainer: orangeSoftPill,
      onPrimaryContainer: const Color(0xFF9A3412),
      secondary: const Color(0xFF9A3412),
      onSecondary: Colors.white,
      secondaryContainer: orangeSoftTint,
      onSecondaryContainer: const Color(0xFF7C2D12),
      tertiary: const Color(0xFF0F766E),
      onTertiary: Colors.white,
      tertiaryContainer: const Color(0xFFCCFBF1),
      onTertiaryContainer: const Color(0xFF0F3D38),
      surface: cardSurface,
      onSurface: inkText,
      surfaceContainerLowest: canvasBackground,
      surfaceContainerLow: subtleSurface,
      surfaceContainer: const Color(0xFFF5EFE9),
      surfaceContainerHigh: const Color(0xFFEDE5DD),
      surfaceContainerHighest: const Color(0xFFE7DDD3),
      onSurfaceVariant: mutedText,
      outline: inputBorder,
      outlineVariant: subtleBorder,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: canvasBackground,
      textTheme: Typography.material2021().black.apply(
        bodyColor: inkText,
        displayColor: inkText,
      ),
      cardTheme: CardThemeData(
        elevation: 1.5,
        shadowColor: const Color(0x0E1C1917),
        surfaceTintColor: Colors.transparent,
        color: cardSurface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: subtleBorder),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: cardSurface,
        foregroundColor: inkText,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: const DividerThemeData(
        color: subtleBorder,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: subtleBorder),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: subtleBorder),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: subtleSurface,
        hintStyle: TextStyle(color: mutedText.withValues(alpha: 0.75)),
        labelStyle: const TextStyle(color: mutedText),
        floatingLabelStyle: const TextStyle(
          color: deepOrange,
          fontWeight: FontWeight.w600,
        ),
        helperStyle: const TextStyle(color: mutedText),
        prefixIconColor: mutedText,
        suffixIconColor: mutedText,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: subtleBorder),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: subtleBorder.withValues(alpha: 0.6)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: primaryOrange, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFB3261E), width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFB3261E), width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return orangeSoftPill;
            return cardSurface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return deepOrange;
            return mutedText;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const BorderSide(color: orangeBorderTint);
            }
            return const BorderSide(color: subtleBorder);
          }),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontWeight: FontWeight.w600),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          elevation: 0,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.15,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: cardSurface,
          foregroundColor: inkText,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          side: const BorderSide(color: inputBorder),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: cardSurface,
          foregroundColor: deepOrange,
          elevation: 1.5,
          shadowColor: const Color(0x141C1917),
          surfaceTintColor: Colors.transparent,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: subtleBorder),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: deepOrange,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryOrange,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardSurface,
        selectedColor: orangeSoftPill,
        checkmarkColor: deepOrange,
        disabledColor: subtleSurface,
        shadowColor: Colors.transparent,
        selectedShadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        pressElevation: 0,
        side: const BorderSide(color: subtleBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: const TextStyle(
          color: inkText,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: const TextStyle(
          color: deepOrange,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        iconTheme: const IconThemeData(color: mutedText, size: 18),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: deepOrange,
        unselectedLabelColor: mutedText,
        indicatorColor: primaryOrange,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: orangeSoftPill,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: deepOrange);
          }
          return const IconThemeData(color: mutedText);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: deepOrange,
            );
          }
          return const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: mutedText,
          );
        }),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: cardSurface,
        indicatorColor: orangeSoftPill,
        selectedIconTheme: IconThemeData(color: deepOrange),
        unselectedIconTheme: IconThemeData(color: mutedText),
        selectedLabelTextStyle: TextStyle(
          color: deepOrange,
          fontWeight: FontWeight.w700,
        ),
      ),
      dataTableTheme: const DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(subtleSurface),
        horizontalMargin: 16,
        columnSpacing: 20,
      ),
    );
  }
}
