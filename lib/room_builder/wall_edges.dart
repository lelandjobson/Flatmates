import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../geometry/geometry.dart' show Geometry;
import '../rendering/mesh_edges.dart';
import 'model.dart';
import 'presentation.dart' show roomSurfaceDepth;

/// Inside corners can lie in the middle of two intersecting wall slabs, where
/// neither mesh has an edge. Add their actual face intersections to the shared
/// Canvas/GPU topology. Keep the lines on both faces so cutaway opacity and
/// Canvas face ordering work from either side of the corner.
class RoomWallEdges {
  List<RoomSurface>? _surfaces;
  final topology = <Geometry, MeshEdges>{};

  void update(
    List<RoomSurface> surfaces,
    List<Geometry> Function(RoomSurface) geometryFor,
  ) {
    if (identical(surfaces, _surfaces)) return;
    _surfaces = surfaces;
    topology.clear();
    final faces = <_WallFace>[];
    for (final surface in surfaces.where((s) => s.wall)) {
      // Room walls are vertical. Leave other orientations to mesh creases.
      if (surface.frame.u.y.abs() > geometryEpsilon ||
          (surface.frame.v.y.abs() - 1).abs() > geometryEpsilon) {
        continue;
      }
      for (final geometry in geometryFor(surface)) {
        for (final (index, face) in geometry.faces.indexed) {
          final points = [for (final i in face) geometry.vertices[i]];
          if (points.length < 3) continue;
          final depths = points
              .map((p) => (p - surface.frame.origin).dot(surface.frame.normal))
              .toList();
          if (![
            0.0,
            roomSurfaceDepth,
          ].any((d) => depths.every((v) => (v - d).abs() < geometryEpsilon))) {
            continue;
          }
          faces.add(_WallFace(surface, geometry, index, points));
        }
      }
    }
    void add(_WallFace face, Vector3 a, Vector3 b) {
      final edges = topology.putIfAbsent(face.geometry, () {
        final original = meshEdges(face.geometry);
        return MeshEdges(
          [...original.segments],
          {
            for (final entry in original.byFace.entries)
              entry.key: [...entry.value],
          },
        );
      });
      final attached = edges.byFace.putIfAbsent(face.index, () => []);
      if (attached.any(
        (e) =>
            (e.a.distanceTo(a) < geometryEpsilon &&
                e.b.distanceTo(b) < geometryEpsilon) ||
            (e.b.distanceTo(a) < geometryEpsilon &&
                e.a.distanceTo(b) < geometryEpsilon),
      )) {
        return;
      }
      final edge = MeshEdge(a, b, [face.index]);
      edges.segments.add(edge);
      attached.add(edge);
    }

    for (var i = 0; i < faces.length; i++) {
      final a = faces[i];
      for (var j = i + 1; j < faces.length; j++) {
        final b = faces[j];
        if (identical(a.surface, b.surface) ||
            !a.bounds.overlaps(b.bounds.inflate(geometryEpsilon))) {
          continue;
        }
        final point = _intersection(a.start, a.end, b.start, b.end);
        if (point == null) continue;
        final ay = a.heights(point), by = b.heights(point);
        if (ay == null || by == null) continue;
        final lo = math.max(ay.$1, by.$1), hi = math.min(ay.$2, by.$2);
        if (hi - lo <= geometryEpsilon) continue;
        final start = Vector3(point.dx, lo, point.dy),
            end = Vector3(point.dx, hi, point.dy);
        add(a, start, end);
        add(b, start, end);
      }
    }
  }
}

class _WallFace {
  _WallFace(this.surface, this.geometry, this.index, this.points) {
    final sorted = [
      ...points,
    ]..sort((a, b) => a.dot(surface.frame.u).compareTo(b.dot(surface.frame.u)));
    start = _flat(sorted.first);
    end = _flat(sorted.last);
    bounds = Rect.fromPoints(start, end);
  }
  final RoomSurface surface;
  final Geometry geometry;
  final int index;
  final List<Vector3> points;
  late final Offset start, end;
  late final Rect bounds;

  // regionGeometry caps are convex slab polygons. Slice the polygon, rather
  // than its bounds, so windows, doorways and sloping cuts stay stroke-free.
  (double, double)? heights(Offset point) {
    final d = end - start;
    final values = <double>[];
    double side(Vector3 p) {
      final delta = _flat(p) - point;
      return (delta.dx * d.dx + delta.dy * d.dy) / d.distance;
    }

    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      final da = side(a), db = side(b);
      if (da.abs() < geometryEpsilon) values.add(a.y);
      if ((da < 0 && db > 0) || (da > 0 && db < 0)) {
        values.add(a.y + (b.y - a.y) * da / (da - db));
      }
    }
    if (values.length < 2) return null;
    return (values.reduce(math.min), values.reduce(math.max));
  }
}

Offset _flat(Vector3 p) => Offset(p.x, p.z);

/// Boost cartesian_segments / Cramer's rule, restricted to finite wall spans.
Offset? _intersection(Offset a, Offset b, Offset c, Offset d) {
  final u = b - a, v = d - c;
  final denominator = cross(u, v);
  if (denominator.abs() <= geometryEpsilon * u.distance * v.distance) {
    return null;
  }
  final t = cross(c - a, v) / denominator, s = cross(c - a, u) / denominator;
  final ta = geometryEpsilon / u.distance, tb = geometryEpsilon / v.distance;
  if (t < -ta || t > 1 + ta || s < -tb || s > 1 + tb) return null;
  return a + u * t.clamp(0.0, 1.0);
}
