import 'dart:math' as math;
import 'definition.dart';
import 'geometry.dart';
import 'math2.dart';

class PackingPiece {
  PackingPiece(this.id, this.ref, this.color);
  final String id, color;
  final CraftRef ref;
}

class PackingJob {
  PackingJob(this.id, this.paper, this.pieces, {this.maxSheets = 8});
  final String id;
  final PaperDefinition paper;
  final List<PackingPiece> pieces;
  final int maxSheets;
  factory PackingJob.fromJson(
    Map<String, dynamic> j,
    ContentRegistry registry,
  ) {
    final p = j['paper'];
    final paper = p == null
        ? PaperDefinition.standard
        : PaperDefinition(
            p['id'] ?? 'job',
            (p['width'] as num).toDouble(),
            (p['height'] as num).toDouble(),
            (p['grid'] as num).toDouble(),
          );
    if (paper.width <= 0 ||
        paper.height <= 0 ||
        paper.grid <= 0 ||
        paper.width / paper.grid > 100 ||
        paper.height / paper.grid > 100) {
      throw const FormatException('Invalid paper or grid');
    }
    final pieces = <PackingPiece>[];
    void expand(
      CraftRef ref,
      String path,
      String color,
      Map<String, dynamic> colors,
      Set<String> visiting,
    ) {
      if (!visiting.add(ref.key)) throw const FormatException('Assembly cycle');
      final d = registry.resolve(ref);
      if (d.isPart) {
        pieces.add(PackingPiece(path, ref, colors[path] ?? color));
      } else {
        for (final s in d.slots) {
          expand(
            CraftRef.fromJson(s['part']),
            '$path/${s['id']}',
            colors['$path/${s['id']}'] ?? color,
            colors,
            {...visiting},
          );
        }
      }
      if (pieces.length > 32) {
        throw const FormatException('Split jobs into at most 32 parts');
      }
    }

    for (final (i, d) in (j['demands'] as List).indexed) {
      final count = d['count'] as int? ?? 1;
      if (count < 1 || count > 32) {
        throw const FormatException('Invalid demand count');
      }
      for (var n = 0; n < count; n++) {
        expand(
          CraftRef.fromJson(d['craft']),
          '$i/$n',
          d['color'] ?? 'white',
          Map<String, dynamic>.from(d['colors'] ?? {}),
          {},
        );
      }
    }
    if (pieces.isEmpty) throw const FormatException('Empty packing job');
    return PackingJob(j['id'], paper, pieces, maxSheets: j['maxSheets'] ?? 8);
  }
}

Polygon2 transformPolygon(Polygon2 p, int turn, double x, double y) {
  Point2 rotate(Point2 p) => switch (turn % 4) {
    1 => Point2(-p.dy, p.dx),
    2 => Point2(-p.dx, -p.dy),
    3 => Point2(p.dy, -p.dx),
    _ => p,
  };
  final rotated = Polygon2(
    p.outer.map(rotate).toList(),
    p.holes.map((h) => h.map(rotate).toList()).toList(),
  );
  final b = rotated.bounds;
  Point2 shift(Point2 p) => p + Point2(x - b.left, y - b.top);
  return Polygon2(
    rotated.outer.map(shift).toList(),
    rotated.holes.map((h) => h.map(shift).toList()).toList(),
  );
}

