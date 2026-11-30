import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Pure-vector "Ruby Orbital Core" emblem matching the Unsensored Dev
/// Android & Windows application icons (anodized obsidian chassis, brushed
/// platinum & crimson-coral dual aperture arcs, and centered `<•>` code node).
class UnDevMark extends StatelessWidget {
  const UnDevMark({
    super.key,
    this.size = 64,
    this.framed = true,
    this.cornerRadius,
  });

  final double size;

  /// When true, renders the emblem inside the dark obsidian squircle tile.
  final bool framed;
  final double? cornerRadius;

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _UnDevMarkPainter(framed: framed),
    );
    if (!framed) return mark;

    final r = cornerRadius ?? size * 0.24;
    return DecoratedBox(
      decoration: ShapeDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1A181E), Color(0xFF0B0A0F), Color(0xFF040406)],
        ),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(r),
          side: BorderSide(
            color: Colors.white.withValues(alpha: 0.16),
            width: 0.85,
          ),
        ),
        shadows: [
          BoxShadow(
            color: const Color(0xFFF43F5E).withValues(alpha: 0.20),
            blurRadius: size * 0.36,
            offset: Offset(0, size * 0.08),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.50),
            blurRadius: size * 0.25,
            offset: Offset(0, size * 0.08),
          ),
        ],
      ),
      child: mark,
    );
  }
}

class _UnDevMarkPainter extends CustomPainter {
  const _UnDevMarkPainter({required this.framed});

  final bool framed;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 1024.0;
    canvas.save();
    canvas.scale(s, s);
    if (!framed) {
      canvas.translate(512, 512);
      canvas.scale(1.22, 1.22);
      canvas.translate(-512, -512);
    }

    // Subtle crimson ambient core glow inside the chassis
    canvas.drawCircle(
      const Offset(512, 512),
      390,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(512, 512),
          390,
          const [Color(0x3DFB7185), Color(0x12E11D48), Color(0x00040406)],
          const [0.0, 0.55, 1.0],
        ),
    );

    // Hairline machined dial ring
    canvas.drawCircle(
      const Offset(512, 512),
      328,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Colors.white.withValues(alpha: 0.08),
    );

    const orbitRect = Rect.fromLTWH(272, 272, 480, 480);

    // Platinum left orbital sweep (90 deg to 270 deg)
    final silverPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 62
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(
        const Offset(240, 260),
        const Offset(620, 760),
        const [Color(0xFFFFFFFF), Color(0xFFE4E4E7), Color(0xFF71717A)],
        const [0.0, 0.5, 1.0],
      );
    canvas.drawArc(orbitRect, 1.5707963, 3.1415926, false, silverPaint);

    // Ruby-Coral interlocking right sweep (-64.8 deg to +64.8 deg)
    final rubyGradient = ui.Gradient.linear(
      const Offset(420, 260),
      const Offset(780, 760),
      const [Color(0xFFFDA4AF), Color(0xFFF43F5E), Color(0xFFBE123C)],
      const [0.0, 0.45, 1.0],
    );
    final rubyArcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 62
      ..strokeCap = StrokeCap.round
      ..shader = rubyGradient;
    canvas.drawArc(orbitRect, -1.132, 2.264, false, rubyArcPaint);

    // Central chamber rounded square
    final chamberRRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(414, 414, 196, 196),
      const Radius.circular(58),
    );
    canvas.drawRRect(chamberRRect, Paint()..color = const Color(0xFF0D0A10));
    canvas.drawRRect(
      chamberRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..shader = rubyGradient,
    );

    // Code chevrons `< >`
    final codePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 18
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    final chevrons = Path()
      ..moveTo(480, 472)
      ..lineTo(442, 512)
      ..lineTo(480, 552)
      ..moveTo(544, 472)
      ..lineTo(582, 512)
      ..lineTo(544, 552);
    canvas.drawPath(chevrons, codePaint);

    // Coral neural node
    canvas.drawCircle(
      const Offset(512, 512),
      14,
      Paint()..color = const Color(0xFFFDA4AF),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_UnDevMarkPainter old) => old.framed != framed;
}
