import 'package:flutter/material.dart';
import 'catalog.dart';
import 'shop_catalog.dart' show patternedPapers;

/// The same procedural paper finish in the store and on unfolded sheets.
class PaperSwatch extends StatelessWidget {
  const PaperSwatch({super.key, required this.paper});
  final String paper;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _PaperPainter(paper));
}

void paintPaperPattern(
  Canvas canvas,
  Rect bounds,
  String paper, {
  double opacity = 1,
  double spacing = 12,
}) {
  if (!patternedPapers.contains(paper)) return;
  final ink = Paint()..color = Colors.grey.withValues(alpha: opacity);
  canvas.save();
  canvas.clipRect(bounds);
  switch (paper) {
    case 'stripes':
      ink.strokeWidth = spacing * .28;
      for (
        double x = bounds.left - bounds.height;
        x < bounds.right;
        x += spacing
      ) {
        canvas.drawLine(
          Offset(x, bounds.bottom),
          Offset(x + bounds.height, bounds.top),
          ink,
        );
      }
    case 'dots':
      for (
        double y = bounds.top + spacing / 2;
        y < bounds.bottom;
        y += spacing
      ) {
        for (
          double x = bounds.left + spacing / 2;
          x < bounds.right;
          x += spacing
        ) {
          canvas.drawCircle(Offset(x, y), spacing * .13, ink);
        }
      }
    case 'gingham':
      for (double x = bounds.left; x < bounds.right; x += spacing) {
        canvas.drawRect(
          Rect.fromLTWH(x, bounds.top, spacing / 2, bounds.height),
          ink,
        );
      }
      for (double y = bounds.top; y < bounds.bottom; y += spacing) {
        canvas.drawRect(
          Rect.fromLTWH(bounds.left, y, bounds.width, spacing / 2),
          ink,
        );
      }
  }
  canvas.restore();
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.paper);
  final String paper;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final color = paperColors[paper]!;
    canvas.drawRect(
      bounds,
      patternedPapers.contains(paper)
          ? (Paint()..color = Colors.white)
          : (Paint()
              ..shader = LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(color, Colors.white, .12)!,
                  color,
                  Color.lerp(color, Colors.black, .1)!,
                ],
              ).createShader(bounds)),
    );
    paintPaperPattern(canvas, bounds, paper, spacing: size.shortestSide / 12);
  }

  @override
  bool shouldRepaint(_PaperPainter oldDelegate) => oldDelegate.paper != paper;
}
