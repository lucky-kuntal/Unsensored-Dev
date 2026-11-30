import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Specular rim lit from the top-left (45°).
class SpecularRimPainter extends CustomPainter {
  SpecularRimPainter({
    required this.shape,
    required this.textDirection,
    this.intensity = 0.5,
    this.width = 1.0,
  });

  final ShapeBorder shape;
  final TextDirection textDirection;
  final double intensity;
  final double width;

  static final List<double> _stops = List<double>.generate(17, (i) => i / 16);
  static final List<double> _factors = List<double>.generate(17, (i) {
    const light = -3 * math.pi / 4;
    return math.cos((i / 16) * 2 * math.pi - light).abs();
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (intensity <= 0 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final path = shape.getOuterPath(rect, textDirection: textDirection);
    final colors = [
      for (final f in _factors) Colors.white.withValues(alpha: intensity * f),
    ];

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * 2
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.sweep(rect.center, colors, _stops);

    canvas.save();
    canvas.clipPath(path);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SpecularRimPainter old) =>
      old.shape != shape ||
      old.intensity != intensity ||
      old.width != width ||
      old.textDirection != textDirection;
}

/// Soft shadow drawn only *outside* the shape, with a small path cache so
/// 120Hz scrolling never re-runs boolean path subtraction on unchanged shapes.
class OuterShadowPainter extends CustomPainter {
  OuterShadowPainter({
    required this.shape,
    required this.textDirection,
    this.color = const Color(0x1A000000),
    this.blur = 24,
    this.offset = const Offset(0, 4),
  });

  final ShapeBorder shape;
  final TextDirection textDirection;
  final Color color;
  final double blur;
  final Offset offset;

  static final Map<int, ({Path inner, Path outside})> _cache = {};

  ({Path inner, Path outside}) _pathsFor(Size size) {
    final key = Object.hash(size, shape, textDirection, blur, offset);
    final hit = _cache[key];
    if (hit != null) return hit;

    final rect = Offset.zero & size;
    final path = shape.getOuterPath(rect, textDirection: textDirection);
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect.inflate(blur * 2.5 + offset.distance)),
      path,
    );
    if (_cache.length > 32) _cache.clear();
    return _cache[key] = (inner: path, outside: outside);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0 || size.isEmpty) return;
    final paths = _pathsFor(size);
    canvas.save();
    canvas.clipPath(paths.outside, doAntiAlias: false);
    canvas.drawPath(
      paths.inner.shift(offset),
      Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur / 2),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(OuterShadowPainter old) =>
      old.shape != shape ||
      old.color != color ||
      old.blur != blur ||
      old.offset != offset;
}
