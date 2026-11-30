import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../design/typography.dart';

/// iOS-style monochrome themes.
class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme => _build(Brightness.dark);
  static ThemeData get lightTheme => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final bg = dark ? IosPalette.darkBackground : IosPalette.lightBackground;
    final surface = dark ? IosPalette.darkSurface : IosPalette.lightSurface;
    final cell = dark ? IosPalette.darkCell : IosPalette.lightCell;
    final separator =
        dark ? IosPalette.darkSeparator : IosPalette.lightSeparator;
    final label = dark ? IosPalette.darkLabel : IosPalette.lightLabel;
    final secondary =
        dark ? IosPalette.darkSecondaryLabel : IosPalette.lightSecondaryLabel;
    final tertiary =
        dark ? IosPalette.darkTertiaryLabel : IosPalette.lightTertiaryLabel;
    final primary = dark ? Colors.white : Colors.black;
    final onPrimary = dark ? Colors.black : Colors.white;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      secondary: secondary,
      onSecondary: onPrimary,
      error: IosPalette.red,
      onError: Colors.white,
      surface: surface,
      onSurface: label,
      surfaceContainerHighest: cell,
      onSurfaceVariant: secondary,
      outline: separator,
      outlineVariant: separator,
    );

    final textTheme = AppType.textTheme(label, secondary);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: AppType.family,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      primaryColor: primary,
      textTheme: textTheme,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.black.withValues(alpha: 0.05),
      hoverColor: dark
          ? Colors.white.withValues(alpha: 0.04)
          : Colors.black.withValues(alpha: 0.03),
      dividerColor: separator,
      dividerTheme: DividerThemeData(color: separator, thickness: 0.5),
      cardColor: cell,
      iconTheme: IconThemeData(color: label),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: brightness,
        primaryColor: primary,
        scaffoldBackgroundColor: bg,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        foregroundColor: label,
        iconTheme: IconThemeData(color: label),
        titleTextStyle: AppType.headline.copyWith(color: label),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cell,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.field),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.field),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.field),
          borderSide: BorderSide(color: secondary.withValues(alpha: 0.5)),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        hintStyle: AppType.callout.copyWith(color: tertiary),
        labelStyle: AppType.callout.copyWith(color: secondary),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          elevation: 0,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          textStyle: AppType.callout.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          textStyle: AppType.callout.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: label,
          side: BorderSide(color: separator),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: AppType.callout.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: label,
          shape: const StadiumBorder(),
          textStyle: AppType.callout.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? IosPalette.green
              : (dark ? IosPalette.darkCellRaised : IosPalette.lightCellRaised),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: primary,
        inactiveTrackColor:
            dark ? IosPalette.darkCellRaised : IosPalette.lightCellRaised,
        thumbColor: Colors.white,
        overlayColor: Colors.transparent,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 12,
          elevation: 3,
          pressedElevation: 4,
        ),
        valueIndicatorColor: cell,
        valueIndicatorTextStyle: AppType.caption.copyWith(color: label),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor:
            dark ? IosPalette.darkCellRaised : IosPalette.lightCellRaised,
        circularTrackColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? IosPalette.darkCellRaised : Colors.black,
        contentTextStyle: AppType.subhead.copyWith(color: Colors.white),
        shape: const StadiumBorder(),
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? IosPalette.darkCell : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.alert),
        ),
        titleTextStyle: AppType.headline.copyWith(color: label),
        contentTextStyle: AppType.footnote.copyWith(color: secondary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: secondary,
        textColor: label,
        titleTextStyle: AppType.body.copyWith(color: label),
        subtitleTextStyle: AppType.footnote.copyWith(color: secondary),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: dark ? IosPalette.darkCell : const Color(0xFFF6F6F7),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.row),
        ),
        textStyle: AppType.body.copyWith(color: label),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// iOS rubber-band scrolling everywhere.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      child;
}
