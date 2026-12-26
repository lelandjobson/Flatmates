import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/blueprint_catalog.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/craft_icon.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import 'package:flatmates/room_builder/controller.dart';
import '../room_builder/view_test.dart' show app, screenshot;
import 'visual_test_helpers.dart';

void main() {
  setUpAll(loadCraftScreenshotFonts);
  Future<dynamic> open(WidgetTester tester, RoomBuilderController world) async {
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
    await tester.pumpAndSettle();
    final dynamic state = tester.state(find.byType(PaperCraftWorkspace));
    (state.camera as TransformationController).value = Matrix4.identity();
    state.gridSnap = false;
    state.vertexSnap = false;
    await tester.pump();
    return state;
  }

  test(
    'short and full names are shared by blueprints, nodes and inventory items',
    () {
      final definition = craftDefinitions['smallPanel']!;
      final item = CraftItem('smallPanel');
      final n = CraftNode(
        'n',
        CraftNodeKind.pattern,
        Offset.zero,
        definition: 'smallPanel',
      );
      expect(definition.fullName, 'Small panel');
      expect(definition.shortName, 'PNL-SM');
      expect(item.fullName, definition.fullName);
      expect(item.shortName, n.shortName);
      expect(CraftItem.fromJson(item.toJson()).shortName, 'PNL-SM');
      expect(CraftNode.fromJson(n.toJson()).fullName, 'Small panel');
      expect(
        matchingBlueprints(craftDefinitions.keys.toSet(), 'pnl-sm').first.id,
        'smallPanel',
      );
    },
  );

  test(
    'pattern collisions use their outlines, allow touching, and block punching',
    () {
      final e = PaperEconomy(), s = PaperEconomy().personal;
      final g = PaperCraftEngine(e, s);
      g.addSheet('white', Offset.zero);
      g.addPattern('carpetSmall', const Offset(5, 5));
      final first = s.nodes.last;
      g.addPattern('carpetSmall', const Offset(39, 5));
      final second = s.nodes.last;
      expect(g.placementIssue(first), 'Patterns cannot overlap');
      expect(g.placementIssue(second), 'Patterns cannot overlap');
      final work = e.work;
      expect(g.punch(first), isNotNull);
      expect(e.work, work);
      expect(s.nodes.first.cuts, isEmpty);
      second.at = const Offset(40, 5);
      expect(g.placementIssue(first), isNull);
      expect(g.placementIssue(second), isNull);
      second.at = const Offset(95, 95);
      expect(g.placementIssue(second), 'Place the pattern on one sheet');
    },
  );

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'blueprints drag, cancel and label their placement with $kind',
      (tester) async {
        tester.view.physicalSize = const Size(800, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = RoomBuilderController(paperGame: true);
        addTearDown(w.dispose);
        final state = await open(tester, w);
        await tester.tap(find.byTooltip('Blueprints'));
        await tester.pumpAndSettle();
        final canvas = find.byKey(state.canvasKey as GlobalKey);
        final target = tester.getTopLeft(canvas) + const Offset(220, 230);
        final tile = find.byKey(const Key('blueprint-leg'));
        final stock = w.paper!.personal.paper['white'];
        final start = tester.getCenter(tile);
        final drag = await tester.startGesture(start, kind: kind);
        await drag.moveTo(target);
        await tester.pump();
        expect(find.byKey(const Key('blueprint-preview')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('part-name-@preview'))).data,
          'LEG',
        );
        expect(w.paper!.personal.nodes, isEmpty);
        await drag.moveTo(start);
        await tester.pump();
        expect(find.byKey(const Key('blueprint-preview')), findsNothing);
        await drag.up();
        await tester.pumpAndSettle();
        expect(w.paper!.personal.nodes, isEmpty);
        final drop = await tester.startGesture(start, kind: kind);
        await drop.moveTo(target);
        await tester.pump();
        await drop.up();
        await tester.pumpAndSettle();
        final placed = w.paper!.personal.nodes.single;
        expect(placed.definition, 'leg');
        expect(
          (placed.bounds.center - const Offset(220, 230)).distance,
          lessThan(.01),
        );
        expect(w.paper!.personal.paper['white'], stock);
        expect(find.byKey(ValueKey('part-name-${placed.id}')), findsOneWidget);
        expect(find.byKey(const Key('blueprint-preview')), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'loose items store across the whole toolbar and restore on full inventory with $kind',
      (tester) async {
        tester.view.physicalSize = const Size(800, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = RoomBuilderController(paperGame: true);
        addTearDown(w.dispose);
        final item = CraftItem('leg');
        w.paper!.personal.nodes.add(
          CraftNode(
            'loose',
            CraftNodeKind.item,
            const Offset(220, 230),
            item: item,
          ),
        );
        final state = await open(tester, w);
        Future<void> drop() async {
          final drag = await tester.startGesture(
            tester.getCenter(find.byKey(const Key('craft-node-loose'))),
            kind: kind,
          );
          // Drop on Select, well away from the inventory button.
          await drag.moveTo(tester.getCenter(find.byTooltip('Select')));
          await tester.pump();
          await drag.up();
          await tester.pumpAndSettle();
        }

        await drop();
        expect(w.paper!.personal.node('loose'), isNull);
        expect(w.paper!.personal.inventory.count(item), 1);
        w.history(false);
        await tester.pumpAndSettle();
        expect(w.paper!.personal.node('loose')!.at, const Offset(220, 230));
        expect(w.paper!.personal.inventory.count(item), 0);
        w.editPaper((e) {
          e.personal.inventory.stacks.clear();
          expect(
            e.personal.inventory.add(
              CraftItem('chair'),
              e.personal.inventory.capacity * 100,
            ),
            true,
          );
          return null;
        });
        await tester.pumpAndSettle();
        await drop();
        expect(w.paper!.personal.node('loose')!.at, const Offset(220, 230));
        expect(w.paper!.personal.inventory.count(item), 0);
        expect(state.error, 'Inventory is full');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'moving patterns fades both colliding pieces and clears warnings after separation',
    (tester) async {
      tester.view.physicalSize = const Size(800, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final g = PaperCraftEngine(w.paper!, w.paper!.personal);
      g.addSheet('white', const Offset(180, 180));
      g.addPattern('carpetSmall', const Offset(185, 190));
      final first = w.paper!.personal.nodes.last.id;
      g.addPattern('carpetSmall', const Offset(230, 190));
      final second = w.paper!.personal.nodes.last.id;
      await open(tester, w);
      dynamic painter(String id) => tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byKey(ValueKey('craft-node-$id')),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter;
      expect(painter(first).invalidAmount, 0);
      final start = tester.getCenter(find.byKey(ValueKey('craft-node-$first')));
      final drag = await tester.startGesture(start);
      await drag.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(painter(first).valid, false);
      expect(painter(second).valid, false);
      expect(painter(first).invalidAmount, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(painter(first).invalidAmount, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(painter(second).invalidAmount, 1);
      await drag.moveTo(start);
      await tester.pump();
      expect(painter(first).valid, true);
      expect(painter(second).valid, true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(painter(first).invalidAmount, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(painter(second).invalidAmount, 0);
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'categories swipe or tap to center and catalog icons share folded geometry',
    (tester) async {
      tester.view.physicalSize = const Size(800, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final state = await open(tester, w);
      expect(find.byKey(const Key('craft-paper-tray-layer')), findsNothing);
      expect(
        tester
            .widget<InteractiveViewer>(find.byKey(state.canvasKey as GlobalKey))
            .maxScale,
        5,
      );
      await tester.tap(find.byTooltip('Blueprints'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('blueprint-leg')), findsOneWidget);
      await tester.tap(find.byTooltip('Furniture'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('blueprint-chair')), findsOneWidget);
      expect(find.byKey(const Key('blueprint-leg')), findsNothing);
      final pages = find.byKey(const Key('blueprint-categories'));
      await tester.drag(pages, Offset(-tester.getSize(pages).width / 3, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('blueprint-carpetSmall')), findsOneWidget);
      expect(find.byKey(const Key('blueprint-chair')), findsNothing);
      await screenshot(tester, 'craft-catalog-rugs');
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('capture'),
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Wrap(
                children: [
                  for (final d in craftDefinitions.values)
                    SizedBox(
                      width: 160,
                      height: 150,
                      child: Column(
                        children: [
                          Text('${d.fullName} · ${d.shortName}'),
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(
                                  child: CraftIcon(kind: d.id, blueprint: true),
                                ),
                                Expanded(child: CraftIcon(kind: d.id)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await screenshot(tester, 'craft-icon-catalog');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
