import 'dart:math' as math;
import 'dart:ui';

import '../geometry/geometry_algorithms.dart';
import '../geometry/polygon_union.dart';
import '../papercut/paper.dart';
import 'model.dart';

class PaperRegion {
  const PaperRegion(this.ring, [this.holes = const []]);
  final List<Offset> ring;
  final List<List<Offset>> holes;
  bool contains(Offset p) =>
      isInsidePolygon(p, ring) && !holes.any((h) => isInsidePolygon(p, h));
  Iterable<List<Offset>> get rings => [ring, ...holes];
}

List<PaperRegion> paperRegions(PipelinePaper paper) => [
  for (final face in paper.sheet.pieces)
    PaperRegion(paper.ring(face, face.vertices), [
      for (final hole in face.holes) paper.ring(face, hole),
    ]),
];

Iterable<(Offset, Offset)> ringEdges(List<Offset> ring) sync* {
  for (var i = 0; i < ring.length; i++) {
    yield (ring[i], ring[(i + 1) % ring.length]);
  }
}

/// Integrates the polygon arrangement, not a raster approximation. Splitting at
/// all vertex/intersection x coordinates makes edge order constant in each slab;
/// midpoint integration of the resulting linear interval heights is exact.
/// Uses the existing Boost.Geometry-derived Cartesian segment intersection
/// (Cramer's rule, including collinear/end-point cases). Holes are classified
/// per region, so disconnected contours do not become accidentally filled.
double arrangementArea(
  List<PaperRegion> regions,
  bool Function(List<bool>) accept,
) {
  final edges = [
    for (final region in regions)
      for (final ring in region.rings) ...ringEdges(ring),
  ];
  final xs = <double>[for (final e in edges) e.$1.dx];
  for (var i = 0; i < edges.length; i++) {
    for (var j = i + 1; j < edges.length; j++) {
      final hit = segmentIntersection(
        edges[i].$1,
        edges[i].$2,
        edges[j].$1,
        edges[j].$2,
      );
      if (hit.point != null) xs.add(hit.point!.dx);
    }
  }
  xs.sort();
  var area = 0.0;
  for (var i = 1; i < xs.length; i++) {
    final width = xs[i] - xs[i - 1];
    if (width < 1e-9) continue;
    final x = (xs[i] + xs[i - 1]) / 2;
    final ys = <double>[];
    for (final (a, b) in edges) {
      if (x <= math.min(a.dx, b.dx) || x >= math.max(a.dx, b.dx)) continue;
      ys.add(a.dy + (b.dy - a.dy) * (x - a.dx) / (b.dx - a.dx));
    }
    ys.sort();
    for (var j = 1; j < ys.length; j++) {
      final height = ys[j] - ys[j - 1];
      if (height < 1e-9) continue;
      final point = Offset(x, (ys[j] + ys[j - 1]) / 2);
      if (accept(regions.map((r) => r.contains(point)).toList())) {
        area += width * height;
      }
    }
  }
  return area;
}

double coverageDifference(List<PaperRegion> a, List<PaperRegion> b) =>
    arrangementArea(
      [...a, ...b],
      (inside) =>
          inside.take(a.length).any((v) => v) !=
          inside.skip(a.length).any((v) => v),
    );

/// Cut faces stay connected where their unfolded boundaries share a nonzero
/// interval that has not been severed. Fold creases are boundaries, not cuts.
List<PapercutSheet> connectedSheets(PapercutSheet sheet) {
  final groups = <Set<int>>[];
  final visited = <int>{};
  for (var i = 0; i < sheet.pieces.length; i++) {
    if (!visited.add(i)) continue;
    final group = <int>{i};
    final queue = [i];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      for (var j = 0; j < sheet.pieces.length; j++) {
        if (visited.contains(j)) continue;
        if (_joined(sheet.pieces[current], sheet.pieces[j], sheet.cutStrokes)) {
          visited.add(j);
          group.add(j);
          queue.add(j);
        }
      }
    }
    groups.add(group);
  }
  return [
    for (final group in groups)
      sheet.copyWith(pieces: [for (final i in group) sheet.pieces[i]]),
  ];
}

bool _joined(PapercutPiece a, PapercutPiece b, List<List<Offset>> cuts) {
  for (final ea in ringEdges(a.vertices)) {
    for (final eb in ringEdges(b.vertices)) {
      final hit = segmentIntersection(ea.$1, ea.$2, eb.$1, eb.$2);
      final start = hit.segmentStart;
      final end = hit.segmentEnd;
      if (!hit.isCollinear ||
          start == null ||
          end == null ||
          (end - start).distance < 1e-7) {
        continue;
      }
      final covered = <(double, double)>[];
      for (final stroke in cuts) {
        for (var k = 1; k < stroke.length; k++) {
          final severed = segmentIntersection(
            start,
            end,
            stroke[k - 1],
            stroke[k],
          );
          if (!severed.isCollinear ||
              severed.segmentStart == null ||
              severed.segmentEnd == null) {
            continue;
          }
          final t0 = parameterOnSegment(
            start,
            end,
            severed.segmentStart!,
          ).clamp(0.0, 1.0);
          final t1 = parameterOnSegment(
            start,
            end,
            severed.segmentEnd!,
          ).clamp(0.0, 1.0);
          covered.add((math.min(t0, t1), math.max(t0, t1)));
        }
      }
      covered.sort((x, y) => x.$1.compareTo(y.$1));
      var to = 0.0;
      for (final interval in covered) {
        if (interval.$1 > to + 1e-7) return true;
        to = math.max(to, interval.$2);
      }
      if (to < 1 - 1e-7) return true;
    }
  }
  return false;
}

String regionSignature(PaperRegion region) {
  String ringKey(List<Offset> ring) {
    final points = ring
        .map((p) => '${p.dx.toStringAsFixed(6)},${p.dy.toStringAsFixed(6)}')
        .toList();
    final candidates = <String>[];
    for (final sequence in [points, points.reversed.toList()]) {
      for (var i = 0; i < sequence.length; i++) {
        candidates.add([...sequence.skip(i), ...sequence.take(i)].join(';'));
      }
    }
    candidates.sort();
    return candidates.first;
  }

  final holes = region.holes.map(ringKey).toList()..sort();
  return '${ringKey(region.ring)}[${holes.join('|')}]';
}

String materialSignature(PapercutSheet sheet) {
  final rings =
      sheet.pieces
          .map((p) => regionSignature(PaperRegion(p.vertices, p.holes)))
          .toList()
        ..sort();
  return rings.join('/');
}
