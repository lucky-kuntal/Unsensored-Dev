import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../theme/app_colors.dart';
import '../glass/glass_quality.dart';
import '../tokens.dart';
import '../typography.dart';

/// Progressive blur along the top edge ("scroll edge effect").
///
/// Stacked bands compound so the blur is strongest at the very top and eases
/// to nothing at the bottom, with a soft page-colour wash for legibility.
class ProgressiveTopBlur extends StatelessWidget {
  const ProgressiveTopBlur({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final ctrl = GlassController.maybe;
    if (ctrl == null) return _build(context, GlassQuality.liquid);
    return Obx(() => _build(context, ctrl.effective));
  }

  Widget _build(BuildContext context, GlassQuality q) {
    final bg = context.bg;
    final sigma = switch (q) {
      GlassQuality.liquid => 10.0,
      GlassQuality.performance => 6.0,
      GlassQuality.off => 0.0,
    };

    return RepaintBoundary(
      child: IgnorePointer(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            children: [
              if (sigma > 0)
                Positioned.fill(
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white, Colors.white, Colors.transparent],
                      stops: [0, 0.52, 1],
                    ).createShader(bounds),
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: sigma,
                          sigmaY: sigma,
                          tileMode: TileMode.mirror,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        bg.withValues(alpha: q == GlassQuality.off ? 0.96 : 0.72),
                        bg.withValues(alpha: q == GlassQuality.off ? 0.80 : 0.36),
                        bg.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.58, 1],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floating top chrome: progressive blur + glass controls + centred title.
///
/// Place it as the last child of a [Stack] above the page content.
class FrostedTopBar extends StatelessWidget {
  const FrostedTopBar({
    super.key,
    this.leading,
    this.center,
    this.title,
    this.actions = const [],
    this.showTitle = true,
  });

  final Widget? leading;

  /// Custom centre widget (e.g. a model selector capsule). Overrides [title].
  final Widget? center;
  final String? title;
  final List<Widget> actions;

  /// Fades the small centred title in/out (e.g. once the large title has
  /// scrolled away).
  final bool showTitle;

  static double heightOf(BuildContext context) =>
      MediaQuery.viewPaddingOf(context).top + Metrics.topBarHeight;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.viewPaddingOf(context).top;
    final barH = top + Metrics.topBarHeight;

    Widget? mid = center;
    if (mid == null && title != null) {
      mid = AnimatedOpacity(
        opacity: showTitle ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        child: Text(
          title!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.headline.copyWith(color: context.text),
        ),
      );
    }

    return SizedBox(
      height: barH + 18,
      child: Stack(
        children: [
          Positioned.fill(child: ProgressiveTopBlur(height: barH + 18)),
          Positioned(
            top: top + (Metrics.topBarHeight - Metrics.topControl) / 2,
            left: 16,
            right: 16,
            height: Metrics.topControl,
            child: NavigationToolbar(
              leading: leading,
              middle: mid,
              trailing: actions.isEmpty
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          actions[i],
                        ],
                      ],
                    ),
              centerMiddle: true,
              middleSpacing: 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// The page fades out behind the floating tab bar.
class BottomFadeScrim extends StatelessWidget {
  const BottomFadeScrim({super.key, this.height = 150});

  final double height;

  @override
  Widget build(BuildContext context) {
    final bg = context.bg;
    return IgnorePointer(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              bg.withValues(alpha: 0),
              bg.withValues(alpha: 0.55),
              bg.withValues(alpha: 0.92),
            ],
            stops: const [0, 0.55, 1],
          ),
        ),
      ),
    );
  }
}

/// iOS large page title that lives in the scroll content.
class LargeTitle extends StatelessWidget {
  const LargeTitle(this.text, {super.key, this.trailing, this.subtitle});

  final String text;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: AppType.largeTitle.copyWith(color: context.text),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: AppType.subhead.copyWith(color: context.textM),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Soft animated colour field (4 drifting radial blobs).
///
/// It drifts once (8 s, ease out) whenever [trigger] changes and then rests,
/// instead of looping forever – friendlier to battery and to on-device
/// inference sharing the GPU.
class AmbientMesh extends StatefulWidget {
  const AmbientMesh({
    super.key,
    this.colors,
    this.trigger,
    this.intensity = 1,
  });

  /// Four colours. Defaults to a violet / blue / cyan / rose "AI" palette.
  final List<Color>? colors;

  /// Any value; when it changes the mesh drifts again.
  final Object? trigger;

  /// 0..1 overall strength.
  final double intensity;

  static const defaultColors = [
    Color(0xFF6E44FF),
    Color(0xFF2F80ED),
    Color(0xFF00C2D1),
    Color(0xFFFF5E9C),
  ];

  @override
  State<AmbientMesh> createState() => _AmbientMeshState();
}

class _AmbientMeshState extends State<AmbientMesh>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift;
  double _base = 0;

  @override
  void initState() {
    super.initState();
    _drift = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  void _start() {
    if (!mounted) return;
    if (GlassController.motionReduced(context)) return;
    _base += _drift.value * 0.45 * math.pi;
    _drift.forward(from: 0);
  }

  @override
  void didUpdateWidget(AmbientMesh old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) _start();
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.intensity),
        duration: const Duration(milliseconds: 1400),
        curve: Curves.easeInOut,
        builder: (context, k, _) => AnimatedBuilder(
          animation: _drift,
          builder: (context, _) {
            final phase = _base +
                Curves.fastOutSlowIn.transform(_drift.value) * 0.45 * math.pi;
            return CustomPaint(
              size: Size.infinite,
              painter: _MeshPainter(
                colors: widget.colors ?? AmbientMesh.defaultColors,
                phase: phase,
                alpha: (dark ? 0.55 : 0.35) * k,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({required this.colors, required this.phase, required this.alpha});

  final List<Color> colors;
  final double phase;
  final double alpha;

  static const _anchors = [
    Offset(0.20, 0.22),
    Offset(0.82, 0.18),
    Offset(0.78, 0.78),
    Offset(0.22, 0.72),
  ];
  static const _speeds = [1.0, -0.7, 0.85, -1.15];

  static double _smootherstep(double t) => t * t * t * (t * (t * 6 - 15) + 10);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || alpha <= 0) return;
    final r = 0.62 * math.max(size.width, size.height);
    for (var i = 0; i < 4; i++) {
      final a = _anchors[i];
      final s = _speeds[i];
      final c = Offset(
        size.width * (a.dx + 0.16 * math.cos(phase * s + i * 1.7)),
        size.height * (a.dy + 0.16 * math.sin(phase * s * 0.9 + i * 2.3)),
      );
      final base = colors[i % colors.length];
      const stopsN = 8;
      final stops = <double>[];
      final cols = <Color>[];
      for (var k = 0; k <= stopsN; k++) {
        final t = k / stopsN;
        stops.add(t);
        cols.add(base.withValues(alpha: alpha * 0.85 * (1 - _smootherstep(t))));
      }
      canvas.drawCircle(
        c,
        r,
        Paint()..shader = ui.Gradient.radial(c, r, cols, stops),
      );
    }
  }

  @override
  bool shouldRepaint(_MeshPainter old) =>
      old.phase != phase || old.alpha != alpha || old.colors != colors;
}
