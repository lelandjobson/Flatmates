import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';
import '../geometry/polygon_union.dart' show splitAllAtIntersections;
import 'model.dart';
import 'graphs.dart';

const friendRadius = .10;
const friendClearance = .12;
const friendNavStep = .075;
typedef WalkCell = (int, int);

// Boost.Geometry projected_point: clamp the scalar projection before measuring.
double pointSegmentDistance(Offset p, Offset a, Offset b) {
  final v = b - a;
  if (v.distanceSquared < 1e-14) return (p - a).distance;
  final t = (((p - a).dx * v.dx + (p - a).dy * v.dy) / v.distanceSquared).clamp(
    0.0,
    1.0,
  );
  return (p - a - v * t).distance;
}

double segmentDistance(Offset a, Offset b, Offset c, Offset d) {
  if (segmentsTouch(a, b, c, d)) return 0;
  return math.min(
    math.min(pointSegmentDistance(a, c, d), pointSegmentDistance(b, c, d)),
    math.min(pointSegmentDistance(c, a, b), pointSegmentDistance(d, a, b)),
  );
}

/// Immutable clearance grid. Polygon work happens on edits, never animation.
class FriendNavigation {
  FriendNavigation(
    List<Region> floors,
    List<Region> obstacles, {
    Iterable<(Offset, Offset)> passages = const [],
  }) : _floors = floors,
       _obstacles = obstacles {
    if (floors.isEmpty) return;
    for (var i = 0; i < floors.length; i++) {
      _floorIndex.insert("$i", floors[i].bounds);
    }
    for (var i = 0; i < obstacles.length; i++) {
      _obstacleIndex.insert("$i", obstacles[i].bounds);
    }
    final all = [
      for (final f in floors)
        for (final ring in f.rings) ...edges(ring),
    ];
    // Remove internal seams, including fragmented floor/slab edges. A segment
    // is a boundary only when its two sides disagree about union membership.
    for (final (a, b) in splitAllAtIntersections(all)) {
      final v = b - a;
      if (v.distance < geometryEpsilon) continue;
      final n = Offset(-v.dy, v.dx) / v.distance * 1e-5;
      final mid = (a + b) / 2;
      if (_inside(mid + n) != _inside(mid - n)) _segments.add((a, b));
    }
    for (final o in obstacles) {
      for (final ring in o.rings) {
        _segments.addAll(edges(ring));
      }
    }
    for (var i = 0; i < _segments.length; i++) {
      final (a, b) = _segments[i];
      _index.insert('$i', Rect.fromPoints(a, b).inflate(friendClearance));
    }
    final bounds = floors
        .map((r) => r.bounds)
        .reduce((a, b) => a.expandToInclude(b));
    for (
      var x = (bounds.left / friendNavStep).ceil();
      x <= (bounds.right / friendNavStep).floor();
      x++
    ) {
      for (
        var y = (bounds.top / friendNavStep).ceil();
        y <= (bounds.bottom / friendNavStep).floor();
        y++
      ) {
        final key = (x, y), p = at((x, y));
        if (safe(p)) neighbors[key] = [];
      }
    }
    for (final key in neighbors.keys) {
      for (final d in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
        final next = (key.$1 + d.$1, key.$2 + d.$2);
        if (neighbors.containsKey(next) && clearSegment(at(key), at(next))) {
          neighbors[key]!.add(next);
          neighbors[next]!.add(key);
        }
      }
    }
    // A narrow doorway can sit between lattice rows. Join nearby safe cells
    // across its threshold using the same full-segment clearance test as every
    // other edge, without increasing grid density for the entire household.
    for (final (entry, exit) in passages) {
      List<WalkCell> nearby(Offset p) {
        final x = (p.dx / friendNavStep).round();
        final y = (p.dy / friendNavStep).round();
        return [
          for (var dx = -1; dx <= 1; dx++)
            for (var dy = -1; dy <= 1; dy++)
              if (neighbors.containsKey((x + dx, y + dy))) (x + dx, y + dy),
        ];
      }

      final candidates =
          [
            for (final a in nearby(entry))
              for (final b in nearby(exit)) (a, b),
          ]..sort(
            (a, b) => (at(a.$1) - at(a.$2)).distanceSquared.compareTo(
              (at(b.$1) - at(b.$2)).distanceSquared,
            ),
          );
      for (final (a, b) in candidates) {
        if (a == b || !clearSegment(at(a), at(b))) continue;
        if (!neighbors[a]!.contains(b)) {
          neighbors[a]!.add(b);
          neighbors[b]!.add(a);
        }
        break;
      }
    }
    for (final key in neighbors.keys) {
      if (component.containsKey(key)) continue;
      final id = components.length,
          queue = Queue<WalkCell>()..add(key),
          cells = <WalkCell>[];
      component[key] = id;
      while (queue.isNotEmpty) {
        final current = queue.removeFirst();
        cells.add(current);
        for (final next in neighbors[current]!) {
          if (!component.containsKey(next)) {
            component[next] = id;
            queue.add(next);
          }
        }
      }
      components.add(cells);
    }
  }
  final List<Region> _floors, _obstacles;
  final _segments = <(Offset, Offset)>[];
  final _index = SpatialBuckets(.3);
  final _floorIndex = SpatialBuckets(.75), _obstacleIndex = SpatialBuckets(.3);
  final neighbors = <WalkCell, List<WalkCell>>{};
  final component = <WalkCell, int>{};
  final components = <List<WalkCell>>[];
  static Offset at(WalkCell c) =>
      Offset(c.$1 * friendNavStep, c.$2 * friendNavStep);
  bool _inside(Offset p) => _floorIndex
      .query(Rect.fromLTWH(p.dx, p.dy, 0, 0))
      .any((id) => _floors[int.parse(id)].contains(p));
  bool safe(Offset p) =>
      _inside(p) &&
      !_obstacleIndex
          .query(Rect.fromLTWH(p.dx, p.dy, 0, 0))
          .any((id) => _obstacles[int.parse(id)].contains(p)) &&
      _index.query(Rect.fromCircle(center: p, radius: friendClearance)).every((
        id,
      ) {
        final (a, b) = _segments[int.parse(id)];
        return pointSegmentDistance(p, a, b) >=
            friendClearance - geometryEpsilon;
      });
  bool clearSegment(Offset a, Offset b) =>
      safe(a) &&
      safe(b) &&
      _index.query(Rect.fromPoints(a, b).inflate(friendClearance)).every((id) {
        final (c, d) = _segments[int.parse(id)];
        return segmentDistance(a, b, c, d) >= friendClearance - geometryEpsilon;
      });
  WalkCell? nearest(Offset p, {bool Function(Offset)? available}) {
    // Most moving agents already sit on (or beside) a grid point. The
    // rounded point is the closest point in the entire regular lattice.
    final rounded = (
      (p.dx / friendNavStep).round(),
      (p.dy / friendNavStep).round(),
    );
    if (neighbors.containsKey(rounded) &&
        (available?.call(at(rounded)) ?? true)) {
      return rounded;
    }
    WalkCell? best;
    var distance = double.infinity;
    for (final c in neighbors.keys) {
      final q = at(c), d = (q - p).distanceSquared;
      if (d < distance && (available?.call(q) ?? true)) {
        best = c;
        distance = d;
      }
    }
    return best;
  }

  List<WalkCell> route(WalkCell start, WalkCell end, {int? maxVisited}) {
    if (component[start] == null || component[start] != component[end]) {
      return [];
    }
    final parent = <WalkCell, WalkCell?>{start: null},
        queue = Queue<WalkCell>()..add(start);
    while (queue.isNotEmpty) {
      if (maxVisited != null && parent.length > maxVisited) return [];
      final current = queue.removeFirst();
      if (current == end) {
        final path = <WalkCell>[];
        WalkCell? p = end;
        while (p != null) {
          path.add(p);
          p = parent[p];
        }
        return path.reversed.toList();
      }
      for (final next in neighbors[current]!) {
        if (!parent.containsKey(next)) {
          parent[next] = current;
          queue.add(next);
        }
      }
    }
    return [];
  }
}
