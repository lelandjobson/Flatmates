import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'library_test.dart' show showLibrary, selectBook;

Rect screenBounds(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

void expectSameRect(Rect actual, Rect expected, {double tolerance = .01}) {
  expect(actual.left, closeTo(expected.left, tolerance));
  expect(actual.top, closeTo(expected.top, tolerance));
  expect(actual.width, closeTo(expected.width, tolerance));
  expect(actual.height, closeTo(expected.height, tolerance));
}

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets(
      'return handoff has no resize or trailing scale animation at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController(paperGame: true);
        addTearDown(world.dispose);
        await showLibrary(tester, world);
        final flow = find.byKey(const Key('library-cover-flow'));
        final book = find.byKey(const Key('library-volume-bedroom'));
        final originalFlow = screenBounds(tester, flow),
            originalBook = screenBounds(tester, book);
        await selectBook(tester, 'bedroom');
        // The dimmed fan keeps the same frame while the reader fills the library.
        expectSameRect(screenBounds(tester, flow), originalFlow);
        expectSameRect(screenBounds(tester, book), originalBook);
        await tester.tapAt(
          tester.getTopLeft(find.byKey(const Key('library-reader-backdrop'))) +
              const Offset(12, 12),
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 419));
        final arriving = screenBounds(
          tester,
          find.byKey(const Key('library-opening-book')),
        );
        expectSameRect(arriving, originalBook, tolerance: .1);
        expectSameRect(screenBounds(tester, flow), originalFlow);
        await tester.pump(const Duration(milliseconds: 2));
        await tester.pump();
        expect(find.byKey(const Key('library-opening-book')), findsNothing);
        expectSameRect(screenBounds(tester, book), originalBook);
        expectSameRect(screenBounds(tester, flow), originalFlow);
        await tester.pump(const Duration(milliseconds: 90));
        expectSameRect(screenBounds(tester, book), originalBook);
        await tester.pumpAndSettle();
        expectSameRect(screenBounds(tester, book), originalBook);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('return uses current flow bounds after resizing the reader', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    await showLibrary(tester, world);
    await selectBook(tester, 'bedroom');
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    final book = find.byKey(const Key('library-volume-bedroom'));
    final destination = screenBounds(tester, book);
    await tester.tapAt(
      tester.getTopLeft(find.byKey(const Key('library-reader-backdrop'))) +
          const Offset(12, 12),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 419));
    expectSameRect(
      screenBounds(tester, find.byKey(const Key('library-opening-book'))),
      destination,
      tolerance: .1,
    );
    await tester.pumpAndSettle();
    expectSameRect(screenBounds(tester, book), destination);
    expect(tester.takeException(), isNull);
  });
}
