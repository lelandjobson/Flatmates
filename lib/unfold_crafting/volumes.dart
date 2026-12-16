import 'dart:math' as math;
import 'dart:ui' show Offset;
import 'package:vector_math/vector_math_64.dart';

import 'model.dart';
import 'net.dart';

/// Closed, connected polygon shells. Furniture parts remain independent shells.
/// Comparisons use a scale-relative tolerance, following Boost.Geometry's
/// finite-value / scaled-epsilon comparison policy (util/math.hpp).
class CraftVolume {
  CraftVolume._(
    this.faces,
    this.vertices,
    this.rings,
    this.tolerance,
    this.volume,
  );
  final List<SourceFace> faces;
  final List<Vector3> vertices;
  final List<List<int>> rings;
  final double tolerance, volume;
  Set<String> get ids => faces.map((f) => f.id).toSet();

  static CraftVolume? closed(List<SourceFace> faces) {
    if (faces.length < 4) return null;
    final points = faces.expand((f) => f.vertices).toList();
    if (points.any((p) => !p.storage.every((n) => n.isFinite))) return null;
    final origin = points.first;
    final scale = points.fold(1.0, (s, p) => math.max(s, (p - origin).length));
    final epsilon = scale * 1e-7;
    final vertices = <Vector3>[], rings = <List<int>>[];
    final edges = <(int, int), List<(int, int)>>{};
    for (var f = 0; f < faces.length; f++) {
      final face = faces[f];
      if (face.vertices.length < 3 || face.normal.length < .5) return null;
      final ring = <int>[];
      for (final p in face.vertices) {
        if ((p - face.vertices.first).dot(face.normal).abs() > epsilon) {
          return null;
        }
        var index = vertices.indexWhere((v) => (p - v).length <= epsilon);
        if (index < 0) {
          index = vertices.length;
          vertices.add(p);
        }
        ring.add(index);
      }
      if (ring.toSet().length != ring.length) return null;
      rings.add(ring);
      for (var i = 0; i < ring.length; i++) {
        final a = ring[i], b = ring[(i + 1) % ring.length];
        final key = a < b ? (a, b) : (b, a);
        edges.putIfAbsent(key, () => []).add((f, a < b ? 1 : -1));
      }
    }
    // Every boundary edge must have exactly two incident faces. Orient the
    // shell consistently without relying on imported face winding.
    if (edges.values.any((e) => e.length != 2)) return null;
    final links = List.generate(faces.length, (_) => <(int, int)>[]);
    for (final pair in edges.values) {
      final a = pair[0], b = pair[1], sign = -pair[0].$2 * pair[1].$2;
      links[a.$1].add((b.$1, sign));
      links[b.$1].add((a.$1, sign));
    }
    final orientation = <int, int>{0: 1}, queue = [0];
    for (var i = 0; i < queue.length; i++) {
      for (final link in links[queue[i]]) {
        final sign = orientation[queue[i]]! * link.$2;
        if (orientation.containsKey(link.$1)) {
          if (orientation[link.$1] != sign) return null;
        } else {
          orientation[link.$1] = sign;
          queue.add(link.$1);
        }
      }
    }
    if (orientation.length != faces.length) return null;
    var sixVolume = 0.0;
    for (var f = 0; f < rings.length; f++) {
      final ring = rings[f], a = vertices[ring.first] - origin;
      for (var i = 1; i + 1 < ring.length; i++) {
        sixVolume +=
            orientation[f]! *
            a.dot(
              (vertices[ring[i]] - origin).cross(
                vertices[ring[i + 1]] - origin,
              ),
            );
      }
    }
    final volume = sixVolume.abs() / 6;
    if (volume <= epsilon * scale * scale) return null;
    return CraftVolume._(faces, vertices, rings, epsilon, volume);
  }

  /// Verify a rigid isometry against every vertex and every face boundary.
  /// Equal volume, bounding dimensions, or a distance histogram alone is not
  /// sufficient. Both polygon windings are accepted; mirrored shells are not.
  bool matches(CraftVolume other) => match(other) != null;

