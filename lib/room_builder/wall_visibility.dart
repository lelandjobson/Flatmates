import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'model.dart';

/// Reveal useful interior content, not empty space beyond the structure.
/// An empty room is still editable: the floor under the reticle is a target.
/// Furniture contributes its center, including items supported by other items.
Map<String, List<Vector3>> wallRevealTargets(
  RoomBuilderController world,
  Camera camera,
) {
  final result = <String, List<Vector3>>{};
  final ray = CameraRay(origin: camera.position, direction: camera.forward);
  for (final room in world.rooms) {
    final floor = world.surface(room.id, 'floor')!;
    final point = Camera.intersectPlane(
      ray: ray,
      point: floor.frame.origin,
      normal: floor.frame.normal,
    );
    if (point != null &&
        floor.regions.any(
          (r) => r.contains(floor.frame.local(point), boundary: false),
        )) {
      result.putIfAbsent(room.id, () => []).add(point);
    }
  }
  for (final item in world.visibleItems.where((e) => !e.item.isOpening)) {
    var parent = world.entities[item.support];
    final visited = <String>{};
    while (parent != null && !parent.item.isRoom && visited.add(parent.id)) {
      parent = world.entities[parent.support];
    }
    if (parent == null || !parent.item.isRoom) continue;
    result
        .putIfAbsent(parent.id, () => [])
        .add(
          item.frame.point(
            item.object.region.bounds.center,
            item.item.height / 2,
          ),
        );
  }
  for (final friend in world.friends.values) {
    if (!friend.collected || friend.homeVolume == null) continue;
    final volume = world.volumes
        .where((v) => v.object.region.contains(friend.position))
        .firstOrNull;
    if (volume != null) {
      result
          .putIfAbsent(volume.id, () => [])
          .add(Vector3(friend.position.dx, .12, -friend.position.dy));
    }
  }
  final targets = result.values.expand((points) => points).toList();
  for (final partition in world.entities.values.where(
    (e) => e.item == RoomItem.partition,
  )) {
    result[partition.id] = targets;
  }
  return result;
}

/// A ray from interior content toward the viewer must cross intact wall
/// material before reaching the camera. Parallel orthographic rays must not
/// change direction when panning (unlike perspective rays).
double wallObstruction(
  RoomSurface wall,
  Camera camera,
  Iterable<Vector3> targets, {
  bool twoSided = false,
}) {
  var weight = 0.0;
  for (final target in targets) {
    final towardEye = camera.projection == ProjectionType.orthographic
        ? -camera.forward
        : (camera.position - target).normalized();
    final facing = towardEye.dot(wall.frame.normal);
    if ((twoSided ? facing.abs() : facing) <= geometryEpsilon) continue;
    final hit = Camera.intersectPlane(
      ray: CameraRay(origin: target, direction: towardEye),
      point: wall.frame.origin,
      normal: wall.frame.normal,
    );
    if (hit == null ||
        (hit - target).length <= geometryEpsilon ||
        (camera.position - hit).dot(towardEye) <= camera.near) {
      continue;
    }
    final local = wall.frame.local(hit);
    if (!wall.regions.any((r) => r.contains(local, boundary: false))) continue;
    // Ease the reveal in as the obstruction enters the wall, rather than
    // switching a whole panel off when a ray barely touches a corner.
    final b = wall.frame.region.bounds;
    final margin = math.min(
      math.min(local.dx - b.left, b.right - local.dx),
      math.min(local.dy - b.top, b.bottom - local.dy),
    );
    final t = (margin / .12).clamp(0.0, 1.0);
    weight = math.max(weight, t * t * (3 - 2 * t));
  }
  return weight;
}
