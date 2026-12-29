import 'package:flatmates/paper_crafting/paper_cover_flow.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/shop.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/shop_catalog.dart';
import 'package:flatmates/paper_crafting/paper_swatch.dart';
import 'package:flatmates/paper_crafting/paper_flow_layout.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_settings.dart';
import '../room_builder/view_test.dart' show screenshot;
import 'visual_test_helpers.dart';
import 'paper_shop_helpers.dart';

void main() {
  setUpAll(loadCraftScreenshotFonts);
  testWidgets('reopening the store restores the browsed collection and paper', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    world.rememberShopPaper('sage');
    Widget shop() => MaterialApp(
      home: Scaffold(
        body: PaperShop(world: world, onClose: () {}),
      ),
    );
    await tester.pumpWidget(shop());
    await tester.pumpAndSettle();
    expect(find.text('Sage'), findsOneWidget);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(
          find.byKey(const ValueKey('paper-stack-pastel')),
        ),
        scrollDelta: const Offset(0, 70),
      ),
    );
    await tester.pumpAndSettle();
    final selected = world.lastShopPaper;
    expect(selected, isNot('sage'));
    final label = tester
        .widget<Text>(find.byKey(const Key('paper-selected-name')))
        .data;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(shop());
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('paper-selected-name'))).data,
      label,
    );
    expect(world.lastShopPaper, selected);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'paper packs grant ten sheets atomically and preserve patterned stock',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 100;
      final before = world.toJson()..remove('lastShopPaper');
      final sage = world.paper!.personal.paper['sage'] ?? 0;
      expect(world.buyShopItem('paper/stripes', quantity: 2), isNull);
      expect(world.paper!.personal.paper['stripes'], 20);
      world.history(false);
      expect(world.toJson()..remove('lastShopPaper'), before);
      world.history(true);
      expect(world.buyShopItem('paper/sage'), isNull);
      expect(world.paper!.personal.paper['sage'], sage + 10);
      expect(world.paper!.coins, 92);
      final restored = RoomBuilderController.fromJson(
        jsonDecode(world.encode()),
      );
      addTearDown(restored.dispose);
      expect(restored.paper!.personal.paper['stripes'], 20);
      expect(
        PaperCraftEngine(
          restored.paper!,
          restored.paper!.personal,
        ).addSheet('stripes', Offset.zero),
        isNull,
      );
      expect(restored.paper!.personal.nodes.last.color, 'stripes');
      expect(restored.paper!.personal.paper['stripes'], 19);
      world.paperFlowAngle.value = 55;
      world.paperFlowRange.value = 4;
      RoomDevSettings.apply(
        RoomDevSettings.capture(world, null),
        restored,
        null,
      );
      expect(restored.paperFlowAngle.value, 55);
      expect(restored.paperFlowRange.value, 4);
      final papers = paperCollections.expand((c) => c.papers).toList();
      expect(papers.toSet().length, papers.length);
      for (final paper in papers) {
        expect(paperShopItems['paper/$paper']!.packSize, 10);
      }
    },
  );

  test(
    'face-on center, mirrored fans and physical thickness share one projection',
    () {
      final layout = PaperFlowLayout(const Size(390, 600));
      expect(layout.side, closeTo(390 * .66 * 2 / 3, 1e-9));
      final center = layout.pose(0),
          above = layout.pose(-1),
          below = layout.pose(1);
      expect(center.angle, 90);
      expect(center.bounds.size, Size.square(layout.side));
      expect(above.angle, 25);
      expect(below.angle, 25);
      expect(above.transform.entry(2, 1), greaterThan(0));
      expect(below.transform.entry(2, 1), lessThan(0));
      expect(above.depth, below.depth);
      expect(below.depth, lessThan(center.depth));
      expect(
        above.projectedBounds.bottom,
        closeTo(-below.projectedBounds.top, 1e-8),
      );
      expect(
        below.projectedBounds.top - center.projectedBounds.bottom,
        closeTo(layout.gap, 1e-8),
      );
      expect(layout.thickness, greaterThanOrEqualTo(3));
      expect((below.back.first - below.front.first).distance, greaterThan(2));
    },
  );

  test(
    'incoming sheets stay underneath each stack throughout the exchange',
    () {
      for (final angle in [15.0, 25.0, 45.0, 65.0, 85.0]) {
        for (final range in [1.0, 3.0, 5.0]) {
          final layout = PaperFlowLayout(
            const Size(320, 420),
            neighborAngle: angle,
            range: range,
          );
          for (var step = 0; step <= 100; step++) {
            final focus = step / 100;
            final layers = layout.layers(focus);
            for (var i = 1; i < layers.length; i++) {
              expect(
                layers[i].pose.distance.abs(),
                greaterThanOrEqualTo(layers[i - 1].pose.distance.abs()),
              );
            }
            for (final direction in [-1, 1]) {
              final stack = layers
                  .where((layer) => layer.pose.distance.sign == direction)
                  .toList();
              // Later children paint on top and receive overlapping taps first.
              expect(
                stack.first.pose.distance.abs(),
                lessThan(stack.last.pose.distance.abs()),
              );
            }
            expect(
              layout
                  .pose(-focus)
                  .projectedBounds
                  .overlaps(layout.pose(1 - focus).projectedBounds),
              false,
              reason: 'angle $angle, range $range, focus $focus',
            );
            final prior = layout.pose(.5 - .0001),
                next = layout.pose(.5 + .0001);
            expect((next.offset - prior.offset).abs(), lessThan(.1));
            expect((next.angle - prior.angle).abs(), lessThan(.1));
          }
        }
      }
    },
  );

  test(
    'old center-angle settings migrate while new neighbor angles round trip',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      RoomDevSettings.apply(
        {
          'version': 1,
          'world': {'paperFlowAngle': 40},
        },
        world,
        null,
      );
      expect(world.paperFlowAngle.value, 25);
      world.paperFlowAngle.value = 32;
      final saved = RoomDevSettings.capture(world, null);
      world.paperFlowAngle.value = 10;
      RoomDevSettings.apply(saved, world, null);
      expect(world.paperFlowAngle.value, 32);
    },
  );

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets(
      'wrapping collections and vertical papers fit $size and buy packs',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController(paperGame: true);
        addTearDown(world.dispose);
        world.paper!.coins = 100;
        final before = world.paper!.personal.paper['white'] ?? 0;
        await tester.pumpWidget(
          MaterialApp(
            home: RepaintBoundary(
              key: const Key('capture'),
              child: Scaffold(
                body: PaperShop(world: world, onClose: () {}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Basic colors'), findsOneWidget);
        expect(find.text('White'), findsOneWidget);
        expect(find.text('10 sheets'), findsOneWidget);
        expect(find.byType(Scrollbar), findsOneWidget);
        final tilt = tester.widget<Transform>(
          find.byKey(const ValueKey('paper-tilt-0')),
        );
        expect(tilt.transform.entry(1, 1), closeTo(1, 1e-7));
        await screenshot(tester, 'paper-flow-basic-${size.width.toInt()}');
        await tapPaper(tester);
        await tester.pumpAndSettle();
        expect(world.paper!.personal.paper['white'], before + 10);
        expect(world.paper!.coins, 99);
        final stack = find.byKey(const ValueKey('paper-stack-basic'));
        await tester.fling(stack, const Offset(0, 90), 400);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('paper-selected-name')))
              .data,
          isNot('White'),
        );
        final paper = tester
            .widget<Text>(find.byKey(const Key('paper-selected-name')))
            .data;
        await tester.tap(find.byKey(const Key('paper-collection-previous')));
        await tester.pumpAndSettle();
        expect(find.text('Patterned'), findsOneWidget);
        expect(find.text('Stripes'), findsOneWidget);
        await screenshot(tester, 'paper-flow-patterned-${size.width.toInt()}');
        await tapPaper(tester);
        await tester.pumpAndSettle();
        expect(world.paper!.personal.paper['stripes'], 10);
        await tester.tap(find.byKey(const Key('paper-collection-next')));
        await tester.pumpAndSettle();
        expect(find.text('Basic colors'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('paper-selected-name')))
              .data,
          paper,
        );
        await tester.drag(
          find.byKey(const Key('paper-collections')),
          Offset(-size.width * .7, 0),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pastel'), findsOneWidget);
        world.paperFlowAngle.value = 65;
        world.paperFlowRange.value = 2;
        await tester.pumpAndSettle();
        final tilted = tester.widget<Transform>(
          find.byKey(const ValueKey('paper-tilt-1')),
        );
        expect(
          tilted.transform.entry(1, 1),
          closeTo(math.sin(65 * math.pi / 180), 1e-7),
        );
        await screenshot(tester, 'paper-flow-pastel-${size.width.toInt()}');
        expect(
          find
              .descendant(
                of: find.byType(PaperCoverFlow),
                matching: find.byType(PaperSwatch),
              )
              .evaluate()
              .length,
          lessThanOrEqualTo(16),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'mouse scroll selects without buying, and unaffordable packs are disabled',
    (tester) async {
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
      final before = world.toJson()..remove('lastShopPaper');
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(
            find.byKey(const ValueKey('paper-stack-basic')),
          ),
          scrollDelta: const Offset(0, 70),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Charcoal'), findsOneWidget);
      expect(world.toJson()..remove('lastShopPaper'), before);
      expect(
        tester
            .widget<GestureDetector>(find.byKey(const Key('paper-buy-pack')))
            .onTap,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'paper tilt tracks dragging and range controls neighboring sheets',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaperShop(world: world, onClose: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      double tilt(int index) => tester
          .widget<Transform>(find.byKey(ValueKey('paper-tilt-$index')))
          .transform
          .entry(1, 1);
      final before = world.toJson()..remove('lastShopPaper');
      final mainTilt = tilt(0), neighborTilt = tilt(1);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('paper-stack-basic'))),
      );
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      expect(tilt(0), lessThan(mainTilt));
      expect(tilt(1), greaterThan(neighborTilt));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tilt(0), closeTo(mainTilt, 1e-7));
      world.paperFlowRange.value = 1;
      await tester.pump();
      expect(tilt(1), closeTo(math.sin(25 * math.pi / 180), 1e-7));
      expect(tilt(2), closeTo(math.sin(2 * math.pi / 180), 1e-7));
      await tester.tap(find.byKey(const ValueKey('paper-tilt-1')));
      await tester.pumpAndSettle();
      expect(find.text('Charcoal'), findsOneWidget);
      expect(tilt(1), closeTo(mainTilt, 1e-7));
      expect(world.toJson()..remove('lastShopPaper'), before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'paper collections remain usable with large text and reduced motion',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: PaperShop(world: world, onClose: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paper-collection-next')));
      await tester.pumpAndSettle();
      expect(find.text('Pastel'), findsOneWidget);
      expect(
        find.byKey(const Key('paper-buy-pack')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('each sheet retracts continuously while the next pulls forward', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: const Key('capture'),
          child: Scaffold(
            body: PaperShop(world: world, onClose: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final stack = find.byKey(const ValueKey('paper-stack-basic'));
    final layout = PaperFlowLayout(tester.getSize(stack));
    final gesture = await tester.startGesture(tester.getCenter(stack));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    double depth(int index) => tester
        .widget<Transform>(find.byKey(ValueKey('paper-tilt-$index')))
        .transform
        .entry(2, 3);
    var outgoingDepth = depth(0), incomingDepth = depth(1);
    for (var step = 1; step <= 3; step++) {
      await gesture.moveBy(Offset(0, -layout.separation / 4));
      await tester.pump();
      expect(depth(0), lessThan(outgoingDepth));
      expect(depth(1), greaterThan(incomingDepth));
      outgoingDepth = depth(0);
      incomingDepth = depth(1);
      await screenshot(tester, 'paper-flow-pull-$step');
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Charcoal'), findsOneWidget);
    expect(depth(1), closeTo(0, 1e-8));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  test(
    'nearest sheets fit the short landscape viewport at the default angle',
    () {
      final layout = PaperFlowLayout(const Size(844, 175));
      expect(
        layout.pose(-1).projectedBounds.top,
        greaterThanOrEqualTo(-175 / 2),
      );
      expect(layout.pose(1).projectedBounds.bottom, lessThanOrEqualTo(175 / 2));
    },
  );
  testWidgets(
    'overlapping paper taps reach the sheet above the incoming sheet',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaperShop(world: world, onClose: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final stack = find.byKey(const ValueKey('paper-stack-basic'));
      final layout = PaperFlowLayout(tester.getSize(stack));
      final overlap = layout
          .pose(1)
          .projectedBounds
          .intersect(layout.pose(2).projectedBounds);
      expect(overlap.isEmpty, false);
      final tap = tester.getCenter(stack) + overlap.center;
      await tester.tapAt(tap);
      await tester.pumpAndSettle();
      expect(find.text('Red'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
