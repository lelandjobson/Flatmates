import 'dart:ui';

import 'geometry.dart';
import 'model.dart';

List<Offset> rectangle(double x, double y, double width, double height) => [
  Offset(x, y),
  Offset(x + width, y),
  Offset(x + width, y + height),
  Offset(x, y + height),
];

class OverlapRegion {
  const OverlapRegion(this.region, this.layers);
  final PaperRegion region;
  final int layers;
}

class PipelineBlueprint {
  const PipelineBlueprint(
    this.id,
    this.name,
    this.parts, {
    this.overlap = const [],
  });
  final String id;
  final String name;
  final List<PaperRegion> parts;
  final List<OverlapRegion> overlap;
  Rect get bounds => Rect.fromPoints(
    Offset(
      parts
          .expand((p) => p.ring)
          .map((p) => p.dx)
          .reduce((a, b) => a < b ? a : b),
      parts
          .expand((p) => p.ring)
          .map((p) => p.dy)
          .reduce((a, b) => a < b ? a : b),
    ),
    Offset(
      parts
          .expand((p) => p.ring)
          .map((p) => p.dx)
          .reduce((a, b) => a > b ? a : b),
      parts
          .expand((p) => p.ring)
          .map((p) => p.dy)
          .reduce((a, b) => a > b ? a : b),
    ),
  );
}

PaperRegion _r(double x, double y, double w, double h) =>
    PaperRegion(rectangle(x, y, w, h));
final pipelineBlueprints = <PipelineBlueprint>[
  PipelineBlueprint('room-square', 'Square room', [_r(0, 0, 4, 4)]),
  PipelineBlueprint('room-triangle', 'Triangular room', [
    PaperRegion([
      const Offset(0, 0),
      const Offset(4, 0),
      const Offset(2, 3.4641016151377544),
    ]),
  ]),
  PipelineBlueprint('partition', 'Partition wall', [_r(0, 0, 6, 4)]),
  PipelineBlueprint('column', 'Column', [
    _r(1, 0, 2, 1),
    _r(1.5, 1, 1, 4),
    _r(1, 5, 2, 1),
  ]),
  PipelineBlueprint('pillow', 'Pillow', [_r(0, 0, 4, 2)]),
  PipelineBlueprint('desk', 'Desk', [
    _r(0, 0, 6, 1),
    _r(0, 1, 1, 3),
    _r(5, 1, 1, 3),
  ]),
  PipelineBlueprint('bed', 'Bed', [
    _r(1, 1, 5, 1),
    _r(0, 0, 1, 3),
    _r(1, 2, 1, 1),
    _r(5, 2, 1, 1),
  ]),
  PipelineBlueprint('windows', 'Window facade', [
    _r(0, 0, 7, 1),
    _r(0, 3, 7, 1),
    _r(0, 1, 1, 2),
    _r(3, 1, 1, 2),
    _r(6, 1, 1, 2),
  ]),
  PipelineBlueprint('door', 'Door facade', [
    _r(0, 0, 6, 1),
    _r(0, 1, 2, 3),
    _r(4, 1, 2, 3),
  ]),
  PipelineBlueprint(
    'rug',
    'Rug',
    [_r(1, 0, 4, 3), _r(0, 0, 1, 3), _r(5, 0, 1, 3)],
    overlap: [OverlapRegion(_r(0, 0, 6, 3), 2)],
  ),
  PipelineBlueprint('chair', 'Chair', [
    _r(0, 0, 3, 2),
    _r(0, 2, 3, 1),
    _r(0, 3, 1, 2),
    _r(2, 3, 1, 2),
  ]),
  PipelineBlueprint('sofa', 'Sofa', [
    _r(1, 0, 4, 2),
    _r(1, 2, 4, 1),
    _r(0, 1, 1, 2),
    _r(5, 1, 1, 2),
  ]),
  PipelineBlueprint('bookcase', 'Bookcase', [
    _r(0, 0, 1, 5),
    _r(5, 0, 1, 5),
    _r(1, 0, 4, 1),
    _r(1, 2, 4, 1),
    _r(1, 4, 4, 1),
  ]),
  PipelineBlueprint('lamp', 'Floor lamp', [
    const PaperRegion([Offset(2, 0), Offset(4, 2), Offset(0, 2)]),
    _r(1.5, 2, 1, 3),
    _r(0, 5, 4, 1),
  ]),
  PipelineBlueprint('planter', 'Planter', [
    _r(0, 2, 4, 2),
    const PaperRegion([Offset(0, 2), Offset(2, 0), Offset(2, 2)]),
    const PaperRegion([Offset(2, 2), Offset(2, 0), Offset(4, 2)]),
  ]),
];

PipelineBlueprint? blueprintById(String id) =>
    pipelineBlueprints.where((b) => b.id == id).firstOrNull;

class CraftMatch {
  const CraftMatch({
    required this.valid,
    this.standard = false,
    this.reason = '',
    this.signature = '',
  });
  final bool valid;
  final bool standard;
  final String reason;
  final String signature;
}

CraftMatch matchCraft(PipelineBlueprint blueprint, List<PipelinePaper> papers) {
  if (papers.isEmpty) {
    return const CraftMatch(
      valid: false,
      reason: 'Select paper for the assembly.',
    );
  }
  final regions = papers.expand(paperRegions).toList();
  final tolerance = blueprint.bounds.width * blueprint.bounds.height * 1e-5;
  if (coverageDifference(regions, blueprint.parts) > tolerance) {
    return const CraftMatch(
      valid: false,
      reason: 'Fill the blueprint exactly, including its openings.',
    );
  }
  final overlap = arrangementArea(
    [...regions, ...blueprint.overlap.map((o) => o.region)],
    (inside) {
      final count = inside.take(regions.length).where((v) => v).length;
      var permitted = 1;
      for (var i = 0; i < blueprint.overlap.length; i++) {
        if (inside[regions.length + i] &&
            blueprint.overlap[i].layers > permitted) {
          permitted = blueprint.overlap[i].layers;
        }
      }
      return count > permitted;
    },
  );
  if (overlap > tolerance) {
    return const CraftMatch(
      valid: false,
      reason: 'Paper overlaps outside the blueprint’s layer allowance.',
    );
  }
  final used = <int>{};
  var standard = papers.length == blueprint.parts.length;
  for (final paper in papers) {
    final candidates = [
      for (var i = 0; i < blueprint.parts.length; i++)
        if (!used.contains(i) &&
            coverageDifference(paperRegions(paper), [blueprint.parts[i]]) <=
                tolerance)
          i,
    ];
    if (candidates.isEmpty) {
      standard = false;
    } else {
      used.add(candidates.first);
    }
  }
  final signatures = papers.map((p) {
    final faces = paperRegions(p).map(regionSignature).toList()..sort();
    return '${p.sheet.pieces.first.color.toARGB32()}:${faces.join('/')}';
  }).toList()..sort();
  return CraftMatch(
    valid: true,
    standard: standard,
    signature: signatures.join('||'),
  );
}
