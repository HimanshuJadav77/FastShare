import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Custom Vector Brand Icon for FastShare.
/// Combines Multiplatform Sharing (Smartphone & Laptop) with high-speed bidirectional
/// transfer highways, supersonic white chevron darts, and active document glyphs.
class FastShareLogo extends StatelessWidget {
  final double size;
  final bool showGlow;

  const FastShareLogo({
    super.key,
    this.size = 56.0,
    this.showGlow = true,
  });

  @override
  Widget build(BuildContext context) {
    final icon = CustomPaint(
      size: Size(size, size),
      painter: FastShareLogoPainter(showGlow: showGlow),
    );

    if (showGlow) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.225),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFF6B00).withValues(alpha: 0.25),
              blurRadius: size * 0.30,
              spreadRadius: 1,
              offset: Offset(0, size * 0.06),
            ),
          ],
        ),
        child: icon,
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: icon,
    );
  }
}

class FastShareLogoPainter extends CustomPainter {
  final bool showGlow;

  const FastShareLogoPainter({this.showGlow = true});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Rect.fromLTWH(0, 0, w, h);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.225));
    final center = Offset(w * 0.5, h * 0.68);

    // Full-bleed OLED Pitch-Black background
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.5, h * 0.45),
          w * 0.72,
          const [Color(0xFF1F1108), Color(0xFF0A0A0F), Color(0xFF040406)],
          const [0.0, 0.55, 1.0],
        ),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    // 3 bold wireless arcs (Concept 8 — Wireless Beam Pulse)
    for (final spec in [
      (r: 0.48, color: const Color(0xFFFF5500)),
      (r: 0.34, color: const Color(0xFFFF8800)),
      (r: 0.20, color: const Color(0xFFFFC107)),
    ]) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: w * spec.r),
        -math.pi * 0.80,
        math.pi * 0.60,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.065
          ..strokeCap = StrokeCap.round
          ..color = spec.color,
      );
    }

    // Glowing white core node
    canvas.drawCircle(center, w * 0.085, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FastShareLogoPainter oldDelegate) =>
      oldDelegate.showGlow != showGlow;
}

