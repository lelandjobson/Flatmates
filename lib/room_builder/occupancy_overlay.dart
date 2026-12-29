import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../rendering/scene/scene.dart';
import 'controller.dart';

/// Diagnostic projection of the headless graph and its cached surface links.
class OccupancyDebugPainter extends CustomPainter {
  OccupancyDebugPainter(this.world, this.scene) : super(repaint: scene);
  final RoomBuilderController world;
  final Scene scene;
  @override
  void paint(Canvas canvas, Size size) {
    final camera = scene.camera;
    if (camera == null) return;
    final graph = world.occupancy;
    Offset? project(Vector3 point) => camera.projectToScreen(point, size);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    void line(Vector3 a, Vector3 b, Color color) {
      final p = project(a), q = project(b);
      if (p == null || q == null) return;
      canvas.drawLine(p, q, pen..color = color);
    }

    void dot(Vector3 point, Color color, double radius) {
      final p = project(point);
      if (p != null) canvas.drawCircle(p, radius, Paint()..color = color);
    }

    for (final surface in graph.surfaces.values) {
      for (final region in surface.regions) {
        final path = Path()..fillType = PathFillType.evenOdd;
        for (final ring in region.rings) {
          final points = [for (final p in ring) ?project(surface.point(p))];
          if (points.length != ring.length) continue;
          path.addPolygon(points, true);
        }
        canvas.drawPath(path, Paint()..color = const Color(0x333be4b2));
        canvas.drawPath(path, pen..color = const Color(0xff3be4b2));
      }
      dot(surface.point(surface.definition.placement), Colors.yellow, 5);
      for (final p in surface.candidates) {
        dot(
          surface.point(p),
          graph.valid(surface.at(p)) ? Colors.greenAccent : Colors.redAccent,
          2,
        );
      }
      final ring = surface.definition.region.outer;
      for (final i in surface.definition.entries) {
        line(
          surface.point(ring[i]),
          surface.point(ring[(i + 1) % ring.length]),
          Colors.lightBlueAccent,
        );
      }
    }
    for (final portal in graph.portals) {
      for (var i = 0; i < 12; i++) {
        line(
          portal.point(i / 12),
          portal.point((i + 1) / 12),
          const Color(0x995ccfff),
        );
      }
    }
    for (final rejected in graph.rejected) {
      line(rejected.$1, rejected.$2, const Color(0x66ff4949));
    }
    for (final state in world.traversal.values) {
      final target = state.intent == null ? null : graph.point(state.intent!);
      if (target != null) dot(target, Colors.purpleAccent, 6);
      final segment = state.segment;
      if (segment != null) line(segment.start, segment.end, Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant OccupancyDebugPainter oldDelegate) => true;
}
