import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/catalog.dart';
import 'package:flatmates/room_builder/model.dart';

void main() {
  for (final width in [224.0, 294.0, 748.0]) {
    testWidgets(
      'vertical rows wrap both ways and select center at width $width',
      (tester) async {
        var selected = RoomItem.square;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  child: StatefulBuilder(
                    builder: (context, setState) => RoomCatalog(
                      selected: selected,
                      stock: {for (final item in RoomItem.values) item: 8},
                      onSelected: (item) => setState(() => selected = item),
                      onBlueprint: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final catalog = find.byKey(const Key('room-catalog'));
        Future<void> step(int direction) async {
          final g = await tester.startGesture(
            tester.getCenter(find.byKey(const Key('catalog-rows'))),
          );
          await g.moveBy(Offset(0, -20.0 * direction));
          await tester.pump(const Duration(milliseconds: 16));
          await g.moveBy(Offset(0, -64.0 * direction));
          await tester.pump(const Duration(milliseconds: 150));
          await g.up();
          await tester.pumpAndSettle();
        }

        void topCenter(RoomItem item) {
          expect(selected, item);
          expect(find.text(item.categoryLabel.toUpperCase()), findsOneWidget);
          final center = tester.getCenter(
            find.byKey(ValueKey('catalog-${item.name}')),
          );
          final rect = tester.getRect(catalog);
          expect(center.dx, closeTo(rect.center.dx, .01));
          expect(center.dy, closeTo(rect.top + 52 + 32, .01));
        }

        topCenter(RoomItem.square);
        await step(-1);
        topCenter(RoomItem.desk);
        await step(1);
        topCenter(RoomItem.square);
        await step(1);
        topCenter(RoomItem.window);
        await step(1);
        topCenter(RoomItem.desk);
        await step(1);
        topCenter(RoomItem.square);

        // Only the current category is visible. Horizontal motion preserves it.
        expect(
          find.byKey(const ValueKey('catalog-door')).hitTestable(),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('catalog-desk')).hitTestable(),
          findsNothing,
        );
        final square = find.byKey(const ValueKey('catalog-square'));
        final cellWidth = tester.getSize(square).width;
        final horizontal = await tester.startGesture(tester.getCenter(square));
        await horizontal.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 16));
        await horizontal.moveBy(Offset(-cellWidth, 0));
        await tester.pump(const Duration(milliseconds: 150));
        await horizontal.up();
        await tester.pumpAndSettle();
        topCenter(RoomItem.triangle);
        await step(1);
        topCenter(RoomItem.window);
        await tester.tap(find.byKey(const ValueKey('catalog-window')));
        await tester.pumpAndSettle();
        topCenter(RoomItem.window);
        await step(1);
        topCenter(RoomItem.desk);
        await tester.tap(find.byKey(const ValueKey('catalog-bed')));
        await tester.pumpAndSettle();
        topCenter(RoomItem.bed);
        await step(1);
        topCenter(RoomItem.triangle);
        await step(1);
        topCenter(RoomItem.window);
        await step(1);
        topCenter(RoomItem.bed);
        await step(-1);
        topCenter(RoomItem.window);
        await step(-1);
        topCenter(RoomItem.triangle);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final width in [132.0, 220.0, 748.0]) {
    testWidgets('horizontal wrap follows visible capacity at $width', (
      tester,
    ) async {
      var selected = RoomItem.pillow;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                child: StatefulBuilder(
                  builder: (context, setState) => RoomCatalog(
                    selected: selected,
                    stock: {for (final item in RoomItem.values) item: 8},
                    onSelected: (item) => setState(() => selected = item),
                    onBlueprint: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.byKey(const Key('catalog-rows'));
      final itemWidth = tester
          .getSize(find.byKey(const ValueKey('catalog-pillow')))
          .width;
      expect(itemWidth, greaterThanOrEqualTo(44));
      expect(tester.getSize(row).width, width);
      expect(tester.getSize(row).height, 64);
      await tester.drag(row, Offset(-itemWidth, 0));
      await tester.pumpAndSettle();
      // Four furniture items wrap in three slots, but not in five or seven.
      expect(selected, width == 132 ? RoomItem.desk : RoomItem.pillow);
      await tester.drag(row, Offset(itemWidth, 0));
      await tester.pumpAndSettle();
      expect(selected, width == 132 ? RoomItem.pillow : RoomItem.bed);
      expect(find.text('FURNITURE'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('resizing changes wrapping without losing selection', (
    tester,
  ) async {
    var selected = RoomItem.pillow;
    var width = 132.0;
    late StateSetter resize;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) {
                resize = setState;
                return SizedBox(
                  width: width,
                  child: RoomCatalog(
                    selected: selected,
                    stock: {for (final item in RoomItem.values) item: 8},
                    onSelected: (item) => setState(() => selected = item),
                    onBlueprint: (_) {},
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('catalog-rows'));
    for (final nextWidth in [220.0, 132.0]) {
      resize(() => width = nextWidth);
      await tester.pumpAndSettle();
      expect(selected, RoomItem.pillow);
      expect(
        tester.getCenter(find.byKey(const ValueKey('catalog-pillow'))).dx,
        tester.getCenter(row).dx,
      );
      await tester.drag(row, const Offset(-44, 0));
      await tester.pumpAndSettle();
      expect(selected, nextWidth == 132 ? RoomItem.desk : RoomItem.pillow);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('vertical selection updates during a drag, before release', (
    tester,
  ) async {
    var selected = RoomItem.square;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 294,
              child: StatefulBuilder(
                builder: (context, setState) => RoomCatalog(
                  selected: selected,
                  stock: {for (final item in RoomItem.values) item: 8},
                  onSelected: (item) => setState(() => selected = item),
                  onBlueprint: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('catalog-rows'))),
    );
    await g.moveBy(const Offset(0, -20));
    await tester.pump();
    await g.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(selected, RoomItem.window);
    await g.up();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
