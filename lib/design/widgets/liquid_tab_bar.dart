import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

import '../../theme/app_colors.dart';
import '../glass/glass_painters.dart';
import '../glass/glass_quality.dart';
import '../glass/glass_surface.dart';
import '../motion/liquid_pill_physics.dart';
import '../motion/motion.dart';
import '../tokens.dart';
import '../typography.dart';

class LiquidTabItem {
  const LiquidTabItem({
    required this.icon,
    required this.label,
    IconData? selectedIcon,
  }) : selectedIcon = selectedIcon ?? icon;

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Floating liquid-glass tab bar with a spring-driven selection pill.
///
/// * Tap a tab: the pill lifts out of the bar, travels on a spring,
///   stretches with its acceleration and lands as a flat highlight.
/// * Drag along the bar: the pill follows the finger, with a haptic tick on
///   every tab boundary.
/// * [collapsed]: the bar folds into a compact icon-only capsule.
class LiquidTabBar extends StatefulWidget {
  const LiquidTabBar({
    super.key,
    required this.items,
    required this.index,
    required this.onChanged,
    this.onReselect,
    this.collapsed = false,
    this.onExpand,
  });

  final List<LiquidTabItem> items;
  final int index;
  final ValueChanged<int> onChanged;
  final ValueChanged<int>? onReselect;
  final bool collapsed;
  final VoidCallback? onExpand;

  /// Height of the bar for a collapse fraction (used to place accessories).
  static double heightFor(double collapse) =>
      lerpDouble(Metrics.tabBarHeight, _collapsedHeight, collapse)!;

  static const double _collapsedHeight = 50;

