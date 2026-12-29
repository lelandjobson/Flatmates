import 'package:flatmates/paper_crafting/price_tag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/paper_crafting/shop.dart';
import 'package:flatmates/paper_crafting/library_area.dart';
import 'package:flatmates/paper_crafting/shop_inventory_tray.dart';
import 'package:flatmates/paper_crafting/store_exchange.dart';
import 'package:flatmates/rendering/scene_view.dart';
import '../room_builder/view_test.dart' show app, screenshot;
import 'visual_test_helpers.dart';
import 'paper_shop_helpers.dart';

void fillSlots(CraftSpace space) {
  for (
    var i = 0;
    space.occupiedInventorySlots < space.inventory.capacity;
    i++
  ) {
    expect(space.inventory.add(CraftItem('bed', null, 'fill-$i')), isTrue);
  }
}

void main() {
  setUpAll(loadCraftScreenshotFonts);

  test('each immediate purchase has one save notification and undo step', () {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    world.paper!.coins = 100;
    final before = world.encode();
    final white = world.paper!.personal.paper['white']!;
    var notifications = 0;
    world.addListener(() => notifications++);
    expect(world.buyPaper('white', 3), isNull);
    expect(world.paper!.coins, 97);
    expect(world.paper!.personal.paper['white'], white + 30);
    expect(notifications, 1);
    final afterPaper = world.encode();
    expect(world.buyPaper('gold', 1), isNull);
    expect(world.paper!.coins, 95);
    expect(world.paper!.ownedBooks, isEmpty);
    expect(notifications, 2);
    final restored = RoomBuilderController.fromJson(world.toJson());
    addTearDown(restored.dispose);
    expect(restored.encode(), world.encode());
    world.history(false);
    expect(world.encode(), afterPaper);
    world.history(false);
    expect(world.encode(), before);
    world.history(true);
    world.history(true);
    expect(world.paper!.coins, 95);
    expect(world.paper!.ownedBooks, isEmpty);
  });

  test(
    'invalid, retired, busy and unaffordable purchases leave state unchanged',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final before = world.encode();
      for (final (id, count) in [
        ('unknown', 1),
        ('paper/white', 0),
        ('paper/white', -1),
        ('paper/white', 10000),
        ('book/bedroom', 2),
        ('book/bedroom', 1),
      ]) {
        expect(world.buyShopItem(id, quantity: count), isNotNull);
        expect(world.encode(), before);
        expect(world.canUndo, false);
      }
      world.paper!.coins = 100;
      final owned = world.encode();
      expect(world.buyShopItem('book/bedroom'), 'Item is no longer available');
      expect(world.encode(), owned);
      world.productionBusy = true;
      expect(world.buyPaper('white', 1), 'Wait for the phase to finish saving');
      expect(world.encode(), owned);
    },
  );

  test(
    'paper shares displayed slots with crafts; matching colors can stack',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      fillSlots(world.paper!.personal);
      final before = world.encode();
      expect(world.paperShopIssue('paper/cobalt'), 'Inventory full');
      expect(world.buyPaper('cobalt', 1), 'Inventory full');
      expect(world.encode(), before);
      expect(world.canUndo, false);
      final white = world.paper!.personal.paper['white']!;
      expect(world.buyPaper('white', 2), isNull);
      expect(world.paper!.personal.paper['white'], white + 20);
      expect(world.paper!.personal.occupiedInventorySlots, 16);
      // Legacy book ownership does not occupy stock slots.
      world.paper!.ownedBooks.add('lighting');
      expect(world.buyPaper('white', 1), isNull);
      expect(world.paper!.personal.occupiedInventorySlots, 16);
    },
  );

  test(
    'a new color consumes the last slot and freed space becomes available',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      fillSlots(world.paper!.personal);
      world.paper!.personal.inventory.stacks.removeLast();
      world.paper!.personal.paper['cobalt'] = 0;
      expect(world.buyPaper('cobalt', 3), isNull);
      expect(world.paper!.personal.paper['cobalt'], 30);
      expect(world.paper!.personal.occupiedInventorySlots, 16);
      final full = world.encode();
      expect(world.buyPaper('gold', 1), 'Inventory full');
      expect(world.encode(), full);
      world.editPaper((e) {
        e.personal.paper['cobalt'] = 0;
        return null;
      });
      expect(world.buyPaper('gold', 1), isNull);
      expect(world.paper!.personal.occupiedInventorySlots, 16);
    },
  );

  test(
    'migration overflow counts as occupied space and cannot be bought into',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      fillSlots(world.paper!.personal);
      world.paper!.personal.inventory.overflow.add(
        ItemStack(CraftItem('bed'), 1),
      );
      final before = world.encode();
      expect(world.buyPaper('white', 1), 'Inventory full');
      expect(world.buyPaper('cobalt', 1), 'Inventory full');
      expect(world.encode(), before);
    },
  );

  test(
    'emergency supplies require a slot and cannot be repeatedly claimed',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 0;
      world.paper!.personal.paper.clear();
      fillSlots(world.paper!.personal);
      final before = world.encode();
      expect(world.emergencyPaper(), 'Inventory full');
      expect(world.encode(), before);
      world.paper!.personal.inventory.stacks.removeLast();
      expect(world.emergencyPaper(), isNull);
      expect(world.paper!.personal.paper['white'], 1);
      expect(world.paper!.coins, 0);
      expect(world.emergencyPaper(), 'Supplies are not needed');
    },
  );

  testWidgets(
    'single taps buy once after departure and stop when funds run out',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 2;
      final before = world.paper!.personal.paper['white']!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaperShop(world: world, onClose: () {}),
          ),
        ),
      );
      final white = find.byKey(const Key('paper-buy-pack'));

      for (var count = 1; count <= 2; count++) {
        await tapPaper(tester);
        expect(world.paper!.personal.paper['white'], before + (count - 1) * 10);
        expect(tester.widget<GestureDetector>(white).onTap, isNull);
        await tester.pump(const Duration(milliseconds: 380));
        expect(world.paper!.personal.paper['white'], before + count * 10);
        await tester.pumpAndSettle();
      }
      expect(world.paper!.coins, 0);
      expect(tester.widget<GestureDetector>(white).onTap, isNull);
      expect(find.byKey(const Key('shop-checkout')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('full inventory disables purchases and stale taps revalidate', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PaperShop(world: world, onClose: () {}),
        ),
      ),
    );
    for (var i = 0; i < 2; i++) {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(
            find.byKey(const ValueKey('paper-stack-basic')),
          ),
          scrollDelta: const Offset(0, 70),
        ),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('Red'), findsOneWidget);
    final red = find.byKey(const Key('paper-buy-pack'));
    final staleTap = tester.widget<GestureDetector>(red).onTap!;
    world.editPaper((e) {
      fillSlots(e.personal);
      return null;
    });
    await tester.pump();
    expect(tester.widget<GestureDetector>(red).onTap, isNull);
    expect(
      tester.widget<Text>(find.byKey(const Key('paper-purchase-issue'))).data,
      'Inventory full',
    );
    final before = world.encode();
    staleTap();
    await tester.pump();
    expect(world.encode(), before);
    world.editPaper((e) {
      e.personal.inventory.stacks.removeLast();
      return null;
    });
    await tester.pump();
    expect(tester.widget<GestureDetector>(red).onTap, isNotNull);
    await tapPaper(tester);
    await tester.pumpAndSettle();
    expect(world.paper!.personal.paper['red'], 10);
    expect(world.paper!.personal.occupiedInventorySlots, 16);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('emergency store buys directly and returns to paper on mobile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    world.paper!.coins = 0;
    world.paper!.personal.paper['white'] = 0;
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('room-side-tab-store')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('shop-category-supplies')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shop-category-supplies')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shop-item-supplies')));
    await tester.pumpAndSettle();
    expect(world.paper!.personal.paper['white'], 1);
    expect(world.paper!.coins, 0);
    expect(find.byKey(const Key('shop-category-supplies')), findsNothing);
    expect(find.byKey(const Key('paper-buy-pack')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PaperShop), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'icon header centers the wallet and unaffordable prices turn red without an alert',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaperShop(world: world, onClose: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Paper'), findsNothing);
      expect(find.text('Library'), findsNothing);
      expect(find.byKey(const Key('shop-category-tabs')), findsNothing);
      expect(find.byTooltip('Library'), findsNothing);
      expect(find.byKey(const Key('shop-inventory-space')), findsNothing);
      final balance = find
          .ancestor(
            of: find.byKey(const Key('shop-wallet')),
            matching: find.byType(Row),
          )
          .first;
      expect(tester.getCenter(balance).dx, closeTo(160, .01));
      final tag = find.descendant(
        of: find.byKey(const Key('paper-buy-pack')),
        matching: find.byType(ShopPriceTag),
      );
      expect(tester.widget<ShopPriceTag>(tag).affordable, isFalse);
      expect(
        tester
            .widget<Icon>(
              find.descendant(of: tag, matching: find.byIcon(Icons.toll)),
            )
            .color,
        ShopPriceTag.unaffordable,
      );
      expect(
        tester
            .widget<Text>(find.descendant(of: tag, matching: find.byType(Text)))
            .style!
            .color,
        ShopPriceTag.unaffordable,
      );
      expect(find.text('Not enough coins'), findsNothing);
      world.editPaper((e) {
        e.coins = 1;
        return null;
      });
      await tester.pumpAndSettle();
      expect(tester.widget<ShopPriceTag>(tag).affordable, isTrue);
      expect(
        tester
            .widget<Icon>(
              find.descendant(of: tag, matching: find.byIcon(Icons.toll)),
            )
            .color,
        ShopPriceTag.gold,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('store buys directly without moving the world at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 100;
      final paperBefore = world.paper!.personal.paper['white']!;
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final target = scene.camera!.target.clone();
      final viewport = tester.getRect(find.byType(SceneView));
      final storeTab = find.byKey(const Key('room-side-tab-store'));
      final tabTop = tester.getTopLeft(storeTab).dy;
      Color? tabColor(Finder tab) => tester
          .widget<Material>(
            find.ancestor(of: tab, matching: find.byType(Material)).first,
          )
          .color;
      final storeColor = tabColor(storeTab);
      final libraryColor = tabColor(
        find.byKey(const Key('room-side-tab-library')),
      );
      expect(storeColor, isNot(libraryColor));
      await screenshot(tester, 'room-left-tabs-${size.width.toInt()}');
      await tester.tap(storeTab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getRect(find.byType(PaperShop)).left, lessThan(0));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(SceneView)), viewport);
      expect(scene.camera!.target, target);
      final panel = tester.getRect(find.byType(PaperShop));
      expect(find.byKey(const Key('shop-close')), findsNothing);
      expect(
        find.byKey(const ValueKey('craft-area-tab-personal')).hitTestable(),
        findsNothing,
      );
      final dismissTab = find.byKey(const Key('room-side-tab-store-close'));
      expect(tester.getRect(dismissTab).right, closeTo(panel.right, .01));
      expect(tester.getRect(dismissTab).top, closeTo(tabTop, .01));
      expect(tabColor(dismissTab), storeColor);
      expect(find.byKey(const ValueKey('paper-stack-basic')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('paper-selected-name'))).data,
        'White',
      );
      expect(find.text('10 sheets'), findsOneWidget);
      await screenshot(tester, 'store-direct-paper-${size.width.toInt()}');
      await tapPaper(tester);
      await tester.pumpAndSettle();
      expect(world.paper!.coins, 99);
      expect(world.paper!.personal.paper['white'], paperBefore + 10);
      expect(find.byKey(const Key('paper-replacement')), findsNothing);
      expect(find.byKey(const Key('shop-category-library')), findsNothing);
      await tester.tap(dismissTab);
      await tester.pumpAndSettle();
      final libraryTab = find.byKey(const Key('room-side-tab-library'));
      expect(tester.getRect(libraryTab).left, tester.getRect(storeTab).left);
      expect(
        tester.getRect(libraryTab).top,
        tester.getRect(storeTab).bottom + 18,
      );
      await tester.tap(libraryTab);
      await tester.pumpAndSettle();
      expect(find.byType(PaperShop), findsNothing);
      expect(find.byType(LibraryArea), findsOneWidget);
      expect(find.byKey(const Key('library-close')), findsNothing);
      expect(find.byKey(const Key('shop-wallet')), findsNothing);
      expect(find.byType(ShopInventoryTray), findsNothing);
      expect(find.byType(StoreDropTarget), findsNothing);
      await screenshot(tester, 'library-flow-area-${size.width.toInt()}');
      final libraryDismiss = find.byKey(
        const Key('room-side-tab-library-close'),
      );
      expect(tester.getRect(libraryDismiss).top, closeTo(tabTop + 82, .01));
      expect(tabColor(libraryDismiss), libraryColor);
      await tester.tap(find.byKey(const Key('library-book-bedroom')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(world.paper!.coins, 99);
      expect(world.paper!.ownedBooks, isEmpty);
      expect(world.paper!.unlocked, isNot(contains('twinBed')));
      expect(find.byKey(const Key('library-buy-book')), findsNothing);
      await screenshot(tester, 'room-library-${size.width.toInt()}');
      expect(libraryDismiss, findsNothing);
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('library-reader-backdrop'))) +
            const Offset(12, 12),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(libraryDismiss, findsOneWidget);
      await tester.tap(libraryDismiss);
      await tester.pumpAndSettle();
      await tester.tap(storeTab);
      await tester.pumpAndSettle();
      expect(world.paper!.coins, 99);
      expect(world.paper!.personal.paper['white'], paperBefore + 10);
      expect(find.byKey(const Key('shop-category-cart')), findsNothing);
      expect(find.byKey(const Key('shop-checkout')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PaperShop), findsNothing);
      expect(scene.camera!.target, target);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
