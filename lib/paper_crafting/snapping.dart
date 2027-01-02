import 'dart:ui';
import '../protoplane/geometry.dart';
import 'model.dart';

class CraftSnapResult {
  const CraftSnapResult(this.at, [this.contacts = const []]);
  final Offset at;
  final List<(Offset, Offset)> contacts;
}

class _Constraint {
  const _Constraint(this.normal, this.distance, this.a, this.b, this.c);
  final Offset normal, a, b, c;
  final double distance;
}

/// Translation constraints use the same determinant construction as Boost's
/// cartesian_segments::cramers_rule. Parallel constraints cannot fix two axes.
CraftSnapResult snapCraftNode(
  CraftNode node,
  Offset at,
  Iterable<CraftNode> others, {
  double scale = 1,
  bool vertices = true,
  bool grid = true,
  bool Function(Offset)? valid,
}) {
  final radius = 16 / scale;
  final candidate = CraftNode(
    node.id,
    node.type,
    at,
    definition: node.definition,
    contentRevision: node.contentRevision,
    angle: node.angle,
    mirrored: node.mirrored,
  );
  if (![
    CraftNodeKind.sheet,
    CraftNodeKind.pattern,
    CraftNodeKind.cutout,
  ].contains(node.type)) {
    return CraftSnapResult(at);
  }
  final constraints = <_Constraint>[];
  final candidates = <(int, Offset, List<(Offset, Offset)>)>[];
  void add(int priority, Offset delta, List<(Offset, Offset)> contacts) {
    if (delta.distance <= radius &&
        delta.dx.isFinite &&
        delta.dy.isFinite &&
        (valid?.call(at + delta) ?? true)) {
      candidates.add((priority, delta, contacts));
    }
  }

  if (vertices) {
    for (final other in others) {
      if (other.id == node.id ||
          !other.visible ||
          ![
            CraftNodeKind.sheet,
            CraftNodeKind.pattern,
            CraftNodeKind.cutout,
          ].contains(other.type)) {
        continue;
      }
      if (!other.bounds.inflate(radius).overlaps(candidate.bounds)) continue;
      for (final region in [other.region, ...other.cuts]) {
        for (final ring in region.rings) {
          for (final a in candidate.region.rings.expand((r) => r)) {
            for (final b in ring) {
              add(1, b - a, [(a, b)]);
            }
            for (final (b, c) in edges(ring)) {
              final edge = c - b;
              if (edge.distance < geometryEpsilon) continue;
              final normal = Offset(-edge.dy, edge.dx) / edge.distance;
              final distance = (b - a).dx * normal.dx + (b - a).dy * normal.dy;
              if (distance.abs() > radius) continue;
              final hit = a + normal * distance;
              final t =
                  ((hit - b).dx * edge.dx + (hit - b).dy * edge.dy) /
                  edge.distanceSquared;
              if (t < -geometryEpsilon || t > 1 + geometryEpsilon) continue;
              constraints.add(_Constraint(normal, distance, a, b, c));
              add(2, normal * distance, [(a, hit)]);
            }
          }
        }
      }
    }
    // Only nearby constraints enter this quadratic pass; deterministic ordering
    // and a geometry check keep corner snaps stable at all zoom levels.
    for (var i = 0; i < constraints.length; i++) {
      final a = constraints[i];
      for (var j = i + 1; j < constraints.length; j++) {
        final b = constraints[j];
        final denominator = cross(a.normal, b.normal);
        if (denominator.abs() < 1e-6) continue;
        final delta = Offset(
          (a.distance * b.normal.dy - a.normal.dy * b.distance) / denominator,
          (a.normal.dx * b.distance - a.distance * b.normal.dx) / denominator,
        );
        bool onSegment(_Constraint constraint) {
          final edge = constraint.c - constraint.b;
          final offset = constraint.a + delta - constraint.b;
          final t =
              (offset.dx * edge.dx + offset.dy * edge.dy) /
              edge.distanceSquared;
          return t >= -geometryEpsilon && t <= 1 + geometryEpsilon;
        }

        if (!onSegment(a) || !onSegment(b)) continue;
        add(0, delta, [(a.a, a.a + delta), (b.a, b.a + delta)]);
      }
    }
  }
  candidates.sort((a, b) {
    final priority = a.$1.compareTo(b.$1);
    return priority != 0
        ? priority
        : a.$2.distanceSquared.compareTo(b.$2.distanceSquared);
  });
  if (candidates.isNotEmpty) {
    return CraftSnapResult(at + candidates.first.$2, candidates.first.$3);
  }
  final snapped = grid
      ? Offset((at.dx / 5).round() * 5, (at.dy / 5).round() * 5)
      : at;
  return CraftSnapResult((valid?.call(snapped) ?? true) ? snapped : at);
}

bool selectionIntersects(
  List<Offset> polygon,
  Rect bounds, {
  List<Offset>? outline,
}) {
  if (polygon.length < 3) return false;
  final path = Path()..addPolygon(polygon, true);
  final target =
      outline ??
      [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft];
  if (target.any(path.contains)) return true;
  final targetPath = Path()..addPolygon(target, true);
  if (polygon.any(targetPath.contains)) return true;
  for (final (a, b) in edges(polygon)) {
    for (final (c, d) in edges(target)) {
      final u = b - a, v = d - c, denominator = cross(u, v);
      if (denominator.abs() < geometryEpsilon) continue;
      final t = cross(c - a, v) / denominator,
          s = cross(c - a, u) / denominator;
      if (t >= 0 && t <= 1 && s >= 0 && s <= 1) return true;
    }
  }
  return false;
}
