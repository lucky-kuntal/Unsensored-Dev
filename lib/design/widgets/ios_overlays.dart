import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../glass/glass_quality.dart';
import '../glass/glass_surface.dart';
import '../motion/motion.dart';
import '../tokens.dart';
import '../typography.dart';

// ═══════════════════════════════════════════════════════════════════
// iOS popover menu
// ═══════════════════════════════════════════════════════════════════

class IosMenuItem {
  const IosMenuItem({
    required this.label,
    required this.onTap,
    this.icon,
    this.subtitle,
    this.destructive = false,
    this.enabled = true,
  });

  /// Use as a separator between groups.
  const IosMenuItem.divider()
      : label = '',
        onTap = null,
        icon = null,
        subtitle = null,
        destructive = false,
        enabled = false;

  final String label;
  final String? subtitle;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool destructive;
  final bool enabled;

  bool get isDivider => label.isEmpty && onTap == null && icon == null;
}

/// Shows an iOS-style context menu anchored to [anchorContext]'s render box
/// (or [anchorRect] in global coordinates).
///
/// Opens with scale 0.3 → 1 from the corner nearest the anchor on a
/// critically damped spring; closes in 170 ms.
Future<void> showIosMenu({
  required BuildContext context,
  required List<IosMenuItem> items,
  BuildContext? anchorContext,
  Rect? anchorRect,
}) {
  Rect rect = anchorRect ?? Rect.zero;
  final ctx = anchorContext ?? context;
  if (anchorRect == null) {
    final box = ctx.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      rect = box.localToGlobal(Offset.zero) & box.size;
    }
  }
  return Navigator.of(context).push(_IosMenuRoute(anchor: rect, items: items));
}

class _IosMenuRoute extends PopupRoute<void> {
  _IosMenuRoute({required this.anchor, required this.items});

  final Rect anchor;
  final List<IosMenuItem> items;

  @override
  Color? get barrierColor => null; // drawn ourselves, bound to progress

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss menu';

  @override
  Duration get transitionDuration => SpringCurves.menu.duration;

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 170);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _IosMenuLayout(
      anchor: anchor,
      items: items,
      animation: animation,
      onClose: () => Navigator.of(context).maybePop(),
    );
  }
}

class _IosMenuLayout extends StatelessWidget {
  const _IosMenuLayout({
    required this.anchor,
    required this.items,
    required this.animation,
    required this.onClose,
  });

  final Rect anchor;
  final List<IosMenuItem> items;
  final Animation<double> animation;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final dark = context.isDark;
    final reduced = GlassController.motionReduced(context);
    final width = math.min(256.0, size.width - 28);
    final openDown = anchor.center.dy < size.height / 2;
    final right = (size.width - anchor.right).clamp(14.0, size.width - width - 14);

    final curved = CurvedAnimation(
      parent: animation,
      curve: SpringCurves.menu,
      reverseCurve: Curves.fastOutSlowIn,
    );

    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) {
        final p = curved.value.clamp(0.0, 1.2);
        final alpha = (p * 2.5).clamp(0.0, 1.0);
        final scale = reduced ? 1.0 : ui.lerpDouble(0.3, 1.0, p)!;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
                onVerticalDragStart: (_) {},
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: (dark ? 0.30 : 0.14) * p.clamp(0.0, 1.0),
                  ),
                ),
              ),
            ),
            Positioned(
              right: right,
              top: openDown
                  ? math.max(anchor.top, mq.viewPadding.top + 8)
                  : null,
              bottom: openDown
                  ? null
                  : math.max(
                      size.height - anchor.bottom,
                      mq.viewPadding.bottom + 12,
                    ),
              width: width,
              child: Opacity(
                opacity: alpha,
                child: Transform.scale(
                  scale: scale,
                  alignment:
                      openDown ? Alignment.topRight : Alignment.bottomRight,
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
      child: _IosMenuPanel(items: items, onClose: onClose),
    );
  }
}

class _IosMenuPanel extends StatelessWidget {
  const _IosMenuPanel({required this.items, required this.onClose});