class PackingAnalyzer {
  PackingAnalyzer(this.registry);
  final ContentRegistry registry;
  final _rotations = <String, Polygon2>{};
  Polygon2 shape(CraftRef ref, int turn) => _rotations.putIfAbsent(
    '${ref.key}/${turn % 4}',
    () => transformPolygon(registry.resolve(ref).net!.outline, turn, 0, 0),
  );
  Polygon2 placed(CraftRef ref, Map<String, dynamic> p) => transformPolygon(
    shape(ref, p['turn'] ?? 0),
    0,
    (p['x'] as num).toDouble(),
    (p['y'] as num).toDouble(),
  );
  Polygon2 paper(PackingJob job) => Polygon2([
    const Point2(0, 0),
    Point2(job.paper.width, 0),
    Point2(job.paper.width, job.paper.height),
    Point2(0, job.paper.height),
  ]);
  Map<String, dynamic> prepare(PackingJob job) {
    final columns = (job.paper.width / job.paper.grid).ceil();
    final types = <String, dynamic>{};
    for (final piece in job.pieces) {
      if (types.containsKey(piece.ref.key)) continue;
      final candidates = <Map<String, dynamic>>[];
      var exact = true;
      for (var turn = 0; turn < 4; turn++) {
        final p = shape(piece.ref, turn), b = p.bounds, grid = job.paper.grid;
        final gridAligned =
            p.rings
                .expand(edges)
                .every(
                  (e) =>
                      (e.$1.dx - e.$2.dx).abs() < geometryEpsilon ||
                      (e.$1.dy - e.$2.dy).abs() < geometryEpsilon,
                ) &&
            p.rings
                .expand((r) => r)
                .every(
                  (v) =>
                      (v.dx / grid - (v.dx / grid).round()).abs() <
                          geometryEpsilon &&
                      (v.dy / grid - (v.dy / grid).round()).abs() <
                          geometryEpsilon,
                );
        exact &= gridAligned;
        final cells = <List<int>>[];
        for (var y = 0; y < (b.height / grid).ceil(); y++) {
          for (var x = 0; x < (b.width / grid).ceil(); x++) {
            // Only full cells are constraints for non-grid polygons. All chosen
            // layouts are checked exactly; partial-cell conflicts use lazy cuts.
            final cell = Polygon2([
              Point2(x * grid, y * grid),
              Point2((x + 1) * grid, y * grid),
              Point2((x + 1) * grid, (y + 1) * grid),
              Point2(x * grid, (y + 1) * grid),
            ]);
            if (gridAligned
                ? p.contains(Point2((x + .5) * grid, (y + .5) * grid))
                : p.containsPolygon2(cell)) {
              cells.add([x, y]);
            }
          }
        }
        for (
          var y = 0;
          y * grid + b.height <= job.paper.height + geometryEpsilon;
          y++
        ) {
          for (
            var x = 0;
            x * grid + b.width <= job.paper.width + geometryEpsilon;
            x++
          ) {
            candidates.add({
              'turn': turn,
              'x': x * grid,
              'y': y * grid,
              'cells': [for (final c in cells) (y + c[1]) * columns + x + c[0]],
            });
          }
        }
      }
      types[piece.ref.key] = {
        'area': shape(piece.ref, 0).area,
        'perimeter': shape(piece.ref, 0).perimeter,
        'bounds': [
          shape(piece.ref, 0).bounds.width,
          shape(piece.ref, 0).bounds.height,
        ],
        'exactCells': exact,
        'candidates': candidates,
      };
    }
    final byColor = <String, double>{};
    for (final p in job.pieces) {
      byColor.update(
        p.color,
        (v) => v + shape(p.ref, 0).area,
        ifAbsent: () => shape(p.ref, 0).area,
      );
    }
    return {
      'id': job.id,
      'paper': {
        'width': job.paper.width,
        'height': job.paper.height,
        'grid': job.paper.grid,
      },
      'pieces': [
        for (final p in job.pieces)
          {'id': p.id, 'ref': p.ref.key, 'color': p.color},
      ],
      'types': types,
      'areaLowerBounds': {
        for (final c in byColor.keys)
          c: (byColor[c]! / (job.paper.width * job.paper.height)).ceil(),
      },
      'maxSheets': job.maxSheets,
    };
  }

