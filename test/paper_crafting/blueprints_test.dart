import 'dart:convert';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/model.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/assembly_slots.dart';
import 'package:flatmates/paper_crafting/blueprint_engine.dart';
import 'package:flatmates/paper_crafting/fold_graph.dart';
import 'package:flatmates/paper_crafting/snapping.dart';

CraftNode component(PaperEconomy e, String kind, String color, Offset at) {
  final g = PaperCraftEngine(e, e.personal);
  expect(g.addSheet(color, at), isNull);
  expect(g.addPattern(kind, at), isNull);
  final part = e.personal.nodes.last;
  expect(g.punch(part), isNull);
  expect(g.fold(part), isNull);
  return part;
}

CraftNode desk(PaperEconomy e) {
  final g = PaperCraftEngine(e, e.personal);
  final parts = [
    component(e, 'leg', 'sage', Offset.zero),
    component(e, 'leg', 'rose', const Offset(100, 0)),
    component(e, 'leg', 'blue', const Offset(0, 100)),
    component(e, 'leg', 'gold', const Offset(100, 100)),
    component(e, 'widePanel', 'white', const Offset(200, 0)),
  ];
  g.addAssembly('desk', const Offset(220, 110));
  final assembly = e.personal.nodes.last;
  for (var i = 0; i < parts.length; i++) {
    expect(g.attach(assembly, parts[i], assemblySlots('desk')[i].id), isNull);
  }
  return assembly;
}

String save(PaperEconomy e, CraftNode output) {
  expect(e.saveBlueprint(e.personal, {output.id}, 'DESK'), isNull);
  return e.blueprints.keys.last;
}

CraftSpace productionArea(PaperEconomy e, String id) {
  final s = CraftSpace(id, 2);
  for (final c in paperColors.keys) {
    s.paper[c] = 10;
  }
  e.spaces[id] = s;
  return s;
}

