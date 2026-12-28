import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../geometry/geometry.dart' show Geometry;
import '../rendering/mesh.dart';
import 'controller.dart';
import 'model.dart';

String meshOwner(Mesh mesh) => mesh.id.startsWith('@friend/')
    ? mesh.id.split('/').take(2).join('/')
    : mesh.id.split('/').first;

/// Furniture geometry is authored in world space; friend bodies use mesh-local
/// coordinates. Persist edits relative to their owner so moving keeps the cut.
Matrix4 editAnchor(RoomBuilderController world, String owner, Mesh mesh) {
  final entity = world.entities[owner];
  if (entity == null) return mesh.transformMatrix;
  final frame = entity.frame;
  final origin = frame.point(entity.object.region.bounds.center);
  final anchor = Matrix4.identity()
    ..setColumn(0, Vector4(frame.u.x, frame.u.y, frame.u.z, 0))
    ..setColumn(1, Vector4(frame.v.x, frame.v.y, frame.v.z, 0))
    ..setColumn(2, Vector4(frame.normal.x, frame.normal.y, frame.normal.z, 0))
    ..setColumn(3, Vector4(origin.x, origin.y, origin.z, 1));
  // Keep saved owner-relative cuts attached when presentation lifts the mesh
  // above its logical support plane. Raw geometry and saved frames stay intact.
  return mesh.transformMatrix * anchor;
}

CraftPlane transformEditFrame(CraftPlane frame, Matrix4 transform) {
  final origin = transform.transformed3(frame.origin);
  return CraftPlane(
    id: frame.id,
    origin: origin,
    u: transform.transformed3(frame.origin + frame.u) - origin,
    v: transform.transformed3(frame.origin + frame.v) - origin,
    region: frame.region,
    grids: [],
  );
}

CraftPlane? polygonFrame(String id, List<Vector3> vertices) {
  if (vertices.length < 3) return null;
  final origin = vertices.first;
  final u = vertices[1] - origin;
  if (u.length < geometryEpsilon) return null;
  u.normalize();
  Vector3? normal;
  for (final vertex in vertices.skip(2)) {
    final n = u.cross(vertex - origin);
    if (n.length > geometryEpsilon) {
      normal = n.normalized();
      break;
    }
  }
  if (normal == null) return null;
  final v = normal.cross(u);
  final region = Region([
    for (final p in vertices) Offset((p - origin).dot(u), (p - origin).dot(v)),
  ]);
  return CraftPlane(
    id: id,
    origin: origin,
    u: u,
    v: v,
    region: region,
    grids: [],
  );
}

/// Reuses the same polygon overlay as architectural cuts. Only coplanar faces
/// are clipped; cuts never extend through the back or into another object.
class RoomMeshEdits {
  final _cache =
      Expando<
        ({
          Geometry source,
          Geometry result,
          List<FaceMark> marks,
          Object? entity,
        })
      >();

  RoomSurface? surface(Mesh mesh, int index) {
    final current = mesh.geometry;
    final cached = _cache[mesh];
    var source = current;
    if (cached != null && identical(current, cached.result)) {
      // A clipped face is triangulated. Re-enter its original polygon so later
      // edits can cross triangle boundaries and widen an existing hole.
      final points = current.faces[index]
          .map((i) => current.vertices[i])
          .toList();
      final center = points.reduce((a, b) => a + b) / points.length.toDouble();
      for (final (originalIndex, face) in cached.source.faces.indexed) {
        final plane = polygonFrame(mesh.id, [
          for (final i in face) cached.source.vertices[i],
        ]);
        if (plane != null &&
            points.every(
              (p) => (p - plane.origin).dot(plane.normal).abs() < 1e-6,
            ) &&
            plane.region.contains(plane.local(center))) {
          source = cached.source;
          index = originalIndex;
          break;
        }
      }
    }
    final frame = polygonFrame('@mesh/${mesh.id}/$index', [
      for (final i in source.faces[index])
        mesh.transformMatrix.transformed3(source.vertices[i]),
    ]);
    return frame == null
        ? null
        : RoomSurface(meshOwner(mesh), '@mesh/${mesh.id}/$index', frame, [
            frame.region,
          ]);
  }

