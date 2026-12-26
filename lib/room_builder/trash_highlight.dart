import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import '../rendering/scene/scene.dart';

const roomTrashColor = Color(0xffff625f);

/// A screen-space halo follows the selected craft's actual mesh edges. Material
/// tint stays in the scene so depth ordering is retained by both renderers.
class RoomTrashHighlightPainter extends CustomPainter {
  RoomTrashHighlightPainter({
    required this.scene,
    required this.camera,
    required this.owner,
  });
  final Scene scene;
  final Camera camera;
  final String owner;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path();
    for (final mesh in scene.meshes.where(
      (mesh) =>
          mesh.visible &&
          mesh.material.opacity >= .4 &&
          mesh.id.startsWith('$owner/'),
    )) {
      final transform = mesh.transformMatrix;
      final points = [
        for (final vertex in mesh.geometry.vertices)
          camera.projectToScreen(transform.transformed3(vertex), size),
      ];
      for (final face in mesh.geometry.faces) {
        if (face.length < 3 || face.any((i) => points[i] == null)) continue;
        outline.addPolygon([for (final i in face) points[i]!], true);
      }
    }
    canvas.drawPath(
      outline,
      Paint()
        ..color = roomTrashColor.withValues(alpha: .65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(
      outline,
      Paint()
        ..color = roomTrashColor.withValues(alpha: .85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant RoomTrashHighlightPainter oldDelegate) => true;
}
