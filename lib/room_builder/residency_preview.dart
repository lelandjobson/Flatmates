import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';

class ResidencyTilePreview extends StatelessWidget {
  const ResidencyTilePreview({
    super.key,
    required this.world,
    required this.camera,
  });
  final RoomBuilderController world;
  final Camera camera;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      key: const Key('residency-tile-preview'),
      painter: _ResidencyPainter(world, camera),
      size: Size.infinite,
    ),
  );
}

class _ResidencyPainter extends CustomPainter {
  _ResidencyPainter(this.world, this.camera);
  final RoomBuilderController world;
  final Camera camera;
  @override
  void paint(Canvas canvas, Size size) {
    final point = camera.intersectGround(size.center(Offset.zero), size);
    if (point == null) return;
    for (final tile in world.volumes) {
      final floor = world.surface(tile.id, 'floor');
      if (floor == null ||
          !floor.regions.any((r) => r.contains(floor.frame.local(point)))) {
        continue;
      }
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final region in floor.regions) {
        for (final ring in region.rings) {
          final points = ring
              .map(
                (p) => camera.projectToScreen(floor.frame.point(p, .006), size),
              )
              .toList();
          if (points.every((p) => p != null)) {
            path.addPolygon(points.cast<Offset>(), true);
          }
        }
      }
      canvas.drawPath(path, Paint()..color = const Color(0x33f0ce84));
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      break;
    }
  }

  @override
  bool shouldRepaint(_ResidencyPainter oldDelegate) => true;
}
