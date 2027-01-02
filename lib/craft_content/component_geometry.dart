import 'package:vector_math/vector_math_64.dart';
import '../geometry/geometry.dart' show Geometry;
import 'definition.dart';
import 'geometry.dart' show cross;

/// Generic folded component, independent of its assembly slot's replacement
/// mesh. Coordinates here are derived from the actual face/hinge graph.
Geometry foldedComponentGeometry(ContentDefinition content) {
  final net = content.net!, poses = content.net!.pose(1);
  final room = content.room;
  final upright =
      content.metadata['genericOrientation'] == 'upright' ||
      (content.metadata['genericOrientation'] == null &&
          room['height'] > (room['size'][0] as num) &&
          room['height'] > (room['size'][1] as num));
  final vertices = <Vector3>[], faces = <List<int>>[];
  for (final face in net.faces) {
    final ring = face.polygon.outer;
    final turns = [
      for (var i = 0; i < ring.length; i++)
        cross(
          ring[(i + 1) % ring.length] - ring[i],
          ring[(i + 2) % ring.length] - ring[(i + 1) % ring.length],
        ),
    ];
    final convex =
        turns.every((v) => v >= -1e-7) || turns.every((v) => v <= 1e-7);
    final cells = face.polygon.holes.isEmpty && convex
        ? [ring]
        : face.polygon.triangles;
    for (final triangle in cells) {
      final first = vertices.length;
      for (final p in triangle) {
        final folded = poses[face.id]!.transformed3(Vector3(p.dx, p.dy, 0));
        vertices.add(
          upright
              ? Vector3(folded.x, folded.y, -folded.z)
              : Vector3(folded.x, folded.z, -folded.y),
        );
      }
      faces.add([for (var i = 0; i < triangle.length; i++) first + i]);
    }
  }
  return Geometry(
    id: 'component/${content.ref.key}',
    name: content.metadata['label'],
    vertices: vertices,
    faces: faces,
    colorSeed: 0,
  );
}
