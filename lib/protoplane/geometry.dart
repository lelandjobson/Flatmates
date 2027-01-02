import 'dart:math' as math;
import 'dart:ui';
import '../craft_content/geometry.dart' as core;
import '../craft_content/math2.dart' as core;

import '../geometry/polygon_union.dart' show polygonSignedArea;

const geometryEpsilon = 1e-7;
const curveTolerance = 0.001;
double cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
bool near(Offset a, Offset b) => (a - b).distance < geometryEpsilon;

/// Cramer's rule, following Boost.Geometry cartesian_segments. Collinear
/// contacts are classified separately, so shared boundaries aren't overlaps.
Offset? crossing(Offset a, Offset b, Offset c, Offset d) {
  final u = b - a, v = d - c;
  final denominator = cross(u, v);
  if (denominator.abs() < geometryEpsilon) return null;
  final t = cross(c - a, v) / denominator;
  final s = cross(c - a, u) / denominator;
  if (t < -geometryEpsilon ||
      t > 1 + geometryEpsilon ||
      s < -geometryEpsilon ||
      s > 1 + geometryEpsilon) {
    return null;
  }
  return a + u * t;
}

bool onSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  if (ab.distance < geometryEpsilon) return near(p, a);
  return cross(p - a, ab).abs() < geometryEpsilon * ab.distance &&
      (p - a).dx * ab.dx + (p - a).dy * ab.dy >= -geometryEpsilon &&
      (p - b).dx * ab.dx + (p - b).dy * ab.dy <= geometryEpsilon;
}

bool segmentsTouch(Offset a, Offset b, Offset c, Offset d) =>
    crossing(a, b, c, d) != null ||
    onSegment(a, c, d) ||
    onSegment(b, c, d) ||
    onSegment(c, a, b) ||
    onSegment(d, a, b);

bool simplePath(List<Offset> points, {required bool closed}) {
  final n = closed ? points.length : points.length - 1;
  if (n < 1) return false;
  for (var i = 0; i < n; i++) {
    final a = points[i], b = points[(i + 1) % points.length];
    if (near(a, b)) return false;
    for (var j = i + 1; j < n; j++) {
      final c = points[j], d = points[(j + 1) % points.length];
      if (j == i + 1 || (closed && i == 0 && j == n - 1)) {
        // Adjacent segments may meet, but cannot double back.
        final shared = j == i + 1 ? b : a;
        final p = j == i + 1 ? a : b;
        final q = j == i + 1 ? d : c;
        if (onSegment(p, shared, q) || onSegment(q, shared, p)) return false;
      } else if (segmentsTouch(a, b, c, d)) {
        return false;
      }
    }
  }
  return !closed || polygonSignedArea(points).abs() > geometryEpsilon;
}