  final List<IosMenuItem> items;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final fill = dark ? const Color(0xFF1C1C1E) : const Color(0xFFF6F6F7);
    return Material(
      type: MaterialType.transparency,
      child: GlassSurface(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Radii.menu),
        ),
        blur: 24,
        saturation: 1.8,
        tint: fill.withValues(alpha: dark ? 0.72 : 0.78),
        solidColor: fill,
        shadowColor: Colors.black.withValues(alpha: 0.30),
        shadowBlur: 40,
        rimIntensity: 0.25,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in items)
                if (item.isDivider)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    child: Container(
                      height: 1,
                      color: dark
                          ? Colors.white.withValues(alpha: 0.10)
                          : Colors.black.withValues(alpha: 0.09),
                    ),
                  )
                else
                  _IosMenuRow(item: item, onClose: onClose),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosMenuRow extends StatefulWidget {
  const _IosMenuRow({required this.item, required this.onClose});

  final IosMenuItem item;
  final VoidCallback onClose;

  @override
  State<_IosMenuRow> createState() => _IosMenuRowState();
}

class _IosMenuRowState extends State<_IosMenuRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final dark = context.isDark;
    final color = item.destructive
        ? AppColors.red
        : (dark ? Colors.white : const Color(0xFF1A1A1A));

    return Opacity(
      opacity: item.enabled ? 1 : 0.4,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: item.enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: item.enabled
            ? () {
                Haptics.tick();
                widget.onClose();
                // Let the close animation start before running the action.
                Future.microtask(() => item.onTap?.call());
              }
            : null,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
          decoration: ShapeDecoration(
            color: _down ? context.pressedFill : Colors.transparent,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(Radii.row),
            ),
          ),
          child: Row(
            children: [
              if (item.icon != null) ...[
                SizedBox(
                  width: 28,
                  child: Icon(item.icon, size: 21, color: color),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.label,
                      style: AppType.body.copyWith(
                        fontSize: 17,
                        height: 21 / 17,
                        letterSpacing: -0.3,
                        color: color,
                      ),
                    ),
                    if (item.subtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        item.subtitle!,
                        style: AppType.subhead.copyWith(
                          color: color.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// Glass bottom sheet
// ═══════════════════════════════════════════════════════════════════

/// Shows a liquid-glass bottom sheet with a grabber.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  double maxHeightFactor = 0.88,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: context.isDark ? 0.40 : 0.20),
    elevation: 0,
    sheetAnimationStyle: AnimationStyle(
      curve: SpringCurves.uiKit,
      duration: const Duration(milliseconds: 420),
      reverseCurve: Curves.easeInCubic,
      reverseDuration: const Duration(milliseconds: 240),
    ),
    builder: (ctx) {
      final mq = MediaQuery.of(ctx);
      return Padding(
        padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: mq.size.height * maxHeightFactor,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: GlassSurface(
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(Radii.sheet + 8),
              ),
              blur: 28,
              saturation: 1.6,
              tint: ctx.isDark
                  ? const Color(0xCC1C1C1E)
                  : const Color(0xD9F7F7F9),
              shadowBlur: 40,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 36,
                      height: 5,
                      decoration: ShapeDecoration(
                        color: ctx.textD.withValues(alpha: 0.6),
                        shape: const StadiumBorder(),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Flexible(child: builder(ctx)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Sheet header: title + optional trailing action.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.trailing, this.leading});

  final String title;
  final Widget? trailing;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 12, 10),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Expanded(
            child: Text(
              title,
              style: AppType.title3.copyWith(color: context.text),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// Glass alert
// ═══════════════════════════════════════════════════════════════════

class GlassAlertAction<T> {
  const GlassAlertAction({
    required this.label,
    this.value,
    this.isDestructive = false,
    this.isDefault = false,
    this.onPressed,
  });

  final String label;
  final T? value;
  final bool isDestructive;
  final bool isDefault;

  /// Optional callback run after the alert closes.
  final VoidCallback? onPressed;
}

/// iOS-style centred alert on frosted glass. Returns the tapped action's
/// [GlassAlertAction.value].
Future<T?> showGlassAlert<T>({
  required BuildContext context,
  required String title,
  String? message,
  Widget? content,
  required List<GlassAlertAction<T>> actions,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'Dismiss',
    barrierColor: Colors.black.withValues(alpha: context.isDark ? 0.45 : 0.25),
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (ctx, _, _) => _GlassAlert<T>(
      title: title,
      message: message,
      content: content,
      actions: actions,
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final reduced = GlassController.motionReduced(ctx);
      final scale = Tween(begin: 1.12, end: 1.0).animate(
        CurvedAnimation(parent: anim, curve: SpringCurves.pop),
      );
      return FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: reduced ? child : ScaleTransition(scale: scale, child: child),
      );
    },
  );
}

class _GlassAlert<T> extends StatelessWidget {
  const _GlassAlert({
    required this.title,
    required this.message,
    required this.content,
    required this.actions,
  });

  final String title;
  final String? message;
  final Widget? content;
  final List<GlassAlertAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final sep = dark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);
    final horizontal = actions.length == 2;

    Widget actionButton(GlassAlertAction<T> a) => _AlertButton(
          label: a.label,
          destructive: a.isDestructive,
          bold: a.isDefault,
          onTap: () {
            Navigator.of(context).pop(a.value);
            a.onPressed?.call();
          },
        );

    return Center(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom * 0.5,
        ),
        child: SizedBox(
          width: 290,
          child: Material(
            type: MaterialType.transparency,
            child: GlassSurface(
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(Radii.card),
              ),
              blur: 30,
              saturation: 1.8,
              tint: dark ? const Color(0xC71C1C1E) : const Color(0xD9F6F6F7),
              rimIntensity: 0.3,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                    child: Column(
                      children: [
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: AppType.headline.copyWith(color: context.text),
                        ),
                        if (message != null) ...[
                          const SizedBox(height: 5),
                          Text(
                            message!,
                            textAlign: TextAlign.center,
                            style: AppType.footnote.copyWith(
                              color: context.text.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                        if (content != null) ...[
                          const SizedBox(height: 12),
                          content!,
                        ],
                      ],
                    ),
                  ),
                  Container(height: 0.5, color: sep),
                  if (horizontal)
                    IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(child: actionButton(actions[0])),
                          Container(width: 0.5, color: sep),
                          Expanded(child: actionButton(actions[1])),
                        ],
                      ),
                    )
                  else
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) Container(height: 0.5, color: sep),
                      actionButton(actions[i]),
                    ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AlertButton extends StatefulWidget {
  const _AlertButton({
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.bold = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool destructive;
  final bool bold;

  @override
  State<_AlertButton> createState() => _AlertButtonState();
}

class _AlertButtonState extends State<_AlertButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: Duration(milliseconds: _down ? 0 : 200),
        color: _down ? context.pressedFill : Colors.transparent,
        height: 46,
        alignment: Alignment.center,
        child: Text(
          widget.label,
          style: AppType.body.copyWith(
            fontSize: 17,
            color: widget.destructive ? AppColors.red : AppColors.accent,
            fontWeight: widget.bold ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// Glass toast
// ═══════════════════════════════════════════════════════════════════

OverlayEntry? _toastEntry;
Timer? _toastTimer;

/// Small glass capsule that drops in from the top and auto-dismisses.
void showGlassToast(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle_rounded,
  Color? iconColor,
  Duration duration = const Duration(milliseconds: 1600),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastTimer?.cancel();
  _toastEntry?.remove();

  final key = GlobalKey<_ToastState>();
  final entry = OverlayEntry(
    builder: (_) => _Toast(
      key: key,
      message: message,
      icon: icon,
      iconColor: iconColor,
    ),
  );
  _toastEntry = entry;
  overlay.insert(entry);
  _toastTimer = Timer(duration, () async {
    await key.currentState?.hide();
    if (_toastEntry == entry) {
      entry.remove();
      _toastEntry = null;
    }
  });
}

class _Toast extends StatefulWidget {
  const _Toast({
    super.key,
    required this.message,
    required this.icon,
    this.iconColor,
  });

  final String message;
  final IconData icon;
  final Color? iconColor;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: SpringCurves.pop.duration,
    reverseDuration: const Duration(milliseconds: 200),
  )..forward();

  Future<void> hide() => _c.reverse();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.viewPaddingOf(context).top + 10;
    final anim = CurvedAnimation(
      parent: _c,
      curve: SpringCurves.pop,
      reverseCurve: Curves.easeIn,
    );
    return Positioned(
      top: top,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: AnimatedBuilder(
            animation: anim,
            builder: (context, child) => Opacity(
              opacity: _c.value.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, -24 * (1 - anim.value)),
                child: Transform.scale(
                  scale: 0.85 + 0.15 * anim.value,
                  child: child,
                ),
              ),
            ),
            child: GlassSurface(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Material(
                type: MaterialType.transparency,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.icon,
                      size: 18,
                      color: widget.iconColor ?? AppColors.green,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      widget.message,
                      style: AppType.subhead.copyWith(
                        color: context.onGlass,
                        fontWeight: FontWeight.w600,
                      ),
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
