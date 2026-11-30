import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../glass/glass_surface.dart';
import '../motion/motion.dart';
import '../tokens.dart';
import '../typography.dart';

/// iOS switch (51×31) with a spring thumb that widens while pressed.
class IosSwitch extends StatefulWidget {
  const IosSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  @override
  State<IosSwitch> createState() => _IosSwitchState();
}

class _IosSwitchState extends State<IosSwitch> {
  bool _pressed = false;

  void _toggle() {
    if (widget.onChanged == null) return;
    Haptics.toggle();
    widget.onChanged!(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final on = widget.value;
    final track = on
        ? (widget.activeColor ?? AppColors.green)
        : context.cellRaised;
    final curve = SpringCurves.thumb;

    return Semantics(
      toggled: on,
      enabled: enabled,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: _toggle,
        onHorizontalDragEnd: enabled
            ? (d) {
                final v = d.primaryVelocity ?? 0;
                if ((v > 0 && !on) || (v < 0 && on)) _toggle();
              }
            : null,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.45,
          duration: const Duration(milliseconds: 150),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            width: 51,
            height: 31,
            padding: const EdgeInsets.all(2),
            decoration: ShapeDecoration(color: track, shape: const StadiumBorder()),
            child: AnimatedAlign(
              alignment: on ? Alignment.centerRight : Alignment.centerLeft,
              duration: curve.duration,
              curve: curve,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                width: _pressed ? 34 : 27,
                height: 27,
                decoration: const ShapeDecoration(
                  color: Colors.white,
                  shape: StadiumBorder(),
                  shadows: [
                    BoxShadow(
                      color: Color(0x26000000),
                      blurRadius: 8,
                      offset: Offset(0, 3),
                    ),
                    BoxShadow(
                      color: Color(0x0F000000),
                      blurRadius: 1,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Segment definition for [PillSegmentedControl].
class Segment<T> {
  const Segment(this.value, this.label, {this.icon});
  final T value;
  final String label;
  final IconData? icon;
}

/// iOS segmented control with a sliding spring pill.
class PillSegmentedControl<T> extends StatelessWidget {
  const PillSegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.height = 34,
  });

  final List<Segment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final n = segments.length;
    final idx = segments.indexWhere((s) => s.value == value).clamp(0, n - 1);
    final dark = context.isDark;
    final curve = SpringCurves.segmented;

    return Container(
      height: height,
      padding: const EdgeInsets.all(2),
      decoration: ShapeDecoration(
        color: dark ? const Color(0xFF1C1C1E) : const Color(0xFFEEEEF0),
        shape: const StadiumBorder(),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth / n;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: curve.duration,
                curve: curve,
                left: w * idx,
                top: 0,
                bottom: 0,
                width: w,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: dark ? const Color(0xFF636366) : Colors.white,
                    shape: const StadiumBorder(),
                    shadows: dark
                        ? null
                        : const [
                            BoxShadow(
                              color: Color(0x1F000000),
                              blurRadius: 8,
                              offset: Offset(0, 3),
                            ),
                          ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < n; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (i == idx) return;
                          Haptics.select();
                          onChanged(segments[i].value);
                        },
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (segments[i].icon != null) ...[
                                Icon(
                                  segments[i].icon,
                                  size: 15,
                                  color: context.text,
                                ),
                                const SizedBox(width: 5),
                              ],
                              Flexible(
                                child: AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 180),
                                  style: AppType.footnote.copyWith(
                                    color: context.text,
                                    fontWeight: i == idx
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                  child: Text(
                                    segments[i].label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// iOS "inset grouped" section.
class InsetGroup extends StatelessWidget {
  const InsetGroup({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 26),
    this.dividerIndent = 16,
  });

  final List<Widget> children;
  final String? header;
  final String? footer;
  final EdgeInsetsGeometry margin;

  /// Separator inset from the leading edge (use 58 for rows with icon tiles).
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: EdgeInsets.only(left: dividerIndent),
            child: Container(height: 0.5, color: context.separator),
          ),
        );
      }
      rows.add(children[i]);
    }

    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
              child: Text(
                header!.toUpperCase(),
                style: AppType.sectionHeader.copyWith(color: context.textM),
              ),
            ),
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(Radii.card),
            child: ColoredBox(
              color: context.cell,
              child: Column(children: rows),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
              child: Text(
                footer!,
                style: AppType.footnote.copyWith(color: context.textM),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded coloured square holding a white glyph (Settings-style icon).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, required this.color, this.size = 29});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: color,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(size * 0.26),
        ),
      ),
      child: Icon(icon, size: size * 0.62, color: Colors.white),
    );
  }
}

/// A row inside an [InsetGroup].
class IosRow extends StatefulWidget {
  const IosRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.value,
    this.onTap,
    this.chevron,
    this.destructive = false,
    this.titleStyle,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;

