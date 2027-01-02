import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/inventory.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_settings.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/model.dart';

void main() {
  for (final paperGame in [false, true]) {
    test(
      'God mode replenishes construction and survives history/save, paper=$paperGame',
      () {
        final world = RoomBuilderController(paperGame: paperGame);
        addTearDown(world.dispose);
        world.setGodMode(true);
        expect(world.availableStock.values.every((n) => n == 999), true);
        for (final at in [const Offset(.75, .75), const Offset(2.25, .75)]) {
          expect(world.place(world.preview(RoomItem.square, at)), isNull);
        }
        expect(
          world.place(
            world.preview(RoomItem.partition, const Offset(1.5, .75)),
          ),
          isNull,
        );
        expect(world.availableStock[RoomItem.square], 999);
        expect(world.availableStock[RoomItem.partition], 999);
        final saved = RoomBuilderController.fromJson(world.toJson());
        addTearDown(saved.dispose);
        expect(saved.godMode, true);
        expect(saved.entities.length, world.entities.length);
        expect(saved.availableStock.values.every((n) => n == 999), true);
        world.history(false);
        expect(world.godMode, true);
        expect(world.availableStock[RoomItem.partition], 999);
        world.history(true);
        expect(world.availableStock[RoomItem.partition], 999);
        world.setGodMode(false);
        final before = paperGame
            ? world.paper!.personal.paper['white']!
            : world.stock[RoomItem.square]!;
        expect(
          world.place(world.preview(RoomItem.square, const Offset(3.75, .75))),
          isNull,
        );
        final after = paperGame
            ? world.paper!.personal.paper['white']!
            : world.stock[RoomItem.square]!;
        expect(after, before - (paperGame ? 5 : 1));
        final disabled = RoomBuilderController.fromJson(world.toJson());
        addTearDown(disabled.dispose);
        expect(disabled.godMode, false);
      },
    );
  }

  test(
    'all crafts/papers fit, custom stock is preserved, consumption replenishes',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final custom = CraftItem('chair', ['rose'], 'custom');
      world.paper!.personal.inventory.overflow.add(ItemStack(custom, 1200));
      world.setGodMode(true);
      void checkStock() {
        final personal = world.paper!.personal;
        for (final kind in craftDefinitions.keys) {
          expect(personal.inventory.count(CraftItem(kind)), 999, reason: kind);
          expect(world.paper!.unlocked, contains(kind));
        }
        for (final color in paperColors.keys) {
          expect(personal.paper[color], 999, reason: color);
        }
        expect(
          personal.occupiedInventorySlots,
          lessThanOrEqualTo(personal.inventory.capacity),
        );
        expect(personal.inventory.overflow, isEmpty);
        expect(personal.inventory.count(custom), 1200);
      }

      checkStock();
      expect(
        world.editPaper((economy) {
          expect(economy.personal.inventory.take(CraftItem('lamp'), 999), true);
          economy.personal.paper['white'] = 0;
          return null;
        }),
        isNull,
      );
      checkStock();
      final copy = RoomBuilderController.fromJson(world.toJson());
      addTearDown(copy.dispose);
      expect(copy.paper!.personal.inventory.count(custom), 1200);
      expect(copy.paper!.personal.inventory.stackLimit, 999);
      world.clear();
      expect(world.paper!.personal.inventory.count(CraftItem('lamp')), 999);
      world.setGodMode(false);
      expect(
        world.editPaper((economy) {
          economy.personal.inventory.take(CraftItem('lamp'));
          return null;
        }),
        isNull,
      );
      expect(world.paper!.personal.inventory.count(CraftItem('lamp')), 998);
    },
  );

  test('legacy conversion and Devtools settings retain God mode', () {
    final world = RoomBuilderController()..setGodMode(true);
    addTearDown(world.dispose);
    world.enablePaperEconomy();
    for (final kind in craftDefinitions.keys) {
      expect(world.paper!.personal.inventory.count(CraftItem(kind)), 999);
    }
    expect(world.paper!.personal.inventory.overflow, isEmpty);
    final restored = RoomBuilderController(paperGame: true);
    addTearDown(restored.dispose);
    RoomDevSettings.apply(RoomDevSettings.capture(world, null), restored, null);
    expect(restored.godMode, true);
    expect(restored.paper!.personal.inventory.count(CraftItem('rug')), 999);
    world.setGodMode(false);
    RoomDevSettings.apply(RoomDevSettings.capture(world, null), restored, null);
    expect(restored.godMode, false);
  });

  for (final width in [320.0, 844.0]) {
    testWidgets('God mode switch is right of Load demo at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RoomBuilderDevTools(
              world: world,
              onClose: () {},
              onClear: () {},
              onLoadDemo: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('god-mode'));
      expect(
        tester.getRect(toggle).left,
        greaterThan(tester.getRect(find.byKey(const Key('load-demo'))).right),
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(world.godMode, true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CraftInventoryGrid(world: world, area: 'personal'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('999'),
        findsNWidgets(craftDefinitions.length + paperColors.length),
      );
      final scroll = find.byKey(const ValueKey('inventory-stock-scroll'));
      await tester.drag(scroll, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
