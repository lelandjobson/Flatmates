import 'dart:math' as math;
import 'dart:ui';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../geometry/geometry.dart' show Geometry;
import '../rendering/mesh_edges.dart';
import 'graphs.dart';
import 'model.dart';
import 'presentation.dart' show roomSurfaceDepth;

class _Seam {
  _Seam(this.a, this.b, this.primary);
  final Offset a, b;
  final bool primary;
}

/// Presentation topology built only when floor surfaces/volume adjacency change.
/// Shared spans are intersected with BOTH intact floor boundaries, so cuts and
/// missing neighbors expose ordinary floor edges instead of phantom seams.
class RoomFloorEdges {
  List<RoomSurface>? _surfaces;
  VolumeGraph? _graph;
  final topology = <Geometry, MeshEdges>{};

  void update(
    List<RoomSurface> surfaces,
    VolumeGraph graph,
    List<Geometry> Function(RoomSurface) geometryFor,
  ) {
    if (identical(surfaces, _surfaces) && identical(graph, _graph)) return;
    _surfaces = surfaces;
    _graph = graph;
    topology.clear();
    final floors = {
      for (final s in surfaces)
        if (s.key == 'floor') s.owner: s,
    };
    final top = <String, List<MeshEdge>>{};
    for (final s in floors.values) {
      top[s.owner] = [
        for (final g in geometryFor(s))
          for (final edge in meshEdges(g).segments)
            if (_top(edge, s)) edge,
      ];
    }
    final seams = <String, List<_Seam>>{};
    for (final link in graph.links) {
      final first = top[link.a], second = top[link.b];
      if (first == null || second == null) continue;
      final d = link.end - link.start;
      final spans = <(double, double)>[];
      for (final a in first) {
        final sa = _overlap(link.start, link.end, _flat(a.a), _flat(a.b));
        if (sa == null) continue;
        for (final b in second) {
          final sb = _overlap(link.start, link.end, _flat(b.a), _flat(b.b));
          if (sb == null) continue;
          final lo = math.max(sa.$1, sb.$1), hi = math.min(sa.$2, sb.$2);
          if (hi - lo > geometryEpsilon) spans.add((lo, hi));
        }
      }
      spans.sort((a, b) => a.$1.compareTo(b.$1));
      final merged = <(double, double)>[];
      for (final span in spans) {
        if (merged.isNotEmpty && span.$1 <= merged.last.$2 + geometryEpsilon) {
          final last = merged.removeLast();
          merged.add((last.$1, math.max(last.$2, span.$2)));
        } else {
          merged.add(span);
        }
      }
      for (final (lo, hi) in merged) {
        for (final owner in [link.a, link.b]) {
          seams
              .putIfAbsent(owner, () => [])
              .add(
                _Seam(
                  link.start + d * lo,
                  link.start + d * hi,
                  owner == (link.a.compareTo(link.b) < 0 ? link.a : link.b),
                ),
              );
        }
      }
    }
    for (final s in floors.values) {
      final shared = seams[s.owner];
      if (shared == null) continue;
      for (final g in geometryFor(s)) {
        final segments = <MeshEdge>[];
        final byFace = <int, List<MeshEdge>>{};
        void add(MeshEdge edge) {
          segments.add(edge);
          for (final face in edge.faces) {
            byFace.putIfAbsent(face, () => []).add(edge);
          }
        }

        for (final edge in meshEdges(g).segments) {
          final overlaps = <(double, double, bool)>[];
          for (final seam in shared) {
            final interval = _overlap(
              _flat(edge.a),
              _flat(edge.b),
              seam.a,
              seam.b,
            );
            if (interval != null) {
              overlaps.add((interval.$1, interval.$2, seam.primary));
            }
          }
          if (overlaps.isEmpty) {
            add(edge);
            continue;
          }
          final stops = {
            0.0,
            1.0,
            for (final span in overlaps) ...[span.$1, span.$2],
          }.toList()..sort();
          for (var i = 1; i < stops.length; i++) {
            final lo = stops[i - 1], hi = stops[i], mid = (lo + hi) / 2;
            if (hi - lo <= geometryEpsilon) continue;
            final seam = overlaps
                .where((s) => mid >= s.$1 && mid <= s.$2)
                .firstOrNull;
            if (seam != null && (!seam.$3 || !_top(edge, s))) continue;
            add(
              MeshEdge(
                edge.a + (edge.b - edge.a) * lo,
                edge.a + (edge.b - edge.a) * hi,
                edge.faces,
                category: seam == null ? null : MeshEdgeCategory.floorSeams,
              ),
            );
          }
        }
        topology[g] = MeshEdges(segments, byFace);
      }
    }
  }
}

Offset _flat(Vector3 p) => Offset(p.x, -p.z);
bool _top(MeshEdge e, RoomSurface s) =>
    ((e.a - s.frame.origin).dot(s.frame.normal) - roomSurfaceDepth).abs() <
        geometryEpsilon &&
    ((e.b - s.frame.origin).dot(s.frame.normal) - roomSurfaceDepth).abs() <
        geometryEpsilon;

/// Boost projected-point parameterization; accept collinear overlap only.
(double, double)? _overlap(Offset a, Offset b, Offset c, Offset d) {
  final v = b - a;
  if (v.distanceSquared < geometryEpsilon * geometryEpsilon) return null;
  if (cross(c - a, v).abs() > geometryEpsilon * v.distance ||
      cross(d - a, v).abs() > geometryEpsilon * v.distance) {
    return null;
  }
  double t(Offset p) =>
      ((p - a).dx * v.dx + (p - a).dy * v.dy) / v.distanceSquared;
  final tc = t(c), td = t(d);
  final lo = math.max(0.0, math.min(tc, td)),
      hi = math.min(1.0, math.max(tc, td));
  return hi - lo > geometryEpsilon ? (lo, hi) : null;
}
