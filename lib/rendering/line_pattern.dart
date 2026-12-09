import 'dart:math' as math;
import 'dart:ui';

/// Shared mesh-edge pattern vocabulary. Distances are logical screen pixels;
/// GPU ribbons implement these same cycles in renderer/mesh_edge.fmat.
enum LinePattern {
  solid('Solid'),
  dotted('Dotted'),
  dashed('Dashed'),
  longDash('Long dash'),
  dashDot('Dash-dot');

  const LinePattern(this.label);
  final String label;
}

/// Paint one projected mesh edge with the same pixel sizing as the GPU path.
/// Endpoints, rather than time or camera position, anchor the pattern phase.
void paintPatternedLine(
  Canvas canvas,
  Offset a,
  Offset b,
  Paint paint,
  LinePattern pattern,
) {
  if (pattern == LinePattern.solid) {
    canvas.drawLine(a, b, paint);
    return;
  }
  final length = (b - a).distance;
  if (length < 1e-6) return;
  final direction = (b - a) / length;
  final width = paint.strokeWidth;
  final unit = math.max(1.0, width);
  final gap = 3 * unit;
  final dash = (pattern == LinePattern.longDash ? 10 : 5) * unit;
  final period = switch (pattern) {
    LinePattern.dotted => 4 * unit,
    LinePattern.dashDot => dash + gap * 2 + width,
    _ => dash + gap,
  };
  final previousCap = paint.strokeCap;
  final previousStyle = paint.style;
  paint.style = PaintingStyle.fill;
  paint.strokeCap = StrokeCap.butt;
  for (var start = 0.0; start < length; start += period) {
    if (pattern != LinePattern.dotted) {
      canvas.drawLine(
        a + direction * start,
        a + direction * math.min(start + dash, length),
        paint,
      );
    }
    if (pattern == LinePattern.dotted || pattern == LinePattern.dashDot) {
      final center =
          start +
          (pattern == LinePattern.dotted ? period / 2 : dash + gap + width / 2);
      if (center + width / 2 <= length) {
        canvas.drawCircle(a + direction * center, width / 2, paint);
      }
    }
  }
  paint.strokeCap = previousCap;
  paint.style = previousStyle;
}
