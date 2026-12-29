import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/ui/book/book_widget.dart';
import 'package:flatmates/ui/book/page_turn.dart';
import 'package:flatmates/paper_crafting/book_flow_layout.dart';
import 'package:flatmates/paper_crafting/paper_flow_layout.dart';
import 'package:flatmates/paper_crafting/price_tag.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'library_test.dart' show showLibrary, selectBook;

Future<void> doubleTapAt(WidgetTester tester, Offset point) async {
  await tester.tapAt(point);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(point);
  await tester.pumpAndSettle();
}

Future<void> pinch(WidgetTester tester, double from, double to) async {
  const center = Offset(400, 300);
  final a = await tester.startGesture(center - Offset(from, 0), pointer: 10);
  final b = await tester.startGesture(center + Offset(from, 0), pointer: 11);
  for (var i = 1; i <= 12; i++) {
    final span = from + (to - from) * i / 12;
    await a.moveTo(center - Offset(span, 0));
    await b.moveTo(center + Offset(span, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await a.up();
  await b.up();
  await tester.pumpAndSettle();
}

void main() {
  test(
    'positive depth faces viewer and slab recedes instead of extruding forward',
    () {
      final projection = bookVolumeProjection(angle: 0, perspective: .002);
      Offset project(double z) => MatrixUtils.transformPoint(
        projection.clone()..translateByDouble(0, 0, z, 1),
        const Offset(60, 100),
      );
      expect(project(9).dx, greaterThan(project(-9).dx));
      expect(project(9).dy, greaterThan(project(-9).dy));
      final far = bookVolumeProjection(
        angle: 0,
        perspective: .002,
        depth: -100,
      );
      expect(
        MatrixUtils.transformPoint(far, const Offset(60, 100)).distance,
        lessThan(const Offset(60, 100).distance),
      );
    },
  );

  test(
    'paper angles, overlapping layers and doubled center gaps remain consistent mid-drag',
    () {
      for (final angle in [25.0, 65.0]) {
        final layout = BookFlowLayout(
          const Size(800, 600),
          neighborAngle: angle,
          range: 4,
        );
        final paper = PaperFlowLayout(
          const Size(600, 800),
          neighborAngle: angle,
          range: 4,
        );
        for (final distance in [-2.0, -.5, 0.0, .5, 1.0, 2.0]) {
          final expected = (90 - paper.pose(distance).angle) * math.pi / 180;
          expect(layout.pose(distance).angle.abs(), closeTo(expected, 1e-9));
        }
        final center = layout.pose(0).bounds;
        final next = layout.pose(1).bounds.shift(Offset(layout.offset(1), 0));
        final farther = layout
            .pose(2)
            .bounds
            .shift(Offset(layout.offset(2), 0));
        expect(
          next.left - center.right,
          closeTo(layout.size.width * .36, .001),
        );
        expect(next.overlaps(farther), isTrue);
        final exposedCover = layout
            .pose(1)
            .frontBounds
            .shift(Offset(layout.offset(1), 0));
        expect(farther.left, greaterThan(exposedCover.center.dx));
        for (final focus in [0.0, .2, .5, .8, 1.0]) {
          final layers = layout.layers(focus);
          final distances = layers.map((i) => (i - focus).abs()).toList();
          expect(distances, orderedEquals([...distances]..sort()));
        }
      }
    },
  );

  testWidgets(
    'pinch clamps 1–3x; zoomed swipes pan and double tap still turns',
    (tester) async {
      var navigation = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookWidget(
              zoomable: true,
              openOnMount: true,
              onNavigation: () => navigation++,
              pages: [
                for (var i = 0; i < 4; i++)
                  ColoredBox(key: ValueKey('page-$i'), color: Colors.amber),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Matrix4 transform() => tester
          .widget<Transform>(find.byKey(const Key('book-reader-zoom')))
          .transform;
      final before = navigation;
      await pinch(tester, 25, 250);
      expect(transform().entry(0, 0), 3);
      expect(navigation, before);
      final offset = transform().entry(0, 3);
      await tester.dragFrom(const Offset(400, 300), const Offset(50, 30));
      await tester.pumpAndSettle();
      expect(transform().entry(0, 3), greaterThan(offset));
      expect(navigation, before);
      await doubleTapAt(tester, const Offset(700, 300));
      expect(navigation, before + 1);
      expect(transform().entry(0, 0), 3);
      await pinch(tester, 200, 8);
      expect(transform().entry(0, 0), 1);
      expect(transform().entry(0, 3), 0);
      expect(transform().entry(1, 3), 0);
      final turns = navigation;
      await tester.dragFrom(const Offset(400, 300), const Offset(-110, 0));
      await tester.pumpAndSettle();
      expect(navigation, turns + 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'trackpad pinch zooms and two-finger panning never turns a page',
    (tester) async {
      var navigation = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookWidget(
              zoomable: true,
              openOnMount: true,
              onNavigation: () => navigation++,
              pages: const [
                ColoredBox(color: Colors.white),
                ColoredBox(color: Colors.white),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = navigation;
      Matrix4 transform() => tester
          .widget<Transform>(find.byKey(const Key('book-reader-zoom')))
          .transform;
      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      const at = Offset(400, 300);
      await gesture.panZoomStart(at);
      await gesture.panZoomUpdate(at, scale: 1);
      await tester.pump();
      await gesture.panZoomUpdate(at, scale: 2);
      await tester.pump();
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      expect(transform().entry(0, 0), closeTo(2, .01));
      final pan = transform().entry(0, 3);
      await gesture.panZoomStart(at);
      await gesture.panZoomUpdate(at, pan: const Offset(60, 20));
      await tester.pump();
      await gesture.panZoomUpdate(at, pan: const Offset(120, 40));
      await tester.pump();
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      expect(transform().entry(0, 3), greaterThan(pan));
      expect(navigation, before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('double tapping either inside cover closes in its direction', (
    tester,
  ) async {
    var closed = 0;
    Future<void> open() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookWidget(
              zoomable: true,
              openOnMount: true,
              onClosed: () => closed++,
              insideFrontCover: const ColoredBox(
                key: Key('inside-front'),
                color: Colors.pink,
              ),
              insideBackCover: const ColoredBox(
                key: Key('inside-back'),
                color: Colors.pink,
              ),
              pages: const [
                ColoredBox(color: Colors.white),
                ColoredBox(color: Colors.white),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.byKey(const Key('inside-front')), findsOneWidget);
    await doubleTapAt(tester, const Offset(200, 300));
    expect(closed, 1);
    await open();
    await doubleTapAt(tester, const Offset(600, 300));
    expect(find.byKey(const Key('inside-back')), findsOneWidget);
    await doubleTapAt(tester, const Offset(600, 300));
    expect(closed, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'every catalog book opens without coins, capacity, or ownership; opening dims and zooms',
    (tester) async {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.paper!.coins = 0;
      for (var i = 0; i < 16; i++) {
        world.paper!.personal.inventory.add(CraftItem('leg', null, '$i'));
      }
      final before = (world.toJson()..remove('lastLibraryBook'));
      await showLibrary(tester, world);
      expect(find.byType(ShopPriceTag), findsNothing);
      await tester.tap(find.byKey(const Key('library-book-bedroom')));
      await tester.pump();
      final start = tester.getRect(
        find.byKey(const Key('library-opening-book')),
      );
      await tester.pump(const Duration(milliseconds: 210));
      final middle = tester.getRect(
        find.byKey(const Key('library-opening-book')),
      );
      expect(middle.width, greaterThan(start.width));
      expect(
        tester
            .widget<ColoredBox>(
              find.byKey(const Key('library-reader-backdrop')),
            )
            .color
            .a,
        greaterThan(0),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BookWidget), findsOneWidget);
      expect((world.toJson()..remove('lastLibraryBook')), before);
      for (final id in ['lighting', 'rugs']) {
        await tester.tapAt(
          tester.getTopLeft(find.byKey(const Key('library-reader-backdrop'))) +
              const Offset(12, 12),
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        await selectBook(tester, id);
        expect(find.byType(BookWidget), findsOneWidget);
        expect((world.toJson()..remove('lastLibraryBook')), before);
      }
      expect(tester.takeException(), isNull);
    },
  );
}
