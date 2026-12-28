import 'package:flutter/material.dart';
import '../rendering/scene/scene.dart';
import 'assignment_appearance.dart';
import 'friend_hover_outline.dart';

/// Full-object silhouette ink, at display resolution for both renderers.
class AssignmentOutlinePainter extends CustomPainter {
  AssignmentOutlinePainter({required this.scene, required this.appearance})
    : super(repaint: Listenable.merge([scene, appearance.animation]));
  static const width = 5.0;
  final Scene scene;
  final AssignmentAppearance appearance;

  @override
  void paint(Canvas canvas, Size size) {
    final camera = scene.camera;
    if (camera == null || size.isEmpty) return;
    final targets = {
      ...appearance.previousObjects.keys,
      ...appearance.objects.keys,
    };
    final paths = <String, Path>{};
    final projection = camera.viewProjectionMatrix(size);
    for (final mesh in scene.meshes) {
      final owner = mesh.id.split('/').first;
      if (!targets.contains(owner) ||
          !mesh.visible ||
          mesh.material.opacity <= 0) {
        continue;
      }
      paths
          .putIfAbsent(owner, Path.new)
          .addPath(
            RoomFriendHoverOutlinePainter.projectSilhouette(
              mesh.geometry,
              projection * mesh.transformMatrix,
              size,
            ),
            Offset.zero,
          );
    }
    void draw(Map<String, List<Color>> objects, double opacity) {
      if (opacity <= 0) return;
      for (final entry in objects.entries) {
        final path = paths[entry.key];
        if (path == null) continue;
        final bounds = path.getBounds().inflate(12);
        if (!bounds.overlaps(Offset.zero & size)) continue;
        canvas.save();
        canvas.clipRect(bounds);
        canvas.saveLayer(
          bounds,
          Paint()..color = Colors.white.withValues(alpha: opacity),
        );
        for (final (index, color) in entry.value.indexed) {
          canvas.save();
          canvas.clipRect(
            Rect.fromLTWH(
              bounds.left + bounds.width * index / entry.value.length,
              bounds.top,
              bounds.width / entry.value.length,
              bounds.height,
            ),
          );
          canvas.drawPath(
            path,
            Paint()
              ..color = color.withValues(alpha: .25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 18
              ..strokeJoin = StrokeJoin.round,
          );
          canvas.drawPath(
            path,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = width * 2
              ..strokeJoin = StrokeJoin.round,
          );
          canvas.restore();
        }
        // Erase the union of faces, leaving only exterior silhouette ink.
        canvas.drawPath(path, Paint()..blendMode = BlendMode.dstOut);
        canvas.restore();
        canvas.restore();
      }
    }

    draw(appearance.previousObjects, 1 - appearance.progress);
    draw(appearance.objects, appearance.progress);
  }

  @override
  bool shouldRepaint(covariant AssignmentOutlinePainter oldDelegate) => true;
}
