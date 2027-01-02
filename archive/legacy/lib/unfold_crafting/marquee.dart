import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../protoplane/geometry.dart' show inRing, segmentsTouch;
import 'geometry.dart';
import 'painter.dart' show unfoldAccent;

/// Window selection includes boundary vertices. Crossing selection also accepts
/// edge contact and a box entirely inside a projected face.
bool marqueeMatches(List<Offset> ring, Rect box, {required bool crossing}) {
  bool inside(Offset p) =>
      p.dx >= box.left - unfoldEpsilon &&
      p.dx <= box.right + unfoldEpsilon &&
      p.dy >= box.top - unfoldEpsilon &&
      p.dy <= box.bottom + unfoldEpsilon;
  if (!crossing) return ring.every(inside);
  if (ring.any(inside)) return true;
  final corners = [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft];
  if (corners.any((p) => inRing(p, ring))) return true;
  for (var i = 0; i < ring.length; i++) {
    for (var j = 0; j < 4; j++) {
      if (segmentsTouch(
        ring[i],
        ring[(i + 1) % ring.length],
        corners[j],
        corners[(j + 1) % 4],
      )) {
        return true;
      }
    }
  }
  return false;
}

class MarqueePainter extends CustomPainter {
  const MarqueePainter({required this.crossing});
  final bool crossing;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = (Offset.zero & size).deflate(.7);
    canvas.drawRect(rect, Paint()..color = unfoldAccent.withValues(alpha: .08));
    if (!crossing) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = unfoldAccent
          ..strokeWidth = 1.3
          ..style = PaintingStyle.stroke,
      );
      return;
    }
    final corners = [
      rect.topLeft,
      rect.topRight,
      rect.bottomRight,
      rect.bottomLeft,
    ];
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4];
      final count = math.max(1, ((b - a).distance / 5).ceil());
      for (var j = 0; j < count; j++) {
        canvas.drawCircle(
          Offset.lerp(a, b, j / count)!,
          1,
          Paint()..color = unfoldAccent,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant MarqueePainter old) => old.crossing != crossing;
}
