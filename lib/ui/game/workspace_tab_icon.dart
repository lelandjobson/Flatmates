import 'package:flutter/material.dart';

enum WorkspaceTabSymbol { crafting, shop, library }

/// Outline tab symbols with a shared, light stroke at their displayed size.
class WorkspaceTabIcon extends StatelessWidget {
  const WorkspaceTabIcon({
    super.key,
    required this.symbol,
    this.color = Colors.white,
    this.size = 24,
  });

  final WorkspaceTabSymbol symbol;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _WorkspaceTabIconPainter(symbol, color),
  );
}

class _WorkspaceTabIconPainter extends CustomPainter {
  const _WorkspaceTabIconPainter(this.symbol, this.color);
  final WorkspaceTabSymbol symbol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    switch (symbol) {
      case WorkspaceTabSymbol.crafting:
        // Crossed ruler sections stop behind the pencil.
        path
          ..moveTo(9, 12)
          ..lineTo(3, 6)
          ..lineTo(6, 3)
          ..lineTo(12, 9)
          ..moveTo(15, 12)
          ..lineTo(21, 18)
          ..lineTo(18, 21)
          ..lineTo(12, 15)
          ..moveTo(6, 7)
          ..lineTo(7.5, 5.5)
          ..moveTo(16.5, 17.5)
          ..lineTo(18, 16)
          ..moveTo(3, 21)
          ..lineTo(4, 16)
          ..lineTo(17, 3)
          ..quadraticBezierTo(18, 2, 19, 3)
          ..lineTo(21, 5)
          ..quadraticBezierTo(22, 6, 21, 7)
          ..lineTo(8, 20)
          ..close()
          ..moveTo(16, 4)
          ..lineTo(20, 8)
          ..moveTo(4, 16)
          ..lineTo(8, 20);
      case WorkspaceTabSymbol.library:
        path
          ..moveTo(12, 6)
          ..quadraticBezierTo(7, 3, 2, 5)
          ..lineTo(2, 20)
          ..quadraticBezierTo(7, 18, 12, 21)
          ..quadraticBezierTo(17, 18, 22, 20)
          ..lineTo(22, 5)
          ..quadraticBezierTo(17, 3, 12, 6)
          ..lineTo(12, 21)
          ..moveTo(5, 9)
          ..quadraticBezierTo(7, 8.5, 9, 10)
          ..moveTo(15, 10)
          ..quadraticBezierTo(17, 8.5, 19, 9);
      case WorkspaceTabSymbol.shop:
        path
          ..moveTo(2, 9)
          ..lineTo(5, 3)
          ..lineTo(19, 3)
          ..lineTo(22, 9);
        for (var x = 2.0; x < 22; x += 5) {
          path
            ..moveTo(x, 9)
            ..cubicTo(x, 13, x + 5, 13, x + 5, 9);
        }
        path
          ..moveTo(7, 9)
          ..lineTo(8, 3)
          ..moveTo(12, 9)
          ..lineTo(12, 3)
          ..moveTo(17, 9)
          ..lineTo(16, 3)
          ..moveTo(4, 12)
          ..lineTo(4, 21)
          ..lineTo(20, 21)
          ..lineTo(20, 12)
          ..moveTo(10, 21)
          ..lineTo(10, 15)
          ..lineTo(15, 15)
          ..lineTo(15, 21);
    }
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WorkspaceTabIconPainter oldDelegate) =>
      oldDelegate.symbol != symbol || oldDelegate.color != color;
}
