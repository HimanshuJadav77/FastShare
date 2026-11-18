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

    // 1. Deep OLED Obsidian Background
    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(w * 0.1, 0),
        Offset(w * 0.9, h),
        const [
          Color(0xFF14141B),
          Color(0xFF0A0A0F),
          Color(0xFF040406),
        ],
        const [0.0, 0.5, 1.0],
      );
    canvas.drawRRect(rrect, bgPaint);

    // 2. Ambient Core Neon Glow
    if (showGlow) {
      final glowPaint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.48, h * 0.50),
          w * 0.48,
          const [
            Color(0x38FF6B00),
            Color(0x12FF3D00),
            Colors.transparent,
          ],
          const [0.0, 0.55, 1.0],
        );
      canvas.drawRRect(rrect, glowPaint);
    }

    // 3. Hairline Metallic Border Rim
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.018).clamp(1.0, 4.0)
      ..shader = ui.Gradient.linear(
        Offset(w * 0.2, 0),
        Offset(w * 0.8, h),
        const [Color(0x80FFA000), Color(0x20FFFFFF), Color(0x15FF4500)],
        const [0.0, 0.5, 1.0],
      );
    canvas.drawRRect(rrect, borderPaint);

    // 4. Clip to squircle for inner elements
    canvas.save();
    canvas.clipRRect(rrect);

    // ── Upper Transfer Highway (Phone -> Laptop: Flowing Rightwards) ──
    final y1 = h * 0.405;
    final x1Start = w * 0.27;
    final x1End = w * 0.54;

    final upperRibbon = Path()
      ..moveTo(x1Start, y1 - h * 0.020)
      ..lineTo(x1End, y1 - h * 0.012)
      ..lineTo(x1End, y1 + h * 0.012)
      ..lineTo(x1Start, y1 + h * 0.020)
      ..close();

    if (showGlow) {
      canvas.drawPath(
        upperRibbon,
        Paint()
          ..color = const Color(0x60FF6B00)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.035),
      );
    }

    canvas.drawPath(
      upperRibbon,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x1Start, y1),
          Offset(x1End, y1),
          const [Color(0xFFFFB300), Color(0xFFFF6B00), Color(0xFFFF2A00)],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Velocity Streaks behind upper dart (Fast speed streaks)
    final streakPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.007).clamp(0.6, 2.5)
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xB0FFFFFF);
    canvas.drawLine(Offset(w * 0.29, y1 - h * 0.010), Offset(w * 0.36, y1 - h * 0.010), streakPaint);
    canvas.drawLine(Offset(w * 0.28, y1), Offset(w * 0.38, y1), streakPaint);
    canvas.drawLine(Offset(w * 0.30, y1 + h * 0.010), Offset(w * 0.35, y1 + h * 0.010), streakPaint);

    // Supersonic Chevron Arrow 1 (Flying into Laptop)
    final arrow1Center = Offset(w * 0.435, y1);
    final arrow1 = Path()
      ..moveTo(arrow1Center.dx + w * 0.056, arrow1Center.dy)
      ..lineTo(arrow1Center.dx - w * 0.038, arrow1Center.dy - w * 0.038)
      ..lineTo(arrow1Center.dx - w * 0.018, arrow1Center.dy)
      ..lineTo(arrow1Center.dx - w * 0.038, arrow1Center.dy + w * 0.038)
      ..close();
    if (showGlow) {
      canvas.drawPath(
        arrow1,
        Paint()
          ..color = const Color(0x90FF6B00)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.025),
      );
    }
    canvas.drawPath(arrow1, Paint()..color = Colors.white);

    // ── Lower Transfer Highway (Laptop -> Phone: Flowing Leftwards) ──
    final y2 = h * 0.535;
    final x2Start = w * 0.54;
    final x2End = w * 0.27;

    final lowerRibbon = Path()
      ..moveTo(x2Start, y2 - h * 0.012)
      ..lineTo(x2End, y2 - h * 0.020)
      ..lineTo(x2End, y2 + h * 0.020)
      ..lineTo(x2Start, y2 + h * 0.012)
      ..close();

    if (showGlow) {
      canvas.drawPath(
        lowerRibbon,
        Paint()
          ..color = const Color(0x60FF3D00)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.035),
      );
    }

    canvas.drawPath(
      lowerRibbon,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x2Start, y2),
          Offset(x2End, y2),
          const [Color(0xFFFFC107), Color(0xFFFF7A00), Color(0xFFFF1744)],
          const [0.0, 0.5, 1.0],
        ),
    );

    // Velocity Streaks behind lower dart
    canvas.drawLine(Offset(w * 0.52, y2 - h * 0.010), Offset(w * 0.45, y2 - h * 0.010), streakPaint);
    canvas.drawLine(Offset(w * 0.54, y2), Offset(w * 0.43, y2), streakPaint);
    canvas.drawLine(Offset(w * 0.51, y2 + h * 0.010), Offset(w * 0.46, y2 + h * 0.010), streakPaint);

    // Supersonic Chevron Arrow 2 (Flying into Phone)
    final arrow2Center = Offset(w * 0.380, y2);
    final arrow2 = Path()
      ..moveTo(arrow2Center.dx - w * 0.056, arrow2Center.dy)
      ..lineTo(arrow2Center.dx + w * 0.038, arrow2Center.dy - w * 0.038)
      ..lineTo(arrow2Center.dx + w * 0.018, arrow2Center.dy)
      ..lineTo(arrow2Center.dx + w * 0.038, arrow2Center.dy + w * 0.038)
      ..close();
    if (showGlow) {
      canvas.drawPath(
        arrow2,
        Paint()
          ..color = const Color(0x90FF3D00)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.025),
      );
    }
    canvas.drawPath(arrow2, Paint()..color = Colors.white);

    // ── Center High-Speed Wireless Pulse Node ──
    final centerPulse = Offset(w * 0.407, h * 0.470);
    if (showGlow) {
      canvas.drawCircle(
        centerPulse,
        w * 0.052,
        Paint()..shader = ui.Gradient.radial(centerPulse, w * 0.060, const [Color(0x80FF8800), Colors.transparent]),
      );
    }
    canvas.drawCircle(
      centerPulse,
      w * 0.024,
      Paint()..shader = ui.Gradient.radial(centerPulse, w * 0.026, const [Color(0xFFFFFFFF), Color(0xFFFF8800)]),
    );
    canvas.drawCircle(centerPulse, w * 0.010, Paint()..color = Colors.white);

    // ── 1. Smartphone Hardware (Left side - Modern Flagship Proportions) ──
    final pLeft = w * 0.105;
    final pTop = h * 0.300;
    final pW = w * 0.180;
    final pH = h * 0.390;

    final phoneRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(pLeft, pTop, pW, pH),
      Radius.circular(w * 0.038),
    );
    canvas.drawRRect(phoneRect, Paint()..color = const Color(0xFF161622));

    final pScreen = RRect.fromRectAndRadius(
      Rect.fromLTWH(pLeft + w * 0.016, pTop + h * 0.020, pW - w * 0.032, pH - h * 0.040),
      Radius.circular(w * 0.022),
    );
    canvas.drawRRect(
      pScreen,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(pLeft, pTop),
          Offset(pLeft + pW, pTop + pH),
          const [Color(0x50FF9500), Color(0x12FF5E00)],
        ),
    );

    // File document card inside phone screen
    final pDocCenterX = pLeft + pW * 0.5;
    final pDocCenterY = pTop + pH * 0.5;
    final pDocHalfW = w * 0.036;
    final pDocHalfH = h * 0.048;
    final pFoldSize = pDocHalfW * 0.55;

    final phoneDoc = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(pDocCenterX, pDocCenterY), width: pDocHalfW * 2, height: pDocHalfH * 2),
      Radius.circular(w * 0.008),
    );
    canvas.drawRRect(phoneDoc, Paint()..color = const Color(0x2AFFFFFF));
    canvas.drawRRect(
      phoneDoc,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.005).clamp(0.5, 1.8)
        ..color = const Color(0x60FFA000),
    );

    // Corner fold on phone document
    final pFold = Path()
      ..moveTo(pDocCenterX + pDocHalfW - pFoldSize, pDocCenterY - pDocHalfH)
      ..lineTo(pDocCenterX + pDocHalfW, pDocCenterY - pDocHalfH + pFoldSize)
      ..lineTo(pDocCenterX + pDocHalfW - pFoldSize, pDocCenterY - pDocHalfH + pFoldSize)
      ..close();
    canvas.drawPath(pFold, Paint()..color = const Color(0xFFFF9500));

    final docLinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.004).clamp(0.4, 1.5)
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x95FFFFFF);
    canvas.drawLine(Offset(pDocCenterX - pDocHalfW * 0.55, pDocCenterY - pDocHalfH * 0.1), Offset(pDocCenterX + pDocHalfW * 0.55, pDocCenterY - pDocHalfH * 0.1), docLinePaint);
    canvas.drawLine(Offset(pDocCenterX - pDocHalfW * 0.55, pDocCenterY + pDocHalfH * 0.3), Offset(pDocCenterX + pDocHalfW * 0.25, pDocCenterY + pDocHalfH * 0.3), docLinePaint);

    canvas.drawRRect(
      phoneRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.015).clamp(1.0, 3.5)
        ..shader = ui.Gradient.linear(
          Offset(pLeft, pTop),
          Offset(pLeft + pW, pTop + pH),
          const [Color(0xFFFFB300), Color(0xFFFF6B00)],
        ),
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(pLeft + pW * 0.5, pTop + h * 0.010), width: w * 0.035, height: h * 0.005),
        Radius.circular(w * 0.003),
      ),
      Paint()..color = const Color(0x60FFFFFF),
    );

    // ── 2. Modern Widescreen Laptop Hardware (Right side - 16:10 Sleek Aspect Ratio) ──
    final lLeft = w * 0.525;
    final lScreenW = w * 0.355;
    final lScreenH = h * 0.265;
    final lTop = h * 0.330;

    // A. Widescreen Display Lid
    final laptopScreen = RRect.fromRectAndRadius(
      Rect.fromLTWH(lLeft, lTop, lScreenW, lScreenH),
      Radius.circular(w * 0.028),
    );
    canvas.drawRRect(laptopScreen, Paint()..color = const Color(0xFF161622));

    final lScreenInner = RRect.fromRectAndRadius(
      Rect.fromLTWH(lLeft + w * 0.016, lTop + h * 0.016, lScreenW - w * 0.032, lScreenH - h * 0.032),
      Radius.circular(w * 0.018),
    );
    canvas.drawRRect(
      lScreenInner,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(lLeft, lTop),
          Offset(lLeft + lScreenW, lTop + lScreenH),
          const [Color(0x12FF5E00), Color(0x50FF9500)],
        ),
    );

    // File document card inside laptop screen (matching phone doc)
    final lDocCenterX = lLeft + lScreenW * 0.5;
    final lDocCenterY = lTop + lScreenH * 0.5;
    final lDocHalfW = w * 0.038;
    final lDocHalfH = h * 0.050;
    final lFoldSize = lDocHalfW * 0.55;

    final laptopDoc = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(lDocCenterX, lDocCenterY), width: lDocHalfW * 2, height: lDocHalfH * 2),
      Radius.circular(w * 0.008),
    );
    canvas.drawRRect(laptopDoc, Paint()..color = const Color(0x2AFFFFFF));
    canvas.drawRRect(
      laptopDoc,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.005).clamp(0.5, 1.8)
        ..color = const Color(0x60FFA000),
    );

    // Corner fold on laptop document
    final lFold = Path()
      ..moveTo(lDocCenterX + lDocHalfW - lFoldSize, lDocCenterY - lDocHalfH)
      ..lineTo(lDocCenterX + lDocHalfW, lDocCenterY - lDocHalfH + lFoldSize)
      ..lineTo(lDocCenterX + lDocHalfW - lFoldSize, lDocCenterY - lDocHalfH + lFoldSize)
      ..close();
    canvas.drawPath(lFold, Paint()..color = const Color(0xFFFF9500));

    canvas.drawLine(Offset(lDocCenterX - lDocHalfW * 0.55, lDocCenterY - lDocHalfH * 0.1), Offset(lDocCenterX + lDocHalfW * 0.55, lDocCenterY - lDocHalfH * 0.1), docLinePaint);
    canvas.drawLine(Offset(lDocCenterX - lDocHalfW * 0.55, lDocCenterY + lDocHalfH * 0.3), Offset(lDocCenterX + lDocHalfW * 0.25, lDocCenterY + lDocHalfH * 0.3), docLinePaint);

    canvas.drawRRect(
      laptopScreen,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.015).clamp(1.0, 3.5)
        ..shader = ui.Gradient.linear(
          Offset(lLeft, lTop),
          Offset(lLeft + lScreenW, lTop + lScreenH),
          const [Color(0xFFFF8800), Color(0xFFFFC107)],
        ),
    );

    // B. Laptop Keyboard Base (Professional Slim Deck - Dark Metallic matching screen)
    final baseW = lScreenW + w * 0.040;
    final baseH = h * 0.024;
    final baseL = lLeft - w * 0.020;
    final baseT = lTop + lScreenH - h * 0.002;

    final baseRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(baseL, baseT, baseW, baseH),
      Radius.circular(w * 0.012),
    );

    // Base body: Dark metallic `#161622` matching the screen
    canvas.drawRRect(baseRect, Paint()..color = const Color(0xFF161622));

    // Base glowing rim: Pure flame orange-to-crimson
    canvas.drawRRect(
      baseRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.014).clamp(1.0, 3.0)
        ..shader = ui.Gradient.linear(
          Offset(baseL, baseT),
          Offset(baseL + baseW, baseT + baseH),
          const [Color(0xFFFF7A00), Color(0xFFFF3D00)],
        ),
    );

    // Center display opening recess notch
    final notchW = w * 0.040;
    final notchH = h * 0.005;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(baseL + baseW * 0.5, baseT + notchH * 0.5), width: notchW, height: notchH),
        Radius.circular(w * 0.003),
      ),
      Paint()..color = const Color(0x80000000),
    );

    // Subtle trackpad outline
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(baseL + baseW * 0.5, baseT + baseH * 0.55), width: w * 0.080, height: h * 0.010),
        Radius.circular(w * 0.003),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0x40FFA000),
    );

    // Ground velocity streak
    final groundStreakPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.010).clamp(0.8, 2.5)
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(
        Offset(w * 0.12, h * 0.72),
        Offset(w * 0.88, h * 0.72),
        const [Color(0x00FF8800), Color(0x80FF8800), Color(0x00FF8800)],
        const [0.0, 0.5, 1.0],
      );
    canvas.drawLine(Offset(w * 0.12, h * 0.72), Offset(w * 0.88, h * 0.72), groundStreakPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FastShareLogoPainter oldDelegate) =>
      oldDelegate.showGlow != showGlow;
}

