import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Named spring specs that define the app's motion language.
///
/// Expressed as damping ratio (ζ) + stiffness (k) with unit mass.
class Springs {
  Springs._();

  static SpringDescription of({required double ratio, required double k}) =>
      SpringDescription.withDampingRatio(mass: 1, stiffness: k, ratio: ratio);

  /// Tab indicator travel and icon scale – one soft overshoot (~⅓ s).
  static final glass = of(ratio: 0.72, k: 320);

  /// Popover menus – critically damped, no overshoot.
  static final menuOpen = of(ratio: 1.0, k: 600);

  /// Long-press lift – small "pop".
  static final contextPop = of(ratio: 0.72, k: 420);

  /// Switch thumb.
  static final switchThumb = of(ratio: 0.78, k: 700);

  /// Segmented control pill.
  static final segmented = of(ratio: 0.8, k: 400);

  /// Sheets sliding in/out.
  static final sheet = of(ratio: 1.0, k: 195);

  /// Generic "settle" for width/size changes.
  static final settle = of(ratio: 1.0, k: 400);
}

/// A [Curve] that follows a spring from 0 → 1. Lets springs be used anywhere
/// a curve is accepted (AnimatedContainer, implicit animations, ...).
class SpringCurve extends Curve {
  SpringCurve(this.spring)
      : _sim = SpringSimulation(spring, 0, 1, 0),
        _duration = _settleTime(spring);

  final SpringDescription spring;
  final SpringSimulation _sim;
  final double _duration;

  /// Suggested animation duration for this spring.
  Duration get duration => Duration(milliseconds: (_duration * 1000).round());

  static double _settleTime(SpringDescription s) {
    final sim = SpringSimulation(s, 0, 1, 0);
    var t = 0.0;
    while (t < 3) {
      if (sim.isDone(t)) break;
      t += 1 / 120;
    }
    return math.max(t, 0.1);
  }

  @override
  double transformInternal(double t) => _sim.x(t * _duration);
}

/// Pre-built curves.
class SpringCurves {
  SpringCurves._();
  static final glass = SpringCurve(Springs.glass);
  static final menu = SpringCurve(Springs.menuOpen);
  static final pop = SpringCurve(Springs.contextPop);
  static final thumb = SpringCurve(Springs.switchThumb);
  static final segmented = SpringCurve(Springs.segmented);
  static final sheet = SpringCurve(Springs.sheet);
  static final settle = SpringCurve(Springs.settle);

  /// UIKit sheet curve.
  static const uiKit = Cubic(0.32, 0.72, 0, 1);
}

/// Haptic vocabulary (kept short and subtle).
class Haptics {
  Haptics._();

  /// Crossing a boundary while dragging.
  static void tick() => HapticFeedback.selectionClick();

  /// Selecting a tab / option.
  static void select() => HapticFeedback.lightImpact();

  /// Toggling a switch.
  static void toggle() => HapticFeedback.lightImpact();

  /// Sending / confirming.
  static void confirm() => HapticFeedback.mediumImpact();

  /// Destructive or warning.
  static void warn() => HapticFeedback.heavyImpact();
}