  @override
  State<LiquidTabBar> createState() => _LiquidTabBarState();
}

class _LiquidTabBarState extends State<LiquidTabBar>
    with TickerProviderStateMixin {
  late LiquidPillPhysics _p;
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _tabWidth = 100;
  int _lastDragIndex = 0;

  late final AnimationController _collapse;

  @override
  void initState() {
    super.initState();
    _p = LiquidPillPhysics(count: widget.items.length, index: widget.index);
    _ticker = createTicker(_onTick);
    _collapse = AnimationController.unbounded(
      vsync: this,
      value: widget.collapsed ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(LiquidTabBar old) {
    super.didUpdateWidget(old);
    if (old.items.length != widget.items.length) {
      _p = LiquidPillPhysics(count: widget.items.length, index: widget.index);
    } else if (widget.index != _p.target.round() && !_p.dragging) {
      _moveTo(widget.index);
    }
    if (old.collapsed != widget.collapsed) {
      final to = widget.collapsed ? 1.0 : 0.0;
      if (GlassController.motionReduced(context)) {
        _collapse.value = to;
      } else {
        _collapse.animateWith(
          SpringSimulation(Springs.glass, _collapse.value, to, _collapse.velocity),
        );
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _collapse.dispose();
    super.dispose();
  }

  void _kick() {
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _last == Duration.zero
        ? 1 / 60
        : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _p.step(dt, pxPerTab: _tabWidth);
    if (_p.settled) {
      _p.snapTo(_p.target.round());
      _ticker.stop();
    }
    setState(() {});
  }

  void _moveTo(int i) {
    if (GlassController.motionReduced(context)) {
      setState(() => _p.snapTo(i));
      return;
    }
    _p.tapTo(i);
    _kick();
  }

  void _onTap(int i) {
    if (widget.collapsed) {
      widget.onExpand?.call();
      return;
    }
    if (i == widget.index) {
      Haptics.tick();
      if (!GlassController.motionReduced(context)) {
        _p.tapTo(i);
        _kick();
      }
      widget.onReselect?.call(i);
      return;
    }
    Haptics.select();
    _moveTo(i);
    widget.onChanged(i);
  }

  double _toTabPos(double dx) =>
      (dx - Metrics.tabBarInset) / _tabWidth - 0.5;

  void _onDragStart(DragStartDetails d) {
    if (widget.collapsed || GlassController.motionReduced(context)) return;
    _lastDragIndex = _p.nearestIndex;
    _p.startDrag(_toTabPos(d.localPosition.dx));
    _kick();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_p.dragging) return;
    _p.updateDrag(_toTabPos(d.localPosition.dx));
    final i = _p.nearestIndex;
    if (i != _lastDragIndex) {
      _lastDragIndex = i;
      Haptics.tick();
    }
    _kick();
  }

  void _onDragEnd([DragEndDetails? _]) {
    if (!_p.dragging) return;
    final i = _p.endDrag();
    _kick();
    if (i != widget.index) {
      Haptics.select();
      widget.onChanged(i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    final dark = context.isDark;
    final onGlass = context.onGlass;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fullW = math.min(constraints.maxWidth, Metrics.tabBarMaxWidth);
        final compactW = n * 52.0 + Metrics.tabBarInset * 2;

        return AnimatedBuilder(
          animation: _collapse,
          builder: (context, _) {
            final c = _collapse.value;
            final barW = lerpDouble(fullW, compactW, c)!;
            final barH = LiquidTabBar.heightFor(c.clamp(0.0, 1.05));
            final labelAlpha = (1 - c * 2.2).clamp(0.0, 1.0);
            const inset = Metrics.tabBarInset;
            _tabWidth = (barW - inset * 2) / n;

            // ── Pill geometry ──
            final restH = barH - inset * 2;
            final restW = _tabWidth;
            final liftedH = barH + 9;
            final liftedW = restW * (liftedH / restH);
            final pillW = lerpDouble(restW, liftedW, _p.liftX)! * (1 + _p.deform);
            final pillH = lerpDouble(restH, liftedH, _p.liftY)! * (1 - _p.deform);
            final cx = inset + _tabWidth * (_p.pos + 0.5);
            final cy = barH / 2;
            final pillRect = Rect.fromCenter(
              center: Offset(cx, cy),
              width: math.max(pillW, 8),
              height: math.max(pillH, 8),
            );
            final material = _p.material;
            final flatFill = dark
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.55);

            return RepaintBoundary(
              child: Center(
                child: SizedBox(
                  width: barW,
                  height: barH,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 1. Bar glass
                    Positioned.fill(
                      child: GlassSurface(
                        blur: 12,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    // 2. Flat selection highlight (below the icons)
                    Positioned.fromRect(
                      rect: pillRect,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: (1 - material).clamp(0.0, 1.0),
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: flatFill,
                              shape: const StadiumBorder(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 3. Tabs
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: _onDragStart,
                        onHorizontalDragUpdate: _onDragUpdate,
                        onHorizontalDragEnd: _onDragEnd,
                        onHorizontalDragCancel: _onDragEnd,
                        child: Padding(
                          padding: const EdgeInsets.all(inset),
                          child: Row(
                            children: [
                              for (var i = 0; i < n; i++)
                                Expanded(
                                  child: _TabCell(
                                    item: widget.items[i],
                                    // Highlight follows the pill, not the page.
                                    selectedness: (1 - (_p.pos - i).abs())
                                        .clamp(0.0, 1.0),
                                    labelAlpha: labelAlpha,
                                    color: onGlass,
                                    onTap: () => _onTap(i),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // 4. Lifted clear-glass lens (above the icons)
                    if (material > 0.01)
                      Positioned.fromRect(
                        rect: pillRect,
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: OuterShadowPainter(
                              shape: const StadiumBorder(),
                              textDirection: Directionality.of(context),
                              blur: 12,
                              offset: const Offset(0, 2),
                              color: Colors.black
                                  .withValues(alpha: 0.30 * material),
                            ),
                            foregroundPainter: SpecularRimPainter(
                              shape: const StadiumBorder(),
                              textDirection: Directionality.of(context),
                              intensity: 0.85 * material,
                              width: 1.2,
                            ),
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: const StadiumBorder(),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white.withValues(
                                      alpha: (dark ? 0.16 : 0.45) * material,
                                    ),
                                    Colors.white.withValues(
                                      alpha: (dark ? 0.05 : 0.20) * material,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            );
          },
        );
      },
    );
  }
}

class _TabCell extends StatelessWidget {
  const _TabCell({
    required this.item,
    required this.selectedness,
    required this.labelAlpha,
    required this.color,
    required this.onTap,
  });

  final LiquidTabItem item;
  final double selectedness;
  final double labelAlpha;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selected = selectedness > 0.5;
    final tint = Color.lerp(
      color.withValues(alpha: 0.62),
      color,
      selectedness,
    )!;
    final scale = 1 + 0.08 * selectedness;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform.scale(
                scale: scale,
                child: SizedBox(
                  width: 28,
                  height: 26,
                  child: Icon(
                    selected ? item.selectedIcon : item.icon,
                    size: 24,
                    color: tint,
                  ),
                ),
              ),
              if (labelAlpha > 0.01)
                Opacity(
                  opacity: labelAlpha,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: AppType.tabLabel.copyWith(
                        color: tint,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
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
