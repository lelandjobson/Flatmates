import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/paper_crafting/shop.dart';
import 'package:flatmates/paper_crafting/shop_catalog.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/ui/game/control_set_switcher.dart';
import '../room_builder/view_test.dart' show app, screenshot;
import 'visual_test_helpers.dart';

void main() {
  setUpAll(loadCraftScreenshotFonts);

  test('checkout is one atomic purchase with one undo, including unlocks', () {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    world.paper!.coins = 100;
    final before = world.encode();
    var notifications = 0;
    world.addListener(() => notifications++);
    expect(
      world.checkoutPaperShop({
        'paper/white': 3,
        'paper/rose': 2,
        'blueprint/twinBed': 1,
      }),
      isNull,
    );
    expect(world.paper!.coins, 68);
    expect(world.paper!.unlocked, contains('twinBed'));
    expect(notifications, 1);
    world.history(false);
    expect(world.encode(), before);
    world.history(true);
    expect(world.paper!.coins, 68);
    expect(world.paper!.unlocked, contains('twinBed'));
  });

  test(
    'invalid, duplicate, owned and unaffordable orders never partly buy',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      final before = world.encode();
      for (final order in <Map<String, int>>[
        {},
        {'paper/white': 1, 'unknown': 1},
        {'paper/white': 0},
        {'paper/white': -1},
        {'paper/white': 10000},
        {'paper/white': 1, 'blueprint/twinBed': 2},
        {'paper/white': 1, 'blueprint/twinBed': 1},
      ]) {
        expect(world.checkoutPaperShop(order), isNotNull);
        expect(world.encode(), before);
        expect(world.canUndo, false);
      }
      world.paper!.coins = 100;
      world.paper!.unlock('twinBed');
      final owned = world.encode();
      expect(
        world.checkoutPaperShop({'paper/rose': 2, 'blueprint/twinBed': 1}),
        'Blueprint already owned',
      );
      expect(world.encode(), owned);
      world.productionBusy = true;
      expect(world.checkoutPaperShop({'paper/white': 1}), isNotNull);
      expect(world.encode(), owned);
    },
  );

  test('emergency supplies use checkout and cannot be repeatedly claimed', () {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    world.paper!.coins = 0;
    world.paper!.personal.paper['white'] = 0;
    expect(world.checkoutPaperShop({'supplies': 1}), isNull);
    expect(world.paper!.personal.paper['white'], 1);
    expect(world.checkoutPaperShop({'supplies': 1}), 'Supplies are not needed');
  });

  testWidgets(
    'unaffordable carts can be removed; emergency store fits mobile',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 1;
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-side-tab-store')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-category-blueprints')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-item-blueprint/twinBed')));
      await tester.pumpAndSettle();
      expect(find.text('Not enough coins'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('shop-checkout')))
            .onPressed,
        isNull,
      );
      expect(world.paper!.coins, 1);
      await tester.tap(find.byKey(const Key('shop-minus')));
      await tester.pumpAndSettle();
      expect(find.text('Total 0'), findsOneWidget);
      expect(find.text('Not enough coins'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('shop-category-cart')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-category-cart')));
      await tester.pumpAndSettle();
      expect(find.text('0 items'), findsOneWidget);
      world.editPaper((e) {
        e.coins = 0;
        e.personal.paper['white'] = 0;
        return null;
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-category-supplies')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-item-supplies')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-checkout')));
      await tester.pumpAndSettle();
      expect(world.paper!.personal.paper['white'], 1);
      expect(world.paper!.coins, 0);
      expect(find.byKey(const Key('shop-category-supplies')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PaperShop), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('rapid double taps and item X remove only that cart line', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    final before = world.encode();
    final cart = PaperShopCart();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PaperShop(world: world, cart: cart, onClose: () {}),
        ),
      ),
    );
    final white = find.byKey(const Key('shop-item-paper/white'));
    final rose = find.byKey(const Key('shop-item-paper/rose'));
    await tester.tap(white);
    await tester.pump();
    expect(cart.quantities['paper/white'], 1);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(white);
    await tester.pump();
    expect(cart.quantities, isEmpty);
    expect(find.byKey(const Key('shop-selected-item-title')), findsNothing);
    await tester.tap(white);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(white);
    await tester.pump();
    expect(cart.quantities['paper/white'], 1);
    await tester.tap(rose);
    await tester.pump();
    await tester.tap(find.byKey(const Key('shop-remove-paper/white')));
    await tester.pump();
    expect(cart.quantities, {'paper/rose': 1});
    expect(
      tester
          .widget<Text>(find.byKey(const Key('shop-selected-item-title')))
          .data,
      'Rose',
    );
    await tester.ensureVisible(find.byKey(const Key('shop-category-cart')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shop-category-cart')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('shop-remove-paper/rose')));
    await tester.pump();
    expect(cart.quantities, isEmpty);
    expect(find.text('0 items'), findsOneWidget);
    expect(world.encode(), before);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('store slides in, edits basket and checks out at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 100;
      final paperBefore = Map.of(world.paper!.personal.paper);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final target = scene.camera!.target.clone();
      final viewport = tester.getRect(find.byType(SceneView));
      expect(
        tester
            .widget<ControlSetSwitcher>(find.byType(ControlSetSwitcher))
            .sets
            .map((s) => s.label),
        isNot(contains('Shop')),
      );
      final storeTab = find.byKey(const Key('room-side-tab-store'));
      expect(tester.getRect(storeTab).left, 0);
      final tabTop = tester.getTopLeft(storeTab).dy;
      await tester.tap(storeTab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getRect(find.byType(PaperShop)).left, lessThan(0));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(SceneView)), viewport);
      expect(scene.camera!.target, target);
      final panel = tester.getRect(find.byType(PaperShop));
      final close = find.byKey(const Key('shop-close'));
      expect(tester.getRect(close).left, closeTo(panel.left + 8, .01));
      expect(tester.getRect(close).top, closeTo(panel.top + 8, .01));
      final dismissTab = find.byKey(const Key('room-side-tab-store-close'));
      expect(tester.getRect(dismissTab).left, closeTo(panel.right, .01));
      expect(tester.getRect(dismissTab).top, closeTo(tabTop, .01));
      final categoryTitle = find.byKey(const Key('shop-category-title'));
      expect(tester.widget<Text>(categoryTitle).data, 'Paper');
      expect(
        tester.getRect(categoryTitle).bottom,
        lessThan(
          tester.getRect(find.byKey(const Key('shop-category-paper'))).top,
        ),
      );
      final swatch = find.byKey(const Key('shop-paper-swatch-white'));
      final swatchBounds = tester.getRect(swatch);
      expect(swatchBounds.width, closeTo(swatchBounds.height, .01));
      expect(
        (tester.widget<DecoratedBox>(swatch).decoration as BoxDecoration)
            .gradient,
        isA<LinearGradient>(),
      );
      final title = find.byKey(const Key('shop-item-title-paper/white'));
      expect(tester.widget<Text>(title).data, 'White');
      expect(tester.getRect(title).bottom, lessThan(swatchBounds.top));
      await screenshot(tester, 'store-paper-${size.width.toInt()}');
      final white = find.byKey(const Key('shop-item-paper/white'));
      await tester.tap(white);
      await tester.pumpAndSettle();
      expect(world.paper!.coins, 100);
      expect(find.text('Total 1'), findsOneWidget);
      final selectedTitle = find.byKey(const Key('shop-selected-item-title'));
      final quantityControl = find.byKey(const Key('shop-quantity'));
      expect(tester.widget<Text>(selectedTitle).data, 'White');
      expect(
        tester.getRect(selectedTitle).bottom,
        lessThan(tester.getRect(quantityControl).top),
      );
      expect(
        tester.getCenter(selectedTitle).dx,
        closeTo(tester.getCenter(quantityControl).dx, .01),
      );
      await screenshot(tester, 'store-selected-${size.width.toInt()}');
      await tester.tap(find.byKey(const Key('shop-plus')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-quantity')));
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('shop-quantity-input'));
      expect(
        tester.widget<TextField>(input).keyboardType,
        TextInputType.number,
      );
      await tester.enterText(input, '10000');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('shop-quantity-apply')))
            .onPressed,
        isNull,
      );
      await tester.enterText(input, '7');
      await tester.pump();
      await tester.tap(find.byKey(const Key('shop-quantity-apply')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-minus')));
      await tester.pumpAndSettle();
      await tester.tap(white);
      await tester.pumpAndSettle();
      expect(find.text('Total 6'), findsOneWidget);
      final rose = find.byKey(const Key('shop-item-paper/rose'));
      await tester.ensureVisible(rose);
      await tester.pumpAndSettle();
      await tester.tap(rose);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-category-blueprints')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-item-blueprint/twinBed')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<IconButton>(find.byKey(const Key('shop-plus'))).onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('shop-quantity')))
            .onPressed,
        isNull,
      );
      expect(find.text('Total 33'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('shop-category-cart')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-category-cart')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(categoryTitle).data, 'Cart');
      expect(find.byKey(const Key('shop-item-paper/white')), findsOneWidget);
      expect(find.byKey(const Key('shop-item-paper/rose')), findsOneWidget);
      await screenshot(tester, 'store-cart-${size.width.toInt()}');
      await tester.tap(dismissTab);
      await tester.pumpAndSettle();
      expect(world.paper!.coins, 100);
      await tester.tap(storeTab);
      await tester.pumpAndSettle();
      expect(find.text('Total 33'), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop-checkout')));
      await tester.pumpAndSettle();
      expect(world.paper!.coins, 67);
      expect(
        world.paper!.personal.paper['white'],
        (paperBefore['white'] ?? 0) + 6,
      );
      expect(
        world.paper!.personal.paper['rose'],
        (paperBefore['rose'] ?? 0) + 1,
      );
      expect(world.paper!.unlocked, contains('twinBed'));
      expect(find.byKey(const Key('shop-purchased')), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('shop-checkout')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const Key('shop-category-blueprints')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InkWell>(
              find.byKey(const Key('shop-item-blueprint/twinBed')),
            )
            .onTap,
        isNull,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PaperShop), findsNothing);
      expect(scene.camera!.target, target);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
