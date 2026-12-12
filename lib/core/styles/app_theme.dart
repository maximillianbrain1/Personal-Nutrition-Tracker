import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';

/// Geometric Web-Brutalist typography using bundled Poppins weights with
/// tabular figures for razor-sharp numeric alignment across dashboards,
/// scales, and workout set tables.
TextTheme appTextTheme(AppPalette p) {
  const f = 'Poppins';
  const tabular = [FontFeature.tabularFigures()];
  TextStyle s(
    double size,
    FontWeight w, {
    double spacing = 0,
    Color? color,
    double? height,
  }) => TextStyle(
    fontFamily: f,
    fontSize: size,
    fontWeight: w,
    letterSpacing: spacing,
    height: height,
    fontFeatures: tabular,
    color: color ?? p.textStrong,
  );
  return TextTheme(
    displayLarge: s(54, FontWeight.w900, spacing: -1.8, height: 1.05),
    displayMedium: s(42, FontWeight.w900, spacing: -1.2, height: 1.08),
    displaySmall: s(34, FontWeight.w800, spacing: -0.9, height: 1.1),
    headlineLarge: s(30, FontWeight.w800, spacing: -0.7),
    headlineMedium: s(25, FontWeight.w800, spacing: -0.5),
    headlineSmall: s(21, FontWeight.w800, spacing: -0.3),
    titleLarge: s(18.5, FontWeight.w700, spacing: -0.2),
    titleMedium: s(15.5, FontWeight.w700, spacing: -0.1),
    titleSmall: s(13.5, FontWeight.w700, spacing: 0.1),
    bodyLarge: s(15.5, FontWeight.w500),
    bodyMedium: s(13.5, FontWeight.w500),
    bodySmall: s(12, FontWeight.w500, color: p.textMuted),
    labelLarge: s(14, FontWeight.w700, spacing: 0.2),
    labelMedium: s(12.5, FontWeight.w700, spacing: 0.3),
    labelSmall: s(11, FontWeight.w700, spacing: 0.4, color: p.textMuted),
  );
}

/// Builds the Web-Brutalist [ThemeData] for a palette: sharp architectural
/// corners, explicit 2px structural ink borders, high-contrast buttons/chips,
/// and zero-blur elevation.
ThemeData buildAppTheme(AppPalette p) {
  final scheme = p.colorScheme;
  final text = appTextTheme(p);
  final buttonShape = RoundedRectangleBorder(
    borderRadius: Dimens.borderRadiusM,
    side: BorderSide(color: p.border, width: Dimens.hairline),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.canvas,
    textTheme: text,
    splashFactory: InkRipple.splashFactory,
    dividerTheme: DividerThemeData(
      color: p.border.withValues(alpha: 0.85),
      thickness: 1.5,
      space: 1.5,
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: Dimens.borderRadiusL,
        side: BorderSide(color: p.border, width: Dimens.hairline),
      ),
      margin: const EdgeInsets.symmetric(vertical: 4),
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      foregroundColor: p.textStrong,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.headlineSmall,
      shape: Border(
        bottom: BorderSide(color: p.border, width: Dimens.hairline),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      indicatorColor: p.accent,
      elevation: 0,
      height: 74,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      indicatorShape: buttonShape,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.accent,
      foregroundColor: p.onAccent,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: Dimens.borderRadiusM,
        side: BorderSide(color: p.border, width: Dimens.hairline),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        minimumSize: const Size(64, Dimens.minTouchTarget),
        shape: buttonShape,
        textStyle: text.labelLarge,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: p.surface,
        foregroundColor: p.textStrong,
        minimumSize: const Size(64, 46),
        side: BorderSide(color: p.border, width: Dimens.hairline),
        shape: const RoundedRectangleBorder(borderRadius: Dimens.borderRadiusM),
        textStyle: text.labelLarge,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.surface,
        foregroundColor: p.textStrong,
        elevation: 0,
        shape: buttonShape,
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accent,
        textStyle: text.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: Dimens.borderRadiusS),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: Dimens.borderRadiusM),
        ),
        side: WidgetStatePropertyAll(
          BorderSide(color: p.border, width: Dimens.hairline),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.accent;
          return p.surface;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.onAccent;
          return p.textStrong;
        }),
        textStyle: WidgetStatePropertyAll(text.labelMedium),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing12,
      ),
      border: OutlineInputBorder(
        borderRadius: Dimens.borderRadiusM,
        borderSide: BorderSide(color: p.border, width: Dimens.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: Dimens.borderRadiusM,
        borderSide: BorderSide(color: p.border, width: Dimens.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: Dimens.borderRadiusM,
        borderSide: BorderSide(color: p.accent, width: 2.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: Dimens.borderRadiusM,
        borderSide: BorderSide(color: scheme.error, width: Dimens.hairline),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const RoundedRectangleBorder(borderRadius: Dimens.borderRadiusS),
      backgroundColor: p.surface,
      selectedColor: p.accent,
      secondarySelectedColor: p.accent,
      labelStyle: text.labelMedium,
      secondaryLabelStyle: text.labelMedium?.copyWith(color: p.onAccent),
      checkmarkColor: p.onAccent,
      side: BorderSide(color: p.border, width: 1.5),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.textStrong,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.surface),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: Dimens.borderRadiusM,
        side: BorderSide(color: p.border, width: Dimens.hairline),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: Dimens.borderRadiusL,
        side: BorderSide(color: p.border, width: Dimens.hairline),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: Dimens.borderRadiusS),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(Dimens.radiusXL),
        ),
        side: BorderSide(color: p.border, width: Dimens.hairline),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
