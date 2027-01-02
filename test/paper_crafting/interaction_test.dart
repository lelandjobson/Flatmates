import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import 'package:flatmates/paper_crafting/paper_drag_preview.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/blueprint_catalog.dart';
import 'package:flatmates/paper_crafting/blueprint_tile.dart';
import 'package:flatmates/paper_crafting/inventory.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart' show RoomItem;
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/ui/rotation_gizmo.dart';
import 'package:flatmates/protoplane/geometry.dart' show Region;
import '../room_builder/view_test.dart' show app, screenshot;
import 'visual_test_helpers.dart';

Future<void> rotateGizmo(WidgetTester tester, {double target = 90}) async {
  final finder = find.byType(RotationGizmo);
  final gizmo = tester.widget<RotationGizmo>(finder);
  final center = tester.getTopLeft(finder) + gizmo.center;
  Offset at(double degrees) =>
      center +
      Offset(
            math.cos(degrees * math.pi / 180),
            math.sin(degrees * math.pi / 180),
          ) *
          gizmo.ringRadius;
  final drag = await tester.startGesture(at(gizmo.rotationDeg));
  await drag.moveTo(at(target - 10));
  await tester.pump();
  await drag.moveTo(at(target));
  await tester.pump();
  await drag.up();
  await tester.pumpAndSettle();
}

