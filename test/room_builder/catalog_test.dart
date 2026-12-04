import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/catalog.dart';
import 'package:flatmates/room_builder/model.dart';

void main() {
  for (final width in [224.0, 294.0, 748.0]) {
    testWidgets(
      'vertical rows wrap both ways and select top-center at width $width',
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
          final g = await tester.startGesture(tester.getCenter(catalog));
          await g.moveBy(Offset(0, -20.0 * direction));
          await tester.pump(const Duration(milliseconds: 16));
          await g.moveBy(Offset(0, -64.0 * direction));
          await tester.pump(const Duration(milliseconds: 150));
          await g.up();
          await tester.pumpAndSettle();
        }

        void topCenter(RoomItem item) {
          expect(selected, item);
          final center = tester.getCenter(
            find.byKey(ValueKey('catalog-${item.name}')),
          );
          final rect = tester.getRect(catalog);
          expect(center.dx, closeTo(rect.center.dx, .01));
          expect(center.dy, closeTo(rect.top + 32, .01));
        }

        topCenter(RoomItem.square);
        await step(-1);
        topCenter(RoomItem.desk);
        await step(1);
        topCenter(RoomItem.square);
        await step(1);
        topCenter(RoomItem.door);
        await step(1);
        topCenter(RoomItem.desk);
        await step(1);
        topCenter(RoomItem.square);

        // A horizontal drag changes only its row, even while still dragging.
        final door = find.byKey(const ValueKey('catalog-door'));
        final desk = find.byKey(const ValueKey('catalog-desk'));
        final doorX = tester.getCenter(door).dx,
            deskX = tester.getCenter(desk).dx;
        final square = find.byKey(const ValueKey('catalog-square'));
        final cellWidth = tester.getSize(square).width;
        final horizontal = await tester.startGesture(tester.getCenter(square));
        await horizontal.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 16));
        await horizontal.moveBy(Offset(-cellWidth, 0));
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getCenter(door).dx, closeTo(doorX, .01));
        expect(tester.getCenter(desk).dx, closeTo(deskX, .01));
        await horizontal.up();
        await tester.pumpAndSettle();
        topCenter(RoomItem.triangle);
        expect(tester.getCenter(door).dx, closeTo(doorX, .01));
        expect(tester.getCenter(desk).dx, closeTo(deskX, .01));
        await step(1);
        topCenter(RoomItem.door);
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
      tester.getCenter(find.byKey(const Key('room-catalog'))),
    );
    await g.moveBy(const Offset(0, -20));
    await tester.pump();
    await g.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(selected, RoomItem.door);
    await g.up();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
