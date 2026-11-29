import 'dart:ui';
import 'package:vector_math/vector_math_64.dart';
import '../rendering/scene/camera.dart';
import 'models.dart';

/// Style values use 256 ink units per world unit, independent of camera zoom.
const paperInkUnits = 256.0;

/// The same plane-to-viewport transform used by the paper's planar textures.
/// Ink is drawn on the plane, so its width and glow foreshorten with the paper.
Matrix4 paperInkTransform(CraftPlane plane, Camera camera, Size size) {
  final origin = plane.origin,
      u = plane.u / paperInkUnits,
      v = plane.v / paperInkUnits;
  final basis = Matrix4.identity()
    ..setColumn(0, Vector4(u.x, u.y, u.z, 0))
    ..setColumn(1, Vector4(v.x, v.y, v.z, 0))
    ..setColumn(3, Vector4(origin.x, origin.y, origin.z, 1));
  final viewport = Matrix4.identity()
    ..setEntry(0, 0, size.width / 2)
    ..setEntry(1, 1, -size.height / 2)
    ..setEntry(0, 3, size.width / 2)
    ..setEntry(1, 3, size.height / 2);
  return viewport * camera.viewProjectionMatrix(size) * basis;
}