Future<void> openInventory(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(PaperCraftWorkspace),
      matching: find.byTooltip('Inventory'),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openPaper(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Paper'));
  await tester.pumpAndSettle();
}

Finder whiteSample() => find.byWidgetPredicate(
  (w) => w is Draggable<PaperSampleDrag> && w.data?.color == 'white',
);

CraftSpace stockedProduction(RoomBuilderController world) {
  final area = CraftSpace('desk', 2);
  area.paper['white'] = 36;
  area.inventory.add(CraftItem('leg', ['sage']), 7);
  world.paper!.spaces[area.id] = area;
  return area;
}

void main() {
  setUpAll(loadCraftScreenshotFonts);
  test('blueprint search ranks names, categories and nearby spellings', () {
    final unlocked = craftDefinitions.keys.toSet();
    expect(matchingBlueprints(unlocked, 'leg').first.id, 'leg');
    expect(matchingBlueprints(unlocked, 'chiar').first.id, 'chair');
    expect(matchingBlueprints(unlocked, 'rugs').every((d) => d.flat), true);
    expect(matchingBlueprints({'leg'}, 'chair'), isEmpty);
    expect(matchingBlueprints(unlocked, 'xxxxxx'), isEmpty);
  });

  test(
    'copies preserve blueprint transforms without cloning materials or work',
    () {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final e = w.paper!, s = e.personal, g = PaperCraftEngine(e, s);
      g.addSheet('white', const Offset(20, 20));
      g.addPattern('leg', const Offset(30, 30));
      final pattern = s.nodes.last, before = pattern.bounds.center;
      expect(g.transform(pattern, mirrored: true, angle: .5), isNull);
      expect((pattern.bounds.center - before).distance, lessThan(1e-6));
      final work = e.work, stock = s.paper['white'];
      expect(g.duplicate(pattern, const Offset(180, 60)), isNull);
      expect(s.nodes.last.angle, pattern.angle);
      expect(s.nodes.last.mirrored, true);
      expect(e.work, work);
      expect(s.paper['white'], stock);
      g.addAssembly('chair', const Offset(260, 60));
      final assembly = s.nodes.last;
      assembly.ingredients.add(CraftItem('leg'));
      expect(g.duplicate(assembly, const Offset(360, 60)), isNull);
      expect(s.nodes.last.ingredients, isEmpty);
      final item = CraftNode(
        'item',
        CraftNodeKind.item,
        const Offset(450, 60),
        item: CraftItem('leg'),
      );
      s.nodes.add(item);
      expect(g.duplicate(item, const Offset(490, 60)), isNotNull);
      s.inventory.add(item.item!);
      expect(g.duplicate(item, const Offset(490, 60)), isNotNull);
      expect(s.inventory.count(item.item!), 1);
    },
  );

  Future<dynamic> open(WidgetTester tester, RoomBuilderController w) async {
    await tester.pumpWidget(app(w));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('craft-area-tab-personal')),
    );
    await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
    await tester.pumpAndSettle();
    return tester.state(find.byType(PaperCraftWorkspace)) as dynamic;
  }

  testWidgets(
    'room stays mounted behind inset crafting and restores its camera on close',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.floor, Offset.zero));
      await open(tester, w);
      final worldRect = tester.getRect(find.byKey(const Key('room-world')));
      final craftRect = tester.getRect(find.byType(PaperCraftWorkspace));
      expect(craftRect.left, greaterThan(worldRect.left));
      expect(craftRect.right, worldRect.right);
      expect(craftRect.top, greaterThan(worldRect.top));
      expect(craftRect.bottom, lessThan(worldRect.bottom));
      expect(find.byType(BackdropFilter), findsWidgets);
      final scene = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene;
      final camera = scene.camera!, before = camera.target.clone();
      await screenshot(tester, 'crafting-overlay');
      await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.byType(PaperCraftWorkspace), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(PaperCraftWorkspace), findsNothing);
      expect(tester.getRect(find.byKey(const Key('room-world'))), worldRect);
      expect((camera.target - before).length, lessThan(1e-6));
      await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PaperCraftWorkspace), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reticle previews, transforms and places only after explicit canvas taps',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final state = await open(tester, w);
      await tester.ensureVisible(find.byTooltip('Blueprints'));
      await tester.tap(find.byTooltip('Blueprints'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('blueprint-search')), 'leg');
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, true);
      await tester.tap(find.byKey(const Key('blueprint-leg')));
      await tester.pumpAndSettle();
      expect(w.paper!.personal.nodes, isEmpty);
      expect(find.byKey(const Key('craft-reticle')), findsOneWidget);
      final canvas = find.byKey(state.canvasKey as GlobalKey);
      final center = tester.getCenter(canvas);
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('craft-selection-actions')), findsOneWidget);
      expect(find.byTooltip('Rotate 15°'), findsNothing);
      await tester.tap(find.byTooltip('Rotate'));
      await tester.pumpAndSettle();
      await rotateGizmo(tester);
      await tester.tap(find.byTooltip('Move'));
      await tester.tap(find.byTooltip('Mirror'));
      await tester.pumpAndSettle();
      expect(w.paper!.personal.nodes, isEmpty);
      // Use open canvas, clear of the floating edge controls and paper tray.
      final away = center - const Offset(85, 95);
      await tester.tapAt(away);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('craft-selection-actions')), findsNothing);
      expect(w.paper!.personal.nodes, isEmpty);
      await tester.tapAt(away);
      await tester.pumpAndSettle();
      final n = w.paper!.personal.nodes.single;
      expect(n.mirrored, true);
      expect(n.angle, closeTo(math.pi / 2, .00001));
      expect(find.byKey(ValueKey('part-name-${n.id}')), findsOneWidget);
      await screenshot(tester, 'crafting-blueprint-placement');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final size in [const Size(320, 640), const Size(844, 390)]) {
    testWidgets(
      'production inventory stays compact and rejects loose paper drops at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = RoomBuilderController(paperGame: true);
        addTearDown(w.dispose);
        final area = stockedProduction(w);
        final state = await open(tester, w);
        state.selectArea(area.id);
        await tester.pumpAndSettle();
        await openInventory(tester);
        final white = find.byKey(const Key('paper-white'));
        final grid = find.descendant(
          of: find.byType(PaperCraftWorkspace),
          matching: find.byType(CraftInventoryGrid),
        );
        expect(white.hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: grid, matching: find.text('7')).hitTestable(),
          findsOneWidget,
        );
        expect(
          tester.getSize(grid).height,
          lessThanOrEqualTo(size.width < 400 ? 106 : 58),
        );
        expect(find.byKey(const Key('craft-paper-tray-layer')), findsNothing);
        final canvas = find.byKey(state.canvasKey as GlobalKey);
        (state.camera as TransformationController).value = Matrix4.identity();
        final dropTarget = tester.getTopLeft(canvas) + const Offset(100, 140);
        final before = area.paper['white']!;
        final drag = await tester.startGesture(
          tester.getCenter(white),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(dropTarget);
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(area.paper['white'], before);
        expect(area.nodes, isEmpty);
        w.editPaper((e) {
          e.spaces[area.id]!.paper.clear();
          return null;
        });
        await tester.pumpAndSettle();
        expect(white, findsNothing);
        expect(
          find.descendant(of: grid, matching: find.text('7')),
          findsOneWidget,
        );
        await screenshot(tester, 'crafting-inventory-${size.width.toInt()}');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('paper sample drops preserve stock and validate canvas placement', (
    tester,
  ) async {
    final w = RoomBuilderController(paperGame: true);
    addTearDown(w.dispose);
    final state = await open(tester, w);
    await openPaper(tester);
    final canvas = find.byKey(state.canvasKey as GlobalKey);
    final target = tester.getCenter(canvas);
    final stock = w.paper!.personal.paper['white']!;
    final ghost = find.byType(PaperDragPreview);
    Color outline() =>
        ((tester
                            .widget<DecoratedBox>(
                              find.descendant(
                                of: ghost,
                                matching: find.byType(DecoratedBox),
                              ),
                            )
                            .decoration
                        as BoxDecoration)
                    .border!
                as Border)
            .top
            .color;
    Future<void> drop({required bool valid}) async {
      final start = tester.getCenter(whiteSample());
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveTo(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 680));
      expect(tester.widget<PaperDragPreview>(ghost).valid, valid);
      expect(outline(), valid ? paperColors['white'] : const Color(0xffde776c));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await drop(valid: true);
    expect(w.paper!.personal.paper['white'], stock);
    expect(
      w.paper!.personal.nodes.where((n) => n.type == CraftNodeKind.sheet),
      hasLength(1),
    );
    await drop(valid: false);
    expect(w.paper!.personal.paper['white'], stock);
    expect(w.paper!.personal.nodes, hasLength(2));
    expect(find.text('Separate overlapping sheets'), findsNothing);
    // The pointer can be inside the viewport while part of its sheet is beyond
    // the crafting area's edge. Preview and commit must agree at that position.
    (state.camera as TransformationController).value = Matrix4.identity()
      ..translateByDouble(150, 100, 0, 1)
      ..scaleByDouble(.5, .5, 1, 1);
    await tester.pump();
    final origin = tester.getTopLeft(canvas);
    final gesture = await tester.startGesture(
      tester.getCenter(whiteSample()),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(origin + const Offset(150, 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 680));
    expect(tester.widget<PaperDragPreview>(ghost).valid, false);
    expect(outline(), const Color(0xffde776c));
    await gesture.moveTo(origin + const Offset(300, 350));
    await tester.pump();
    expect(tester.widget<PaperDragPreview>(ghost).valid, true);
    expect(outline(), const Color(0xffde776c));
    await tester.pump(const Duration(milliseconds: 100));
    expect(outline(), isNot(paperColors['white']));
    expect(outline(), isNot(const Color(0xffde776c)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(outline(), paperColors['white']);
    await gesture.moveTo(origin + const Offset(150, 200));
    await tester.pump();
    expect(outline(), paperColors['white']);
    await tester.pump(const Duration(milliseconds: 200));
    expect(outline(), const Color(0xffde776c));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(w.paper!.personal.paper['white'], stock);
    expect(w.paper!.personal.nodes, hasLength(3));
    expect(find.text('Move inside the crafting area'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'existing sheet previews and preserves invalid moves with $kind',
      (tester) async {
        final w = RoomBuilderController(paperGame: true);
        addTearDown(w.dispose);
        final engine = PaperCraftEngine(w.paper!, w.paper!.personal);
        expect(engine.addSheet('white', const Offset(100, 100)), isNull);
        final id = w.paper!.personal.nodes.single.id;
        w.paper!.personal
            .node(id)!
            .cuts
            .add(
              Region([
                const Offset(110, 110),
                const Offset(130, 110),
                const Offset(130, 130),
                const Offset(110, 130),
              ]),
            );
        expect(engine.addSheet('white', const Offset(300, 100)), isNull);
        final original = w.paper!.personal.node(id)!.toJson();
        final stock = w.paper!.personal.paper['white'];
        final state = await open(tester, w);
        (state.camera as TransformationController).value = Matrix4.identity()
          ..translateByDouble(150, 100, 0, 1);
        await tester.pump();
        final canvas = find.byKey(state.canvasKey as GlobalKey);
        Offset screen(Offset point) =>
            tester.getTopLeft(canvas) +
            MatrixUtils.transformPoint(state.camera.value as Matrix4, point);
        final node = find.byKey(ValueKey('craft-node-$id'));
        bool valid() =>
            (tester
                            .widget<CustomPaint>(
                              find.descendant(
                                of: node,
                                matching: find.byType(CustomPaint),
                              ),
                            )
                            .painter
                        as dynamic)
                    .valid
                as bool;
        final originalBounds = tester.getRect(node);

        // Fully overlap the later sheet: the moving sheet stays visible on top.
        for (final at in [const Offset(350, 150), const Offset(-25, 150)]) {
          final drag = await tester.startGesture(
            screen(const Offset(150, 150)),
            kind: kind,
          );
          await drag.moveTo(screen(at));
          await tester.pump();
          expect(valid(), false);
          expect(tester.getRect(node), isNot(originalBounds));
          expect(w.paper!.personal.node(id)!.toJson(), original);
          await drag.up();
          await tester.pumpAndSettle();
          expect(tester.getRect(node), isNot(originalBounds));
          expect(w.paper!.personal.node(id)!.toJson(), isNot(original));
          expect(w.paper!.personal.paper['white'], stock);
          expect(w.canUndo, true);
          w.history(false);
          await tester.pumpAndSettle();
          expect(tester.getRect(node), originalBounds);
          expect(w.paper!.personal.node(id)!.toJson(), original);
        }

        final drag = await tester.startGesture(
          screen(const Offset(150, 150)),
          kind: kind,
        );
        await drag.moveTo(screen(const Offset(350, 150)));
        await tester.pump();
        expect(valid(), false);
        await drag.moveTo(screen(const Offset(160, 250)));
        await tester.pump();
        expect(valid(), true);
        await drag.up();
        await tester.pumpAndSettle();
        expect(w.paper!.personal.node(id)!.at, const Offset(110, 200));
        expect(
          w.paper!.personal.node(id)!.cuts.single.outer.first,
          const Offset(120, 210),
        );
        expect(w.paper!.personal.paper['white'], stock);
        w.history(false);
        await tester.pumpAndSettle();
        expect(w.paper!.personal.node(id)!.toJson(), original);
        expect(tester.getRect(node), originalBounds);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets('paper sample drag can be canceled with $kind', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final state = await open(tester, w);
      await openPaper(tester);
      final white = whiteSample();
      final start = tester.getCenter(white);
      final stock = w.paper!.personal.paper['white']!;
      final canvas = find.byKey(state.canvasKey as GlobalKey);
      final target = tester.getCenter(canvas);
      final gesture = await tester.startGesture(start, kind: kind);
      if (kind == PointerDeviceKind.touch) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await gesture.moveBy(const Offset(0, -26));
      await tester.pump();
      await gesture.moveTo(target);
      await tester.pump();
      expect(state.sheetColor, 'white');
      final ghost = find.byKey(const Key('paper-drag-preview'));
      expect(ghost, findsOneWidget);
      double opacity() => tester
          .widget<Opacity>(
            find.descendant(of: ghost, matching: find.byType(Opacity)),
          )
          .opacity;
      double growth() => tester
          .widget<Transform>(
            find.descendant(of: ghost, matching: find.byType(Transform)),
          )
          .transform
          .entry(0, 0);
      double fill() =>
          (tester
                      .widget<DecoratedBox>(
                        find.descendant(
                          of: ghost,
                          matching: find.byType(DecoratedBox),
                        ),
                      )
                      .decoration
                  as BoxDecoration)
              .color!
              .a;
      await tester.pump(const Duration(milliseconds: 100));
      expect(opacity(), 0);
      await tester.pump(const Duration(milliseconds: 90));
      expect(opacity(), 1);
      expect(growth(), inExclusiveRange(.12, 1));
      expect(fill(), 0);
      await gesture.moveBy(const Offset(4, 0));
      await tester.pump(const Duration(milliseconds: 90));
      expect(growth(), closeTo(1, .001));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fill(), inExclusiveRange(0, .12));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fill(), closeTo(.12, .005));
      expect(w.paper!.personal.paper['white'], stock);
      await screenshot(tester, 'paper-drag-preview-${kind.name}');

      await gesture.moveTo(start);
      await tester.pump();
      expect(ghost, findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
      expect(ghost, findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(w.paper!.personal.paper['white'], stock);
      expect(w.paper!.personal.nodes, isEmpty);

      final quick = await tester.startGesture(start, kind: kind);
      if (kind == PointerDeviceKind.touch) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await quick.moveTo(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      await quick.moveTo(start);
      await tester.pump();
      expect(ghost, findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
      expect(ghost, findsNothing);
      // Reentering restarts the reveal; a quick drop still commits immediately.
      await quick.moveTo(target);
      await tester.pump();
      expect(ghost, findsOneWidget);
      expect(opacity(), 0);
      await quick.up();
      await tester.pump();
      expect(w.paper!.personal.paper['white'], stock);
      expect(w.paper!.personal.nodes.single.type, CraftNodeKind.sheet);
      expect(ghost, findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
      expect(ghost, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'selection defaults to move, rotates with the gizmo, and leaves panning separate',
    (tester) async {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final s = w.paper!.personal, g = PaperCraftEngine(w.paper!, s);
      g.addPattern('leg', const Offset(180, 180));
      final id = s.nodes.single.id;
      final state = await open(tester, w);
      final piece = find.byKey(ValueKey('craft-node-$id'));
      await tester.tap(piece);
      await tester.pumpAndSettle();
      expect(w.paper!.personal.node(id)!.type, CraftNodeKind.pattern);
      expect(find.byTooltip('Punch'), findsOneWidget);
      expect(find.byTooltip('Transform'), findsNothing);
      expect(find.byTooltip('Rotate 15°'), findsNothing);
      final actions = find.byKey(const Key('craft-selection-actions'));
      final buttons = tester.widgetList<IconButton>(
        find.descendant(of: actions, matching: find.byType(IconButton)),
      );
      expect(buttons.first.tooltip, 'Move');
      expect(buttons.first.isSelected, true);
      expect(find.byType(RotationGizmo), findsNothing);
      var angle = 0.0;
      for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
        // Separate clicks select; a rapid pair turns clockwise without a gizmo.
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(piece, kind: kind);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(piece, kind: kind);
        await tester.pump();
        expect(find.byType(RotationGizmo), findsNothing);
        final pivot = w.paper!.personal.node(id)!.bounds.center;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(piece, kind: kind);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        final displayed =
            state.displayedRotation(w.paper!.personal.node(id)!) as CraftNode;
        expect(displayed.angle, inExclusiveRange(angle, angle + math.pi / 2));
        expect((displayed.bounds.center - pivot).distance, lessThan(.00001));
        expect(find.byType(RotationGizmo), findsNothing);
        await tester.pumpAndSettle();
        angle += math.pi / 2;
        expect(w.paper!.personal.node(id)!.angle, closeTo(angle, .00001));
        expect(
          (w.paper!.personal.node(id)!.bounds.center - pivot).distance,
          lessThan(.00001),
        );
      }
      await tester.tap(find.byTooltip('Rotate'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<IconButton>(
              find.descendant(of: actions, matching: find.byType(IconButton)),
            )
            .first
            .isSelected,
        false,
      );
      expect(
        tester.widget<RotationGizmo>(find.byType(RotationGizmo)).snapDegrees,
        5,
      );
      await rotateGizmo(tester, target: 37);
      expect(
        w.paper!.personal.node(id)!.angle * 180 / math.pi,
        closeTo(35, .00001),
      );
      await rotateGizmo(tester, target: 38);
      expect(
        w.paper!.personal.node(id)!.angle * 180 / math.pi,
        closeTo(40, .00001),
      );
      await rotateGizmo(tester);
      expect(w.paper!.personal.node(id)!.angle, closeTo(math.pi / 2, .00001));
      await tester.tap(piece);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(piece);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<IconButton>(
              find.descendant(of: actions, matching: find.byType(IconButton)),
            )
            .first
            .isSelected,
        true,
      );
      expect(find.byType(RotationGizmo), findsNothing);
      expect(w.paper!.personal.node(id)!.angle, closeTo(math.pi, .00001));
      // Animation frames must not create intermediate history entries.
      w.history(false);
      await tester.pumpAndSettle();
      expect(w.paper!.personal.node(id)!.angle, closeTo(math.pi / 2, .00001));
      w.history(true);
      await tester.pumpAndSettle();
      expect(w.paper!.personal.node(id)!.angle, closeTo(math.pi, .00001));
      final before = w.paper!.personal.node(id)!.at;
      await screenshot(tester, 'crafting-transform');
      final gesture = await tester.startGesture(tester.getCenter(piece));
      await gesture.moveBy(const Offset(35, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        (w.paper!.personal.node(id)!.at - before).distance,
        greaterThan(5),
      );
      await tester.tap(find.byTooltip('Duplicate'));
      await tester.pumpAndSettle();
      expect(w.paper!.personal.nodes, hasLength(2));
      expect(find.byTooltip('Pan'), findsNothing);
      final positions = w.paper!.personal.nodes.map((n) => n.at).toList();
      final cameraBefore = (state.camera as TransformationController).value
          .clone();
      final canvas = find.byKey(state.canvasKey as GlobalKey);
      await tester.dragFrom(
        tester.getTopLeft(canvas) + const Offset(80, 160),
        const Offset(35, 20),
      );
      await tester.pumpAndSettle();
      expect(w.paper!.personal.nodes.map((n) => n.at).toList(), positions);
      expect(
        (state.camera as TransformationController).value,
        isNot(cameraBefore),
      );
      expect(state.vertexSnap, true);
      expect(state.gridSnap, true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'vertex matches take priority over one-axis alignment and grid rounding',
    (tester) async {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final s = w.paper!.personal;
      PaperCraftEngine(w.paper!, s).addSheet('white', const Offset(53, 67));
      final state = await open(tester, w);
      final part = CraftNode(
        'preview',
        CraftNodeKind.pattern,
        Offset.zero,
        definition: 'leg',
      );
      final corner = s.nodes.single.region.outer.first;
      final start = corner - part.region.outer.first;
      final snapped = state.snapped(part, start + const Offset(1, 1)) as Offset;
      expect((snapped - start).distance, lessThan(.00001));
      expect(
        part.at,
        Offset.zero,
        reason: 'Preview snapping does not mutate saved nodes',
      );
      state.vertexSnap = false;
      state.gridSnap = false;
      expect(
        state.snapped(part, start + const Offset(1, 1)),
        start + const Offset(1, 1),
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'production inventory shows crafts and paper with bottom-right counts',
    (tester) async {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      final area = stockedProduction(w);
      final state = await open(tester, w);
      state.selectArea(area.id);
      await tester.pumpAndSettle();
      await openInventory(tester);
      final grid = find.descendant(
        of: find.byType(PaperCraftWorkspace),
        matching: find.byType(CraftInventoryGrid),
      );
      final count = find.descendant(of: grid, matching: find.text('7'));
      final tile = find.ancestor(of: count, matching: find.byType(Stack)).first;
      expect(
        tester.getCenter(count).dx,
        greaterThan(tester.getCenter(tile).dx),
      );
      expect(
        tester.getCenter(count).dy,
        greaterThan(tester.getCenter(tile).dy),
      );
      expect(
        find.byKey(const Key('paper-white')).hitTestable(),
        findsOneWidget,
      );
      expect(count.hitTestable(), findsOneWidget);
      expect(
        find.descendant(of: grid, matching: find.byType(PageView)),
        findsNothing,
      );
      expect(tester.getSize(grid).height, lessThanOrEqualTo(58));
      await screenshot(tester, 'crafting-inventory-combined');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('blueprint search remains above the device keyboard at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      await open(tester, w);
      await tester.ensureVisible(find.byTooltip('Blueprints'));
      await tester.tap(find.byTooltip('Blueprints'));
      await tester.pumpAndSettle();
      await screenshot(tester, 'crafting-catalog-${size.width.toInt()}');
      await tester.enterText(
        find.byKey(const Key('blueprint-search')),
        'chiar',
      );
      final keyboard = size.height > 500 ? 300.0 : 180.0;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      final search = tester.getRect(find.byKey(const Key('blueprint-search')));
      expect(search.bottom, lessThan(size.height - keyboard));
      expect(find.byKey(const Key('craft-paper-tray-layer')), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('blueprint-search')))
            .controller!
            .text,
        'chiar',
      );
      await screenshot(tester, 'crafting-keyboard-${size.width.toInt()}');
      expect(
        find.byKey(const Key('blueprint-chair')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
