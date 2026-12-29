import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/book_catalog.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/book_reading.dart';
import 'package:flatmates/paper_crafting/craft_icon.dart';
import 'package:flatmates/paper_crafting/shop.dart';
import 'package:flatmates/paper_crafting/shop_catalog.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/ui/book/book_widget.dart';
import '../room_builder/view_test.dart' show screenshot;
import 'visual_test_helpers.dart';

RoomBuilderController worldWithBooks() {
  final world = RoomBuilderController(paperGame: true);
  addTearDown(world.dispose);
  world.paper!.coins = 100;
  return world;
}

Future<void> showLibrary(
  WidgetTester tester,
  RoomBuilderController world, {
  String? craft,
  bool reduced = false,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: tester.view.physicalSize,
          disableAnimations: reduced,
          textScaler: TextScaler.linear(textScale),
        ),
        child: RepaintBoundary(
          key: const Key('capture'),
          child: Scaffold(
            body: PaperShop(
              world: world,
              initialCategory: PaperShopCategory.library,
              initialCraft: craft,
              onClose: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder illustration(String craft) => find.descendant(
  of: find.byKey(ValueKey('read-$craft')),
  matching: find.byType(CraftIcon),
);

Future<void> openBook(WidgetTester tester, String book) async {
  await tester.tap(find.byKey(ValueKey('library-book-$book')));
  await tester.pumpAndSettle();
  await tester.tapAt(tester.getCenter(find.byType(BookWidget)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadCraftScreenshotFonts);
  test(
    'ownership is separate from learning; progress, energy and undo are atomic',
    () {
      final world = worldWithBooks();
      expect(world.beginReading('lighting', 'lamp'), 'Buy this book first');
      expect(world.buyBook('lighting'), isNull);
      expect(world.paper!.coins, 88);
      expect(world.paper!.unlocked, isNot(contains('lamp')));
      expect(world.buyBook('lighting'), 'Book already owned');
      expect(
        world.beginReading('lighting', 'twinBed'),
        'Blueprint unavailable',
      );
      final before = world.encode();
      expect(world.beginReading('lighting', 'lamp'), isNull);
      expect(world.beginReading('lighting', 'lamp'), isNotNull);
      for (var i = 0; i < 10; i++) {
        world.advanceReading(.25);
      }
      world.endReading();
      expect(world.paper!.readProgress('lamp'), closeTo(.5, 1e-9));
      expect(world.paper!.readingEnergy, closeTo(87.5, 1e-9));
      final halfway = world.encode();
      world.history(false);
      expect(world.encode(), before);
      world.history(true);
      expect(world.encode(), halfway);
      final restored = RoomBuilderController.fromJson(jsonDecode(halfway));
      addTearDown(restored.dispose);
      expect(restored.beginReading('lighting', 'lamp'), isNull);
      restored.advanceReading(2.5);
      expect(restored.paper!.unlocked, contains('lamp'));
      expect(restored.paper!.readingEnergy, closeTo(75, 1e-9));
      expect(restored.paper!.unlocked, isNot(contains('twinBed')));
      expect(restored.beginReading('lighting', 'lamp'), 'Already read');
      expect(restored.advanceReading(5), 0);
      restored.history(false);
      expect(restored.encode(), halfway);
      restored.history(true);
      expect(restored.paper!.unlocked, contains('lamp'));
    },
  );

  test('energy depletion caps progress and only a new game day refills it', () {
    final world = worldWithBooks();
    world.buyBook('lighting');
    world.paper!.readingEnergy = 5;
    world.beginReading('lighting', 'lamp');
    world.advanceReading(5);
    expect(world.paper!.readProgress('lamp'), .2);
    expect(world.paper!.readingEnergy, 0);
    expect(world.beginReading('lighting', 'lamp'), 'No reading energy');
    world.advancePhase();
    expect(world.paper!.readingEnergy, 0);
    world.dayTick = 6;
    final day = world.day;
    world.advancePhase();
    expect(world.day, day + 1);
    expect(world.paper!.readingEnergy, 100);
    world.beginReading('lighting', 'lamp');
    world.advanceReading(4);
    expect(world.paper!.readingEnergy, 80);
    expect(world.paper!.unlocked, contains('lamp'));
  });

  test('old paid recipes grant books without changing starter recipes', () {
    final world = worldWithBooks();
    world.paper!.unlocked.add('twinBed');
    final legacy = jsonDecode(world.encode()) as Map<String, dynamic>;
    (legacy['paperEconomy'] as Map).remove('library');
    final restored = RoomBuilderController.fromJson(legacy);
    addTearDown(restored.dispose);
    expect(restored.paper!.ownedBooks, {'bedroom'});
    expect(restored.paper!.readProgress('twinBed'), 1);
    expect(restored.paper!.unlocked, containsAll(['bed', 'desk', 'chair']));
    expect(restored.paper!.readingEnergy, 100);
    final modern = RoomBuilderController.fromJson(world.toJson());
    addTearDown(modern.dispose);
    expect(modern.paper!.ownedBooks, isEmpty);
    for (final book in craftBooks.values) {
      for (final page in book.pages) {
        expect([1, 2, 4], contains(page.length));
        expect(page.every(craftDefinitions.containsKey), isTrue);
      }
    }
  });

  test('invalid deltas and production locks never consume energy', () {
    final world = worldWithBooks();
    world.buyBook('rugs');
    world.beginReading('rugs', 'rug');
    final before = world.encode();
    for (final delta in [-1.0, 0.0, double.nan, double.infinity]) {
      expect(world.advanceReading(delta), 0);
    }
    expect(world.encode(), before);
    world.productionBusy = true;
    expect(world.advanceReading(1), 0);
    expect(world.encode(), before);
    world.productionBusy = false;
    expect(world.beginReading('rugs', 'rug'), isNull);
    world.paper!.unlocked.remove('leg');
    world.advanceReading(5);
    expect(world.paper!.unlocked, contains('rug'));
    expect(world.paper!.unlocked, isNot(contains('leg')));
  });

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('shelf, ownership, page layouts and end covers fit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = worldWithBooks();
      await showLibrary(tester, world);
      expect(find.text('Library'), findsWidgets);
      await screenshot(tester, 'library-shelf-${size.width.toInt()}');
      await tester.tap(find.byKey(const ValueKey('library-book-lighting')));
      await tester.pumpAndSettle();
      final reader = find.byType(BookWidget);
      await tester.tapAt(tester.getCenter(reader));
      await tester.pumpAndSettle();
      expect(find.byType(ReadableCraft), findsNothing);
      await tester.tap(find.byKey(const Key('library-buy-book')));
      await tester.pumpAndSettle();
      expect(world.paper!.ownedBooks, contains('lighting'));
      expect(world.paper!.unlocked, isNot(contains('lamp')));
      await tester.tapAt(tester.getCenter(reader));
      await tester.pumpAndSettle();
      expect(illustration('lamp'), findsOneWidget);
      await screenshot(tester, 'library-one-${size.width.toInt()}');
      await tester.drag(reader, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(find.byType(ReadableCraft), findsNothing);
      await tester.drag(reader, const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(illustration('lamp'), findsOneWidget);
      await tester.tap(find.byKey(const Key('library-back')));
      await tester.pumpAndSettle();
      for (final book in ['bedroom', 'rugs']) {
        world.buyBook(book);
        await openBook(tester, book);
        expect(
          find.byType(ReadableCraft),
          findsNWidgets(book == 'rugs' ? 4 : 2),
        );
        await screenshot(tester, 'library-$book-${size.width.toInt()}');
        await tester.tap(find.byKey(const Key('library-back')));
        await tester.pumpAndSettle();
      }
      expect(find.byType(Scrollbar), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('holding, release, resume and final wipe with $kind', (
      tester,
    ) async {
      final world = worldWithBooks();
      world.buyBook('lighting');
      await showLibrary(tester, world);
      await openBook(tester, 'lighting');
      final gesture = await tester.startGesture(
        tester.getCenter(illustration('lamp')),
        kind: kind,
      );
      await tester.pump(const Duration(milliseconds: 210));
      await tester.pump(const Duration(milliseconds: 1500));
      expect(world.paper!.readProgress('lamp'), closeTo(.3, .01));
      await screenshot(tester, 'library-scanning');
      await gesture.up();
      await tester.pumpAndSettle();
      final progress = world.paper!.readProgress('lamp');
      final energy = world.paper!.readingEnergy;
      await tester.pump(const Duration(seconds: 1));
      expect(world.paper!.readingEnergy, energy);
      final resume = await tester.startGesture(
        tester.getCenter(illustration('lamp')),
        kind: kind,
      );
      await tester.pump(const Duration(milliseconds: 210));
      await tester.pump(const Duration(milliseconds: 200));
      expect(world.paper!.readProgress('lamp'), progress);
      await tester.pump(const Duration(milliseconds: 3500));
      expect(world.paper!.unlocked, contains('lamp'));
      expect(world.paper!.readingEnergy, closeTo(75, .01));
      await resume.up();
      await tester.pumpAndSettle();
      await screenshot(tester, 'library-read');
      final again = await tester.startGesture(
        tester.getCenter(illustration('lamp')),
        kind: kind,
      );
      await tester.pump(const Duration(seconds: 1));
      await again.up();
      expect(world.paper!.readingEnergy, closeTo(75, .01));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'leave bounds, cancel, background and disposal checkpoint a hold',
    (tester) async {
      final world = worldWithBooks();
      world.buyBook('lighting');
      await showLibrary(tester, world);
      await openBook(tester, 'lighting');
      for (final ending in ['bounds', 'cancel', 'background', 'dispose']) {
        final drag = await tester.startGesture(
          tester.getCenter(illustration('lamp')),
        );
        await tester.pump(const Duration(milliseconds: 210));
        if (world.paper!.readProgress('lamp') > 0) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        await tester.pump(const Duration(milliseconds: 110));
        final before = world.paper!.readProgress('lamp');
        switch (ending) {
          case 'bounds':
            await drag.moveTo(Offset.zero);
          case 'cancel':
            await drag.cancel();
          case 'background':
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
          case 'dispose':
            await tester.pumpWidget(const SizedBox());
        }
        expect(world.paper!.readProgress('lamp'), greaterThan(before));
        expect(world.isReading('lighting', 'lamp'), isFalse);
        if (ending != 'cancel') await drag.up();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'desired craft targets its page; large text and reduced motion fit',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = worldWithBooks();
      world.buyBook('bedroom');
      await showLibrary(
        tester,
        world,
        craft: 'twinBed',
        reduced: true,
        textScale: 1.8,
      );
      await tester.tapAt(tester.getCenter(find.byType(BookWidget)));
      await tester.pumpAndSettle();
      expect(illustration('twinBed').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'persisted day rollover refills energy only after a successful save',
    () async {
      final world = worldWithBooks();
      world.buyBook('lighting');
      world.beginReading('lighting', 'lamp');
      world.advanceReading(1);
      world.endReading();
      world.dayTick = 6;
      final before = world.encode();
      await expectLater(
        world.advancePhasePersisted((_) async {
          throw StateError('Disk unavailable');
        }),
        throwsStateError,
      );
      expect(world.encode(), before);
      await world.advancePhasePersisted((staged) async {
        expect(staged.paper!.readingEnergy, 100);
        expect(staged.paper!.readProgress('lamp'), .2);
        expect(world.paper!.readingEnergy, 95);
      });
      expect(world.paper!.readingEnergy, 100);
      expect(world.dayTick, 0);
    },
  );

  testWidgets('two-page book closes and reopens its actual final page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = worldWithBooks();
    world.buyBook('bedroom');
    await showLibrary(tester, world);
    await openBook(tester, 'bedroom');
    final reader = find.byType(BookWidget);
    expect(illustration('bedBase').hitTestable(), findsOneWidget);
    // A swipe that starts on an illustration must navigate, not read.
    await tester.drag(illustration('bedBase'), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(illustration('twinBed').hitTestable(), findsOneWidget);
    expect(world.paper!.readingEnergy, 100);
    await tester.drag(reader, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(find.byType(ReadableCraft), findsNothing);
    await tester.drag(reader, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(illustration('twinBed').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'exhaustion pauses, changing tabs checkpoints, and undo locks the cover',
    (tester) async {
      final world = worldWithBooks();
      world.buyBook('lighting');
      world.paper!.readingEnergy = 1;
      await showLibrary(tester, world);
      await openBook(tester, 'lighting');
      final hold = await tester.startGesture(
        tester.getCenter(illustration('lamp')),
      );
      await tester.pump(const Duration(milliseconds: 210));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 220));
      expect(world.paper!.readingEnergy, 0);
      expect(world.paper!.readProgress('lamp'), closeTo(.04, 1e-9));
      expect(find.text('No reading energy'), findsOneWidget);
      await hold.up();
      world.history(false);
      await tester.pumpAndSettle();
      expect(world.paper!.readProgress('lamp'), 0);
      world.history(false);
      await tester.pumpAndSettle();
      expect(world.paper!.ownedBooks, isEmpty);
      expect(find.byType(ReadableCraft), findsNothing);
      world.buyBook('lighting');
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(BookWidget)));
      await tester.pumpAndSettle();
      final partial = await tester.startGesture(
        tester.getCenter(illustration('lamp')),
      );
      await tester.pump(const Duration(milliseconds: 210));
      await tester.pump(const Duration(milliseconds: 110));
      await tester.tap(find.byKey(const Key('shop-category-paper')));
      await tester.pumpAndSettle();
      await partial.up();
      expect(world.paper!.readProgress('lamp'), greaterThan(0));
      expect(world.isReading('lighting', 'lamp'), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('original book demo retains cover and last-spread navigation', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BookWidget())),
    );
    final reader = find.byType(BookWidget);
    await tester.tapAt(tester.getCenter(reader));
    await tester.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await tester.drag(reader, const Offset(-100, 0));
      await tester.pumpAndSettle();
    }
    // Closed back can be flipped to the front and opened again.
    await tester.drag(reader, const Offset(-100, 0));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(reader));
    await tester.pumpAndSettle();
    expect(find.text('Contents'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