  VolumeMatch? match(CraftVolume other) {
    if (faces.length != other.faces.length ||
        vertices.length != other.vertices.length) {
      return null;
    }
    final epsilon = math.max(tolerance, other.tolerance) * 4;
    if ((volume - other.volume).abs() > math.max(volume, other.volume) * 1e-6) {
      return null;
    }
    final source = faces.first.vertices,
        a = source[0],
        x = (source[1] - a).normalized();
    var third = 2;
    while (third < source.length &&
        x.cross(source[third] - a).length < epsilon) {
      third++;
    }
    if (third == source.length) return null;
    final z = x.cross(source[third] - a).normalized(), y = z.cross(x);
    String boundary(List<int> ring) {
      final variants = <String>[];
      for (var i = 0; i < ring.length; i++) {
        for (final sign in [1, -1]) {
          variants.add(
            List.generate(
              ring.length,
              (j) => ring[(i + sign * j) % ring.length],
            ).join(','),
          );
        }
      }
      variants.sort();
      return variants.first;
    }

    final targetBoundaries = {
      for (var i = 0; i < other.rings.length; i++) boundary(other.rings[i]): i,
    };
    for (final face in other.faces.where(
      (f) => f.vertices.length == source.length,
    )) {
      for (var start = 0; start < source.length; start++) {
        for (final direction in [1, -1]) {
          final b = face.vertices[start];
          final edge = face.vertices[(start + direction) % source.length] - b;
          if ((edge.length - (source[1] - a).length).abs() > epsilon) continue;
          final tx = edge.normalized();
          final diagonal =
              face.vertices[(start + direction * third) % source.length] - b;
          final tz = tx.cross(diagonal).normalized(), ty = tz.cross(tx);
          if (tz.length < .5) continue;
          final mapping = <int>[];
          for (final vertex in vertices) {
            final p = vertex - a;
            final transformed =
                b + tx * p.dot(x) + ty * p.dot(y) + tz * p.dot(z);
            mapping.add(
              other.vertices.indexWhere(
                (v) => (v - transformed).length <= epsilon,
              ),
            );
          }
          if (mapping.contains(-1) ||
              mapping.toSet().length != vertices.length) {
            continue;
          }
          if (rings.every(
            (ring) => targetBoundaries.containsKey(
              boundary(ring.map((i) => mapping[i]).toList()),
            ),
          )) {
            final faceMap = <String, String>{},
                vertexMap = <String, List<int>>{};
            for (var f = 0; f < faces.length; f++) {
              final mapped = rings[f].map((i) => mapping[i]).toList();
              final target = targetBoundaries[boundary(mapped)]!;
              faceMap[faces[f].id] = other.faces[target].id;
              vertexMap[faces[f].id] = mapped
                  .map(other.rings[target].indexOf)
                  .toList();
            }
            return VolumeMatch(faceMap, vertexMap);
          }
        }
      }
    }
    return null;
  }
}

List<CraftVolume> closedVolumes(List<SourceFace> faces) => [
  for (final component in faceComponents(faces)) ?CraftVolume.closed(component),
];

/// Face and vertex correspondence for one rigidly congruent shell.
class VolumeMatch {
  VolumeMatch(Map<String, String> faces, Map<String, List<int>> vertices)
    : faces = Map.unmodifiable(faces),
      vertices = Map.unmodifiable(
        vertices.map((k, v) => MapEntry(k, List<int>.unmodifiable(v))),
      );
  final Map<String, String> faces;
  // Each source ring index maps to an index in the destination source face.
  final Map<String, List<int>> vertices;
  Set<String> get targetIds => faces.values.toSet();

  List<UnfoldPattern> copyLayout(List<UnfoldPattern> patterns) {
    int edge(String id, int index) {
      final ring = vertices[id]!,
          a = ring[index],
          b = ring[(index + 1) % ring.length];
      return b == (a + 1) % ring.length ? a : b;
    }

    final result = <UnfoldPattern>[];
    for (final pattern in patterns) {
      final mappedFaces = <FlatFace>[];
      for (final face in pattern.faces) {
        final target = faces[face.id];
        if (target == null) continue;
        final indices = vertices[face.id]!;
        final ring = List<Offset>.filled(indices.length, Offset.zero);
        for (var i = 0; i < indices.length; i++) {
          ring[indices[i]] = face.ring[i];
        }
        mappedFaces.add(FlatFace(target, ring));
      }
      if (mappedFaces.isEmpty) continue;
      result.add(
        UnfoldPattern(mappedFaces, [
          for (final hinge in pattern.hinges)
            if (faces.containsKey(hinge.a) && faces.containsKey(hinge.b))
              NetHinge(
                faces[hinge.a]!,
                faces[hinge.b]!,
                edge(hinge.a, hinge.edgeA),
                edge(hinge.b, hinge.edgeB),
              ),
        ]),
      );
    }
    return result;
  }
}
