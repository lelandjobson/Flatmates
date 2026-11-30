import 'dart:ui';

import 'blueprints.dart';
import 'engine.dart';
import 'geometry.dart';
import 'model.dart';

/// Three modules; the center scrap is automatically recycled.
PipelineDefinition deskExample() {
  final d = PipelineDefinition(
    name: 'Desk workshop',
    nodes: [
      PipelineNode(
        id: 'paper',
        cell: (x: 0, y: 1),
        kind: ModuleKind.paper,
        width: 6,
        height: 4,
      ),
      PipelineNode(id: 'cut', cell: (x: 1, y: 1), kind: ModuleKind.cut),
      PipelineNode(id: 'craft', cell: (x: 2, y: 1), kind: ModuleKind.craft),
    ],
    links: [
      const PipelineLink('paper', Port.e, 'cut'),
      const PipelineLink('cut', Port.e, 'craft'),
      const PipelineLink('craft', Port.e, null),
    ],
  );
  d.node('paper')!.outputs['paper:paper'] = Port.e;
  var papers = evaluatePipeline(d).nodes['cut']!.pieces;
  void cut(String id, List<PipelinePaper> targets, Offset a, Offset b) {
    final c = PipelineCommand(
      id: id,
      kind: CommandKind.cut,
      targets: targets.map((p) => p.id).toList(),
      points: [a, b],
    );
    d.node('cut')!.commands.add(c);
    papers = applyCommand(papers, c, ModuleKind.cut);
  }

  cut('desktop', papers, const Offset(0, 1), const Offset(6, 1));
  cut(
    'left-leg',
    papers
        .where(
          (p) => paperRegions(p).any((r) => r.contains(const Offset(3, 2))),
        )
        .toList(),
    const Offset(1, 1),
    const Offset(1, 4),
  );
  cut(
    'right-leg',
    papers
        .where(
          (p) => paperRegions(p).any((r) => r.contains(const Offset(3, 2))),
        )
        .toList(),
    const Offset(5, 1),
    const Offset(5, 4),
  );
  for (final p in papers) {
    if (p.area > 10) continue;
    d.node('cut')!.outputs[p.id] = Port.e;
    d.node('craft')!.assembly.add(p.id);
  }
  return d;
}

PipelineDefinition foldExample() {
  final d = PipelineDefinition(
    name: 'Folded rug workshop',
    nodes: [
      PipelineNode(
        id: 'paper',
        cell: (x: 0, y: 0),
        kind: ModuleKind.paper,
        width: 6,
        height: 6,
      ),
      PipelineNode(id: 'fold', cell: (x: 1, y: 0), kind: ModuleKind.fold),
      PipelineNode(id: 'cut', cell: (x: 1, y: 1), kind: ModuleKind.cut),
      PipelineNode(
        id: 'craft',
        cell: (x: 2, y: 1),
        kind: ModuleKind.craft,
        blueprintId: 'rug',
      ),
    ],
    links: [
      const PipelineLink('paper', Port.e, 'fold'),
      const PipelineLink('fold', Port.s, 'cut'),
      const PipelineLink('cut', Port.e, 'craft'),
      const PipelineLink('craft', Port.e, null),
    ],
  );
  d.node('paper')!.outputs['paper:paper'] = Port.e;
  d
      .node('fold')!
      .commands
      .add(
        PipelineCommand(
          id: 'half',
          kind: CommandKind.fold,
          targets: ['paper:paper'],
          points: [const Offset(0, 3), const Offset(6, 3), const Offset(3, 5)],
        ),
      );
  d.node('fold')!.outputs['paper:paper'] = Port.s;
  d
      .node('cut')!
      .commands
      .add(
        PipelineCommand(
          id: 'band',
          kind: CommandKind.cut,
          targets: ['paper:paper'],
          points: [const Offset(1, 0), const Offset(1, 3)],
        ),
      );
  final pieces = evaluatePipeline(d).nodes['cut']!.pieces;
  for (final p in pieces) {
    d.node('cut')!.outputs[p.id] = Port.e;
    d.node('craft')!.assembly.add(p.id);
  }
  return d;
}

/// A reproducible guillotine-cut fixture for every catalog blueprint. Each part
/// is cut out of its own horizontal band, then manually recorded placement
/// commands assemble the pieces in the Craft module.
PipelineDefinition blueprintExample(PipelineBlueprint blueprint) {
  if (blueprint.id == 'desk') return deskExample();
  final d = PipelineDefinition(
    name: '${blueprint.name} workshop',
    nodes: [
      PipelineNode(
        id: 'paper',
        cell: (x: 0, y: 1),
        kind: ModuleKind.paper,
        width: 8,
        height: 24,
      ),
      PipelineNode(id: 'cut', cell: (x: 1, y: 1), kind: ModuleKind.cut),
      PipelineNode(
        id: 'craft',
        cell: (x: 2, y: 1),
        kind: ModuleKind.craft,
        blueprintId: blueprint.id,
      ),
    ],
    links: [
      const PipelineLink('paper', Port.e, 'cut'),
      const PipelineLink('cut', Port.e, 'craft'),
      const PipelineLink('craft', Port.e, null),
    ],
  );
  d.node('paper')!.outputs['paper:paper'] = Port.e;
  var papers = evaluatePipeline(d).nodes['cut']!.pieces;
  var step = 0;
  var y = 0.0;
  void cut(PipelinePaper target, Offset a, Offset b) {
    final command = PipelineCommand(
      id: 'cut-${step++}',
      kind: CommandKind.cut,
      targets: [target.id],
      points: [a, b],
    );
    d.node('cut')!.commands.add(command);
    papers = applyCommand(papers, command, ModuleKind.cut);
  }

  PipelinePaper under(Offset p) => papers.firstWhere(
    (piece) => paperRegions(piece).any((r) => r.contains(p)),
  );
  for (final part in blueprint.parts) {
    final xs = part.ring.map((p) => p.dx).toList()..sort();
    final ys = part.ring.map((p) => p.dy).toList()..sort();
    final width = xs.last - xs.first;
    final height = ys.last - ys.first;
    cut(
      under(Offset(0.1, y + 0.1)),
      Offset(0, y + height),
      Offset(8, y + height),
    );
    cut(
      under(Offset(0.1, y + 0.1)),
      Offset(width, y),
      Offset(width, y + height),
    );
    final shift = Offset(-xs.first, y - ys.first);
    final ring = part.ring.map((p) => p + shift).toList();
    final center = ring.reduce((a, b) => a + b) / ring.length.toDouble();
    if (ring.length == 3) {
      for (final (a, b) in ringEdges(ring)) {
        if ((a.dx - b.dx).abs() > 1e-6 && (a.dy - b.dy).abs() > 1e-6) {
          cut(under(center), a, b);
        }
      }
    }
    final piece = under(center);
    d.node('cut')!.outputs[piece.id] = Port.e;
    d.node('craft')!.assembly.add(piece.id);
    d
        .node('craft')!
        .commands
        .add(
          PipelineCommand(
            id: 'place-${step++}',
            kind: CommandKind.move,
            targets: [piece.id],
            points: [-shift],
          ),
        );
    y += height;
  }
  return d;
}
