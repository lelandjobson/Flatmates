import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'book_catalog.dart';

/// Small vector illustrations stay crisp in the fan and the zoomed reader.
class IllustratedBookCover extends StatelessWidget {
  const IllustratedBookCover({
    super.key,
    required this.book,
    this.back = false,
  });
  final CraftBook book;
  final bool back;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: book.color,
      border: Border.all(color: Colors.white24),
    ),
    child: FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: 180,
        height: 291,
        child: CustomPaint(painter: _CoverArt(book.id, book.color, back)),
      ),
    ),
  );
}

class _CoverArt extends CustomPainter {
  const _CoverArt(this.id, this.color, this.back);
  final String id;
  final Color color;
  final bool back;
  static const ink = Color(0xfff2dfb9);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 180, size.height / 291);
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = ink.withValues(alpha: .18);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(9, 9, 162, 273),
        const Radius.circular(3),
      ),
      line..color = ink.withValues(alpha: .48),
    );
    canvas.drawLine(
      const Offset(15, 12),
      const Offset(15, 279),
      line..color = Colors.black26,
    );
    line.color = ink;
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(
        Offset(65 + i * 7, 31 + i * 5),
        Offset(115 - i * 7, 31 + i * 5),
        line..color = ink.withValues(alpha: .5),
      );
    }
    canvas.save();
    if (back) {
      canvas.translate(45, 65);
      canvas.scale(.5);
    }
    line.color = ink;
    switch (id) {
      case 'bedroom':
        final arch = Path()
          ..moveTo(46, 177)
          ..lineTo(46, 91)
          ..cubicTo(46, 45, 134, 45, 134, 91)
          ..lineTo(134, 177)
          ..close();
        canvas.drawPath(arch, fill);
        canvas.drawPath(arch, line);
        canvas.drawLine(const Offset(90, 60), const Offset(90, 117), line);
        canvas.drawLine(const Offset(48, 100), const Offset(132, 100), line);
        canvas.drawCircle(const Offset(111, 80), 11, Paint()..color = ink);
        canvas.drawCircle(
          const Offset(116, 76),
          10,
          Paint()..color = Color.lerp(color, ink, .18)!,
        );
        final bed = Path()
          ..moveTo(39, 142)
          ..lineTo(64, 126)
          ..lineTo(140, 142)
          ..lineTo(117, 164)
          ..close();
        canvas.drawPath(bed, Paint()..color = color);
        canvas.drawPath(bed, line);
        canvas.drawPath(
          Path()
            ..moveTo(39, 142)
            ..lineTo(39, 161)
            ..lineTo(117, 183)
            ..lineTo(140, 160)
            ..lineTo(140, 142)
            ..moveTo(117, 164)
            ..lineTo(117, 183),
          line,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(55, 130, 28, 13),
            const Radius.circular(5),
          ),
          fill,
        );
        canvas.drawLine(const Offset(45, 164), const Offset(45, 177), line);
        canvas.drawLine(const Offset(132, 170), const Offset(132, 180), line);
        canvas.drawLine(const Offset(118, 183), const Offset(118, 192), line);
      case 'lighting':
        canvas.drawCircle(const Offset(90, 113), 51, fill);
        for (var i = 0; i < 12; i++) {
          final a = i * math.pi / 6;
          canvas.drawLine(
            Offset(90 + math.cos(a) * 58, 113 + math.sin(a) * 58),
            Offset(90 + math.cos(a) * 65, 113 + math.sin(a) * 65),
            line..color = ink.withValues(alpha: .7),
          );
        }
        line.color = ink;
        final shade = Path()
          ..moveTo(70, 88)
          ..lineTo(110, 88)
          ..lineTo(131, 135)
          ..quadraticBezierTo(90, 146, 49, 135)
          ..close();
        canvas.drawPath(shade, Paint()..color = color);
        canvas.drawPath(shade, line);
        canvas.drawLine(const Offset(90, 143), const Offset(90, 185), line);
        canvas.drawOval(const Rect.fromLTWH(67, 181, 46, 10), fill);
        canvas.drawOval(const Rect.fromLTWH(67, 181, 46, 10), line);
        canvas.drawLine(const Offset(111, 140), const Offset(111, 155), line);
        canvas.drawCircle(const Offset(111, 158), 2, Paint()..color = ink);
        for (var i = 0; i < 3; i++) {
          canvas.drawLine(
            Offset(77 + i * 13, 93),
            Offset(70 + i * 20, 130),
            line..color = ink.withValues(alpha: .35),
          );
        }
      default:
        canvas.save();
        canvas.translate(90, 126);
        canvas.rotate(-.14);
        canvas.drawRect(const Rect.fromLTWH(-48, -62, 96, 124), fill);
        canvas.drawRect(const Rect.fromLTWH(-48, -62, 96, 124), line);
        canvas.drawRect(const Rect.fromLTWH(-39, -53, 78, 106), line);
        for (final radius in [30.0, 20.0, 10.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(0, -radius * 1.4)
              ..lineTo(radius, 0)
              ..lineTo(0, radius * 1.4)
              ..lineTo(-radius, 0)
              ..close(),
            line,
          );
        }
        for (var i = -4; i <= 4; i++) {
          canvas.drawLine(Offset(i * 10.0, -62), Offset(i * 10.0, -70), line);
          canvas.drawLine(Offset(i * 10.0, 62), Offset(i * 10.0, 70), line);
        }
        for (final y in [-43.0, 43.0]) {
          for (final x in [-27.0, 27.0]) {
            canvas.drawCircle(Offset(x, y), 2.5, Paint()..color = ink);
          }
        }
        canvas.restore();
    }
    canvas.restore();
    for (var i = 0; i < (back ? 7 : 3); i++) {
      final half = [31.0, 40.0, 24.0, 35.0][i % 4];
      canvas.drawLine(
        Offset(90 - half, 248 + i * 5.0 - (back ? 35 : 0)),
        Offset(90 + half, 248 + i * 5.0 - (back ? 35 : 0)),
        line
          ..color = ink.withValues(alpha: .45)
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_CoverArt old) =>
      id != old.id || color != old.color || back != old.back;
}
