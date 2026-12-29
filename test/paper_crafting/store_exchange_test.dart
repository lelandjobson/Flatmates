import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/ui_theme.dart';
import 'package:flatmates/paper_crafting/inventory.dart';
import 'package:flatmates/paper_crafting/store_trade.dart';
import 'package:flatmates/paper_crafting/store_exchange.dart';
import 'package:flatmates/paper_crafting/shop_inventory_tray.dart';
import 'package:flatmates/paper_crafting/price_tag.dart';
import 'package:flatmates/paper_crafting/book_cover_flow.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import '../room_builder/view_test.dart' show app;
import 'library_test.dart' show showLibrary;
import 'paper_pack_test.dart' show showPacks;

RoomBuilderController tradeWorld() {
  final world = RoomBuilderController(paperGame: true);
  addTearDown(world.dispose);
  return world;
}

void main() {
  test(
    'ten-sheet sales refund full pack value, preserve remainders and undo',
    () {
      final world = tradeWorld();
      world.paper!.personal.paper['stripes'] = 27;
      const trade = StoreTrade('personal', paper: 'stripes');
      final before = world.encode(), coins = world.paper!.coins;
      expect(trade.available(world.paper!), 2);
      expect(world.editPaper((e) => trade.sell(e, 3)), isNotNull);
      expect(world.encode(), before);
      expect(world.editPaper((e) => trade.sell(e, 2)), isNull);
      expect(world.paper!.personal.paper['stripes'], 7);
      expect(world.paper!.coins, coins + 6);
      final saved = RoomBuilderController.fromJson(world.toJson());
      addTearDown(saved.dispose);
      expect(saved.encode(), world.encode());
      world.history(false);
      expect(world.encode(), before);
    },
  );

  test(
    'retired book purchases leave state intact; craft sale removes only stock',
    () {
      final world = tradeWorld();
      world.paper!.coins = 100;
      world.paper!.ownedBooks.add('lighting');
      world.paper!.unlocked.add('lamp');
      final legacy = world.encode();
      expect(world.buyShopItem('book/lighting'), isNotNull);
      expect(world.encode(), legacy);
      final item = CraftItem('leg', ['sage']);
      world.paper!.personal.inventory.add(item, 2);
      final trade = StoreTrade('personal', item: item);
      final price = trade.price;
      expect(price, greaterThan(0));
      expect(world.editPaper((e) => trade.sell(e, 1)), isNull);
      expect(world.paper!.personal.inventory.count(item), 1);
      expect(world.paper!.coins, 100 + price);
      final before = world.encode();
      expect(world.editPaper((e) => trade.sell(e, 2)), isNotNull);
      expect(world.encode(), before);
    },
  );

  testWidgets(
    'drag to store quotes batches, outside tap cancels, confirm exchanges atomically',
    (tester) async {
      final world = tradeWorld();
      world.paper!.personal.paper['white'] = 27;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                CraftInventoryGrid(world: world, area: 'personal'),
                StoreDropTarget(
                  world: world,
                  child: const SizedBox(
                    key: Key('store'),
                    width: 100,
                    height: 100,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      Future<void> drop() async {
        final start = tester.getCenter(
          find.byKey(const Key('paper-white')).hitTestable(),
        );
        final drag = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(0, 10));
        await tester.pump();
        await drag.moveTo(tester.getCenter(find.byKey(const Key('store'))));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
      }

      final before = world.encode();
      await drop();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('store-exchange-quantity')))
            .data,
        '10',
      );
      await tester.tap(find.byTooltip('More'));
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('store-exchange-quantity')))
            .data,
        '20',
      );
      expect(
        tester
            .widget<ShopPriceTag>(find.byKey(const Key('store-exchange-coins')))
            .coins,
        2,
      );
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-exchange')), findsNothing);
      expect(world.encode(), before);
      await drop();
      await tester.tap(find.text('All'));
      await tester.pump();
      final coins = world.paper!.coins;
      await tester.tap(find.byKey(const Key('store-exchange-confirm')));
      await tester.pumpAndSettle();
      expect(world.paper!.personal.paper['white'], 7);
      expect(world.paper!.coins, coins + 2);
      expect(find.byKey(const Key('store-exchange')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('room and crafting inventories can sell through the store tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = tradeWorld();
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    for (final crafting in [false, true]) {
      if (crafting) {
        await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
        await tester.pumpAndSettle();
        expect(find.byType(PaperCraftWorkspace), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Inventory').hitTestable());
      await tester.pumpAndSettle();
      final start = tester.getCenter(
        find.byKey(const Key('paper-white')).hitTestable(),
      );
      final drag = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(0, -10));
      await tester.pump();
      await drag.moveTo(
        tester.getCenter(find.byKey(const Key('room-side-tab-store'))),
      );
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-exchange')), findsOneWidget);
      final sheets = world.paper!.personal.paper['white']!,
          coins = world.paper!.coins;
      await tester.tap(find.byKey(const Key('store-exchange-confirm')));
      await tester.pumpAndSettle();
      expect(world.paper!.personal.paper['white'], sheets - 10);
      expect(world.paper!.coins, coins + 1);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('inventory shows two rows and snaps touch and wheel scrolling', (
    tester,
  ) async {
    final world = tradeWorld();
    for (var i = 0; i < 15; i++) {
      world.paper!.personal.inventory.add(CraftItem('leg', ['white'], '$i'));
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 320, child: ShopInventoryTray(world: world)),
        ),
      ),
    );
    final body = find.byKey(const Key('inventory-stock-body'));
    expect(tester.getSize(body).height, 96);
    expect(tester.widget<Scrollbar>(find.byType(Scrollbar)).thickness, 2);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
    await tester.drag(body, const Offset(0, -32));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels % 48, closeTo(0, .01));
    scroll.position.jumpTo(0);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(body),
        scrollDelta: const Offset(0, 25),
      ),
    );
    await tester.pumpAndSettle();
    expect(scroll.position.pixels % 48, closeTo(0, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'paper purchases arrive with one haptic; opening free books has no purchase effects',
    (tester) async {
      final world = tradeWorld();
      world.paper!.coins = 100;
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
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
      await showPacks(tester, world);
      await tester.tap(find.byKey(const Key('paper-buy-pack')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 370));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pump();
      expect(world.paper!.coins, 99);
      expect(haptics, ['HapticFeedbackType.mediumImpact']);
      expect(find.byKey(const Key('shop-purchase-arrival')), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await showLibrary(tester, world);
      await tester.tap(find.byKey(const Key('library-book-bedroom')));
      await tester.pumpAndSettle();
      expect(world.paper!.coins, 99);
      expect(world.paper!.ownedBooks, isEmpty);
      expect(find.byKey(const Key('inventory-book-bedroom')), findsNothing);
      expect(haptics.length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'fade is five percent per neighbor and adjustable preference survives save',
    (tester) async {
      final world = tradeWorld();
      expect(world.uiTheme.coverFlowOpacityStep, .05);
      await showLibrary(tester, world);
      double opacity(String id) => tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.byKey(ValueKey('library-volume-$id')),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      expect(opacity('bedroom'), 1);
      expect(opacity('lighting'), closeTo(.95, .0001));
      world.uiTheme.coverFlowOpacityStep = .1;
      await tester.pump();
      expect(opacity('lighting'), closeTo(.9, .0001));
      final saved = RoomUiTheme()..restore(world.uiTheme.toJson());
      expect(saved.coverFlowOpacityStep, .1);
      saved.restore({});
      expect(saved.coverFlowOpacityStep, .05);
      saved.dispose();
      expect(find.byType(BookCoverFlow), findsOneWidget);
    },
  );
}