  Map<String, dynamic> verify(PackingJob job, List<dynamic> raw) {
    final placements = raw.map((p) => Map<String, dynamic>.from(p)).toList();
    final issues = <String>[], conflicts = <List<int>>[];
    final seen = <String>{}, polygons = <Polygon2>[];
    final sheetColors = <int, String>{};
    if (placements.length != job.pieces.length) {
      issues.add('Wrong number of parts');
    }
    for (var i = 0; i < placements.length; i++) {
      final p = placements[i],
          piece = job.pieces.where((x) => x.id == p['id']).firstOrNull;
      if (piece == null || !seen.add(p['id'])) {
        issues.add('Unknown or duplicate part');
        return {'valid': false, 'issues': issues, 'conflicts': conflicts};
      }
      if (p['sheet'] is! int ||
          p['sheet'] < 0 ||
          p['turn'] is! int ||
          p['turn'] < 0 ||
          p['turn'] > 3 ||
          p['x'] is! num ||
          p['y'] is! num ||
          !p['x'].isFinite ||
          !p['y'].isFinite) {
        return {
          'valid': false,
          'issues': ['Invalid placement'],
          'conflicts': [],
        };
      }
      if (sheetColors.containsKey(p['sheet']) &&
          sheetColors[p['sheet']] != piece.color) {
        issues.add('Mixed paper colors');
      }
      sheetColors[p['sheet']] = piece.color;
      final polygon = placed(piece.ref, p);
      polygons.add(polygon);
      if (!paper(job).containsPolygon2(polygon)) {
        issues.add('${piece.id} overhangs');
      }
      if (((p['x'] / job.paper.grid) - (p['x'] / job.paper.grid).round())
                  .abs() >
              geometryEpsilon ||
          ((p['y'] / job.paper.grid) - (p['y'] / job.paper.grid).round())
                  .abs() >
              geometryEpsilon) {
        issues.add('${piece.id} is off grid');
      }
      for (var j = 0; j < i; j++) {
        if (p['sheet'] == placements[j]['sheet'] &&
            polygon.bounds.overlaps(polygons[j].bounds) &&
            polygon.overlaps(polygons[j])) {
          conflicts.add([j, i]);
        }
      }
    }
    if (issues.isNotEmpty || conflicts.isNotEmpty) {
      return {'valid': false, 'issues': issues, 'conflicts': conflicts};
    }
    final leftovers = <String, dynamic>{};
    var cut = 0.0;
    for (final sheet in sheetColors.keys) {
      var remaining = [paper(job)];
      final boundaries = <Polygon2>[paper(job)];
      for (var i = 0; i < polygons.length; i++) {
        if (placements[i]['sheet'] != sheet) continue;
        cut += newBoundaryLength(polygons[i], boundaries);
        boundaries.add(polygons[i]);
        remaining = [for (final r in remaining) ...r.subtract(polygons[i])];
      }
      leftovers['$sheet'] = {
        'color': sheetColors[sheet],
        'area': remaining.fold(0.0, (a, r) => a + r.area),
        'largestArea': remaining.fold(0.0, (a, r) => math.max(a, r.area)),
        'fragments': remaining.length,
        'regions': [for (final r in remaining) r.toJson()],
      };
    }
    final area = polygons.fold(0.0, (a, p) => a + p.area);
    return {
      'valid': true,
      'issues': issues,
      'conflicts': conflicts,
      'sheets': sheetColors.length,
      'sheetsByColor': {
        for (final c in sheetColors.values.toSet())
          c: sheetColors.values.where((v) => v == c).length,
      },
      'materialArea': area,
      'utilization':
          area / (sheetColors.length * job.paper.width * job.paper.height),
      'cutLength': cut,
      'leftovers': leftovers,
    };
  }
}

double newBoundaryLength(Polygon2 shape, List<Polygon2> existing) {
  var length = 0.0;
  for (final (a, b) in shape.rings.expand(edges)) {
    final v = b - a, ranges = <List<double>>[];
    for (final (p, q) in existing.expand((r) => r.rings).expand(edges)) {
      if (cross(v, p - a).abs() > geometryEpsilon * v.distance ||
          cross(v, q - a).abs() > geometryEpsilon * v.distance) {
        continue;
      }
      double t(Point2 p) =>
          ((p - a).dx * v.dx + (p - a).dy * v.dy) / v.distanceSquared;
      final start = math.max(0.0, math.min(t(p), t(q))),
          end = math.min(1.0, math.max(t(p), t(q)));
      if (end > start) ranges.add([start, end]);
    }
    ranges.sort((a, b) => a[0].compareTo(b[0]));
    var cursor = 0.0, covered = 0.0;
    for (final r in ranges) {
      if (r[1] > cursor) {
        covered += r[1] - math.max(cursor, r[0]);
        cursor = r[1];
      }
    }
    length += v.distance * (1 - covered);
  }
  return length;
}
