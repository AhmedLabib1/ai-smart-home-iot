import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const radius = 18.0;
}

abstract final class AppTheme {
  static final light = _build(false);
  static final dark = _build(true);
  static const lightBackground = Color(0xFFF6F3ED);
  static const darkBackground = Color(0xFF1C1A17);

  static Color brass(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFE1B77D)
      : const Color(0xFFD9AA6C);

  static Color button(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFE1B77D)
      : const Color(0xFF2D2924);

  static ThemeData _build(bool dark) {
    final colors =
        ColorScheme.fromSeed(
          seedColor: const Color(0xFFA76B32),
          brightness: dark ? Brightness.dark : Brightness.light,
        ).copyWith(
          surface: dark ? darkBackground : lightBackground,
          onSurface: dark ? const Color(0xFFF5F0E7) : const Color(0xFF27231F),
          onSurfaceVariant: dark
              ? const Color(0xFFB2A99B)
              : const Color(0xFF766E64),
          surfaceContainerLow: dark
              ? const Color(0xFF26231F)
              : const Color(0xFFFFFCF7),
          surfaceContainer: dark
              ? const Color(0xFF302C27)
              : const Color(0xFFEEE9E0),
          surfaceContainerHigh: dark
              ? const Color(0xFF302C27)
              : const Color(0xFFEEE9E0),
          outlineVariant: dark
              ? const Color(0xFF3B352E)
              : const Color(0xFFE4DED4),
          primary: dark ? const Color(0xFFE0B277) : const Color(0xFFA76B32),
          onPrimary: dark ? const Color(0xFF2B2117) : const Color(0xFFFFF9F0),
          primaryContainer: dark
              ? const Color(0xFF433725)
              : const Color(0xFFF0E2CD),
          onPrimaryContainer: dark
              ? const Color(0xFFEFD2A5)
              : const Color(0xFF704315),
          error: dark ? const Color(0xFFE49A8F) : const Color(0xFFA34739),
        );
    final base = ThemeData(
      colorScheme: colors,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
    );
    final type = base.textTheme.apply(
      bodyColor: colors.onSurface,
      displayColor: colors.onSurface,
    );
    final buttonColor = dark
        ? const Color(0xFFE1B77D)
        : const Color(0xFF2D2924);
    final controlColor = dark
        ? const Color(0xFFE1B77D)
        : const Color(0xFFD9AA6C);
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    final small = type.bodySmall?.copyWith(
      fontSize: 12,
      height: 1.35,
      letterSpacing: .05,
      color: colors.onSurfaceVariant,
    );
    return base.copyWith(
      scaffoldBackgroundColor: colors.surface,
      textTheme: type.copyWith(
        displaySmall: type.displaySmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -1.2,
          fontSize: 40,
          height: 1.03,
        ),
        headlineMedium: type.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -1.0,
          fontSize: 29,
          height: 1.12,
        ),
        headlineSmall: type.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -.65,
          fontSize: 25,
          height: 1.14,
        ),
        titleLarge: type.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -.45,
          fontSize: 19,
          height: 1.15,
        ),
        titleMedium: type.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -.22,
          fontSize: 16,
          height: 1.2,
        ),
        titleSmall: type.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -.15,
          fontSize: 14,
          height: 1.22,
        ),
        bodyMedium: type.bodyMedium?.copyWith(height: 1.35, letterSpacing: .05),
        bodySmall: small,
        labelSmall: type.labelSmall?.copyWith(
          letterSpacing: .1,
          fontWeight: FontWeight.w700,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 62,
        titleSpacing: 16,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          systemNavigationBarColor: colors.surfaceContainerLow,
          systemNavigationBarIconBrightness: dark
              ? Brightness.light
              : Brightness.dark,
        ),
        titleTextStyle: type.titleLarge?.copyWith(
          color: colors.onSurface,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -.4,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: buttonColor,
          foregroundColor: colors.onPrimary,
          minimumSize: const Size(0, 48),
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.onSurface,
          backgroundColor: colors.surfaceContainerLow,
          side: BorderSide(color: colors.outlineVariant),
          minimumSize: const Size(0, 48),
          shape: buttonShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 60,
        backgroundColor: colors.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected)
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStatePropertyAll(
          small?.copyWith(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerLow,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 14,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? const Color(0xFFFFFCF7)
              : colors.onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith((states) {
          final fill = states.contains(WidgetState.selected)
              ? controlColor
              : colors.surfaceContainer;
          return states.contains(WidgetState.disabled)
              ? fill.withValues(alpha: .55)
              : fill;
        }),
        trackOutlineColor: WidgetStatePropertyAll(colors.outlineVariant),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: controlColor,
        thumbColor: controlColor,
        inactiveTrackColor: colors.outlineVariant,
        trackHeight: 4,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant,
        space: 1,
        thickness: 1,
      ),
    );
  }
}
