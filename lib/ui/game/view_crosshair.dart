import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Diameter and stroke of the reticle's circle, shared with the scissors'
/// handle so the two are the same circle.
const double kReticleDiameter = 14;
const double kReticleStroke = 3.5;

/// The reticle's circle, centered on [at].
void paintReticleCircle(Canvas canvas, Offset at, Color color) {
  final box = kReticleDiameter + kReticleStroke;
  canvas.save();
  canvas.translate(at.dx - box / 2, at.dy - box / 2);
  CrosshairPainter(
    diameter: kReticleDiameter,
    strokeWidth: kReticleStroke,
    color: color,
    morph: 0,
  ).paint(canvas, Size.square(box));
  canvas.restore();
}

/// A thick-stroke circle, centered by default or placed at [position], that morphs into an X
/// when nothing under the cursor can be selected.
class ViewCrosshair extends StatelessWidget {
  const ViewCrosshair({
    super.key,
    this.selectable = true,
    this.visible = true,
    this.diameter = kReticleDiameter,
    this.strokeWidth = kReticleStroke,
    this.color = const Color(0xF2FFFFFF),
    this.duration = const Duration(milliseconds: 220),
    this.position,
    this.shadowOpacity = .8,
    this.shadowBlur = 3,
    this.shadowOffset = 2,
  });

  final double shadowOpacity, shadowBlur, shadowOffset;
  final bool selectable, visible;
  final double diameter;
  final double strokeWidth;
  final Color color;
  final Duration duration;
  final Offset? position;

  @override
  Widget build(BuildContext context) {
    final glyph = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: selectable ? 0 : 1),
      duration: duration,
      curve: Curves.easeInOutCubic,
      builder: (context, morph, _) => CustomPaint(
        size: Size.square(diameter + strokeWidth),
        painter: CrosshairPainter(
          diameter: diameter,
          strokeWidth: strokeWidth,
          color: color,
          morph: morph,
          shadowOpacity: shadowOpacity,
          shadowBlur: shadowBlur,
          shadowOffset: shadowOffset,
        ),
      ),
    );
    final indicator = AnimatedScale(
      scale: visible ? 1 : 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : duration,
      curve: Curves.easeInOutCubic,
      child: glyph,
    );
    return IgnorePointer(
      child: position == null
          ? Center(child: indicator)
          : Stack(
              children: [
                Positioned(
                  left: position!.dx - (diameter + strokeWidth) / 2,
                  top: position!.dy - (diameter + strokeWidth) / 2,
                  child: indicator,
                ),
              ],
            ),
    );
  }
}

/// [morph] 0 = circle, 1 = X.
class CrosshairPainter extends CustomPainter {
  CrosshairPainter({
    required this.diameter,
    required this.strokeWidth,
    required this.color,
    required this.morph,
    this.shadowOpacity = .8,
    this.shadowBlur = 3,
    this.shadowOffset = 2,
  });

  final double diameter;
  final double strokeWidth;
  final Color color;
  final double morph;
  final double shadowOpacity, shadowBlur, shadowOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final radius = diameter * 0.5;
    final t = morph.clamp(0.0, 1.0);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    final sweep = math.pi * (1 - t);
    if (sweep > 0.04) {
      final rect = Rect.fromCircle(center: center, radius: radius);
      final rot = t * math.pi / 4;
      path.addArc(rect, rot, sweep);
      path.addArc(rect, rot + math.pi, sweep);
    }

    if (t > 0.02) {
      final half = radius * 0.72 * Curves.easeOutCubic.transform(t);
      path.moveTo(center.dx - half, center.dy - half);
      path.lineTo(center.dx + half, center.dy + half);
      path.moveTo(center.dx + half, center.dy - half);
      path.lineTo(center.dx - half, center.dy + half);
    }
    if (shadowOpacity > 0) {
      canvas.drawPath(
        path.shift(Offset(0, shadowOffset)),
        Paint()
          ..color = Colors.black.withValues(alpha: shadowOpacity * color.a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 1
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = shadowBlur > 0
              ? MaskFilter.blur(BlurStyle.normal, shadowBlur)
              : null,
      );
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CrosshairPainter oldDelegate) {
    return oldDelegate.shadowOpacity != shadowOpacity ||
        oldDelegate.shadowBlur != shadowBlur ||
        oldDelegate.shadowOffset != shadowOffset ||
        oldDelegate.diameter != diameter ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.color != color ||
        oldDelegate.morph != morph;
  }
}
