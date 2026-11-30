import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design/design.dart';

/// Staggered 3-dot breathing indicator inside a compact liquid-glass capsule.
class TypingIndicator extends StatefulWidget {
  const TypingIndicator({super.key});

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = GlassController.motionReduced(context);
    final dotColor = context.onGlass;

    return GlassSurface(
      shadow: false,
      blur: 10,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (i) {
              double wave = 0.65;
              if (!reduced) {
                final phase = (_controller.value * 2 * math.pi) - (i * 0.9);
                wave = 0.5 + 0.5 * math.sin(phase);
              }
              final scale = 0.72 + 0.36 * wave;
              final alpha = 0.32 + 0.68 * wave;

              return Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                child: Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 7.5,
                    height: 7.5,
                    decoration: BoxDecoration(
                      color: dotColor.withValues(alpha: alpha),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