  RoomSurface refreshSurface(
    RoomBuilderController world,
    RoomSurface surface,
    Mesh mesh,
  ) {
    var material = [surface.frame.region];
    final anchor = editAnchor(world, surface.owner, mesh);
    for (final mark in world.marks.where(
      (m) => m.room == surface.owner && m.meshFrame != null,
    )) {
      final points = mark.points
          .map((p) => anchor.transformed3(mark.meshFrame!.point(p)))
          .toList();
      if (points.any(
        (p) =>
            (p - surface.frame.origin).dot(surface.frame.normal).abs() > 1e-6,
      )) {
        continue;
      }
      final cut = Region(points.map(surface.frame.local).toList());
      material = [for (final part in material) ...part.subtract(cut)];
    }
    return RoomSurface(surface.owner, surface.key, surface.frame, material);
  }

  void apply(RoomBuilderController world, Iterable<Mesh> meshes) {
    final byOwner = <String, List<FaceMark>>{};
    for (final mark in world.marks) {
      if (mark.cut && mark.meshFrame != null) {
        (byOwner[mark.room] ??= []).add(mark);
      }
    }
    for (final mesh in meshes) {
      final owner = meshOwner(mesh), entity = world.entities[meshOwner(mesh)];
      if (entity?.item.isWallStructure == true ||
          (owner.startsWith('@friend/') && !mesh.id.endsWith('/body'))) {
        continue;
      }
      final marks = byOwner[owner] ?? const <FaceMark>[];
      final old = _cache[mesh];
      final source = old != null && identical(mesh.geometry, old.result)
          ? old.source
          : mesh.geometry;
      if (marks.isEmpty) {
        if (old != null && identical(mesh.geometry, old.result)) {
          mesh.geometry = source;
        }
        continue;
      }
      if (old != null &&
          identical(old.source, source) &&
          identical(old.entity, entity) &&
          listEquals(old.marks, marks)) {
        mesh.geometry = old.result;
        continue;
      }
      final Matrix4 toGeometry =
          Matrix4.inverted(mesh.transformMatrix) *
          editAnchor(world, owner, mesh);
      final cuts = <List<Vector3>>[
        for (final mark in marks)
          mark.points
              .map((p) => toGeometry.transformed3(mark.meshFrame!.point(p)))
              .toList(),
      ];
      final vertices = <Vector3>[], faces = <List<int>>[];
      final colors = <Color>[];
      for (final (index, original) in source.faces.indexed) {
        final polygon = [for (final i in original) source.vertices[i]];
        final frame = polygonFrame('$owner/$index', polygon);
        var material = frame == null ? <Region>[] : [frame.region];
        var changed = false;
        if (frame != null) {
          for (final cut in cuts) {
            if (cut.any(
              (p) => (p - frame.origin).dot(frame.normal).abs() > 1e-6,
            )) {
              continue;
            }
            final region = Region(cut.map(frame.local).toList());
            if (!material.any((part) => part.overlaps(region))) continue;
            material = [for (final part in material) ...part.subtract(region)];
            changed = true;
          }
        }
        final polygons = changed
            ? [
                for (final region in material)
                  for (final triangle in region.triangles)
                    triangle.map(frame!.point).toList(),
              ]
            : [polygon];
        for (final piece in polygons) {
          final start = vertices.length;
          vertices.addAll(piece);
          faces.add(List.generate(piece.length, (i) => start + i));
          if (source.faceColors != null) colors.add(source.faceColors![index]);
        }
      }
      final result = Geometry(
        id: '${source.id}/edited',
        name: source.name,
        vertices: vertices,
        faces: faces,
        colorSeed: source.colorSeed,
        faceColors: source.faceColors == null ? null : colors,
      );
      _cache[mesh] = (
        source: source,
        result: result,
        marks: marks,
        entity: entity,
      );
      mesh.geometry = result;
    }
  }
}