void main() {
  test(
    'free authoring preserves full graph without material or inventory rewards',
    () {
      final e = PaperEconomy(),
          before = jsonEncode(PaperEconomy().personal.inventory.toJson());
      final paper = Map.of(e.personal.paper), work = e.work;
      final a = desk(e);
      expect(a.type, CraftNodeKind.assembly);
      expect(a.progress, 1);
      expect(a.attachments.length, 5);
      expect(e.personal.nodes.length, 11);
      expect(e.work, work);
      expect(e.personal.paper, paper);
      expect(jsonEncode(e.personal.inventory.toJson()), before);
      final id = save(e, a), revision = e.blueprints[id]!.latest;
      expect(revision.layout.nodes.length, 11);
      expect(revision.outputs.single.colors, [
        'sage',
        'rose',
        'blue',
        'gold',
        'white',
      ]);
      final copy = revision.layout;
      copy.nodes.clear();
      expect(revision.layout.nodes.length, 11);
    },
  );
  test(
    'colored legs can be removed, swapped, serialized and reproduced exactly',
    () {
      var e = PaperEconomy();
      final a = desk(e), g = PaperCraftEngine(e, e.personal);
      final left = a.attachments['leg-0-0']!, right = a.attachments['leg-1-1']!;
      expect(g.detach(a, 'leg-0-0'), isNull);
      expect(g.detach(a, 'leg-1-1'), isNull);
      expect(a.item, isNull);
      expect(e.personal.node(left)!.visible, isTrue);
      expect(g.attach(a, e.personal.node(left)!, 'leg-1-1'), isNull);
      expect(g.attach(a, e.personal.node(right)!, 'leg-0-0'), isNull);
      final id = save(e, a),
          expected = ['gold', 'rose', 'blue', 'sage', 'white'];
      expect(a.item!.colors, expected);
      e = PaperEconomy.fromJson(jsonDecode(jsonEncode(e.toJson())));
      final area = productionArea(e, 'desk');
      expect(e.placeBlueprint(area, id, Offset.zero), isNull);
      final program = BlueprintProgram(e.blueprints[id]!.latest.layout);
      expect(program.validate(), isNull);
      expect(
        program.operations.where((o) => o.kind.startsWith('fold')).length,
        25,
      );
      expect(
        program.operations
            .where((o) => o.kind.startsWith('attach'))
            .fold<double>(0, (n, o) => n + o.work),
        50,
      );
      final cost = program.operations.fold<double>(0, (n, o) => n + o.work);
      final engine = PaperCraftEngine(e, area);
      expect(engine.produce(cost), closeTo(cost, 1e-6));
      expect(area.inventory.stacks.single.item.colors, expected);
      expect(area.inventory.stacks.single.count, 1);
      expect(area.paper['sage'], 9);
      expect(area.blueprints.single.active, isFalse);
      expect(assemblyPartColor('desk', 'leg-0-0', expected), 'gold');
    },
  );
  test(
    'partial production survives save and full inventory blocks the next batch',
    () {
      var e = PaperEconomy();
      final id = save(e, desk(e));
      var area = productionArea(e, 'desk');
      e.placeBlueprint(area, id, Offset.zero);
      expect(PaperCraftEngine(e, area).produce(7), 7);
      e = PaperEconomy.fromJson(jsonDecode(jsonEncode(e.toJson())));
      area = e.spaces['desk']!;
      expect(area.blueprints.single.progress, 7);
      area.inventory.add(CraftItem('chair'), 600);
      PaperCraftEngine(e, area).produce(10000);
      expect(area.blueprints.single.issue, 'Output blocked');
      expect(area.paper['sage'], 9);
      PaperCraftEngine(e, area).produce(10000);
      expect(area.paper['sage'], 9);
      area.inventory.take(CraftItem('chair'), 100);
      PaperCraftEngine(e, area).produce(.01);
      expect(area.inventory.stacks.any((s) => s.item.kind == 'desk'), isTrue);
    },
  );
  test('shared revisions pin active batches and pause enlarged placements', () {
    final e = PaperEconomy(), a = desk(e);
    final id = save(e, a);
    final area = productionArea(e, 'desk');
    e.placeBlueprint(area, id, Offset.zero);
    final engine = PaperCraftEngine(e, area);
    engine.produce(5);
    final old = e.blueprints[id]!.latest;
    e.personal.nodes.firstWhere((n) => n.type == CraftNodeKind.assembly).at =
        const Offset(500, 110);
    expect(e.saveBlueprint(e.personal, {a.id}, 'BIG', updating: id), isNull);
    engine.produce(10000);
    expect(area.inventory.stacks.single.count, 1);
    expect(area.blueprints.single.revision, old.number);
    expect(
      area.blueprints.single.issue,
      'Move the blueprint inside the work area',
    );
    expect(area.blueprints.single.active, isFalse);
  });
  test(
    'migration wraps legacy production and credits personal stock only once',
    () {
      final old = PaperEconomy();
      final manual = component(old, 'leg', 'sage', Offset.zero);
      final area = productionArea(old, 'legacy');
      final engine = PaperCraftEngine(old, area);
      engine.addSheet('blue', Offset.zero);
      engine.addPattern('leg', const Offset(5, 5));
      engine.produce(7);
      final json = old.toJson()..remove('blueprintVersion');
      final migrated = PaperEconomy.fromJson(json);
      expect(migrated.personal.inventory.count(manual.item!), 1);
      expect(migrated.spaces['legacy']!.nodes, isEmpty);
      expect(
        migrated
            .spaces['legacy']!
            .blueprints
            .single
            .legacy!
            .nodes
            .last
            .progress,
        7,
      );
      final again = PaperEconomy.fromJson(
        jsonDecode(jsonEncode(migrated.toJson())),
      );
      expect(again.personal.inventory.count(manual.item!), 1);
      final runtime = again.spaces['legacy']!;
      final paid = runtime.paper['blue'];
      PaperCraftEngine(again, runtime).produce(1);
      expect(runtime.paper['blue'], paid);
      expect(runtime.blueprints.single.legacy!.nodes.last.progress, 8);
    },
  );
  test(
    'shared revision adopts immediately while idle and layouts compose with fresh identities',
    () {
      final e = PaperEconomy();
      final part = component(e, 'leg', 'rose', Offset.zero), id = save(e, part);
      final area = productionArea(e, 'desk');
      expect(e.placeBlueprint(area, id, Offset.zero), isNull);
      expect(
        e.saveBlueprint(e.personal, {part.id}, 'NEW', updating: id),
        isNull,
      );
      expect(area.blueprints.single.revision, 2);
      expect(e.placeBlueprint(e.personal, id, Offset.zero), isNull);
      expect(e.placeBlueprint(e.personal, id, const Offset(110, 0)), isNull);
      final draft = e.blueprintDrafts['personal']!.layout;
      expect(draft.nodes.map((n) => n.id).toSet().length, 4);
      expect(
        e.saveBlueprint(draft, draft.nodes.map((n) => n.id).toSet(), 'PAIR'),
        isNull,
      );
      expect(e.blueprints.values.last.latest.outputs.length, 2);
      final before = BlueprintProgram(e.blueprints.values.last.latest.layout);
      expect(before.validate(), isNull);
      final engine = PaperCraftEngine(e, draft);
      expect(
        moveAuthoringNodes(
          engine,
          draft.nodes.map((n) => n.id).toSet(),
          const Offset(20, 30),
        ),
        isNull,
      );
      final after = BlueprintProgram(draft);
      expect(after.validate(), isNull);
      expect(
        after.operations.map((o) => o.work),
        before.operations.map((o) => o.work),
      );
    },
  );
  test(
    'multiple placements share one allowance and incomplete drafts cannot publish',
    () {
      final e = PaperEconomy();
      final part = component(e, 'leg', 'blue', Offset.zero), id = save(e, part);
      final area = productionArea(e, 'desk');
      e.placeBlueprint(area, id, Offset.zero);
      e.placeBlueprint(area, id, const Offset(110, 0));
      expect(PaperCraftEngine(e, area).produce(20), 20);
      expect(area.blueprints.map((b) => b.progress), [10, 10]);
      expect(area.paper['blue'], 8);
      e.personal.nodes.last.item = null;
      expect(e.saveBlueprint(e.personal, {part.id}, 'BAD'), isNotNull);
      expect(e.blueprints.length, 1);
    },
  );
  test(
    'fold graph scrubs leaves first and uses the forgiving pinch distances',
    () {
      final graph = FoldGraph(craftDefinitions['leg']!);
      expect(graph.order.first.face, 5);
      expect(
        graph.order.indexWhere((h) => h.face == 5),
        lessThan(graph.order.indexWhere((h) => h.face == 4)),
      );
      expect(FoldGraph.pinchProgress(120, 80), closeTo(.5, 1e-9));
      expect(FoldGraph.pinchProgress(120, 40), 1);
      expect(FoldGraph.pinchProgress(120, 150), 0);
      final poses = graph.pose(.1);
      expect(poses[4]!.isIdentity(), isTrue);
      expect(poses[5]!.isIdentity(), isFalse);
    },
  );
  test(
    'two independent edge contacts solve the corner between separate parts',
    () {
      final n = CraftNode(
        'moving',
        CraftNodeKind.pattern,
        const Offset(103, 102),
        definition: 'carpetSmall',
      );
      final left = CraftNode(
        'left',
        CraftNodeKind.pattern,
        const Offset(65, 90),
        definition: 'carpetSmall',
      );
      final upper = CraftNode(
        'upper',
        CraftNodeKind.pattern,
        const Offset(90, 75),
        definition: 'carpetSmall',
      );
      final snap = snapCraftNode(
        n,
        n.at,
        [left, upper],
        grid: false,
        valid: (at) {
          final c = CraftNode(
            'moving',
            CraftNodeKind.pattern,
            at,
            definition: 'carpetSmall',
          );
          return !c.region.overlaps(left.region) &&
              !c.region.overlaps(upper.region);
        },
      );
      expect(snap.at, const Offset(100, 100));
      expect(snap.contacts.length, 2);
      expect(
        selectionIntersects([
          const Offset(0, 0),
          const Offset(10, 0),
          const Offset(10, 10),
          const Offset(0, 10),
        ], const Rect.fromLTWH(9, 9, 3, 3)),
        isTrue,
      );
    },
  );
}
