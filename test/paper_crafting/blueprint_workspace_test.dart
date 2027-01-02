import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/inventory.dart';
import 'package:flatmates/paper_crafting/blueprint_engine.dart';
import 'package:flatmates/paper_crafting/assembly_viewport.dart';
import 'package:flatmates/paper_crafting/blueprint_tile.dart';
import '../room_builder/view_test.dart' show app, screenshot;
import 'blueprints_test.dart' as fixtures;
import 'visual_test_helpers.dart';
import 'package:flatmates/rendering/gpu/gpu_scene_view.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

Future<dynamic> open(
  WidgetTester tester,
  RoomBuilderController world, {
  bool fitContents = true,
  Size size = const Size(1000, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app(world));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
  await tester.pumpAndSettle();
  final dynamic state = tester.state(find.byType(PaperCraftWorkspace));
  if (fitContents) {
    state.fit(state.viewport as Size);
    await tester.pumpAndSettle();
  }
  return state;
}

void main() {
  setUpAll(loadCraftScreenshotFonts);
  testWidgets('inventory is available only outside blueprint authoring', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    final economy = world.paper!;
    final blueprint = fixtures.save(economy, fixtures.desk(economy));
    final area = fixtures.productionArea(economy, 'desk');
    expect(economy.placeBlueprint(area, blueprint, Offset.zero), isNull);
    final stock = Map.of(economy.personal.paper);
    final state = await open(tester, world);
    final workspace = find.byType(PaperCraftWorkspace);
    final inventory = find.descendant(
      of: workspace,
      matching: find.byTooltip('Inventory'),
    );
    final grid = find.descendant(
      of: workspace,
      matching: find.byType(CraftInventoryGrid),
    );
    expect(inventory, findsNothing);
    expect(grid, findsNothing);
    expect(find.byTooltip('Paper'), findsOneWidget);

    state.selectArea(area.id);
    await tester.pumpAndSettle();
    expect(inventory, findsOneWidget);
    await tester.tap(inventory);
    await tester.pumpAndSettle();
    expect(grid, findsOneWidget);

    final placement = find.descendant(
      of: workspace,
      matching: find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onDoubleTap != null,
      ),
    );
    await tester.tap(placement);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(placement);
    await tester.pumpAndSettle();
    expect(inventory, findsNothing);
    expect(grid, findsNothing);
    expect(find.byTooltip('Paper'), findsOneWidget);

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(inventory, findsOneWidget);
    expect(grid, findsOneWidget);
    state.selectArea('personal');
    await tester.pumpAndSettle();
    expect(inventory, findsNothing);
    expect(grid, findsNothing);
    expect(economy.personal.paper, stock);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'paper samples commit only when dropped on the authoring canvas',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await open(tester, world);
      final stock = Map.of(world.paper!.personal.paper);
      final count = world.paper!.personal.nodes.length;
      await tester.tap(find.byTooltip('Paper'));
      await tester.pumpAndSettle();
      final sample = find.byWidgetPredicate(
        (w) => w is Draggable<PaperSampleDrag> && w.data?.color == 'sage',
      );
      final canceled = await tester.startGesture(tester.getCenter(sample));
      await canceled.moveTo(const Offset(5, 5));
      await tester.pump();
      await canceled.up();
      await tester.pumpAndSettle();
      expect(world.paper!.personal.nodes.length, count);
      final drag = await tester.startGesture(tester.getCenter(sample));
      await drag.moveTo(
        tester.getCenter(find.byKey(const ValueKey('craft-canvas-layer'))),
      );
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(world.paper!.personal.nodes.length, count + 1);
      expect(world.paper!.personal.nodes.last.color, 'sage');
      expect(world.paper!.personal.paper, stock);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('marquee saves a completed creation with its upstream recipe', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    final part = fixtures.component(
      world.paper!,
      'leg',
      'sage',
      const Offset(100, 100),
    );
    final state = await open(tester, world);
    await tester.tap(find.byTooltip('Marquee'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rectangle'));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byKey(ValueKey('craft-node-${part.id}')));
    final drag = await tester.startGesture(
      rect.topLeft - const Offset(4, 4),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(rect.bottomRight + const Offset(4, 4));
    await drag.up();
    await tester.pump();
    expect(state.multiSelection, contains(part.id));
    await tester.tap(find.byTooltip('Save blueprint'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'LEGS');
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    expect(
      world.paper!.blueprints.values.single.latest.outputs.single.kind,
      'leg',
    );
    expect(world.paper!.blueprints.values.single.latest.layout.nodes.length, 2);
    expect(find.byType(CraftingBlueprintTile), findsOneWidget);
    expect(tester.takeException(), isNull);
    await screenshot(tester, 'saved-crafting-blueprint');
  });
  testWidgets(
    'double tapping assembly opens isolated scene with component controls',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final assembly = fixtures.desk(world.paper!);
      await open(tester, world);
      final finder = find.byKey(ValueKey('craft-node-${assembly.id}'));
      final edge = tester.getRect(finder).centerLeft + const Offset(6, 0);
      await tester.tapAt(edge);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(edge);
      await tester.pumpAndSettle();
      expect(find.byType(AssemblyEditor), findsOneWidget);
      final view = find.descendant(
        of: find.byType(AssemblyEditor),
        matching: find.byType(GpuSceneView),
      );
      expect(tester.getSize(view).width, greaterThan(100));
      expect(tester.widget<GpuSceneView>(view).scene.meshes.length, 5);
      // Headless engines cannot render Flutter GPU; never substitute the
      // approximate Canvas painter. Native coverage verifies actual pixels.
      expect(find.byTooltip('Retry 3D renderer'), findsWidgets);

      expect(find.byTooltip('orbit'), findsOneWidget);
      expect(find.byTooltip('pan'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(AssemblyEditor), findsNothing);
    },
  );
  testWidgets(
    'assembly editor removes and swaps colored legs through spatial drag targets',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final assembly = fixtures.desk(world.paper!);
      final first = assembly.attachments['leg-0-0']!,
          second = assembly.attachments['leg-1-1']!;
      await open(tester, world);
      final card = find.byKey(ValueKey('craft-node-${assembly.id}'));
      final edge = tester.getRect(card).centerLeft + const Offset(6, 0);
      await tester.tapAt(edge);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(edge);
      await tester.pumpAndSettle();
      final viewport = find.descendant(
        of: find.byType(AssemblyEditor),
        matching: find.byType(AssemblyViewport),
      );
      Offset slotPosition(String id) {
        final state = tester.state<AssemblyViewportState>(viewport);
        final mesh = state.scene.meshes.firstWhere(
          (m) => m.id == 'assembly/$id',
        );
        final center =
            mesh.geometry.vertices.fold<Vector3>(
              Vector3.zero(),
              (a, b) => a + b,
            ) /
            mesh.geometry.vertices.length.toDouble();
        center.y =
            mesh.geometry.vertices
                .map((p) => p.y)
                .reduce((a, b) => a < b ? a : b) +
            .025;
        final projected = state.scene.camera!.projectToScreen(
          mesh.transformMatrix.transformed3(center),
          state.viewport,
        )!;
        return tester.getTopLeft(viewport) + projected;
      }

      await tester.tap(find.byTooltip('select'));
      await tester.pump();
      await tester.tapAt(slotPosition('leg-0-0'));
      await tester.pump();
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      await tester.tapAt(slotPosition('leg-1-1'));
      await tester.pump();
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      expect(world.paper!.personal.node(assembly.id)!.attachments.length, 3);
      expect(
        world.paper!.personal
            .node(assembly.id)!
            .attachments
            .containsKey('leg-1-1'),
        isFalse,
      );
      expect(
        world.paper!.personal
            .node(assembly.id)!
            .attachments
            .containsKey('leg-0-0'),
        isFalse,
      );
      Future<void> put(String component, String slot) async {
        final source = find.byWidgetPredicate(
          (w) => w is Draggable<String> && w.data == component,
        );
        final target = slotPosition(slot);
        final state = tester.state<AssemblyViewportState>(viewport);
        expect(state.nearestSlot(target, 'leg'), slot);
        final drag = await tester.startGesture(
          tester.getCenter(source),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(target);
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
      }

      await put(first, 'leg-1-1');
      await put(second, 'leg-0-0');
      expect(world.paper!.personal.node(assembly.id)!.item!.colors, [
        'gold',
        'rose',
        'blue',
        'sage',
        'white',
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pinch cancels below halfway and completes above halfway without consuming stock',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final engine = PaperCraftEngine(world.paper!, world.paper!.personal);
      engine.addSheet('blue', const Offset(100, 100));
      engine.addPattern('leg', const Offset(105, 105));
      engine.punch(world.paper!.personal.nodes.last);
      final id = world.paper!.personal.nodes.last.id;
      final state = await open(tester, world);
      await tester.tap(find.byKey(ValueKey('craft-node-$id')));
      await tester.pump();
      final center = tester.getCenter(find.byKey(ValueKey('craft-node-$id')));
      Future<void> pinch(double remaining) async {
        final a = await tester.startGesture(
          center - const Offset(0, 45),
          pointer: 10,
        );
        final b = await tester.startGesture(
          center + const Offset(0, 45),
          pointer: 11,
        );
        await tester.pump();
        await a.moveTo(center - Offset(0, 45 * remaining));
        await b.moveTo(center + Offset(0, 45 * remaining));
        await tester.pump();
        expect(state.pinchProgress, isNotNull);
        await a.up();
        await b.up();
        await tester.pumpAndSettle();
      }

      await pinch(.8);
      expect(world.paper!.personal.node(id)!.type, CraftNodeKind.cutout);
      await pinch(2 / 3);
      expect(world.paper!.personal.node(id)!.type, CraftNodeKind.cutout);
      await pinch(.5);
      expect(world.paper!.personal.node(id)!.type, CraftNodeKind.item);
      expect(world.paper!.work, 1200);
      expect(world.paper!.personal.paper['white'], 36);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'linked draft saves to the library without exposing other workspace objects',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final assembly = fixtures.desk(world.paper!);
      final id = fixtures.save(world.paper!, assembly);
      world.paper!.placeBlueprint(world.paper!.personal, id, Offset.zero);
      final state = await open(tester, world);
      expect(state.space, world.paper!.blueprintDrafts['personal']!.layout);
      await tester.tap(find.byTooltip('Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save').last);
      await tester.pumpAndSettle();
      expect(world.paper!.blueprints[id]!.latest.number, 2);
      expect(world.paper!.blueprintDrafts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
