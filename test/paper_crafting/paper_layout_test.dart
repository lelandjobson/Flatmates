import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/blueprint_engine.dart';
import 'package:flatmates/paper_crafting/craft_minimap.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import 'package:flatmates/paper_crafting/validity_transition.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'blueprints_test.dart' as fixtures;
import 'blueprint_workspace_test.dart' as harness;
import '../room_builder/view_test.dart' show screenshot;
import 'visual_test_helpers.dart';

void main() {
  setUpAll(loadCraftScreenshotFonts);
  testWidgets('minimap is centered above the canvas and fades around panning', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    final state = await harness.open(tester, world, fitContents: false);
    final minimap = find.byType(CraftMinimap);
    final visibility = find.byKey(const ValueKey('craft-minimap-visibility'));
    double opacity() => tester
        .widget<FadeTransition>(
          find.descendant(
            of: visibility,
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    final canvas = find.byKey(state.canvasKey as GlobalKey);
    final rect = tester.getRect(canvas);
    final mapRect = tester.getRect(minimap);
    expect(mapRect.center.dx, closeTo(rect.center.dx, .01));
    expect(mapRect.top, closeTo(rect.top + 12, .01));
    expect(opacity(), 0);
    final drag = await tester.startGesture(rect.center);
    await drag.moveBy(const Offset(40, 0));
    await tester.pump();
    await drag.moveBy(const Offset(20, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 25));
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 25));
    expect(opacity(), 1);
    await tester.pump(const Duration(milliseconds: 300));
    expect(opacity(), 1);
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 249));
    expect(opacity(), 1);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 75));
    expect(opacity(), inExclusiveRange(0, 1));

    final resumed = await tester.startGesture(rect.center);
    await resumed.moveBy(const Offset(40, 0));
    await tester.pump();
    await resumed.moveBy(const Offset(20, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(opacity(), 1);
    await resumed.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(), 0);
    expect(tester.takeException(), isNull);
  });
  test(
    'invalid sheets persist, but cannot be cut or published until repaired',
    () {
      final economy = PaperEconomy(), layout = economy.personal;
      final engine = PaperCraftEngine(economy, layout);
      final part = fixtures.component(
        economy,
        'leg',
        'sage',
        const Offset(100, 100),
      );
      final sheet = layout.node(part.sheet!)!;
      expect(engine.addSheet('blue', const Offset(150, 100)), isNull);
      final second = layout.nodes.last;
      expect(
        engine.sheetPlacementIssue(sheet.bounds, excluding: sheet.id),
        isNotNull,
      );
      expect(
        engine.sheetPlacementIssue(second.bounds, excluding: second.id),
        isNotNull,
      );
      expect(economy.saveBlueprint(layout, {part.id}, 'LEG'), isNotNull);
      engine.addPattern('leg', const Offset(170, 120));
      final pattern = layout.nodes.last;
      expect(engine.punch(pattern), isNotNull);
      expect(pattern.type, CraftNodeKind.pattern);
      expect(
        moveAuthoringNodes(engine, {second.id}, const Offset(950, 0)),
        isNull,
      );
      expect(second.bounds.left, greaterThan(layout.extent));
      expect(
        engine.sheetPlacementIssue(second.bounds, excluding: second.id),
        isNotNull,
      );
      expect(
        engine.sheetPlacementIssue(sheet.bounds, excluding: sheet.id),
        isNull,
      );
      expect(economy.saveBlueprint(layout, {part.id}, 'LEG'), isNull);
      expect(
        moveAuthoringNodes(engine, {sheet.id}, const Offset(-250, 0)),
        isNull,
      );
      expect(economy.saveBlueprint(layout, {part.id}, 'LEG'), isNotNull);
      final restored = PaperEconomy.fromJson(
        jsonDecode(jsonEncode(economy.toJson())),
      );
      expect(restored.personal.node(sheet.id)!.at.dx, -150);
      expect(restored.personal.node(second.id)!.at.dx, 1100);
      expect(
        moveAuthoringNodes(engine, {sheet.id}, const Offset(250, 0)),
        isNull,
      );
      expect(economy.saveBlueprint(layout, {part.id}, 'LEG'), isNull);
    },
  );

  test(
    'minimap clips the camera rectangle and handles a fully exterior view',
    () {
      final camera = TransformationController();
      addTearDown(camera.dispose);
      final painter = CraftMinimapPainter(camera, const Size(500, 500), 1000);
      expect(
        painter.visibleRect(const Size(100, 100)),
        const Rect.fromLTWH(0, 0, 50, 50),
      );
      camera.value = Matrix4.identity()..translateByDouble(200, 300, 0, 1);
      expect(
        painter.visibleRect(const Size(100, 100)),
        const Rect.fromLTWH(0, 0, 30, 20),
      );
      camera.value = Matrix4.identity()..translateByDouble(1000, 1000, 0, 1);
      expect(painter.visibleRect(const Size(100, 100)).isEmpty, isTrue);
    },
  );

  for (final screenSize in [
    const Size(1000, 800),
    const Size(320, 568),
    const Size(390, 844),
  ]) {
    testWidgets(
      'camera starts centered and keeps each area camera pose at $screenSize',
      (tester) async {
        final world = RoomBuilderController(paperGame: true);
        addTearDown(world.dispose);
        final area = fixtures.productionArea(world.paper!, 'desk');
        final dynamic state = await harness.open(
          tester,
          world,
          fitContents: false,
          size: screenSize,
        );
        final camera = state.camera as TransformationController;
        final size = state.viewport as Size;
        expect(
          (camera.toScene(size.center(Offset.zero)) - const Offset(500, 500))
              .distance,
          lessThan(.001),
        );
        expect(find.byType(CraftMinimap), findsOneWidget);
        await screenshot(
          tester,
          'crafting-minimap-${screenSize.width.toInt()}',
        );
        camera.value = Matrix4.identity()..translateByDouble(200, 100, 0, 1);
        final saved = camera.value.clone();
        state.selectArea(area.id);
        await tester.pumpAndSettle();
        expect(
          (camera.toScene(size.center(Offset.zero)) -
                  Offset(area.extent / 2, area.extent / 2))
              .distance,
          lessThan(.001),
        );
        state.selectArea('personal');
        await tester.pumpAndSettle();
        expect(camera.value, saved);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final screenSize in [
    const Size(1000, 800),
    const Size(320, 568),
    const Size(390, 844),
  ]) {
    testWidgets(
      'populated areas fit visible content by default at $screenSize',
      (tester) async {
        final world = RoomBuilderController(paperGame: true);
        addTearDown(world.dispose);
        final economy = world.paper!;
        final blueprint = fixtures.save(economy, fixtures.desk(economy));
        final area = fixtures.productionArea(economy, 'desk');
        expect(
          economy.placeBlueprint(area, blueprint, const Offset(80, 20)),
          isNull,
        );
        economy.personal.nodes.clear();
        final engine = PaperCraftEngine(economy, economy.personal);
        expect(engine.addSheet('sage', const Offset(-180, -120)), isNull);
        expect(engine.addSheet('blue', const Offset(1300, 800)), isNull);
        final dynamic state = await harness.open(
          tester,
          world,
          fitContents: false,
          size: screenSize,
        );
        final camera = state.camera as TransformationController;
        final size = state.viewport as Size;
        void expectFramed(Rect bounds) {
          final screenBounds = MatrixUtils.transformRect(camera.value, bounds);
          expect(screenBounds.left, greaterThan(0));
          expect(screenBounds.top, greaterThan(0));
          expect(screenBounds.right, lessThan(size.width));
          expect(screenBounds.bottom, lessThan(size.height));
          // Fit uses the same clear space between the floating controls as the
          // explicit fit command, rather than the center of the empty work area.
          expect(
            (MatrixUtils.transformPoint(camera.value, bounds.center) -
                    Offset(size.width / 2 - 4, size.height / 2 + 10))
                .distance,
            lessThan(.001),
          );
        }

        expectFramed(const Rect.fromLTRB(-180, -120, 1400, 900));
        final personalPose = camera.value.clone();
        final viewer = tester.widget<InteractiveViewer>(
          find.byKey(state.canvasKey as GlobalKey),
        );
        expect(
          viewer.minScale,
          lessThanOrEqualTo(camera.value.getMaxScaleOnAxis()),
        );
        state.selectArea(area.id);
        await tester.pumpAndSettle();
        final instance = area.blueprints.single;
        expectFramed(
          economy.blueprints[blueprint]!
              .revision(instance.revision)
              .bounds
              .shift(instance.at),
        );
        camera.value = Matrix4.identity()..translateByDouble(27, 43, 0, 1);
        final adjusted = camera.value.clone();
        state.selectArea('personal');
        await tester.pumpAndSettle();
        expect(camera.value, personalPose);
        state.selectArea(area.id);
        await tester.pumpAndSettle();
        expect(camera.value, adjusted);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'opening directly into a populated work area fits its blueprint',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final economy = world.paper!;
      final id = fixtures.save(economy, fixtures.desk(economy));
      final area = fixtures.productionArea(economy, 'desk');
      expect(economy.placeBlueprint(area, id, const Offset(80, 20)), isNull);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaperCraftWorkspace(world: world, initialArea: area.id),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dynamic state = tester.state(find.byType(PaperCraftWorkspace));
      expect(state.camera.value, state.fittedCamera(state.viewport as Size));
      final expected = economy.blueprints[id]!.latest.bounds.shift(
        const Offset(80, 20),
      );
      final visible = MatrixUtils.transformRect(
        state.camera.value as Matrix4,
        expected,
      );
      expect(
        (Offset.zero & (state.viewport as Size)).contains(visible.topLeft),
        true,
      );
      expect(
        (Offset.zero & (state.viewport as Size)).contains(visible.bottomRight),
        true,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'both sheets turn invalid during overlap and recover after moving apart',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final engine = PaperCraftEngine(world.paper!, world.paper!.personal);
      engine.addSheet('sage', const Offset(350, 350));
      engine.addSheet('blue', const Offset(500, 350));
      final ids = world.paper!.personal.nodes.map((n) => n.id).toList();
      final dynamic state = await harness.open(
        tester,
        world,
        fitContents: false,
      );
      state.vertexSnap = false;
      state.gridSnap = false;
      Finder node(String id) => find.byKey(ValueKey('craft-node-$id'));
      bool valid(String id) => tester
          .widget<ValidityTransition>(
            find.descendant(
              of: node(id),
              matching: find.byType(ValidityTransition),
            ),
          )
          .valid;
      expect(ids.every(valid), isTrue);
      final scale = (state.camera as TransformationController).value
          .getMaxScaleOnAxis();
      final drag = await tester.startGesture(tester.getCenter(node(ids.first)));
      await drag.moveBy(const Offset(20, 0));
      await drag.moveBy(Offset(100 * scale - 20, 0));
      await tester.pumpAndSettle();
      expect(ids.any(valid), isFalse);
      await drag.up();
      await tester.pumpAndSettle();
      expect(ids.any(valid), isFalse);
      expect(state.error, isNull);
      await screenshot(tester, 'overlapping-paper');
      await tester.dragFrom(
        tester.getRect(node(ids.first)).centerLeft + const Offset(6, 0),
        Offset(-140 * scale, 0),
      );
      await tester.pumpAndSettle();
      expect(ids.every(valid), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a sheet can be dragged completely outside and grabbed again', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    PaperCraftEngine(
      world.paper!,
      world.paper!.personal,
    ).addSheet('sage', const Offset(50, 200));
    final id = world.paper!.personal.nodes.single.id;
    final dynamic state = await harness.open(tester, world, fitContents: false);
    state.vertexSnap = false;
    state.gridSnap = false;
    (state.camera as TransformationController).value = Matrix4.identity()
      ..translateByDouble(300, 100, 0, 1)
      ..scaleByDouble(.8, .8, 1, 1);
    await tester.pump();
    final node = find.byKey(ValueKey('craft-node-$id'));
    await tester.drag(node, const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(world.paper!.personal.node(id)!.bounds.right, lessThan(0));
    expect(state.error, isNull);
    expect(
      tester
          .widget<ValidityTransition>(
            find.descendant(
              of: node,
              matching: find.byType(ValidityTransition),
            ),
          )
          .valid,
      isFalse,
    );
    await tester.drag(node, const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(world.paper!.personal.node(id)!.bounds.left, greaterThan(0));
    expect(
      tester
          .widget<ValidityTransition>(
            find.descendant(
              of: node,
              matching: find.byType(ValidityTransition),
            ),
          )
          .valid,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
