import 'package:flutter/material.dart';

/// A clipped, two-rectangle overview; it never renders workspace contents.
class CraftMinimap extends StatelessWidget {
  const CraftMinimap({
    super.key,
    required this.camera,
    required this.viewport,
    required this.extent,
  });
  final TransformationController camera;
  final Size viewport;
  final double extent;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xe625282c),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: CustomPaint(
          size: const Size(68, 68),
          painter: CraftMinimapPainter(camera, viewport, extent),
        ),
      ),
    ),
  );
}

class CraftMinimapPainter extends CustomPainter {
  CraftMinimapPainter(this.camera, this.viewport, this.extent)
    : super(repaint: camera);
  final TransformationController camera;
  final Size viewport;
  final double extent;

  Rect visibleRect(Size size) {
    final world = Rect.fromPoints(
      camera.toScene(Offset.zero),
      camera.toScene(viewport.bottomRight(Offset.zero)),
    );
    return Rect.fromLTRB(
      world.left / extent * size.width,
      world.top / extent * size.height,
      world.right / extent * size.width,
      world.bottom / extent * size.height,
    ).intersect(Offset.zero & size);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(area, Paint()..color = const Color(0xff38515c));
    canvas.drawRect(
      area.deflate(.5),
      Paint()
        ..color = Colors.white38
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final visible = visibleRect(size);
    if (visible.isEmpty) return;
    canvas.save();
    canvas.clipRect(area);
    canvas.drawRect(
      visible,
      Paint()..color = Colors.white.withValues(alpha: .12),
    );
    canvas.drawRect(
      visible,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(CraftMinimapPainter old) =>
      camera != old.camera || viewport != old.viewport || extent != old.extent;
}
