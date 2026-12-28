import 'dart:ui';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:vector_math/vector_math_64.dart' show Matrix4, Vector3, Vector4;
import '../protoplane/drawing_visibility.dart';
import '../rendering/mesh.dart';
import '../rendering/scene/camera.dart';
import '../rendering/scene/scene.dart';
import 'model.dart';

bool _wall(Mesh mesh) =>
    !mesh.id.startsWith('@') &&
    mesh.id.split('/').elementAtOrNull(1)?.startsWith('wall-') == true;

/// Friend animation and unchanged scene notifications do not invalidate wall ink.
/// Snapshot values rather than Mesh identity: room refreshes recreate mesh wrappers.
class AssignmentVisibilityCache {
  AssignmentMarkerVisibility? value;
  List<Object?> _wallState = const [];

  AssignmentMarkerVisibility update(Scene scene, Camera camera, Size size) {
    final previous = value;
    final projection = camera.viewProjectionMatrix(size);
    final sameView =
        previous != null &&
        identical(previous.scene, scene) &&
        identical(previous.camera, camera) &&
        previous.size == size &&
        previous.projection == projection;
    final changes = scene.meshChanges;
    if (sameView && changes != null && !changes.any(_wall)) return previous;
    final walls = scene.meshes.where(_wall).toList();
    final state = <Object?>[
      for (final mesh in walls)
        (
          mesh.id,
          mesh.geometry,
          mesh.visible,
          mesh.material.opacity >= .04,
          mesh.material.doubleSided,
          mesh.transformMatrix,
          mesh.cropBox?.min.clone(),
          mesh.cropBox?.max.clone(),
          mesh.groundOcclusion,
        ),
    ];
    if (sameView && listEquals(state, _wallState)) return previous;
    _wallState = state;
    return value = AssignmentMarkerVisibility(scene, camera, size);
  }
}

/// Wall masks are bounded to the marker, share one projection per view, and live
/// until camera/visible wall geometry changes. The bounded cache also limits
/// retained paths when a furniture preview moves through a stationary view.
class AssignmentMarkerVisibility {
  AssignmentMarkerVisibility(this.scene, this.camera, this.size)
    : projection = camera.viewProjectionMatrix(size),
      walls = [
        for (final mesh in scene.meshes)
          if (_wall(mesh) && mesh.visible && mesh.material.opacity >= .04) mesh,
      ] {
    for (final wall in walls) {
      final transform = wall.transformMatrix;
      Rect? bounds;
      var crossesNear = false;
      for (final vertex in wall.geometry.vertices) {
        final point = transform.transformed3(vertex);
        if ((point - camera.position).dot(camera.forward) <= camera.near) {
          crossesNear = true;
          break;
        }
        final screen = project(point);
        if (screen == null) {
          crossesNear = true;
          break;
        }
        final at = Rect.fromLTWH(screen.dx, screen.dy, 0, 0);
        bounds = bounds == null ? at : bounds.expandToInclude(at);
      }
      // Conservative near-plane fallback: clipping may expose a visible sliver.
      _wallBounds[wall] = crossesNear || bounds == null
          ? Offset.zero & size
          : bounds.inflate(1);
    }
  }

  final Scene scene;
  final Camera camera;
  final Size size;
  final Matrix4 projection;
  final List<Mesh> walls;
  final _wallBounds = <Mesh, Rect>{};
  final _planes = <(double, double, double, double, Rect), Path>{};

  Offset? project(Vector3 point) {
    final clip = projection.transformed(Vector4(point.x, point.y, point.z, 1));
    if (!clip.storage.every((v) => v.isFinite) || clip.w < 1e-3) return null;
    return Offset(
      (clip.x / clip.w + 1) * size.width / 2,
      (1 - clip.y / clip.w) * size.height / 2,
    );
  }

  Path onPlane(CraftPlane plane, {Rect? bounds}) {
    final area = (bounds ?? (Offset.zero & size)).intersect(Offset.zero & size);
    if (area.isEmpty) return Path();
    final n = plane.normal;
    final key = (n.x, n.y, n.z, plane.origin.dot(n), area);
    final cached = _planes[key];
    if (cached != null) return cached;
    final covers = Path();
    for (final wall in walls) {
      if (!_wallBounds[wall]!.overlaps(area)) continue;
      covers.addPath(
        drawingOcclusion(
          scene,
          camera,
          size,
          plane,
          onlyMesh: wall,
          includeTransparent: true,
          projection: projection,
        ),
        Offset.zero,
      );
    }
    final visible = Path.combine(
      PathOperation.difference,
      Path()..addRect(area),
      covers,
    );
    if (_planes.length >= 128) _planes.remove(_planes.keys.first);
    _planes[key] = visible;
    return visible;
  }

  /// Floating dots lie in a camera-facing plane through their world anchor.
  Path atPoint(Vector3 point, {Rect? bounds}) => onPlane(
    CraftPlane(
      id: 'occupancy-marker',
      origin: point,
      u: camera.right,
      v: camera.right.cross(camera.forward).normalized(),
      region: rectangle(1, 1),
      grids: const [],
    ),
    bounds: bounds,
  );
}
