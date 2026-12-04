import 'dart:typed_data';
import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart';
import '../../geometry/geometry.dart';
import '../../geometry/svg_path_parser.dart' show triangulatePolygon;
import '../scene/planar_texture.dart';

/// CPU conversion runs only when geometry/UV mapping changes, never per camera.
class GpuMeshData {
  GpuMeshData(
    this.positions,
    this.normals,
    this.uvs,
    this.colors,
    this.indices,
  );
  final Float32List positions, normals, uvs, colors;
  final List<int> indices;
  int get triangles => indices.length ~/ 3;
}

GpuMeshData packGeometry(
  Geometry geometry, {
  PlanarTexture? texture,
  MaterialModel? material,
}) {
  final positions = <double>[],
      normals = <double>[],
      uvs = <double>[],
      colors = <double>[];
  final indices = <int>[];
  for (final (faceIndex, face) in geometry.faces.indexed) {
    if (face.length < 3) continue;
    final points = [for (final i in face) geometry.vertices[i]];
    final normal = Vector3.zero();
    // Sum triangle normals so a collinear initial edge doesn't lose the face.
    for (var i = 1; i < points.length - 1; i++) {
      normal.add((points[i] - points[0]).cross(points[i + 1] - points[0]));
    }
    if (normal.length2 < 1e-16) continue;
    normal.normalize();
    final u =
        (points.firstWhere((p) => (p - points[0]).length2 > 1e-16) - points[0])
            .normalized();
    final v = normal.cross(u);
    // Existing ear clipping works in XY; flatten arbitrary planar faces first.
    final flat = [
      for (final p in points)
        Vector3((p - points[0]).dot(u), (p - points[0]).dot(v), 0),
    ];
    final triangles = triangulatePolygon(flat);
    if (triangles.length != points.length - 2) {
      throw FormatException(
        'Cannot triangulate ${geometry.id} face $faceIndex',
      );
    }
    final start = positions.length ~/ 3;
    final color =
        geometry.faceColors != null && faceIndex < geometry.faceColors!.length
        ? geometry.faceColors![faceIndex]
        : material?.perFaceColors == null
        ? null
        : material!.colorForFace(faceIndex, seed: geometry.colorSeed);
    double linear(double c) =>
        c <= .04045 ? c / 12.92 : math.pow((c + .055) / 1.055, 2.4).toDouble();
    final mappedTexture =
        texture != null &&
            normal.cross(texture.u.cross(texture.v).normalized()).length < 1e-6
        ? texture
        : null;
    for (final p in points) {
      positions.addAll([p.x, p.y, p.z]);
      normals.addAll([normal.x, normal.y, normal.z]);
      colors.addAll([
        linear(color?.r ?? 1),
        linear(color?.g ?? 1),
        linear(color?.b ?? 1),
        color?.a ?? 1,
      ]);
      _appendUV(uvs, p, mappedTexture);
    }
    for (final triangle in triangles) {
      // Our camera preserves the app's screen X instead of Scene's mirrored
      // X basis. Reverse winding once so GPU back-face culling agrees with
      // the original outward normal and CPU picking.
      indices.addAll(triangle.reversed.map((i) => start + i));
    }
  }
  return GpuMeshData(
    Float32List.fromList(positions),
    Float32List.fromList(normals),
    Float32List.fromList(uvs),
    Float32List.fromList(colors),
    indices,
  );
}

// Keep nullable texture handling outside the vertex loop. This also avoids
// speculative nullable field loads observed in the arm64 AOT profile build.
@pragma('vm:never-inline')
void _appendUV(List<double> uvs, Vector3 p, PlanarTexture? texture) {
  if (texture == null) {
    uvs.addAll([-1, -1]);
    return;
  }
  final image = texture.atlas.image;
  if (image == null) {
    uvs.addAll([-1, -1]);
    return;
  }
  final dx = p.x - texture.origin.x;
  final dy = p.y - texture.origin.y;
  final dz = p.z - texture.origin.z;
  final u = texture.u, v = texture.v;
  final x =
      ((dx * u.x + dy * u.y + dz * u.z) / u.length2 - texture.bounds.left) /
      texture.bounds.width;
  final y =
      ((dx * v.x + dy * v.y + dz * v.z) / v.length2 - texture.bounds.top) /
      texture.bounds.height;
  uvs.addAll([
    (texture.source.left + x.clamp(0, 1) * texture.source.width) / image.width,
    (texture.source.top + y.clamp(0, 1) * texture.source.height) / image.height,
  ]);
}

Object textureMappingKey(PlanarTexture? t) => t == null
    ? nullKey
    : (
        t.atlas.image,
        t.origin.x,
        t.origin.y,
        t.origin.z,
        t.u.x,
        t.u.y,
        t.u.z,
        t.v.x,
        t.v.y,
        t.v.z,
        t.bounds,
        t.source,
      );
const nullKey = 'no-texture';
