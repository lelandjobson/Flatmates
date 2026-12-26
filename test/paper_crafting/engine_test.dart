import 'dart:convert';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/model.dart';

void main() {
  test(
    'routing consumes loose icons without leaving empty nodes or dangling arrows',
    () {
      final e = PaperEconomy(), s = CraftSpace('desk', 2);
      final g = PaperCraftEngine(e, s);
      g.addAssembly('chair', const Offset(150, 150));
      final assembly = s.nodes.single;
      final loose = CraftNode(
        s.nextId(),
        CraftNodeKind.item,
        const Offset(20, 20),
        item: CraftItem('leg'),
      );
      s.nodes.add(loose);
      g.produce(100);
      expect(loose.item, isNotNull);
      expect(s.nodes, contains(loose));
      expect(g.connect(loose.id, assembly.id), isNull);
      g.produce(100);
      expect(s.node(loose.id), isNull);
      expect(s.routes, isEmpty);
      expect(assembly.ingredients.single.kind, 'leg');
    },
  );
  test(
    'all authored nets fit a sheet, conserve the six box faces, and have five hinges',
    () {
      for (final d in craftDefinitions.values.where((d) => d.pattern)) {
        expect(d.outline.valid, true, reason: d.id);
        expect(d.outline.bounds.right, lessThanOrEqualTo(100));
        expect(d.outline.bounds.bottom, lessThanOrEqualTo(100));
        final (w, h, z) = d.dimensions!;
        expect(
          d.outline.area,
          closeTo(d.flat ? w * h : 2 * (w * h + w * z + h * z), 1e-5),
        );
        expect(d.hinges.length, d.flat ? 0 : 5);
      }
    },
  );
  test(
    'punching conserves material, saves work on existing edges and rejects holes',
    () {
      final e = PaperEconomy(), s = PaperEconomy().personal;
      final g = PaperCraftEngine(e, s);
      expect(g.addSheet('white', Offset.zero), isNull);
      expect(g.addPattern('carpetSmall', Offset.zero), isNull);
      final p = s.nodes.last;
      expect(g.cutCost(p), 60);
      final work = e.work;
      expect(g.punch(p), isNull);
      expect(e.work, work - 60);
      expect(s.nodes.first.cuts.single.area, 875);
      g.addPattern('carpetSmall', const Offset(35, 0));
      expect(g.cutCost(s.nodes.last), 60);
      expect(g.punch(s.nodes.last), isNull);
      g.addPattern('carpetSmall', const Offset(5, 5));
      expect(g.punch(s.nodes.last), isNotNull);
      expect(g.fold(p), isNull);
      expect(p.item!.kind, 'carpetSmall');
    },
  );
  test(
    'manual assembly consumes semantic colored ingredients and returns them on deletion',
    () {
      final e = PaperEconomy(),
          s = CraftSpace('personal', 3),
          g = PaperCraftEngine(PaperEconomy(), CraftSpace('unused', 1));
      final engine = PaperCraftEngine(e, s);
      expect(engine.addAssembly('chair', const Offset(200, 200)), isNull);
      final a = s.nodes.single;
      for (var i = 0; i < 4; i++)
        expect(engine.supply(a, CraftItem('leg', ['sage'])), isNull);
      engine.supply(a, CraftItem('smallPanel', ['rose']));
      expect(engine.remove(a), isNull);
      expect(s.nodes.length, 5);
      for (final n in s.nodes) {
        for (final other in s.nodes.where((o) => o != n))
          expect(n.bounds.overlaps(other.bounds), false);
      }
      s.nodes.clear();
      engine.addAssembly('chair', const Offset(200, 200));
      final chair = s.nodes.single;
      for (var i = 0; i < 4; i++)
        engine.supply(chair, CraftItem('leg', ['sage']));
      for (var i = 0; i < 2; i++)
        engine.supply(chair, CraftItem('smallPanel', ['rose']));
      expect(chair.type, CraftNodeKind.item);
      expect(chair.item!.colors, [
        'sage',
        'sage',
        'sage',
        'sage',
        'rose',
        'rose',
      ]);
      expect(e.work, 1140);
      expect(g.space.empty, true);
    },
  );
  test(
    'automation preserves partial sheets across save and discards scrap only after completion',
    () {
      var e = PaperEconomy();
      e.spaces['desk'] = CraftSpace('desk', 2)..paper['blue'] = 2;
      var s = e.spaces['desk']!, g = PaperCraftEngine(e, s);
      g.addSheet('blue', Offset.zero);
      g.addPattern('leg', const Offset(5, 5));
      final cost = g.cutCost(s.nodes.last);
      expect(g.produce(10), 10);
      expect(s.paper['blue'], 1);
      expect(s.nodes.first.active, true);
      e = PaperEconomy.fromJson(jsonDecode(jsonEncode(e.toJson())));
      s = e.spaces['desk']!;
      g = PaperCraftEngine(e, s);
      expect(g.produce(cost - 10), closeTo(cost - 10, 1e-6));
      expect(s.inventory.stacks.single.item.colors, ['blue']);
      expect(s.inventory.stacks.single.count, 1);
      expect(s.nodes.first.active, false);
      expect(s.paper['blue'], 1);
    },
  );
  test(
    'local routing bypasses inventory, supports nested recipes, and blocks incompatible edges',
    () {
      final e = PaperEconomy(), s = CraftSpace('desk', 2);
      final g = PaperCraftEngine(e, s);
      g.addAssembly('bedBase', Offset.zero);
      final base = s.nodes.last;
      g.addAssembly('bed', const Offset(150, 0));
      final bed = s.nodes.last;
      expect(g.connect(base.id, bed.id), isNull);
      expect(g.connect(bed.id, base.id), isNotNull);
      for (var i = 0; i < 4; i++) base.ingredients.add(CraftItem('leg'));
      base.ingredients.add(CraftItem('widePanel'));
      bed.ingredients.addAll([
        CraftItem('widePanel'),
        CraftItem('pillow'),
        CraftItem('pillow'),
      ]);
      expect(g.produce(90), 90);
      expect(s.inventory.stacks.single.item.kind, 'bed');
      expect(s.inventory.stacks.single.count, 1);
    },
  );
  test('full inventory holds output and does not consume another sheet', () {
    final e = PaperEconomy(), s = CraftSpace('desk', 1)..paper['white'] = 3;
    s.inventory.add(CraftItem('chair'), 300);
    final g = PaperCraftEngine(e, s);
    g.addSheet('white', Offset.zero);
    g.addPattern('leg', const Offset(5, 5));
    g.produce(2000);
    expect(s.paper['white'], 2);
    expect(s.nodes.last.item, isNotNull);
    g.produce(2000);
    expect(s.paper['white'], 2);
  });
  test(
    'inventory transfers respect color identities, capacity and stale quantities',
    () {
      final a = CraftInventory(16), b = CraftInventory(1);
      final white = CraftItem('leg'), rose = CraftItem('leg', ['rose']);
      a.add(white, 150);
      a.add(rose, 2);
      expect(a.transferTo(b, white, 101), 0);
      expect(a.transferTo(b, white, 100), 100);
      expect(a.transferTo(b, rose, 1), 0);
      expect(a.count(white), 50);
      expect(a.transferTo(b, white, 60), 0);
      expect(a.transferTo(a, white, 1), 0);
    },
  );
}
