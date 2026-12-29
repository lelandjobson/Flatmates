import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flatmates/ui/game/control_set_switcher.dart';
import 'package:flatmates/ui/game/floating_game_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/inventory.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import '../room_builder/view_test.dart' show app, screenshot;
import 'visual_test_helpers.dart';

void main() {
  setUpAll(loadCraftScreenshotFonts);
  testWidgets('mouse drags start immediately at every tile corner', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    final item = CraftItem('leg', ['sage']);
    world.paper!.personal.inventory.add(item, 7);
    final drops = <StockDrag>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Stack(
            children: [
              WorldInventoryOverlay(
                world: world,
                anchors: const {},
                onPlace: (drag, at) => drops.add(drag),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(
                  width: 400,
                  child: CraftInventoryGrid(
                    world: world,
                    area: 'personal',
                    columns: 8,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final tile = find.byWidgetPredicate(
      (w) => w is LongPressDraggable<StockDrag> && w.data?.item == item,
    );
    final rect = tester.getRect(tile);
    expect(rect.size, const Size(48, 48));
    final background =
        tester
                .widget<Container>(
                  find
                      .descendant(
                        of: tile,
                        matching: find.byWidgetPredicate(
                          (w) =>
                              w is Container && w.decoration is BoxDecoration,
                        ),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;
    expect(background.color!.a, 1);
    for (final start in [
      rect.topLeft + const Offset(.5, .5),
      rect.topRight + const Offset(-.5, .5),
      rect.bottomLeft + const Offset(.5, -.5),
      rect.bottomRight + const Offset(-.5, -.5),
      rect.center,
    ]) {
      final count = drops.length;
      final mouse = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(const Offset(400, 200));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(drops.length, count + 1);
      expect(drops.last.item, item);
      expect(world.paper!.personal.inventory.count(item), 7);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'mouse drag pops into a hologram and places at the pointer without moving the camera',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final item = CraftItem('leg', ['sage']);
      world.paper!.personal.inventory.add(item, 2);
      expect(world.place(world.preview(RoomItem.floor, Offset.zero)), isNull);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Inventory'));
      await tester.pumpAndSettle();
      final tile = find.byWidgetPredicate(
        (w) => w is LongPressDraggable<StockDrag> && w.data?.item == item,
      );
      final mouse = await tester.startGesture(
        tester.getTopLeft(tile) + const Offset(.5, .5),
        kind: PointerDeviceKind.mouse,
      );
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final camera = scene.camera!;
      final before = camera.target.clone();
      final floor = world.entities.values.single;
      final local = floor.object.region.bounds.center + const Offset(.25, .125);
      final at = camera.projectToScreen(
        floor.frame.point(local),
        tester.getSize(find.byKey(const Key('room-world'))),
      )!;
      await mouse.moveTo(at);
      await tester.pump();
      final ghosts = scene.meshes.where(
        (m) => m.id.startsWith('@inventory-preview/'),
      );
      expect(ghosts, isNotEmpty);
      expect(ghosts.first.scale.x, lessThan(1));
      await tester.pump(const Duration(milliseconds: 160));
      expect(
        scene.meshes
            .firstWhere((m) => m.id.startsWith('@inventory-preview/'))
            .scale
            .x,
        greaterThan(1),
      );
      expect(world.paper!.personal.inventory.count(item), 2);
      expect(find.byType(RoomFocusReticle), findsNothing);
      final haptics = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pump();
      await mouse.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final placed = world.entities.values.singleWhere(
        (e) => e.item == RoomItem.leg,
      );
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${placed.id}/'))
            .every((m) => m.material.color == Colors.white),
        true,
      );
      expect(haptics, ['HapticFeedbackType.lightImpact']);
      await tester.pumpAndSettle();
      expect(world.placementItem, isNull);
      expect((camera.target - before).length, lessThan(1e-6));
      expect(
        world.entities.values
            .singleWhere((e) => e.item == RoomItem.leg)
            .object
            .region
            .bounds
            .center,
        local,
      );
      expect(
        scene.meshes.where((m) => m.id.startsWith('@inventory-preview/')),
        isEmpty,
      );
      expect(
        world.entities.values.where((e) => e.item == RoomItem.leg),
        hasLength(1),
      );
      expect(world.paper!.personal.inventory.count(item), 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'inventory follows Build and tapping a craft keeps slots and a shadowed name above them',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final item = CraftItem('leg', ['sage']);
      world.paper!.personal.inventory.add(item, 2);
      world.place(world.preview(RoomItem.floor, Offset.zero));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final toolbar = tester.widget<ControlSetSwitcher>(
        find.byType(ControlSetSwitcher),
      );
      final labels = toolbar.sets.map((s) => s.label).toList();
      expect(labels.indexOf('Inventory'), labels.indexOf('Build controls') + 1);
      await tester.tap(find.byTooltip('Inventory'));
      await tester.pumpAndSettle();
      final tile = find.byWidgetPredicate(
        (w) => w is LongPressDraggable<StockDrag> && w.data?.item == item,
      );
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(world.placementItem, item);
      expect(world.paper!.personal.inventory.count(item), 2);
      expect(find.byType(RoomFocusReticle), findsOneWidget);
      expect(find.byType(CraftInventoryGrid), findsOneWidget);
      expect(find.byKey(const ValueKey('paper-white')), findsOneWidget);
      final name = find.byKey(const ValueKey('inventory-selected-name'));
      expect(tester.widget<Text>(name).data, item.fullName);
      expect(
        tester.getBottomLeft(name).dy,
        lessThanOrEqualTo(tester.getTopLeft(tile).dy),
      );
      expect(
        DefaultTextStyle.of(tester.element(name)).style.shadows,
        floatingGameShadows,
      );
      await tester.tap(find.byKey(const Key('room-world')));
      await tester.pumpAndSettle();
      expect(world.paper!.personal.inventory.count(item), 1);
      expect(
        world.entities.values.where((e) => e.item == RoomItem.leg),
        hasLength(1),
      );
      expect(name, findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets(
      'invalid, returned, canceled and escaped inventory drags preserve stock with $kind',
      (tester) async {
        final world = RoomBuilderController(paperGame: true);
        addTearDown(world.dispose);
        final item = CraftItem('leg');
        world.paper!.personal.inventory.add(item, 2);
        world.place(world.preview(RoomItem.floor, Offset.zero));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Inventory'));
        await tester.pumpAndSettle();
        final tile = find.byWidgetPredicate(
          (w) => w is LongPressDraggable<StockDrag> && w.data?.item == item,
        );
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final center = tester.getCenter(find.byKey(const Key('room-world')));
        for (final ending in ['invalid', 'return', 'cancel', 'escape']) {
          final start = tester.getCenter(tile);
          final drag = await tester.startGesture(start, kind: kind);
          if (kind == PointerDeviceKind.touch) {
            await tester.pump(const Duration(milliseconds: 250));
          }
          await drag.moveTo(center);
          await tester.pump();
          expect(
            scene.meshes.any((m) => m.id.startsWith('@inventory-preview/')),
            true,
          );
          switch (ending) {
            case 'invalid':
              // Keep the invalid world drop clear of the store's new sell target.
              await drag.moveTo(const Offset(100, 160));
              await tester.pump();
              expect(
                scene.meshes
                    .firstWhere((m) => m.id.startsWith('@inventory-preview/'))
                    .material
                    .color,
                const Color(0xffed8277),
              );
              await drag.up();
            case 'return':
              await drag.moveTo(start);
              await tester.pump();
              expect(
                scene.meshes.any((m) => m.id.startsWith('@inventory-preview/')),
                false,
              );
              await drag.up();
            case 'cancel':
              await drag.cancel();
            case 'escape':
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
              await drag.moveBy(const Offset(10, 0));
              await drag.up();
          }
          await tester.pumpAndSettle();
          expect(world.paper!.personal.inventory.count(item), 2);
          expect(
            world.entities.values.where((e) => e.item == RoomItem.leg),
            isEmpty,
          );
          expect(world.placementItem, isNull);
          expect(
            scene.meshes.any((m) => m.id.startsWith('@inventory-preview/')),
            false,
          );
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'object inventories expand, close, auto-collapse offscreen and accept single-item drops',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.floor, const Offset(.75, .75)));
      world.place(
        world.preview(
          RoomItem.desk,
          const Offset(.7, .9),
          support: world.surface(world.volumes.single.id, 'floor'),
        ),
      );
      final desk = world.entities.values.singleWhere(
        (e) => e.item == RoomItem.desk,
      );
      final item = CraftItem('leg', ['sage']);
      world.paper!.personal.inventory.add(item);
      world.paper!.personal.paper['sage'] = 10;
      final anchors = ValueNotifier({desk.id: const Offset(260, 200)});
      addTearDown(anchors.dispose);
      var worldDrops = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: Listenable.merge([world, anchors]),
              builder: (context, _) => Stack(
                children: [
                  WorldInventoryOverlay(
                    world: world,
                    anchors: anchors.value,
                    availableBounds: const Rect.fromLTWH(12, 24, 740, 400),
                    onPlace: (_, _) => worldDrops++,
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      width: 400,
                      child: CraftInventoryGrid(
                        key: const Key('personal-stock'),
                        world: world,
                        area: 'personal',
                        columns: 8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final icon = find.byKey(ValueKey('object-inventory-${desk.id}'));
      final panel = find.byKey(ValueKey('object-inventory-panel-${desk.id}'));
      expect(icon, findsOneWidget);
      expect(panel, findsNothing);
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(tester.getSize(panel).height, lessThan(140));
      await tester.tap(
        find.byKey(ValueKey('close-object-inventory-${desk.id}')),
      );
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      await tester.tap(icon);
      await tester.pumpAndSettle();
      anchors.value = {desk.id: const Offset(-100, 200)};
      await tester.pumpAndSettle();
      expect(icon, findsNothing);
      expect(panel, findsNothing);
      anchors.value = {desk.id: const Offset(260, 200)};
      await tester.pumpAndSettle();
      expect(icon, findsOneWidget);
      expect(panel, findsNothing);
      Future<void> drop(bool paper) async {
        final source = find.descendant(
          of: find.byKey(const Key('personal-stock')),
          matching: find.byWidgetPredicate(
            (w) =>
                w is LongPressDraggable<StockDrag> &&
                (paper
                    ? w.data?.paper == 'sage'
                    : w.data?.item?.key == item.key),
          ),
        );
        final drag = await tester.startGesture(
          tester.getCenter(source),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(tester.getCenter(icon));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
      }

      await drop(false);
      expect(find.byType(AlertDialog), findsNothing);
      expect(world.paper!.personal.inventory.count(item), 0);
      expect(world.paper!.spaces[desk.id]!.inventory.count(item), 1);
      await drop(true);
      expect(find.byType(AlertDialog), findsNothing);
      expect(world.paper!.personal.paper['sage'], 0);
      expect(world.paper!.spaces[desk.id]!.paper['sage'], 10);
      expect(worldDrops, 0);
      expect(panel, findsNothing);
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: panel,
          matching: find.byKey(const Key('paper-sage')),
        ),
        findsOneWidget,
      );
      expect(tester.getSize(panel).height, lessThan(140));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('room inventories fit compactly at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.floor, const Offset(.75, .75)));
      world.place(
        world.preview(
          RoomItem.desk,
          const Offset(.7, .9),
          support: world.surface(world.volumes.single.id, 'floor'),
        ),
      );
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Inventory'));
      await tester.pumpAndSettle();
      final grids = find.byType(CraftInventoryGrid);
      expect(grids, findsOneWidget);
      final toolbar = find.byKey(const Key('room-menu-panel'));
      expect(tester.getSize(toolbar).height, lessThanOrEqualTo(130));
      await screenshot(tester, 'room-inventory-${size.width.toInt()}');
      final desk = world.entities.values.singleWhere(
        (e) => e.item == RoomItem.desk,
      );
      final icon = find.byKey(ValueKey('object-inventory-${desk.id}'));
      if (icon.evaluate().isNotEmpty) {
        await tester.tap(icon);
        await tester.pumpAndSettle();
        final panel = find.byKey(ValueKey('object-inventory-panel-${desk.id}'));
        expect(panel, findsOneWidget);
        final rect = tester.getRect(panel);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(tester.getTopLeft(toolbar).dy));
        await screenshot(tester, 'room-object-inventory-${size.width.toInt()}');
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'dragging stock confirms quantities, cancellation preserves stock, and paper transfers separately',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final item = CraftItem('leg', ['sage']);
      world.paper!.personal.inventory.add(item, 7);
      world.paper!.spaces['desk'] = CraftSpace('desk', 1);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: world,
              builder: (context, _) => Column(
                children: [
                  CraftInventoryGrid(
                    key: const Key('source'),
                    world: world,
                    area: 'personal',
                  ),
                  const SizedBox(height: 100),
                  CraftInventoryGrid(
                    key: const Key('target'),
                    world: world,
                    area: 'desk',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Future<void> drag({bool paper = false}) async {
        final source = find.descendant(
          of: find.byKey(const Key('source')),
          matching: find.byWidgetPredicate(
            (w) =>
                w is LongPressDraggable<StockDrag> &&
                (paper ? w.data?.paper != null : w.data?.item?.key == item.key),
          ),
        );
        final start = tester.getCenter(source.first);
        final gesture = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 250));
        await gesture.moveTo(tester.getCenter(find.byKey(const Key('target'))));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
      }

      await drag();
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(world.paper!.personal.inventory.count(item), 7);
      await drag();
      await tester.tap(find.text('All'));
      await tester.pump();
      await tester.tap(find.byTooltip('Confirm'));
      await tester.pumpAndSettle();
      expect(world.paper!.personal.inventory.count(item), 0);
      expect(world.paper!.spaces['desk']!.inventory.count(item), 7);
      await drag(paper: true);
      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      await tester.tap(find.byTooltip('Confirm'));
      await tester.pumpAndSettle();
      expect(world.paper!.spaces['desk']!.paper['white'], 20);
      expect(world.paper!.personal.paper['white'], 16);
      expect(world.paper!.spaces['desk']!.inventory.stacks.length, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
