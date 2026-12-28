import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4, Vector4;

import '../geometry/geometry.dart';
import '../rendering/scene/scene.dart';
import 'selection.dart';
import 'selection_glow.dart';

/// Native-resolution silhouette ink shared by the Canvas and GPU scene views.
/// Only the hovered body is projected; eyes and mesh triangulation aren't inked.
class RoomFriendHoverOutlinePainter extends CustomPainter {
  RoomFriendHoverOutlinePainter({
    required this.scene,
    required this.glow,
    Listenable? selectionChanges,
  }) : super(repaint: Listenable.merge([scene, selectionChanges]));

  static const width = 3.5;
  final Scene scene;
  final RoomSelectionGlow glow;
  Geometry? _geometry;
  Matrix4? _projection;
  Size? _size;
  Path _silhouette = Path();

  @override
  void paint(Canvas canvas, Size size) {
    final target = glow.hovered;
    final camera = scene.camera;
    if (target?.kind != SelectionKind.friend ||
        camera == null ||
        size.isEmpty) {
      return;
    }
    final body = scene.meshById('@friend/${target!.id}/body');
    if (body == null || !body.visible || body.material.opacity <= 0) return;
    final projection = camera.viewProjectionMatrix(size) * body.transformMatrix;
    if (!identical(_geometry, body.geometry) ||
        _projection != projection ||
        _size != size) {
      _geometry = body.geometry;
      _projection = projection;
      _size = size;
      _silhouette = projectSilhouette(body.geometry, projection, size);
    }
    final bounds = _silhouette.getBounds().inflate(width + 2);
    if (!bounds.overlaps(Offset.zero & size)) return;

    // All polygons have the same winding, so the nonzero fill describes their
    // union, including concavities/cutouts. Erasing the filled silhouette from a
    // body-sized layer removes internal strokes without polygon booleans/blur.
    canvas.save();
    canvas.clipRect(bounds);
    canvas.saveLayer(bounds, Paint());
    final alpha = body.material.opacity.clamp(0.0, 1.0);
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      _silhouette,
      ink
        ..strokeWidth = width * 2
        ..color = glow.color.withValues(alpha: alpha),
    );
    canvas.drawPath(_silhouette, Paint()..blendMode = BlendMode.dstOut);
    canvas.restore();
    canvas.restore();
  }

  static Path projectSilhouette(
    Geometry geometry,
    Matrix4 projection,
    Size size,
  ) {
    final points = [
      for (final vertex in geometry.vertices)
        projection.transformed(Vector4(vertex.x, vertex.y, vertex.z, 1)),
    ];
    final path = Path();
    for (final face in geometry.faces) {
      if (face.length < 3) continue;
      final polygon = <Offset>[];
      for (final index in face) {
        final clip = points[index];
        // Do not create a giant outline when the camera crosses a face.
        if (clip.w < 1e-3 || !clip.storage.every((v) => v.isFinite)) break;
        polygon.add(
          Offset(
            (clip.x / clip.w + 1) * size.width / 2,
            (1 - clip.y / clip.w) * size.height / 2,
          ),
        );
      }
      if (polygon.length != face.length) continue;
      var area = 0.0;
      for (var i = 0; i < polygon.length; i++) {
        final a = polygon[i], b = polygon[(i + 1) % polygon.length];
        area += a.dx * b.dy - b.dx * a.dy;
      }
      if (area.abs() < 1e-6) continue;
      path.addPolygon(area < 0 ? polygon.reversed.toList() : polygon, true);
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant RoomFriendHoverOutlinePainter oldDelegate) =>
      oldDelegate.scene != scene || oldDelegate.glow != glow;
}