bool inRing(Offset p, List<Offset> ring, {bool boundary = true}) {
  var inside = false;
  for (var i = 0; i < ring.length; i++) {
    final a = ring[i], b = ring[(i + 1) % ring.length];
    if (onSegment(p, a, b)) return boundary;
    if ((a.dy > p.dy) != (b.dy > p.dy) &&
        p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

List<Offset> simplifyRing(List<Offset> points) {
  final out = List<Offset>.of(points);
  var changed = true;
  while (changed && out.length > 3) {
    changed = false;
    for (var i = 0; i < out.length; i++) {
      if (onSegment(
        out[i],
        out[(i + out.length - 1) % out.length],
        out[(i + 1) % out.length],
      )) {
        out.removeAt(i);
        changed = true;
        break;
      }
    }
  }
  return out;
}

class Region {
  Region(List<Offset> outer, [List<List<Offset>> holes = const []])
    : outer = List.unmodifiable(outer),
      holes = List.unmodifiable(holes.map((h) => List<Offset>.unmodifiable(h)));
  final List<Offset> outer;
  final List<List<Offset>> holes;
  Iterable<List<Offset>> get rings => [outer, ...holes];
  late final core.Polygon2 polygon = core.Polygon2(
    [for (final p in outer) core.Point2(p.dx, p.dy)],
    [
      for (final h in holes) [for (final p in h) core.Point2(p.dx, p.dy)],
    ],
  );
  static Region _from(core.Polygon2 p) => Region.fromJson(p.toJson());
  double get area => polygon.area;
  double get perimeter => polygon.perimeter;
  Rect get bounds {
    final b = polygon.bounds;
    return Rect.fromLTRB(b.left, b.top, b.right, b.bottom);
  }

  bool contains(Offset p, {bool boundary = true}) =>
      polygon.contains(core.Point2(p.dx, p.dy), boundary: boundary);
  bool get valid => polygon.valid;
  bool containsRegion(Region other) => polygon.containsPolygon2(other.polygon);
  bool overlaps(Region other) =>
      bounds.overlaps(other.bounds) && polygon.overlaps(other.polygon);
  late final List<List<Offset>> triangles = [
    for (final t in polygon.triangles) [for (final p in t) Offset(p.dx, p.dy)],
  ];
  List<Region> clipTo(List<Region> surfaces) => polygon
      .clipTo(surfaces.map((s) => s.polygon).toList())
      .map(_from)
      .toList();
  List<Region> subtract(Region cut) =>
      polygon.subtract(cut.polygon).map(_from).toList();
  List<Region> union(Region other) =>
      polygon.union(other.polygon).map(_from).toList();
  Map<String, dynamic> toJson() => polygon.toJson();
  factory Region.fromJson(Map<String, dynamic> json) => Region(
    decodePoints(json['outer']),
    [for (final h in json['holes'] ?? []) decodePoints(h)],
  );
}

Iterable<(Offset, Offset)> edges(List<Offset> ring) sync* {
  for (var i = 0; i < ring.length; i++) {
    yield (ring[i], ring[(i + 1) % ring.length]);
  }
}

/// Vertical decomposition of a planar arrangement. Every vertex and crossing
/// defines a slab; membership is constant between its sorted boundary edges.
/// This handles concave regions and holes without bridging or triangle fans.
List<List<Offset>> slabs(List<Region> regions, bool Function(Offset) keep) {
  final segments = regions.expand((r) => r.rings).expand(edges).toList();
  final xs = segments.expand((e) => [e.$1.dx, e.$2.dx]).toList();
  for (var i = 0; i < segments.length; i++) {
    for (var j = i + 1; j < segments.length; j++) {
      final p = crossing(
        segments[i].$1,
        segments[i].$2,
        segments[j].$1,
        segments[j].$2,
      );
      if (p != null) xs.add(p.dx);
    }
  }
  xs.sort();
  final unique = <double>[];
  for (final x in xs) {
    if (unique.isEmpty || x - unique.last > geometryEpsilon) unique.add(x);
  }
  double yAt((Offset, Offset) e, double x) =>
      e.$1.dy + (e.$2.dy - e.$1.dy) * (x - e.$1.dx) / (e.$2.dx - e.$1.dx);
  final result = <List<Offset>>[];
  for (var i = 0; i + 1 < unique.length; i++) {
    final left = unique[i], right = unique[i + 1], mid = (left + right) / 2;
    final active =
        segments
            .where(
              (e) =>
                  math.min(e.$1.dx, e.$2.dx) < mid &&
                  math.max(e.$1.dx, e.$2.dx) > mid,
            )
            .toList()
          ..sort((a, b) => yAt(a, mid).compareTo(yAt(b, mid)));
    for (var j = 0; j + 1 < active.length; j++) {
      final bottom = active[j], top = active[j + 1];
      if (yAt(top, mid) - yAt(bottom, mid) < geometryEpsilon ||
          !keep(Offset(mid, (yAt(bottom, mid) + yAt(top, mid)) / 2))) {
        continue;
      }
      final quad = [
        Offset(left, yAt(bottom, left)),
        Offset(right, yAt(bottom, right)),
        Offset(right, yAt(top, right)),
        Offset(left, yAt(top, left)),
      ];
      final clean = <Offset>[];
      for (final p in quad) {
        if (clean.isEmpty || !near(clean.last, p)) clean.add(p);
      }
      if (clean.length > 2 && near(clean.first, clean.last)) clean.removeLast();
      if (clean.length >= 3) result.add(clean);
    }
  }
  return result;
}

double measure(List<Region> regions, bool Function(Offset) keep) => slabs(
  regions,
  keep,
).fold(0.0, (sum, p) => sum + polygonSignedArea(p).abs());
List<List<double>> encodePoints(List<Offset> points) =>
    points.map((p) => [p.dx, p.dy]).toList();
List<Offset> decodePoints(dynamic json) => (json as List)
    .map((p) => Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()))
    .toList();

List<Offset> flattenCurve(Offset a, Offset control, Offset b) {
  final out = <Offset>[a];
  void visit(Offset p, Offset c, Offset q, int level) {
    final mid = (p + q) / 2;
    if ((c - mid).distance <= curveTolerance || level >= 12) {
      out.add(q);
      return;
    }
    final pc = (p + c) / 2, cq = (c + q) / 2;
    final center = (pc + cq) / 2;
    visit(p, pc, center, level + 1);
    visit(center, cq, q, level + 1);
  }

  visit(a, control, b, 0);
  return out;
}

/// Trim an open screen path with a closed cutout, or split it where an open
/// blade path crosses. Each returned path is a retained connected panel run.
List<List<Offset>>? cutPolyline(
  List<Offset> path,
  List<Offset> blade,
  bool closed, {
  bool keepInside = false,
}) {
  if (path.length < 2 || blade.length < 2) return null;
  final result = <List<Offset>>[];
  var current = <Offset>[];
  var changed = false;
  void flush() {
    if (current.length > 1) result.add(current);
    current = [];
  }

  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1], b = path[i], d = b - a;
    final ts = <double>[0, 1];
    for (var j = 1; j < blade.length; j++) {
      final p = crossing(a, b, blade[j - 1], blade[j]);
      if (p != null) {
        final t = ((p - a).dx * d.dx + (p - a).dy * d.dy) / d.distanceSquared;
        if (t > geometryEpsilon && t < 1 - geometryEpsilon) ts.add(t);
      }
    }
    ts.sort();
    final unique = <double>[];
    for (final t in ts) {
      if (unique.isEmpty || t - unique.last > geometryEpsilon) unique.add(t);
    }
    for (var j = 1; j < unique.length; j++) {
      final start = a + d * unique[j - 1], end = a + d * unique[j];
      if (closed && inRing((start + end) / 2, blade) != keepInside) {
        changed = true;
        flush();
        continue;
      }
      if (current.isEmpty) current.add(start);
      if (!near(current.last, start)) {
        flush();
        current.add(start);
      }
      current.add(end);
      if (!closed && j < unique.length - 1) {
        changed = true;
        flush();
      }
    }
    if (!closed &&
        i < path.length - 1 &&
        List.generate(
          blade.length - 1,
          (j) => onSegment(b, blade[j], blade[j + 1]),
        ).any((v) => v)) {
      changed = true;
      flush();
    }
  }
  flush();
  return changed ? result : null;
}
