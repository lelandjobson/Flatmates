import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/ui/book/book_widget.dart';
import 'library_test.dart' show worldWithBooks, showLibrary;

Finder selectedBook() => find.byWidgetPredicate(
  (widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith('library-selected-'),
);

void main() {
  testWidgets(
    'reopening the library remembers a browsed book without opening it',
    (tester) async {
      final world = worldWithBooks();
      await showLibrary(tester, world);
      await tester.tap(find.byKey(const Key('library-next-book')));
      await tester.pumpAndSettle();
      final id = world.lastLibraryBook;
      expect(id, isNot('bedroom'));
      await tester.pumpWidget(const SizedBox());
      await showLibrary(tester, world);
      expect(find.byKey(ValueKey('library-selected-$id')), findsOneWidget);
      expect(find.byKey(const Key('library-reader-backdrop')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('centered book opens from its visible cover', (tester) async {
    final world = worldWithBooks();

    await showLibrary(tester, world);
    await tester.tap(find.byKey(const ValueKey('library-book-bedroom')));
    await tester.pumpAndSettle();
    expect(find.byType(BookWidget), findsOneWidget);
  });

  for (final kind in [
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
  ]) {
    testWidgets('horizontal cover browsing and reader return with $kind', (
      tester,
    ) async {
      final world = worldWithBooks();

      await showLibrary(tester, world);
      final before = (world.toJson()..remove('lastLibraryBook'));
      final at = tester.getCenter(find.byKey(const Key('library-cover-flow')));
      if (kind == PointerDeviceKind.trackpad) {
        final gesture = await tester.createGesture(kind: kind);
        await gesture.panZoomStart(at);
        for (var step = 1; step <= 6; step++) {
          await gesture.panZoomUpdate(at, pan: Offset(-step * 30.0, 0));
          await tester.pump(const Duration(milliseconds: 40));
        }
        await gesture.panZoomEnd();
      } else {
        final gesture = await tester.startGesture(at, kind: kind);
        for (var step = 1; step <= 6; step++) {
          await gesture.moveTo(at + Offset(-step * 30.0, 0));
          await tester.pump(const Duration(milliseconds: 40));
        }
        await gesture.up();
      }
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('library-selected-bedroom')),
        findsNothing,
      );
      expect(find.byType(BookWidget), findsNothing);
      expect((world.toJson()..remove('lastLibraryBook')), before);
      final key = tester.widget(selectedBook()).key! as ValueKey<String>;
      final id = key.value.substring('library-selected-'.length);
      await tester.tap(find.byKey(ValueKey('library-book-$id')));
      await tester.pumpAndSettle();
      expect(find.byType(BookWidget), findsOneWidget);
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('library-reader-backdrop'))) +
            const Offset(12, 12),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(key), findsOneWidget);
      expect((world.toJson()..remove('lastLibraryBook')), before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final size in [const Size(320, 568), const Size(844, 390)]) {
    testWidgets(
      'next angled cover stays visible and selects when tapped at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = worldWithBooks();
        await showLibrary(tester, world);
        await tester.tap(find.byKey(const ValueKey('library-book-lighting')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('library-selected-lighting')),
          findsOneWidget,
        );
        expect(find.byType(BookWidget), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'wheel browsing and reduced-motion controls center without opening',
    (tester) async {
      final world = worldWithBooks();

      await showLibrary(tester, world, reduced: true);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(
            find.byKey(const Key('library-cover-flow')),
          ),
          scrollDelta: const Offset(100, 0),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('library-selected-lighting')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('library-next-book')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('library-selected-rugs')),
        findsOneWidget,
      );
      expect(find.byType(BookWidget), findsNothing);
      await tester.tap(find.byKey(const Key('library-next-book')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('library-selected-bedroom')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
