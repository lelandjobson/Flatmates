import 'dart:ui';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../geometry/geometry.dart' show Geometry, MaterialModel;
import '../protoplane/meshes.dart' as meshes;
import '../rendering/mesh.dart';
import '../rendering/mesh_edges.dart';
import 'model.dart';
import 'presentation.dart' as presentation;
import 'floor_edges.dart';
import 'wall_edges.dart';
import 'volume_creation.dart';
import '../paper_crafting/catalog.dart';
import '../paper_crafting/assembly_slots.dart';

/// Geometry follows model changes; panning, selection and fades only change
/// presentation. Weak keys release old surface/element versions after history.
class RoomRenderCache {
  final floorEdges = RoomFloorEdges();
  final wallEdges = RoomWallEdges();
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
            presentation.roomSurfaceDepth,
          ),
      ]);

  List<Mesh> itemMeshes(
    RoomEntity entity, {
    Color? tint,
    List<String>? colors,
    double creationProgress = 1,
  }) {
    final result = _items[entity] ??= colors == null
        ? _batchItem(entity)
        : presentation.itemMeshes(entity);
    for (final mesh in result) {
      mesh.material = MaterialModel(
        color: volumeCreationColor(
          tint ??
              (colors == null
                  ? presentation.roomWallColor
                  : paperColors[assemblyPartColor(
                      entity.item.name,
                      mesh.id.substring(entity.id.length + 1),
                      colors,
                      entity.item.revision,
                    )]!),
          creationProgress,
        ),
        doubleSided: true,
        strokeEdges: false,
      );
    }
    return result;
  }

  // Item parts share an opaque material and already contain world-space
  // vertices. Submit them together: a chair needs one draw, not six. Preserve
  // every face (and its winding) so normals, shadows and CPU picking agree.
  // Keep translucent previews separate for per-part transparency sorting.
  List<Mesh> _batchItem(RoomEntity entity) {
    final parts = presentation.itemMeshes(entity);
    if (parts.length <= 1) return parts;
    final vertices = <Vector3>[];
    final faces = <List<int>>[];
    for (final part in parts) {
      final start = vertices.length;
      vertices.addAll(part.geometry.vertices);
      faces.addAll([
        for (final face in part.geometry.faces)
          [for (final index in face) start + index],
      ]);
    }
    final id = '${entity.id}/body';
    return [
      Mesh(
        id: id,
        name: entity.item.label,
        position: parts.first.position.clone(),
        geometry: Geometry(
          id: id,
          name: entity.item.label,
          vertices: vertices,
          faces: faces,
          colorSeed: parts.first.geometry.colorSeed,
        ),
        material: parts.first.material,
        textureUp: entity.frame.u,
        shadeEdges: true,
        creaseEdges: true,
        edgeCategory: MeshEdgeCategory.furniture,
      ),
    ];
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
                .where(
                  (m) =>
                      !m.id.startsWith('${entity.id}-roof-') &&
                      (entity.item != RoomItem.floor || m.id.contains('floor')),
                )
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
