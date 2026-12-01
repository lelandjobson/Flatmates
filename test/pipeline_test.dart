import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flatmates/papercut/paper.dart';
import 'package:flatmates/pipeline/blueprints.dart';
import 'package:flatmates/pipeline/connections.dart';
import 'package:flatmates/pipeline/engine.dart';
import 'package:flatmates/pipeline/examples.dart';
import 'package:flatmates/pipeline/geometry.dart';
import 'package:flatmates/pipeline/model.dart';
import 'package:flatmates/pipeline/store.dart';
import 'package:flatmates/pipeline/timing.dart';
import 'package:flutter_test/flutter_test.dart';

PipelinePaper paper(
  String id,
  List<Offset> ring, {
  List<List<Offset>> holes = const [],
}) => PipelinePaper(
  id: id,
  sheet: PapercutSheet(
    pieces: [
      PapercutPiece(
        id: id,
        color: const Color(0xfffff3b0),
        vertices: ring,
        holes: holes,
      ),
    ],
  ),
);

void main() {
  test(
    'corner cycle skips impossible axes and preserves other output assignments',
    () {
      final a = PipelineNode(
        id: 'a',
        cell: (x: 0, y: 0),
        kind: ModuleKind.paper,
      );
      final b = PipelineNode(
        id: 'b',
        cell: (x: 1, y: 1),
        kind: ModuleKind.paper,
      );
      final c = PipelineNode(
        id: 'c',
        cell: (x: 1, y: 0),
        kind: ModuleKind.paper,
      );
      final d = PipelineNode(id: 'd', cell: (x: 0, y: 1), kind: ModuleKind.cut);
      var definition = PipelineDefinition(nodes: [a, b, c, d]);
      definition = connectPipeline(
        definition,
        const PipelineLink('a', Port.s, 'd'),
      );
      final pairs = [(a.cell, b.cell), (c.cell, d.cell)];
      definition = cyclePipelineConnections(definition, pairs);
      expect(definition.links.map((l) => l.from), unorderedEquals(['a', 'c']));
      expect(definition.node('a')!.outputs, {'a:paper': Port.s});
      expect(definition.node('c')!.outputs, {'c:paper': Port.sw});
      definition = cyclePipelineConnections(definition, pairs);
      expect(definition.links.single.from, 'a');
      expect(definition.node('a')!.outputs, {'a:paper': Port.s});
      expect(definition.node('c')!.outputs, isEmpty);
    },
  );

  test(
    'corner cycle preserves an existing reverse direction and rejects cycles',
    () {
      var d = PipelineDefinition(
        nodes: [
          PipelineNode(id: 'a', cell: (x: 0, y: 0), kind: ModuleKind.cut),
          PipelineNode(id: 'b', cell: (x: 1, y: 1), kind: ModuleKind.fold),
          PipelineNode(id: 'c', cell: (x: 1, y: 0), kind: ModuleKind.cut),
          PipelineNode(id: 'd', cell: (x: 0, y: 1), kind: ModuleKind.fold),
        ],
        links: [
          const PipelineLink('b', Port.n, 'c'),
          const PipelineLink('d', Port.n, 'a'),
          const PipelineLink('c', Port.sw, 'd'),
        ],
      );
      final pairs = [
        (d.node('a')!.cell, d.node('b')!.cell),
        (d.node('c')!.cell, d.node('d')!.cell),
      ];
      d = cyclePipelineConnections(d, pairs);
      // A → B would close a loop. The opposite direction is valid.
      expect(validateGraph(d), isEmpty);
      expect(d.links.any((l) => l.from == 'b' && l.to == 'a'), isTrue);
      expect(d.links.any((l) => l.from == 'c' && l.to == 'd'), isTrue);
      expect(d.links.length, 4);
    },
  );

  test(
    'new connections assign leftovers without stealing routed or assembled paper',
    () {
      final d = deskExample();
      d.nodes.add(
        PipelineNode(id: 'extra', cell: (x: 1, y: 2), kind: ModuleKind.fold),
      );
      final existing = Map.of(d.node('cut')!.outputs);
      final connected = connectPipeline(
        d,
        const PipelineLink('cut', Port.s, 'extra'),
      );
      expect(connected.node('cut')!.outputs.length, 4);
      for (final entry in existing.entries) {
        expect(connected.node('cut')!.outputs[entry.key], entry.value);
      }
      expect(
        connected.node('cut')!.outputs.values.where((p) => p == Port.s).length,
        1,
      );
      final craftOut = connectPipeline(
        d,
        const PipelineLink('craft', Port.s, null, pending: true),
      );
      expect(craftOut.node('craft')!.assembly, d.node('craft')!.assembly);
      expect(craftOut.node('craft')!.outputs, isEmpty);
    },
  );
  test(
    'naked connections preserve assignments, serialize and block settlement',
    () {
      final d = PipelineDefinition(
        nodes: [
          PipelineNode(id: 'paper', cell: (x: 0, y: 0), kind: ModuleKind.paper),
        ],
      );
      final connected = connectPipeline(
        d,
        const PipelineLink('paper', Port.e, null, pending: true),
      );
      expect(validateGraph(connected), isEmpty);
      expect(connected.node('paper')!.outputs, {'paper:paper': Port.e});
      final restored = connected.clone();
      expect(restored.links.single.pending, isTrue);
      final result = evaluatePipeline(restored);
      expect(result.valid, isFalse);
      expect(
        result.nodes['paper']!.errors.single,
        contains('Naked E connection'),
      );
      expect(result.refund, 0);
      expect(
        () => PipelineAccount().settle('naked', result, restored.revision),
        throwsFormatException,
      );
      restored.nodes.add(
        PipelineNode(id: 'fold', cell: (x: 1, y: 0), kind: ModuleKind.fold),
      );
      final resolved = resolvePendingConnections(restored);
      expect(resolved.links.single.pending, isFalse);
      expect(resolved.links.single.to, 'fold');
      expect(evaluatePipeline(resolved).valid, isTrue);
      expect(resolved.node('paper')!.outputs, {'paper:paper': Port.e});
      expect(
        disconnectPipeline(
          connected,
          connected.links.single,
        ).node('paper')!.outputs,
        isEmpty,
      );
    },
  );
  test('incompatible new neighbor leaves an open connection blocked', () {
    final d = PipelineDefinition(
      nodes: [
        PipelineNode(id: 'a', cell: (x: 0, y: 0), kind: ModuleKind.paper),
      ],
      links: [const PipelineLink('a', Port.e, null, pending: true)],
    );
    d.nodes.add(
      PipelineNode(id: 'b', cell: (x: 1, y: 0), kind: ModuleKind.paper),
    );
    final unresolved = resolvePendingConnections(d);
    expect(unresolved.links.single.pending, isTrue);
    expect(evaluatePipeline(unresolved).valid, isFalse);
    expect(
      connectionChoices(
        unresolved,
        unresolved.node('a')!,
        Port.e,
      ).single.disconnect,
      isTrue,
    );
  });
  test('three cuts cost three turns; source and craft add a turn each', () {
    final d = deskExample();
    var result = evaluatePipeline(d);
    expect(result.timing.nodes['paper']!.duration, 1);
    expect(result.timing.nodes['cut']!.duration, 3);
    expect(result.timing.nodes['cut']!.start, 1);
    expect(result.timing.nodes['craft']!.start, 4);
    expect(result.timing.parallelTurns, 5);
    expect(result.timing.workTurns, 5);
    final target = d.node('craft')!.assembly.first;
    d
        .node('craft')!
        .commands
        .add(
          PipelineCommand(
            id: 'placement',
            kind: CommandKind.move,
            targets: [target],
            points: [Offset.zero],
          ),
        );
    result = evaluatePipeline(d);
    expect(result.timing.parallelTurns, 6);
    d.node('craft')!.commands.addAll([
      PipelineCommand(
        id: 'another-placement',
        kind: CommandKind.move,
        targets: [target],
        points: [const Offset(1, 0)],
      ),
      PipelineCommand(
        id: 'return-placement',
        kind: CommandKind.move,
        targets: [target],
        points: [const Offset(-1, 0)],
      ),
      PipelineCommand(
        id: 'rotate',
        kind: CommandKind.rotate,
        targets: [target],
        points: [Offset.zero],
        angle: math.pi / 2,
      ),
      PipelineCommand(
        id: 'rotate-back',
        kind: CommandKind.rotate,
        targets: [target],
        points: [Offset.zero],
        angle: -math.pi / 2,
      ),
    ]);
    final saved = d.clone();
    expect(evaluatePipeline(saved).valid, isTrue);
    expect(evaluatePipeline(saved).timing.parallelTurns, 6);
    expect(const PipelineTimingPolicy().setupTurns(saved.node('craft')!), 1);
    saved
        .node('craft')!
        .commands
        .removeWhere((c) => c.kind == CommandKind.move);
    expect(evaluatePipeline(saved).timing.parallelTurns, 6);
    saved.node('craft')!.commands.clear();
    expect(evaluatePipeline(saved).timing.parallelTurns, 5);
  });
  test('parallel timing uses the slowest incoming branch at a merge', () {
    final d = PipelineDefinition(
      nodes: [
        PipelineNode(id: 'source', cell: (x: 0, y: 0), kind: ModuleKind.paper),
        PipelineNode(
          id: 'slow',
          cell: (x: 1, y: 0),
          kind: ModuleKind.cut,
          commands: [
            for (var i = 0; i < 3; i++)
              PipelineCommand(
                id: '$i',
                kind: CommandKind.cut,
                targets: ['paper'],
              ),
          ],
        ),
        PipelineNode(
          id: 'fast',
          cell: (x: 0, y: 1),
          kind: ModuleKind.fold,
          commands: [
            PipelineCommand(
              id: 'fold',
              kind: CommandKind.fold,
              targets: ['paper'],
            ),
            PipelineCommand(
              id: 'unfold',
              kind: CommandKind.unfold,
              targets: ['paper'],
            ),
          ],
        ),
        PipelineNode(id: 'craft', cell: (x: 1, y: 1), kind: ModuleKind.craft),
      ],
      links: [
        const PipelineLink('source', Port.e, 'slow'),
        const PipelineLink('source', Port.s, 'fast'),
        const PipelineLink('slow', Port.s, 'craft'),
        const PipelineLink('fast', Port.e, 'craft'),
      ],
    );
    final timing = schedulePipeline(d, ['source', 'slow', 'fast', 'craft']);
    expect(timing.parallelTurns, 5);
    expect(timing.workTurns, 7);
    expect(timing.nodes['craft']!.start, 4);
    d.node('slow')!.commands.removeLast();
    expect(
      schedulePipeline(d, ['source', 'slow', 'fast', 'craft']).parallelTurns,
      4,
    );
  });
  test('sub-unit pieces survive and connected partial cuts complete', () {
    var pieces = [paper('sheet', rectangle(0, 0, 2, 2))];
    pieces = applyCommand(
      pieces,
      PipelineCommand(
        id: 'tiny',
        kind: CommandKind.cut,
        targets: ['sheet'],
        points: [const Offset(0.05, 0), const Offset(0.05, 2)],
      ),
      ModuleKind.cut,
    );
    expect(pieces.length, 2);
    expect(pieces.map((p) => p.area).reduce(math.min), closeTo(0.1, 1e-7));
    expect(pieces.fold<double>(0, (s, p) => s + p.area), closeTo(4, 1e-7));
    pieces = [paper('sheet', rectangle(0, 0, 4, 4))];
    pieces = applyCommand(
      pieces,
      PipelineCommand(
        id: 'start',
        kind: CommandKind.cut,
        targets: ['sheet'],
        points: [const Offset(0, 2), const Offset(2, 2)],
      ),
      ModuleKind.cut,
    );
    expect(pieces.length, 1);
    pieces = applyCommand(
      pieces,
      PipelineCommand(
        id: 'finish',
        kind: CommandKind.cut,
        targets: ['sheet'],
        points: [const Offset(2, 2), const Offset(2, 4)],
      ),
      ModuleKind.cut,
    );
    expect(pieces.length, 2);
    expect(pieces.fold<double>(0, (s, p) => s + p.area), closeTo(16, 1e-7));
  });
  test('a source can branch distinct pieces and a node merges all inputs', () {
    final d = PipelineDefinition(
      nodes: [
        PipelineNode(
          id: 'a',
          cell: (x: 0, y: 0),
          kind: ModuleKind.paper,
          width: 1,
          height: 3,
        ),
        PipelineNode(
          id: 'b',
          cell: (x: 0, y: 2),
          kind: ModuleKind.paper,
          width: 1,
          height: 5,
        ),
        PipelineNode(id: 'merge', cell: (x: 1, y: 1), kind: ModuleKind.cut),
        PipelineNode(id: 'upper', cell: (x: 2, y: 0), kind: ModuleKind.fold),
        PipelineNode(id: 'lower', cell: (x: 2, y: 2), kind: ModuleKind.fold),
      ],
      links: [
        const PipelineLink('a', Port.se, 'merge'),
        const PipelineLink('b', Port.ne, 'merge'),
        const PipelineLink('merge', Port.ne, 'upper'),
        const PipelineLink('merge', Port.se, 'lower'),
      ],
    );
    d.node('a')!.outputs['a:paper'] = Port.se;
    d.node('b')!.outputs['b:paper'] = Port.ne;
    d.node('merge')!.outputs.addAll({'a:paper': Port.ne, 'b:paper': Port.se});
    final result = evaluatePipeline(d);
    expect(result.messages, isEmpty);
    expect(result.nodes['merge']!.inputs.length, 2);
    expect(result.nodes['upper']!.inputs.single.id, 'a:paper');
    expect(result.nodes['lower']!.inputs.single.id, 'b:paper');
    // Refunds round down per physical piece, not after summing area.
    expect(result.refund, 3);
    expect(result.cost, 8);
    expect(result.nodes['merge']!.recycled, isEmpty);
  });
  test('desk replay produces a standard craft, with paid paper and scrap', () {
    final d = deskExample();
    final result = evaluatePipeline(d);
    expect(result.messages, isEmpty);
    expect(result.products.single.standard, isTrue);
    expect(result.cost, 24);
    expect(result.refund, 6);
    final account = PipelineAccount();
    account.settle('one', result, d.revision);
    account.settle('two', evaluatePipeline(d), d.revision);
    expect(account.money, 964);
    expect(account.inventory.values.single.quantity, 2);
    expect(
      () => account.settle('two', result, d.revision),
      throwsFormatException,
    );
  });
  for (final blueprint in pipelineBlueprints) {
    test('${blueprint.name} production fixture fits inside nine modules', () {
      final d = blueprintExample(blueprint);
      final result = evaluatePipeline(d);
      expect(result.messages, isEmpty);
      expect(d.nodes.length, lessThanOrEqualTo(9));
      expect(result.products.single.blueprintId, blueprint.id);
      expect(result.products.single.standard, isTrue);
      final sources = result.cost.toDouble();
      final consumed = result.nodes['craft']!.pieces
          .where((p) => d.node('craft')!.assembly.contains(p.id))
          .fold<double>(0, (s, p) => s + p.area);
      final discarded = result.nodes.values
          .expand((n) => n.recycled)
          .fold<double>(0, (s, p) => s + p.area);
      expect(consumed + discarded, closeTo(sources, 1e-6));
    });
  }
  test(
    'fold-cut fixture retains layers and accepts only designated overlap',
    () {
      final d = foldExample();
      final result = evaluatePipeline(d);
      expect(result.messages, isEmpty);
      expect(result.products.single.standard, isFalse);
      expect(result.nodes['cut']!.pieces.length, 2);
      expect(
        result.nodes['cut']!.pieces.fold<double>(0, (s, p) => s + p.area),
        closeTo(36, 1e-6),
      );
      final strict = PipelineBlueprint(
        'strict',
        'Strict',
        blueprintById('rug')!.parts,
      );
      expect(matchCraft(strict, result.nodes['craft']!.pieces).valid, isFalse);
    },
  );
  test('holes, exact coverage and explicit layer limits', () {
    final target = PipelineBlueprint('frame', 'Frame', [
      PaperRegion(rectangle(0, 0, 4, 4), [rectangle(1, 1, 2, 2)]),
    ]);
    final valid = paper(
      'frame',
      rectangle(0, 0, 4, 4),
      holes: [rectangle(1, 1, 2, 2)],
    );
    expect(matchCraft(target, [valid]).valid, isTrue);
    expect(
      matchCraft(target, [paper('solid', rectangle(0, 0, 4, 4))]).valid,
      isFalse,
    );
    expect(matchCraft(target, [valid, valid]).valid, isFalse);
    final alternative = [
      paper('top', rectangle(0, 0, 4, 1)),
      paper('bottom', rectangle(0, 3, 4, 1)),
      paper('left', rectangle(0, 1, 1, 2)),
      paper('right', rectangle(3, 1, 1, 2)),
    ];
    final variation = matchCraft(target, alternative);
    expect(variation.valid, isTrue);
    expect(variation.standard, isFalse);
  });
  test('rigid transforms retain folded material through cut and unfold', () {
    var pieces = [paper('sheet', rectangle(0, 0, 4, 4))];
    pieces = applyCommand(
      pieces,
      PipelineCommand(
        id: 'fold',
        kind: CommandKind.fold,
        targets: ['sheet'],
        points: [const Offset(2, 0), const Offset(2, 4), const Offset(3, 2)],
      ),
      ModuleKind.fold,
    );
    pieces = applyCommand(
      pieces,
      PipelineCommand(
        id: 'turn',
        kind: CommandKind.rotate,
        targets: ['sheet'],
        points: [Offset.zero],
        angle: math.pi / 2,
      ),
      ModuleKind.fold,
    );
    pieces = applyCommand(
      pieces,
      PipelineCommand(
        id: 'move',
        kind: CommandKind.move,
        targets: ['sheet'],
        points: [const Offset(4, 0)],
      ),
      ModuleKind.fold,
    );
    pieces = applyCommand(
      pieces,
      PipelineCommand(
        id: 'cut',
        kind: CommandKind.cut,
        targets: ['sheet'],
        points: [const Offset(2, 0), const Offset(2, 2)],
      ),
      ModuleKind.cut,
    );
    expect(pieces.length, 2);
    expect(pieces.fold<double>(0, (s, p) => s + p.area), closeTo(16, 1e-6));
    for (final p in pieces) {
      final unfolded = applyCommand(
        [p],
        PipelineCommand(
          id: 'open',
          kind: CommandKind.unfold,
          targets: [p.id],
          points: [p.world(const Offset(2, 2))],
        ),
        ModuleKind.fold,
      );
      expect(unfolded.single.area, closeTo(p.area, 1e-6));
    }
  });
  test('all adjacent directions and irregular board border', () {
    for (final port in Port.values) {
      final d = PipelineDefinition(
        nodes: [
          PipelineNode(id: 'a', cell: (x: 1, y: 1), kind: ModuleKind.cut),
          PipelineNode(
            id: 'b',
            cell: neighbor((x: 1, y: 1), port),
            kind: ModuleKind.fold,
          ),
        ],
        links: [PipelineLink('a', port, 'b')],
      );
      expect(validateGraph(d), isEmpty);
    }
    final d = PipelineDefinition(
      cells: {(x: 0, y: 0), (x: 1, y: 0)},
      nodes: [
        PipelineNode(id: 'a', cell: (x: 0, y: 0), kind: ModuleKind.craft),
      ],
      links: [const PipelineLink('a', Port.s, null)],
    );
    expect(validateGraph(d), isEmpty);
  });
  test('cycles, occupied ports and missing exports fail', () {
    final d = deskExample();
    d.links.add(const PipelineLink('craft', Port.w, 'cut'));
    expect(validateGraph(d).any((e) => e.contains('loop')), isTrue);
    expect(validateGraph(d).any((e) => e.contains('more than one')), isTrue);
    final noExport = deskExample()..links.removeLast();
    expect(evaluatePipeline(noExport).valid, isFalse);
  });
  test(
    'changed topology invalidates routing without replacing selected pieces',
    () {
      final d = deskExample();
      d.node('cut')!.commands.removeAt(0);
      final result = evaluatePipeline(d);
      expect(result.valid, isFalse);
      expect(
        result.nodes['cut']!.errors.any((e) => e.contains('upstream')),
        isTrue,
      );
      expect(result.nodes['craft']!.errors, isNotEmpty);
    },
  );
  test('settlement is atomic for invalid, stale and unaffordable batches', () {
    final d = deskExample();
    final r = evaluatePipeline(d);
    final a = PipelineAccount(money: 23);
    expect(() => a.settle('a', r, d.revision), throwsFormatException);
    expect(a.money, 23);
    expect(a.inventory, isEmpty);
    a.money = 1000;
    d.name = 'changed';
    expect(() => a.settle('b', r, d.revision), throwsFormatException);
    expect(a.money, 1000);
    d.links.removeLast();
    expect(
      () => a.settle('c', evaluatePipeline(d), d.revision),
      throwsFormatException,
    );
    expect(a.inventory, isEmpty);
  });
  test(
    'save/load keeps setup and account independent and preserves bad files',
    () async {
      final dir = await Directory.systemTemp.createTemp('pipeline-test-');
      addTearDown(() => dir.delete(recursive: true));
      final store = PipelineStore(dir);
      final d = deskExample();
      final a = PipelineAccount()
        ..settle('one', evaluatePipeline(d), d.revision);
      await store.save(d);
      await store.saveAccount(a);
      await store.saveDraft(d);
      final entry = (await store.list()).single;
      final loaded = await store.load(entry.path);
      expect(loaded.revision, d.revision);
      expect(evaluatePipeline(loaded).valid, isTrue);
      expect((await store.loadAccount()).money, 982);
      expect((await store.loadDraft())!.revision, d.revision);
      await File(entry.path).writeAsString('{broken');
      await expectLater(store.load(entry.path), throwsFormatException);
      expect(await File(entry.path).readAsString(), '{broken');
      expect((await store.loadAccount()).inventory.values.single.quantity, 1);
    },
  );
}
