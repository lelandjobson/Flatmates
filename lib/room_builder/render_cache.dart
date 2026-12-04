import 'dart:ui';
import '../geometry/geometry.dart' show Geometry, MaterialModel;
import '../protoplane/meshes.dart' as meshes;
import '../rendering/mesh.dart';
import 'model.dart';
import 'presentation.dart' as presentation;

/// Geometry follows model changes; panning, selection and fades only change
/// presentation. Weak keys release old surface/element versions after history.
class RoomRenderCache {
  final _surfaces = Expando<List<Geometry>>();
  final _items = Expando<List<Mesh>>();
  Object? _previewKey;
  List<Mesh> _preview = [];

  List<Geometry> surfaceGeometry(RoomSurface surface) =>
      _surfaces[surface] ??= List.unmodifiable([
        for (final (index, region) in surface.regions.indexed)
          meshes.regionGeometry(
            '${surface.owner}/${surface.key}/$index',
            surface.frame,
            region,
            .01,
          ),
      ]);

  List<Mesh> itemMeshes(RoomEntity entity, {Color? tint}) {
    final result = _items[entity] ??= presentation.itemMeshes(entity);
    for (final mesh in result) {
      mesh.material = MaterialModel(
        color: tint ?? presentation.roomWallColor,
        doubleSided: true,
        strokeEdges: false,
      );
    }
    return result;
  }

  List<Mesh> previewMeshes(RoomEntity entity) {
    final f = entity.frame;
    final key = (
      entity.item,
      entity.id,
      entity.object.region,
      entity.quarterTurns,
      entity.alignment,
      (f.origin.x, f.origin.y, f.origin.z),
      (f.u.x, f.u.y, f.u.z),
      (f.v.x, f.v.y, f.v.z),
    );
    if (key != _previewKey) {
      _previewKey = key;
      const color = Color(0xffb8d8b8);
      _preview = entity.item.isRoom
          ? meshes
                .objectMeshes(entity.object, entity.frame, opacity: .35)
                .where((m) => !m.id.startsWith('${entity.id}-roof-'))
                .toList()
          : presentation.itemMeshes(entity, opacity: .45, tint: color);
      if (entity.item.isRoom) {
        for (final mesh in _preview) {
          mesh.material = const MaterialModel(
            color: color,
            opacity: .35,
            doubleSided: true,
            strokeEdges: true,
          );
        }
      }
    }
    for (final mesh in _preview) {
      mesh.castsShadow = false;
    }
    return _preview;
  }
}
