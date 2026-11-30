import 'package:flutter/material.dart';

import '../design/tokens.dart';

/// Theme-aware colour accessors.
///
/// The legacy names (`bg`, `bgPanel`, `text`, `textM`, ...) are kept so older
/// widgets keep compiling; they now resolve to the iOS monochrome palette.
extension ThemeExt on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  // ── New semantic tokens ────────────────────────────────────────
  /// Monochrome primary: white on dark, black on light.
  Color get primary => isDark ? Colors.white : Colors.black;
  Color get onPrimary => isDark ? Colors.black : Colors.white;
  Color get surface =>
      isDark ? IosPalette.darkSurface : IosPalette.lightSurface;
  Color get cell => isDark ? IosPalette.darkCell : IosPalette.lightCell;
  Color get cellRaised =>
      isDark ? IosPalette.darkCellRaised : IosPalette.lightCellRaised;
  Color get separator =>
      isDark ? IosPalette.darkSeparator : IosPalette.lightSeparator;
  Color get glassTint =>
      isDark ? IosPalette.darkGlassTint : IosPalette.lightGlassTint;

  /// Content drawn on glass: pure white / pure black for legibility over
  /// arbitrary backdrops.
  Color get onGlass => isDark ? Colors.white : Colors.black;

  /// Selection / highlight fill: primary at 14 %.
  Color get selectionFill => primary.withValues(alpha: 0.14);

  /// Pressed row fill.
  Color get pressedFill => isDark
      ? Colors.white.withValues(alpha: 0.10)
      : Colors.black.withValues(alpha: 0.07);

  // ── Legacy names (mapped to the new palette) ───────────────────
  Color get bg => Theme.of(this).scaffoldBackgroundColor;
  Color get bgSidebar => surface;
  Color get bgPanel => cell;
  Color get bgInput => cell;
  Color get bgMsgAi => Colors.transparent;
  Color get bgHover => cellRaised;
  Color get border => separator;
  Color get borderFaint => isDark ? IosPalette.darkCell : IosPalette.lightCell;

  Color get text => isDark ? IosPalette.darkLabel : IosPalette.lightLabel;
  Color get textM =>
      isDark ? IosPalette.darkSecondaryLabel : IosPalette.lightSecondaryLabel;
  Color get textD =>
      isDark ? IosPalette.darkTertiaryLabel : IosPalette.lightTertiaryLabel;
}

/// Static colours. Prefer the [ThemeExt] getters (`context.primary`, ...) for
/// anything that should follow the light/dark theme.
class AppColors {
  AppColors._();

  // ── Semantic (iOS system colours) ──────────────────────────────
  /// Interactive tint for links and small highlights. Large surfaces use the
  /// monochrome `context.primary` instead.
  static const accent = IosPalette.blue;
  static const accentDim = Color(0xFF0060DF);
  static const accentHi = IosPalette.cyan;
  static const green = IosPalette.green;
  static const red = IosPalette.red;
  static const orange = IosPalette.orange;

  // ── Dark Theme Colors ──────────────────────────────────────────
  static const darkBg = IosPalette.darkBackground;
  static const darkBgSidebar = IosPalette.darkSurface;
  static const darkBgPanel = IosPalette.darkCell;
  static const darkBgInput = IosPalette.darkCell;
  static const darkBgMsgAi = Colors.transparent;
  static const darkBgHover = IosPalette.darkCellRaised;
  static const darkBorder = IosPalette.darkSeparator;
  static const darkBorderFaint = IosPalette.darkCell;
  static const darkText = IosPalette.darkLabel;
  static const darkTextM = IosPalette.darkSecondaryLabel;
  static const darkTextD = IosPalette.darkTertiaryLabel;

  // ── Light Theme Colors ─────────────────────────────────────────
  static const lightBg = IosPalette.lightBackground;
  static const lightBgSidebar = IosPalette.lightSurface;
  static const lightBgPanel = IosPalette.lightCell;
  static const lightBgInput = IosPalette.lightCell;
  static const lightBgMsgAi = Colors.transparent;
  static const lightBgHover = IosPalette.lightCellRaised;
  static const lightBorder = IosPalette.lightSeparator;
  static const lightBorderFaint = IosPalette.lightCell;
  static const lightText = IosPalette.lightLabel;
  static const lightTextM = IosPalette.lightSecondaryLabel;
  static const lightTextD = IosPalette.lightTertiaryLabel;

  // ── Label colours ──────────────────────────────────────────────
  static const uncensored = IosPalette.red;
  static const standard = IosPalette.cyan;
  static const custom = IosPalette.green;

  // ── Gradients ──────────────────────────────────────────────────
  /// Brand gradient used for the app mark only.
  static const accentGradient = LinearGradient(
    colors: [Color(0xFF7B61FF), Color(0xFF3FA9F5)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
