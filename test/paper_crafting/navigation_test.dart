import 'package:flatmates/ui/game/workspace_tab_icon.dart';
import 'dart:ui' show Tristate;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/area_tabs.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import '../room_builder/view_test.dart' show app, screenshot;
import 'visual_test_helpers.dart';

void main() {
  setUpAll(loadCraftScreenshotFonts);

  test('designators migrate, reserve P, and survive deletion and saving', () {
    final economy = PaperEconomy();
    for (var i = 0; i < 28; i++) {
      economy.spaces['desk-$i'] = CraftSpace('desk-$i', 1);
    }
    final oldSave = economy.toJson()..remove('nextAreaNumber');
    for (final space in (oldSave['spaces'] as Map).values) {
      (space as Map).remove('designator');
    }
    final migrated = PaperEconomy.fromJson(oldSave);
    expect(migrated.personal.designator, 'P');
    expect(migrated.spaces['desk-0']!.designator, 'A');
    expect(migrated.spaces['desk-15']!.designator, 'Q');
    expect(migrated.spaces['desk-25']!.designator, 'AA');
    expect(
      migrated.spaces.values.map((s) => s.designator).toSet(),
      hasLength(29),
    );
    migrated.spaces.remove('desk-0');
    final restored = PaperEconomy.fromJson(migrated.toJson());
    restored.spaces['new-desk'] = CraftSpace('new-desk', 1);
    restored.ensureAreaDesignators();
    expect(restored.spaces['desk-1']!.designator, 'B');
    expect(restored.spaces['new-desk']!.designator, 'AD');
    expect(
      craftAreaColor(restored.spaces['desk-1']!.designator),
      craftAreaColor(migrated.spaces['desk-1']!.designator),
    );
  });

  test(
    'paper and book browsing persist outside gameplay undo with legacy fallbacks',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      world.rememberShopPaper('sage');
      world.rememberLibraryBook('lighting');
      expect(world.canUndo, false);
      world.place(world.preview(RoomItem.floor, Offset.zero));
      world.history(false);
      expect(world.lastShopPaper, 'sage');
      expect(world.lastLibraryBook, 'lighting');
      final restored = RoomBuilderController.fromJson(world.toJson());
      addTearDown(restored.dispose);
      expect(restored.lastShopPaper, 'sage');
      expect(restored.lastLibraryBook, 'lighting');
      final legacy = world.toJson()
        ..remove('lastShopPaper')
        ..remove('lastLibraryBook');
      final older = RoomBuilderController.fromJson(legacy);
      addTearDown(older.dispose);
      expect(older.lastShopPaper, 'white');
      expect(older.lastLibraryBook, 'bedroom');
      older.restoreSavedWorld(restored);
      expect(older.lastShopPaper, 'sage');
      expect(older.lastLibraryBook, 'lighting');
    },
  );

  test('last workspace is saved UI state, outside gameplay undo', () {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    world.paper!.spaces['desk'] = CraftSpace('desk', 1);
    world.paper!.ensureAreaDesignators();
    world.rememberCraftArea('desk');
    expect(world.canUndo, false);
    expect(world.place(world.preview(RoomItem.floor, Offset.zero)), isNull);
    world.rememberCraftArea('personal');
    world.history(false);
    expect(world.entities, isEmpty);
    expect(world.lastCraftArea, 'personal');
    world.rememberCraftArea('desk');
    final restored = RoomBuilderController.fromJson(world.toJson());
    addTearDown(restored.dispose);
    expect(restored.lastCraftArea, 'desk');
    restored.paper!.spaces.remove('desk');
    expect(restored.lastCraftArea, 'personal');
    final legacy = world.toJson()..remove('lastCraftArea');
    final oldWorld = RoomBuilderController.fromJson(legacy);
    addTearDown(oldWorld.dispose);
    expect(oldWorld.lastCraftArea, 'personal');
  });

  for (final size in [
    const Size(320, 568),
    const Size(844, 390),
    const Size(390, 844),
  ]) {
    testWidgets(
      'crafting opens directly and remembers scrolled tabs at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        if (size.width == 390) {
          tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
        }
        addTearDown(tester.view.reset);
        final world = RoomBuilderController(paperGame: true);
        if (size.width == 390) world.uiTheme.craftingInset = .08;
        addTearDown(world.dispose);
        for (var i = 0; i < 20; i++) {
          world.paper!.spaces['desk-$i'] = CraftSpace('desk-$i', 1);
        }
        world.paper!.ensureAreaDesignators();
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final tabs = find.byKey(const Key('room-work-area-tabs'));
        expect(tester.getRect(tabs).right, size.width);
        expect(find.byTooltip('Crafting'), findsNothing);
        expect(
          tester
              .widgetList<Text>(
                find.descendant(of: tabs, matching: find.byType(Text)),
              )
              .map((text) => text.data),
          world.paper!.spaces.values
              .where((space) => space.automated)
              .map((space) => space.designator),
        );
        expect(
          tester.widget<CraftAreaTabs>(find.byType(CraftAreaTabs)).colorFill,
          true,
        );
        await screenshot(tester, 'room-area-tabs-${size.width.toInt()}');
        await tester.ensureVisible(
          find.byKey(const ValueKey('craft-area-tab-personal')),
        );
        final worldPersonal = tester.getRect(
          find.byKey(const ValueKey('craft-area-tab-personal')),
        );
        await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
        await tester.pumpAndSettle();
        final craftPersonal = tester.getRect(
          find.byKey(const ValueKey('craft-area-tab-personal')),
        );
        expect(craftPersonal.top, closeTo(worldPersonal.top, .01));
        expect(craftPersonal.bottom, closeTo(worldPersonal.bottom, .01));
        expect(find.byType(PaperCraftWorkspace), findsOneWidget);
        expect(find.byTooltip('Close crafting'), findsNothing);
        expect(
          find.byKey(const Key('room-side-tab-store')).hitTestable(),
          findsNothing,
        );
        expect(
          find.byKey(const Key('room-side-tab-library')).hitTestable(),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('craft-area-tab-personal')),
            matching: find.byType(WorkspaceTabIcon),
          ),
          findsOneWidget,
        );
        final state = tester.state(find.byType(PaperCraftWorkspace)) as dynamic;
        expect(state.area, 'personal');
        final personalCamera = Matrix4.identity()
          ..translateByDouble(17, 23, 0, 1)
          ..scaleByDouble(.6, .6, 1, 1);
        state.camera.value = personalCamera;
        await tester.pump();
        final last = find.byKey(const ValueKey('craft-area-tab-desk-19'));
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(state.area, 'desk-19');
        expect(world.lastCraftArea, 'desk-19');
        expect(find.byType(CraftAreaTabs), findsOneWidget);
        expect(
          tester.getSemantics(last).flagsCollection.isSelected,
          Tristate.isTrue,
        );
        final rotation = tester.widget<RotatedBox>(
          find.descendant(of: last, matching: find.byType(RotatedBox)),
        );
        expect(rotation.quarterTurns, 3);
        await screenshot(tester, 'crafting-tabs-${size.width.toInt()}');
        final personal = find.byKey(const ValueKey('craft-area-tab-personal'));
        await tester.ensureVisible(personal);
        await tester.pumpAndSettle();
        await tester.tap(personal);
        await tester.pumpAndSettle();
        expect(state.camera.value, personalCamera);
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        await tester.tap(last);
        await tester.pumpAndSettle();
        final craftLast = tester.getRect(last);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.getRect(last).top, closeTo(craftLast.top, .01));
        expect(tester.getRect(last).bottom, closeTo(craftLast.bottom, .01));
        expect(
          tester.getSemantics(last).flagsCollection.isSelected,
          Tristate.isFalse,
        );
        expect(world.lastCraftArea, 'desk-19');
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        final worldLast = tester.getRect(last);
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(tester.getRect(last).top, closeTo(worldLast.top, .01));
        expect(tester.getRect(last).bottom, closeTo(worldLast.bottom, .01));
        final reopened =
            tester.state(find.byType(PaperCraftWorkspace)) as dynamic;
        expect(reopened.area, 'desk-19');
        expect(last.hitTestable(), findsOneWidget);
        await tester.ensureVisible(personal);
        await tester.tap(personal);
        await tester.pumpAndSettle();
        expect(reopened.area, 'personal');
        expect(personal.hitTestable(), findsOneWidget);
        await tester.ensureVisible(last);
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(reopened.area, 'desk-19');
        expect(last.hitTestable(), findsOneWidget);
        // A gameplay change may remove the currently displayed workspace.
        world.editPaper((e) {
          e.spaces.remove('desk-19');
          return null;
        });
        await tester.pumpAndSettle();
        expect(reopened.area, 'personal');
        expect(personal.hitTestable(), findsOneWidget);
        // Closing should retain a manually browsed position, even when the
        // active workspace tab has been scrolled out of sight.
        final browsed = find.byKey(const ValueKey('craft-area-tab-desk-10'));
        await tester.ensureVisible(browsed);
        await tester.pumpAndSettle();
        final browsedTop = tester.getTopLeft(browsed).dy;
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(browsed).dy, closeTo(browsedTop, .01));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
