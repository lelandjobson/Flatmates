import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart';

typedef CraftBox = ({Vector3 min, Vector3 max});

/// Exact rectilinear union on the boxes' own boundary coordinates, not voxels
/// at an arbitrary resolution. Occupancy uses the Cartesian per-axis interval
/// rule in Boost.Geometry strategies/cartesian/point_in_box.hpp.
/// Coplanar cells are merged into convex rectangles; boundary edges are split
/// at neighboring corners so the resulting shell has no T-junctions.
List<List<Vector3>> fuseBoxSurfaces(List<CraftBox> boxes) {
  if (boxes.isEmpty) return [];
  final extent = boxes.fold(1.0, (n, b) => math.max(n, (b.max - b.min).length));
  final epsilon = extent * 1e-9;
  final axes = List.generate(3, (axis) {
    final values = [
      for (final b in boxes) ...[b.min[axis], b.max[axis]],
    ]..sort();
    final unique = <double>[];
    for (final value in values) {
      if (unique.isEmpty || value - unique.last > epsilon) unique.add(value);
    }
    return unique;
  });
  final occupied = <(int, int, int)>{};
  for (var x = 0; x < axes[0].length - 1; x++) {
    for (var y = 0; y < axes[1].length - 1; y++) {
      for (var z = 0; z < axes[2].length - 1; z++) {
        final index = [x, y, z];
        final point = Vector3.zero();
        for (var a = 0; a < 3; a++) {
          point[a] = (axes[a][index[a]] + axes[a][index[a] + 1]) / 2;
        }
        if (boxes.any(
          (b) => List.generate(
            3,
            (a) => a,
          ).every((a) => point[a] >= b.min[a] && point[a] <= b.max[a]),
        )) {
          occupied.add((x, y, z));
        }
      }
    }
  }
  final planes = <(int, int, int), Set<(int, int)>>{};
  for (final cell in occupied) {
    final index = [cell.$1, cell.$2, cell.$3];
    for (var axis = 0; axis < 3; axis++) {
      final u = (axis + 1) % 3, v = (axis + 2) % 3;
      for (final sign in [-1, 1]) {
        final neighbor = List.of(index)..[axis] += sign;
        if (occupied.contains((neighbor[0], neighbor[1], neighbor[2]))) {
          continue;
        }
        final plane = index[axis] + (sign > 0 ? 1 : 0);
        (planes[(axis, plane, sign)] ??= {}).add((index[u], index[v]));
      }
    }
  }
  final rectangles = <List<Vector3>>[];
  for (final entry in planes.entries) {
    final (axis, plane, sign) = entry.key;
    final u = (axis + 1) % 3, v = (axis + 2) % 3, cells = entry.value;
    Vector3 vertex(int x, int y) => Vector3.zero()
      ..[axis] = axes[axis][plane]
      ..[u] = axes[u][x]
      ..[v] = axes[v][y];
    while (cells.isNotEmpty) {
      final sorted = cells.toList()
        ..sort(
          (a, b) => a.$2 == b.$2 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
        );
      final (x, y) = sorted.first;
      var right = x + 1, top = y + 1;
      while (cells.contains((right, y))) {
        right++;
      }
      while ([for (var i = x; i < right; i++) (i, top)].every(cells.contains)) {
        top++;
      }
      for (var i = x; i < right; i++) {
        for (var j = y; j < top; j++) {
          cells.remove((i, j));
        }
      }
      final ring = [
        vertex(x, y),
        vertex(right, y),
        vertex(right, top),
        vertex(x, top),
      ];
      rectangles.add(sign > 0 ? ring : ring.reversed.toList());
    }
  }
  final corners = rectangles.expand((r) => r).toSet();
  return [for (final rectangle in rectangles) _splitEdges(rectangle, corners)];
}

List<Vector3> _splitEdges(List<Vector3> rectangle, Set<Vector3> corners) {
  final ring = <Vector3>[];
  for (var i = 0; i < rectangle.length; i++) {
    final a = rectangle[i], b = rectangle[(i + 1) % rectangle.length];
    final axis = [0, 1, 2].firstWhere((j) => a[j] != b[j]);
    final other = [0, 1, 2].where((j) => j != axis);
    final inside =
        corners
            .where(
              (p) =>
                  other.every((j) => p[j] == a[j]) &&
                  p[axis] > math.min(a[axis], b[axis]) &&
                  p[axis] < math.max(a[axis], b[axis]),
            )
            .toList()
          ..sort(
            (p, q) =>
                (p[axis] - a[axis]).abs().compareTo((q[axis] - a[axis]).abs()),
          );
    ring.addAll([a, ...inside]);
  }
  // SourceFace's first three vertices define its normal. Start immediately
  // before a corner, rather than with three collinear points on a split edge.
  final start = List.generate(ring.length, (i) => i).firstWhere(
    (i) =>
        (ring[(i + 1) % ring.length] - ring[i])
            .cross(ring[(i + 2) % ring.length] - ring[i])
            .length2 >
        0,
  );
  return [...ring.skip(start), ...ring.take(start)];
}
