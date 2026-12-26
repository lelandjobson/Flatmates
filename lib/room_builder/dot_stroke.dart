import 'dart:math' as math;
import 'dart:ui';
import 'model.dart';

/// Drawing and both renderers use the same discrete targets, including where
/// grid lines meet the face boundary. No invisible, continuously sliding edge
/// projections can become stroke vertices.
List<Offset> faceDots(RoomSurface surface, double spacing) {
  final bounds = surface.frame.region.bounds;
  final result = <Offset>[];
  final seen = <(int, int)>{};
  void add(Offset p) {
    if (!surface.regions.any((r) => r.contains(p))) return;
    if (seen.add((
      (p.dx / geometryEpsilon).round(),
      (p.dy / geometryEpsilon).round(),
    ))) {
      result.add(p);
    }
  }

  final xs = [
    for (
      var x = (bounds.left / spacing).ceil() * spacing;
      x <= bounds.right + geometryEpsilon;
      x += spacing
    )
      x,
  ];
  final ys = [
    for (
      var y = (bounds.top / spacing).ceil() * spacing;
      y <= bounds.bottom + geometryEpsilon;
      y += spacing
    )
      y,
  ];
  for (final x in xs) {
    for (final y in ys) {
      add(Offset(x, y));
    }
  }
  for (final vertex
      in surface.regions.expand((r) => r.rings).expand((ring) => ring)) {
    add(vertex);
  }
  for (final (a, b) in surface.regions.expand((r) => r.rings).expand(edges)) {
    for (final x in xs) {
      final p = crossing(a, b, Offset(x, bounds.top), Offset(x, bounds.bottom));
      if (p != null) add(p);
    }
    for (final y in ys) {
      final p = crossing(a, b, Offset(bounds.left, y), Offset(bounds.right, y));
      if (p != null) add(p);
    }
  }
  return result;
}

/// Capture only near a visible dot. The gaps between capture circles provide
/// hysteresis, so jitter between neighboring dots cannot oscillate the stroke.
class DotStroke {
  DotStroke({required this.points, required this.dots, required this.cutting});
  final List<Offset> points;
  final List<({Offset local, Offset screen})> dots;
  final bool cutting;
  bool _closed = false;

  void add(Offset pointer) {
    if (_closed || dots.isEmpty) return;
    var best = dots.first;
    var distance = (pointer - best.screen).distance;
    for (final dot in dots.skip(1)) {
      final next = (pointer - dot.screen).distance;
      if (next < distance) {
        best = dot;
        distance = next;
      }
    }
    var radius = 12.0;
    for (final dot in dots) {
      if (near(dot.local, best.local)) continue;
      radius = math.min(radius, (dot.screen - best.screen).distance * .4);
    }
    if (distance > radius) return;
    final p = best.local;
    if (points.isEmpty) {
      points.add(p);
      return;
    }
    if (near(points.last, p)) return;
    final closing = points.length >= 3 && near(points.first, p);
    final previous = points.indexWhere((v) => near(v, p));
    if (!closing && previous >= 0) {
      points.removeRange(previous + 1, points.length);
      return;
    }
    final next = List<Offset>.of(points);
    while (next.length >= 2) {
      final a = next[next.length - 2], b = next.last;
      if (cross(b - a, p - b).abs() > geometryEpsilon * (b - a).distance) break;
      next.removeLast();
    }
    next.add(p);
    // Cuts must remain a simple contour; pencil strokes can intentionally cross.
    if (cutting &&
        !simplePath(
          closing ? next.sublist(0, next.length - 1) : next,
          closed: closing,
        )) {
      return;
    }
    points
      ..clear()
      ..addAll(next);
    _closed = cutting && closing;
  }
}
