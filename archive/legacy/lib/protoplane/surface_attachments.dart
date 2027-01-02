import 'controller.dart';

/// Descendants of focused surfaces, following placement frames rather than
/// spatial proximity. A room's other faces are not children of its floor.
({Set<String> surfaces, Set<String> objects}) surfaceAttachments(
  ProtoplaneController model,
  Iterable<String> surfaceIds, {
  Iterable<String> objectIds = const [],
}) {
  final surfaces = surfaceIds.toSet(), objects = objectIds.toSet();
  bool changed;
  do {
    changed = false;
    for (final assembly in model.assemblies.values) {
      if (assembly.supports.any(surfaces.contains)) {
        for (final entry in assembly.components.entries) {
          if (entry.key == 'opening') continue;
          final id = entry.value;
          if (model.objects.containsKey(id) && objects.add(id)) changed = true;
        }
      }
    }
    for (final plane in model.planes.values) {
      if (objects.contains(plane.owner) && surfaces.add(plane.id)) {
        changed = true;
      }
    }
    for (final object in model.objects.values) {
      if (objects.contains(object.id)) continue;
      final frame = model.objectPlane(object);
      var attached =
          surfaces.contains(object.planeId) ||
          surfaces.contains(frame.supportSurfaceId) ||
          surfaces.contains(object.linear?.sourcePlaneId) ||
          objects.contains(frame.owner);
      if (!attached && frame.supportSurfaceId == null) {
        // Older placement frames saved the supporting face's identity/basis,
        // but not its surface ID. Recover only the matching face and region.
        attached = surfaces.any((id) {
          final source = model.planes[id];
          if (source == null ||
              source.owner == null ||
              frame.owner != source.owner ||
              frame.roomId != source.roomId ||
              frame.roomFace != source.roomFace ||
              frame.interior != source.interior ||
              frame.normal.dot(source.normal) < .99999 ||
              (frame.origin - source.origin).dot(source.normal).abs() >
                  .00001) {
            return false;
          }
          return source.region.contains(
            source.local(frame.point(object.region.bounds.center)),
          );
        });
      }
      if (attached && objects.add(object.id)) changed = true;
    }
  } while (changed);
  return (surfaces: surfaces, objects: objects);
}
