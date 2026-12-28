import 'dart:ui';
import 'package:vector_math/vector_math_64.dart' show Matrix4, Vector3, Vector4;

import '../rendering/ground_occlusion.dart';
import '../rendering/scene/camera.dart';
import '../rendering/scene/scene.dart';
import '../rendering/mesh.dart';
import 'models.dart';
import '../geometry/polygon_union.dart' show polygonSignedArea;

/// Screen-space visibility of ink on a plane. Reuses the renderer's face
/// clipping, including crop boxes and ground openings, before projecting masks.
Path drawingVisibility(
  Scene scene,
  Camera camera,
  Size size,
  CraftPlane plane,
) {
  return Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    drawingOcclusion(scene, camera, size, plane),
  );
}

/// Same occluders as the visibility mask, without CPU polygon booleans.
/// Erase this path from an isolated ink layer; nonzero fill unions overlaps.
Path drawingOcclusion(
  Scene scene,
  Camera camera,
  Size size,
  CraftPlane plane, {
  Mesh? onlyMesh,
  bool includeTransparent = false,
  Matrix4? projection,
}) {
  final viewProjection = projection ?? camera.viewProjectionMatrix(size);
  Offset? project(Vector3 vertex) {
    final clip = viewProjection.transformed(
      Vector4(vertex.x, vertex.y, vertex.z, 1),
    );
    if (!clip.storage.every((v) => v.isFinite) || clip.w < 1e-3) return null;
    return Offset(
      (clip.x / clip.w + 1) * size.width / 2,
      (1 - clip.y / clip.w) * size.height / 2,
    );
  }

  final covers = Path()..fillType = PathFillType.nonZero;
  final inkOrigin = plane.origin;
  final towardCamera = plane.normal.dot(camera.position - inkOrigin) >= 0
      ? plane.normal
      : -plane.normal;
  final forward = camera.forward;
  for (final mesh in onlyMesh == null ? scene.meshes : [onlyMesh]) {
    // Preview ghosts and translucent plane guides are not physical covers.
    if (!mesh.visible ||
        (!includeTransparent && mesh.material.opacity < .35) ||
        mesh.id.startsWith('sticker-preview-')) {
      continue;
    }
    final transform = mesh.transformMatrix;
    for (final face in mesh.geometry.faces) {
      if (face.length < 3) continue;
      final vertices = [
        for (final i in face) transform.transformed3(mesh.geometry.vertices[i]),
      ];
      final normal = (vertices[1] - vertices[0]).cross(
        vertices[2] - vertices[0],
      );
      if (normal.length2 == 0) continue;
      final center =
          vertices.reduce((a, b) => a + b) / vertices.length.toDouble();
      if (!mesh.material.doubleSided &&
          normal.normalized().dot((camera.position - center).normalized()) <=
              -.15) {
        continue;
      }
      final cropped = mesh.cropBox?.clip(vertices) ?? vertices;
      final parts = mesh.groundOcclusion == null
          ? [cropped]
          : clipFaceToVisibleParts(camera, cropped, mesh.groundOcclusion!);
      for (final part in parts) {
        // A tiny separation keeps coplanar supporting faces from hiding ink.
        var front = clipPolygonHalfspace(
          part,
          inkOrigin + towardCamera * .0001,
          towardCamera,
          eps: 0,
        );
        front = clipPolygonHalfspace(
          front,
          camera.position + forward * camera.near,
          forward,
          eps: 0,
        );
        if (front.length < 3) continue;
        final points = [for (final vertex in front) project(vertex)];
        if (points.any((p) => p == null)) continue;
        final polygon = points.cast<Offset>();
        // One winding unions overlapping double-sided faces when rasterized.
        covers.addPolygon(
          polygonSignedArea(polygon) < 0 ? polygon.reversed.toList() : polygon,
          true,
        );
      }
    }
  }
  return covers;
}

/// Physical covers in front of this drawing surface. Ignore current opacity so
/// an already faded cover cannot reappear simply because it is transparent.
Set<String> drawingBlockers(
  Scene scene,
  Camera camera,
  Size size,
  CraftPlane plane,
) {
  final surface = Path()..fillType = PathFillType.evenOdd;
  for (final ring in plane.region.rings) {
    final points = ring
        .map((p) => camera.projectToScreen(plane.point(p, .009), size))
        .toList();
    if (points.any((p) => p == null)) continue;
    surface.addPolygon(points.cast<Offset>(), true);
  }
  final blockers = <String>{};
  for (final mesh in scene.meshes) {
    if (mesh.id == plane.id ||
        (plane.owner != null &&
            plane.roomFace != null &&
            mesh.id.startsWith('${plane.owner}-${plane.roomFace}-'))) {
      continue;
    }
    final cover = drawingOcclusion(
      scene,
      camera,
      size,
      plane,
      onlyMesh: mesh,
      includeTransparent: true,
    );
    if (!cover.getBounds().overlaps(surface.getBounds())) continue;
    if (!Path.combine(
      PathOperation.intersect,
      cover,
      surface,
    ).getBounds().isEmpty) {
      blockers.add(mesh.id);
    }
  }
  return blockers;
}
