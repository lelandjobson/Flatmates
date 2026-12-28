import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';
import 'package:collection/collection.dart' show HeapPriorityQueue;
import '../geometry/polygon_union.dart' show splitAllAtIntersections;
import 'model.dart';
import 'graphs.dart';

const friendRadius = .10;
const friendHeight = friendRadius * 2;
const friendClearance = friendRadius + .02;
const friendWallHalfThickness = .005;
const friendWallClearance =
    friendClearance + friendWallHalfThickness + geometryEpsilon;
// Includes the .015 floor lift and up to .0255 of walking hop, plus headroom.
const friendHeadroom = friendHeight + .05;
const friendNavStep = .075;
// Grid coordinates are integral; doorway approach points may lie between cells.
// Both use the same world conversion and Euclidean search costs.
typedef WalkCell = (num, num);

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
    // A narrow doorway need not coincide with a grid line. Insert its exact
    // approach points (at most two per opening), joined to nearby safe cells.
    // Grid-to-grid diagonals alone cannot reliably cross a .24-wide aperture.
    for (final (entry, exit) in passages) {
      if (!clearSegment(entry, exit)) continue;
      List<WalkCell> nearby(Offset p) {
        final x = (p.dx / friendNavStep).round();
        final y = (p.dy / friendNavStep).round();
        return [
          for (var dx = -1; dx <= 1; dx++)
            for (var dy = -1; dy <= 1; dy++)
              if (neighbors.containsKey((x + dx, y + dy)) &&
                  clearSegment(p, at((x + dx, y + dy))))
                (x + dx, y + dy),
        ];
      }

      final entryCells = nearby(entry), exitCells = nearby(exit);
      if (entryCells.isEmpty || exitCells.isEmpty) continue;
      final a = (entry.dx / friendNavStep, entry.dy / friendNavStep);
      final b = (exit.dx / friendNavStep, exit.dy / friendNavStep);
      neighbors.putIfAbsent(a, () => []);
      neighbors.putIfAbsent(b, () => []);
      void connect(WalkCell from, WalkCell to) {
        if (from == to || neighbors[from]!.contains(to)) return;
        neighbors[from]!.add(to);
        neighbors[to]!.add(from);
      }

      connect(a, b);
      for (final cell in entryCells) {
        connect(a, cell);
      }
      for (final cell in exitCells) {
        connect(b, cell);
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

  /// Number of expanded nodes in the most recent search (for diagnostics).
  int lastRouteVisited = 0;

  List<WalkCell> route(WalkCell start, WalkCell end, {int? maxVisited}) {
    lastRouteVisited = 0;
    if (component[start] == null || component[start] != component[end]) {
      return [];
    }
    // Euclidean costs account for diagonals and off-grid doorway bridges.
    // The same distance to the goal is an admissible, consistent heuristic.
    double distance(WalkCell a, WalkCell b) =>
        math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$2 - b.$2, 2));
    final parent = <WalkCell, WalkCell?>{start: null};
    final costs = <WalkCell, double>{start: 0};
    var serial = 0;
    final queue =
        HeapPriorityQueue<
            ({WalkCell cell, double cost, double score, int serial})
          >((a, b) {
            final score = a.score.compareTo(b.score);
            if (score != 0) return score;
            final progress = b.cost.compareTo(a.cost);
            return progress != 0 ? progress : a.serial.compareTo(b.serial);
          })
          ..add((
            cell: start,
            cost: 0,
            score: distance(start, end),
            serial: serial++,
          ));
    while (queue.isNotEmpty) {
      final entry = queue.removeFirst(), current = entry.cell;
      if (entry.cost != costs[current]) continue;
      if (maxVisited != null && lastRouteVisited >= maxVisited) return [];
      lastRouteVisited++;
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
        final cost = entry.cost + distance(current, next);
        if (cost >= (costs[next] ?? double.infinity)) continue;
        costs[next] = cost;
        parent[next] = current;
        queue.add((
          cell: next,
          cost: cost,
          score: cost + distance(next, end),
          serial: serial++,
        ));
      }
    }
    return [];
  }
}