  /// Secondary value text shown at the trailing edge.
  final String? value;
  final VoidCallback? onTap;

  /// Shows a disclosure chevron. Defaults to true when [onTap] is set and no
  /// [trailing] widget is given.
  final bool? chevron;
  final bool destructive;
  final TextStyle? titleStyle;

  @override
  State<IosRow> createState() => _IosRowState();
}

class _IosRowState extends State<IosRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final showChevron =
        widget.chevron ?? (widget.onTap != null && widget.trailing == null);
    final titleColor = widget.destructive ? AppColors.red : context.text;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap != null ? (_) => setState(() => _down = true) : null,
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: Duration(milliseconds: _down ? 0 : 250),
        color: _down ? context.pressedFill : Colors.transparent,
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (widget.leading != null) ...[
              widget.leading!,
              const SizedBox(width: 13),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    style: (widget.titleStyle ?? AppType.body)
                        .copyWith(color: titleColor),
                  ),
                  if (widget.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle!,
                      style: AppType.footnote.copyWith(color: context.textM),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.value != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AppType.body.copyWith(color: context.textM),
                ),
              ),
            ],
            if (widget.trailing != null) ...[
              const SizedBox(width: 8),
              widget.trailing!,
            ],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: context.textD,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum CapsuleStyle { filled, tinted, plain, destructive, glass }

/// Pill-shaped button with press-scale feedback.
class CapsuleButton extends StatelessWidget {
  const CapsuleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = CapsuleStyle.filled,
    this.color,
    this.compact = false,
    this.expand = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final CapsuleStyle style;

  /// Tint colour for [CapsuleStyle.tinted] (defaults to primary).
  final Color? color;
  final bool compact;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.primary;
    late Color bg, fg;
    switch (style) {
      case CapsuleStyle.filled:
        bg = color ?? context.primary;
        fg = color == null ? context.onPrimary : Colors.white;
      case CapsuleStyle.tinted:
        bg = tint.withValues(alpha: 0.15);
        fg = color == null ? context.text : tint;
      case CapsuleStyle.plain:
        bg = Colors.transparent;
        fg = tint;
      case CapsuleStyle.destructive:
        bg = AppColors.red.withValues(alpha: 0.15);
        fg = AppColors.red;
      case CapsuleStyle.glass:
        bg = Colors.transparent;
        fg = context.onGlass;
    }

    final h = compact ? 32.0 : 44.0;
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 18),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 15 : 18, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (compact ? AppType.footnote : AppType.callout).copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    Widget body = style == CapsuleStyle.glass
        ? GlassSurface(height: h, shadow: false, child: Center(child: content))
        : Container(
            height: h,
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
            child: content,
          );

    return Semantics(
      button: true,
      label: label,
      child: PressScale(
        onTap: onPressed,
        pressedScale: 0.96,
        child: body,
      ),
    );
  }
}

/// Thin capsule progress bar with an animated value.
class CapsuleProgress extends StatelessWidget {
  const CapsuleProgress({
    super.key,
    required this.value,
    this.color,
    this.height = 6,
  });

  /// 0..1, or null for indeterminate.
  final double? value;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.primary;
    if (value == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: LinearProgressIndicator(
          minHeight: height,
          color: c,
          backgroundColor: context.cellRaised,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: context.cellRaised)),
            TweenAnimationBuilder<double>(
              tween: Tween(end: value!.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => FractionallySizedBox(
                widthFactor: v,
                heightFactor: 1,
                alignment: Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: c,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small capsule tag (e.g. "Uncensored", "3.2 GB").
class TagCapsule extends StatelessWidget {
  const TagCapsule(this.label, {super.key, this.color, this.icon});

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.textM;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: ShapeDecoration(
        color: c.withValues(alpha: 0.14),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: c),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: AppType.caption2.copyWith(color: c, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
