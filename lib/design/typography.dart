import 'package:flutter/material.dart';

/// Apple-style type scale set in Inter (bundled, OFL).
///
/// Tracking loosens at small sizes and tightens at large sizes, like SF Pro.
class AppType {
  AppType._();

  static const family = 'Inter';

  static const largeTitle = TextStyle(
    fontFamily: family,
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    height: 1.15,
  );
  static const title1 = TextStyle(
    fontFamily: family,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 1.2,
  );
  static const title2 = TextStyle(
    fontFamily: family,
    fontSize: 22,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.25,
    height: 1.25,
  );
  static const title3 = TextStyle(
    fontFamily: family,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.25,
  );
  static const headline = TextStyle(
    fontFamily: family,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.3,
  );
  static const body = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    letterSpacing: -0.1,
    height: 1.45,
  );
  static const callout = TextStyle(
    fontFamily: family,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.4,
  );
  static const subhead = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.1,
    height: 1.35,
  );
  static const footnote = TextStyle(
    fontFamily: family,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.1,
    height: 1.35,
  );
  static const caption = TextStyle(
    fontFamily: family,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.2,
    height: 1.3,
  );
  static const caption2 = TextStyle(
    fontFamily: family,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.3,
    height: 1.25,
  );
  static const tabLabel = TextStyle(
    fontFamily: family,
    fontSize: 10,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.4,
    height: 1.1,
  );

  /// Uppercase section header for inset-grouped lists.
  static const sectionHeader = TextStyle(
    fontFamily: family,
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.4,
    height: 1.2,
  );

  static const mono = TextStyle(
    fontFamily: 'monospace',
    fontSize: 13,
    height: 1.45,
  );

  static TextTheme textTheme(Color label, Color secondary) {
    return TextTheme(
      displayLarge: largeTitle.copyWith(color: label),
      displayMedium: title1.copyWith(color: label),
      displaySmall: title2.copyWith(color: label),
      headlineLarge: title1.copyWith(color: label),
      headlineMedium: title2.copyWith(color: label),
      headlineSmall: title3.copyWith(color: label),
      titleLarge: title3.copyWith(color: label),
      titleMedium: headline.copyWith(color: label),
      titleSmall: subhead.copyWith(color: label, fontWeight: FontWeight.w600),
      bodyLarge: body.copyWith(color: label),
      bodyMedium: callout.copyWith(color: label),
      bodySmall: footnote.copyWith(color: secondary),
      labelLarge: callout.copyWith(color: label, fontWeight: FontWeight.w600),
      labelMedium: caption.copyWith(color: secondary),
      labelSmall: caption2.copyWith(color: secondary),
    );
  }
}
