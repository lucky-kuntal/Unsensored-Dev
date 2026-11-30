import 'package:flutter/material.dart';

/// iOS-style monochrome design tokens.
///
/// Values follow Apple's system palette (systemGray, separator, grouped
/// backgrounds) so the app reads like a native iOS 26 "liquid glass" app.
class IosPalette {
  IosPalette._();

  // ── Dark ───────────────────────────────────────────────────────
  static const darkBackground = Color(0xFF000000);
  static const darkSurface = Color(0xFF0D0D0F);
  static const darkCell = Color(0xFF1C1C1E);
  static const darkCellRaised = Color(0xFF2C2C2E);
  static const darkSeparator = Color(0xFF2C2C2E);
  static const darkLabel = Color(0xFFFFFFFF);
  static const darkSecondaryLabel = Color(0xFF8E8E93);
  static const darkTertiaryLabel = Color(0xFF636366);
  static const darkGlassTint = Color(0x66121212); // #121212 @ 40 %

  // ── Light ──────────────────────────────────────────────────────
  static const lightBackground = Color(0xFFFFFFFF);
  static const lightSurface = Color(0xFFF7F7F9);
  static const lightCell = Color(0xFFF2F2F7);
  static const lightCellRaised = Color(0xFFE5E5EA);
  static const lightSeparator = Color(0xFFE5E5EA);
  static const lightLabel = Color(0xFF000000);
  static const lightSecondaryLabel = Color(0xFF6E6E73);
  static const lightTertiaryLabel = Color(0xFFAEAEB2);
  static const lightGlassTint = Color(0x66FAFAFA); // #FAFAFA @ 40 %

  // ── System accents (semantic only) ─────────────────────────────
  static const green = Color(0xFF30D158);
  static const orange = Color(0xFFFF9F0A);
  static const red = Color(0xFFFF453A);
  static const blue = Color(0xFF0A84FF);
  static const cyan = Color(0xFF64D2FF);
  static const purple = Color(0xFFBF5AF2);

  /// Edge hairline used on every glass surface in both themes.
  static const glassHairline = Color(0x1AFFFFFF); // white @ 10 %
}

/// Corner radii.
class Radii {
  Radii._();
  static const double row = 14;
  static const double card = 22;
  static const double menu = 30;
  static const double field = 11;
  static const double bubble = 20;
  static const double sheet = 28;
  static const double alert = 14;
  static const double art = 8;
}

/// Layout metrics shared by the floating chrome.
class Metrics {
  Metrics._();

  /// Floating tab bar side margin (Apple's 19 pt).
  static const double tabBarSideMargin = 19;
  static const double tabBarHeight = 62;
  static const double tabBarInset = 4;
  static const double tabBarMaxWidth = 440;
  static const double tabBarLift = 6;
  static const double tabBarMinBottom = 15;

  /// Top bar height below the status bar.
  static const double topBarHeight = 52;
  static const double topControl = 44;

  /// Space reserved at the bottom of scrollable pages so content can scroll
  /// out from under the floating tab bar.
  static double bottomChromeSpace(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return (inset < tabBarMinBottom ? tabBarMinBottom : inset) +
        tabBarLift +
        tabBarHeight +
        16;
  }

  static double tabBarBottom(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return (inset < tabBarMinBottom ? tabBarMinBottom : inset) + tabBarLift;
  }
}
