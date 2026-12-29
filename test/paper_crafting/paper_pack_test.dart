import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/paper_pack.dart';
import 'package:flatmates/paper_crafting/shop.dart';
import 'package:flatmates/room_builder/controller.dart';
import '../room_builder/view_test.dart' show screenshot;
import 'paper_shop_helpers.dart';
import 'visual_test_helpers.dart';

Future<void> showPacks(
  WidgetTester tester,
  RoomBuilderController world, {
  bool reduced = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: tester.view.physicalSize,
          disableAnimations: reduced,
        ),
        child: RepaintBoundary(
          key: const Key('capture'),
          child: Scaffold(
            body: PaperShop(world: world, onClose: () {}),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadCraftScreenshotFonts);
  test(
    'labels use the stronger contrast and patterned sheets have white bases',
    () {
      for (final paper in paperColors.keys) {
        final ink = paperPackInk(paper);
        final l = paperColors[paper]!.computeLuminance();
        final contrast = ink == Colors.black
            ? (l + .05) / .05
            : 1.05 / (l + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
      expect(paperPackInk('charcoal'), Colors.white);
      expect(paperPackInk('white'), Colors.black);
      for (final paper in ['stripes', 'dots', 'gingham']) {
        expect(paperColors[paper], Colors.white);
      }
    },
  );

  testWidgets(
    'purchase exits left, commits once, then grows the underlying pack',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await showPacks(tester, world);
      final before = world.encode(),
          sheets = world.paper!.personal.paper['white']!;
      final stalePurchase = tester
          .widget<GestureDetector>(find.byKey(const Key('paper-buy-pack')))
          .onTap!;
      await tapPaper(tester);
      expect(world.encode(), before);
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('paper-replacement')))
            .transform
            .entry(0, 0),
        .9,
      );
      stalePurchase();
      stalePurchase();
      await tester.pump(const Duration(milliseconds: 180));
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('paper-departure')))
            .transform
            .entry(0, 3),
        lessThan(0),
      );
      expect(world.encode(), before);
      await screenshot(tester, 'paper-pack-departing');
      await tester.pump(const Duration(milliseconds: 200));
      expect(world.paper!.personal.paper['white'], sheets + 10);
      expect(world.paper!.coins, 19);
      await tester.pump(const Duration(milliseconds: 90));
      final growth = tester
          .widget<Transform>(find.byKey(const Key('paper-replacement')))
          .transform
          .entry(0, 0);
      expect(growth, greaterThan(.9));
      expect(growth, lessThan(1));
      await screenshot(tester, 'paper-pack-growing');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('paper-replacement')), findsNothing);
      world.history(false);
      expect(world.encode(), before);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'leaving before delivery cancels; late insufficient funds returns the pack',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await showPacks(tester, world);
      final before = world.encode();
      await tapPaper(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const Key('paper-collection-next')));
      await tester.pumpAndSettle();
      expect(world.encode(), before);
      await tester.tap(find.byKey(const Key('paper-collection-previous')));
      await tester.pumpAndSettle();
      await tapPaper(tester);
      world.paper!.coins = 0;
      await tester.pumpAndSettle();
      expect(world.paper!.personal.paper['white'], 36);
      expect(find.text('Not enough coins'), findsNothing);
      world.paper!.coins = 20;
      await tester.pumpWidget(const SizedBox());
      await showPacks(tester, world);
      await tapPaper(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      expect(world.encode(), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collection labels grow with fractional page position and labels stay on center packs',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await showPacks(tester, world);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byKey(const Key('paper-selected-name')), findsOneWidget);
      expect(find.text('10 sheets'), findsOneWidget);
      double scale(int index) => tester
          .widget<Transform>(
            find.byKey(ValueKey('collection-name-scale-$index')),
          )
          .transform
          .entry(0, 0);
      expect(scale(3000), 1);
      expect(scale(3001), .76);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('paper-collections'))),
      );
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-95, 0));
      await tester.pump();
      expect(scale(3000), lessThan(1));
      expect(scale(3001), greaterThan(.76));
      await screenshot(tester, 'paper-collection-name-transition');
      await gesture.cancel();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paper-collection-previous')));
      await tester.pumpAndSettle();
      await screenshot(tester, 'paper-monochrome-wrapped');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'reduced motion purchases immediately without a departing widget',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await showPacks(tester, world, reduced: true);
      await tapPaper(tester);
      expect(world.paper!.personal.paper['white'], 46);
      expect(find.byKey(const Key('paper-departure')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );
}
