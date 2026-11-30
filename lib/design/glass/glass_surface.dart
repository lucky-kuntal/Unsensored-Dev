import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../theme/app_colors.dart';
import '../tokens.dart';
import 'glass_painters.dart';
import 'glass_quality.dart';

/// The single glass material used across the app.
///
/// Layers, bottom to top:
/// 1. outer-only shadow
/// 2. backdrop blur (+ saturation boost in liquid mode)
/// 3. translucent tint (#121212 / #FAFAFA @ 40 %)
/// 4. specular rim lit from 45° (additive)
/// 5. 0.5 dp white-10 % hairline
///
/// The recipe degrades with [GlassQuality]: performance drops the saturation
/// pass and uses a smaller blur; off draws a solid fill + hairline only.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.shape = const StadiumBorder(),
    this.blur = 10,
    this.saturation = 1.5,
    this.tint,
    this.solidColor,
    this.rim = true,
    this.rimIntensity = 0.5,
    this.shadow = true,
    this.shadowColor,
    this.shadowBlur = 24,
    this.hairline = true,
    this.padding,
    this.width,
    this.height,
  });

  final Widget child;
  final OutlinedBorder shape;

  /// Blur sigma (logical px) in liquid mode.
  final double blur;
  final double saturation;

  /// Override for the translucent tint.
  final Color? tint;

  /// Colour used when glass is off (defaults to the theme cell colour).
  final Color? solidColor;
  final bool rim;
  final double rimIntensity;
  final bool shadow;
  final Color? shadowColor;
  final double shadowBlur;
  final bool hairline;
  final EdgeInsetsGeometry? padding;
  final double? width;
  final double? height;

  static ColorFilter saturationMatrix(double s) {
    const r = 0.213, g = 0.715, b = 0.072;
    return ColorFilter.matrix(<double>[
      r + (1 - r) * s, g - g * s, b - b * s, 0, 0, //
      r - r * s, g + (1 - g) * s, b - b * s, 0, 0, //
      r - r * s, g - g * s, b + (1 - b) * s, 0, 0, //
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = GlassController.maybe;
    if (ctrl == null) return _build(context, GlassQuality.liquid);
    return Obx(() => _build(context, ctrl.effective));
  }

  Widget _build(BuildContext context, GlassQuality quality) {
    final dir = Directionality.of(context);
    final dark = context.isDark;

    Widget content = Padding(
      padding: padding ?? EdgeInsets.zero,
      child: child,
    );

    final hairlineShape = hairline
        ? shape.copyWith(
            side: const BorderSide(
              color: IosPalette.glassHairline,
              width: 0.5,
              strokeAlign: BorderSide.strokeAlignInside,
            ),
          )
        : null;

    Widget surface;
    if (quality == GlassQuality.off) {
      surface = DecoratedBox(
        decoration: ShapeDecoration(
          color: solidColor ??
              (dark ? IosPalette.darkCell : const Color(0xFFF7F7F9)),
          shape: hairlineShape ?? shape,
        ),
        child: content,
      );
      surface = ClipPath(
        clipper: ShapeBorderClipper(shape: shape, textDirection: dir),
        child: surface,
      );
    } else {
      final liquid = quality == GlassQuality.liquid;
      final sigma = liquid ? blur : blur * 0.65;
      // Single-pass Gaussian blur avoids Impeller two-pass ImageFilter.compose
      // stalls during 120Hz scrolling.
      final ui.ImageFilter filter = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.mirror,
      );

      final tintColor = tint ??
          (liquid
              ? (dark
                  ? const Color(0x75121214)
                  : const Color(0x88FAFAFC))
              : (dark
                  ? const Color(0x9E121214)
                  : const Color(0xA6FAFAFC)));

      Widget layered = DecoratedBox(
        decoration: ShapeDecoration(
          color: tintColor,
          shape: hairlineShape ?? shape,
        ),
        child: content,
      );
      if (rim) {
        layered = CustomPaint(
          foregroundPainter: SpecularRimPainter(
            shape: shape,
            textDirection: dir,
            intensity: dark ? rimIntensity : rimIntensity * 0.9,
          ),
          child: layered,
        );
      }

      surface = ClipPath(
        clipper: ShapeBorderClipper(shape: shape, textDirection: dir),
        child: BackdropFilter(filter: filter, child: layered),
      );
    }

    if (shadow) {
      surface = CustomPaint(
        painter: OuterShadowPainter(
          shape: shape,
          textDirection: dir,
          blur: shadowBlur,
          color: shadowColor ??
              (dark ? const Color(0x40000000) : const Color(0x1A000000)),
        ),
        child: surface,
      );
    }

    if (width != null || height != null) {
      surface = SizedBox(width: width, height: height, child: surface);
    }
    return surface;
  }
}

/// A 44 dp liquid-glass circle button (top-bar controls, back button).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = Metrics.topControl,
    this.iconSize = 20,
    this.color,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    Widget btn = PressScale(
      onTap: onPressed,
      child: GlassSurface(
        shape: const CircleBorder(),
        width: size,
        height: size,
        child: Center(
          child: Icon(icon, size: iconSize, color: color ?? context.onGlass),
        ),
      ),
    );
    if (tooltip != null) btn = Tooltip(message: tooltip!, child: btn);
    return Semantics(button: true, label: tooltip, child: btn);
  }
}

/// Spring-like press feedback: scales the child while pressed.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.94,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final HitTestBehavior behavior;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.pressedScale : 1,
        duration: Duration(milliseconds: _down ? 90 : 260),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.4,
          duration: const Duration(milliseconds: 150),
          child: widget.child,
        ),
      ),
    );
  }
}
