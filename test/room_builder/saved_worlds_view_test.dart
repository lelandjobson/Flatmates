import 'residency_helpers.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/store.dart';
import 'package:flatmates/room_builder/saved_worlds_tab.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

Future<void> settleIo(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (i >= 10 &&
        find.text('devtools').evaluate().isNotEmpty &&
        find.byKey(const Key('saved-world-busy')).evaluate().isEmpty) {
      break;
    }
  }
  expect(find.byKey(const Key('saved-world-busy')), findsNothing);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'saved worlds tab creates, updates and loads above the overlay at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final directory = await tester.runAsync(
          () => Directory.systemTemp.createTemp('room-saves-ui-'),
        );
        final store = RoomBuilderStore(directory!);
        final world = RoomDemo.wandering.createWorld();
        addTearDown(world.dispose);
        addTearDown(() => directory.delete(recursive: true));
        await tester.pumpWidget(
          RepaintBoundary(
            key: const Key('capture'),
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: RoomBuilderView(
                controller: world,
                store: store,
                animateFriends: false,
              ),
            ),
          ),
        );
        await settleIo(tester);
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Saved worlds'));
        await tester.tap(find.text('Saved worlds'));
        await settleIo(tester);
        expect(find.text('No saved worlds'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('saved-world-name')),
          'Family home',
        );
        tester.testTextInput.hide();
        await tester.pump();
        final original = world.toJson();
        await tester.ensureVisible(find.byKey(const Key('saved-world-save')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('saved-world-save')));
        await settleIo(tester);
        final entries = await tester.runAsync(store.listSavedWorlds);
        expect(entries!.single.name, 'Family home');
        Future<void> showStatus(String label) async {
          await tester.scrollUntilVisible(
            find.text(label),
            80,
            scrollable: find
                .descendant(
                  of: find.byType(RoomSavedWorldsTab),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          expect(find.text(label).hitTestable(), findsOneWidget);
        }

        await showStatus('Saved');
        world.clear();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('saved-world-load')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('saved-world-load')));
        await tester.pumpAndSettle();
        final option = find.byKey(
          ValueKey('load-saved-world-${entries.single.id}'),
        );
        expect(option.hitTestable(), findsOneWidget);
        await tester.tap(option);
        await settleIo(tester);
        expect(world.toJson(), original);
        expect(world.canUndo, isFalse);
        await showStatus('Loaded');
        await screenshot(tester, 'saved-worlds-${size.width.toInt()}');
        assignFixtureResidencies(world);
        world.advancePhase();
        final updated = world.toJson();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('saved-world-update')));
        await tester.tap(find.byKey(const Key('saved-world-update')));
        await settleIo(tester);
        final stored = await tester.runAsync(
          () => store.loadNamedWorld(entries.single.id),
        );
        expect(stored!.toJson(), updated);
        stored.dispose();
        await tester.tap(find.byTooltip('Close devtools'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Saved worlds'));
        await tester.tap(find.text('Saved worlds'));
        await settleIo(tester);
        expect(find.text('No saved worlds'), findsNothing);
        // Corrupting the saved file must leave the current world intact on load.
        await tester.runAsync(
          () => File(
            '${directory.path}/saved-worlds/${entries.single.id}.json',
          ).writeAsString('{bad'),
        );
        await tester.ensureVisible(find.byKey(const Key('saved-world-load')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('saved-world-load')));
        await tester.pumpAndSettle();
        await tester.tap(option);
        await settleIo(tester);
        expect(world.toJson(), updated);
        await showStatus(
          'Could not load this world. Retry or choose another save.',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(
          store.listSavedWorlds,
        ); // Drain queued autosaves before cleanup.
      },
    );
  }
}
