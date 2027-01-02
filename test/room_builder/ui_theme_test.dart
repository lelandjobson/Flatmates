import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/ui_theme.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;
import 'view_test.dart' show app, screenshot;

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'panel preferences persist, load, and remain independent of world undo',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final style = world.uiTheme[RoomPanelKind.build].copyWith(
        color: Colors.indigo,
        opacity: .75,
        radius: 24,
        padding: 16,
        bevel: .8,
        shadow: .2,
      );
      world.uiTheme.update(RoomPanelKind.build, style);
      expect(world.uiTheme.showXpLowerLimit, isFalse);
      world.uiTheme.showXpLowerLimit = true;
      world.uiTheme.craftingInset = .06;
      world.uiTheme.highlightColor = Colors.amber;
      world.uiTheme.update(
        RoomPanelKind.actions,
        world.uiTheme[RoomPanelKind.actions].copyWith(
          color: Colors.white,
          foreground: Colors.indigo,
          radius: 9,
        ),
      );
      world.history(false);
      expect(world.entities, isEmpty);
      expect(world.uiTheme[RoomPanelKind.build].toJson(), style.toJson());
      final saved = RoomBuilderController.fromJson(world.toJson());
      addTearDown(saved.dispose);
      expect(saved.uiTheme.toJson(), world.uiTheme.toJson());
      expect(saved.uiTheme.craftingInset, .06);
      expect(saved.uiTheme.showXpLowerLimit, isTrue);
      expect(saved.uiTheme.highlightColor.toARGB32(), Colors.amber.toARGB32());
      world.uiTheme.reset(RoomPanelKind.build);
      world.restoreSavedWorld(saved);
      expect(world.uiTheme.toJson(), saved.uiTheme.toJson());
      expect(
        world.uiTheme[RoomPanelKind.edit].toJson(),
        RoomUiTheme.defaults[RoomPanelKind.edit]!.toJson(),
      );
    },
  );

  test('old saves keep defaults and malformed preferences stay in range', () {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    final old = world.toJson()..remove('uiTheme');
    final loaded = RoomBuilderController.fromJson(old);
    addTearDown(loaded.dispose);
    expect(loaded.uiTheme.toJson(), world.uiTheme.toJson());
    expect(loaded.uiTheme.showXpLowerLimit, isFalse);
    loaded.uiTheme.restore({
      'craftingInset': 999,
      'build': {
        'opacity': -1,
        'radius': 100,
        'padding': 999,
        'bevel': double.nan,
        'shadow': 'bad',
      },
    });
    final style = loaded.uiTheme[RoomPanelKind.build];
    expect(style.opacity, 0);
    expect(style.radius, 32);
    expect(style.padding, 16);
    expect(style.bevel, .6);
    expect(style.shadow, .45);
    expect(loaded.uiTheme.craftingInset, .1);
  });

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('floating menus preserve full viewport and camera at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
      addTearDown(tester.view.reset);
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final view = find.byKey(const Key('room-world'));
      final camera = tester
          .widget<SceneView>(find.byType(SceneView))
          .scene
          .camera!;
      final at = camera.projectToScreen(Vector3(.3, 0, .2), size);
      final before = world.encode();
      final menu = find.byWidgetPredicate(
        (w) => w is RoomUiPanel && w.kind == RoomPanelKind.build,
      );
      await tester.tapAt(tester.getRect(menu).centerLeft + const Offset(2, 0));
      await tester.pumpAndSettle();
      expect(world.encode(), before, reason: 'Panel padding must consume taps');
      for (final tooltip in [
        'Properties',
        'Build controls',
        'Build controls',
        'Inventory',
        'Statistics',
      ]) {
        await tester.ensureVisible(find.byTooltip(tooltip));
        await tester.tap(find.byTooltip(tooltip));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getRect(view), Offset.zero & size);
        await tester.pumpAndSettle();
        expect(tester.getRect(view), Offset.zero & size);
        expect(camera.projectToScreen(Vector3(.3, 0, .2), size), at);
        expect(tester.takeException(), isNull);
      }
      await screenshot(tester, 'floating-statistics-${size.width.toInt()}');
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('UI theme'));
      await tester.tap(find.text('UI theme'));
      await tester.pumpAndSettle();
      final themeScroll = find.descendant(
        of: find.byType(RoomUiThemeControls),
        matching: find.byType(Scrollable),
      );
      final lowerLimit = find.byKey(const Key('ui-theme-xp-lower-limit'));
      await tester.scrollUntilVisible(lowerLimit, 80, scrollable: themeScroll);
      await tester.tap(lowerLimit);
      await tester.pumpAndSettle();
      expect(world.uiTheme.showXpLowerLimit, isTrue);
      final slider = find.byKey(const Key('ui-theme-opacity'));
      await tester.scrollUntilVisible(slider, 80, scrollable: themeScroll);
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getRect(slider).centerLeft + const Offset(50, 0),
      );
      await tester.pumpAndSettle();
      expect(world.uiTheme[RoomPanelKind.build].opacity, lessThan(.94));
      expect(world.uiTheme[RoomPanelKind.edit].opacity, .94);
      expect(tester.getRect(view), Offset.zero & size);
      await screenshot(tester, 'floating-theme-${size.width.toInt()}');
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      for (final kind in RoomPanelKind.values) {
        world.uiTheme.update(kind, world.uiTheme[kind].copyWith(padding: 16));
      }
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Build controls'));
      await tester.tap(find.byTooltip('Build controls'));
      await tester.pumpAndSettle();
      expect(tester.getRect(view), Offset.zero & size);
      expect(camera.projectToScreen(Vector3(.3, 0, .2), size), at);
      expect(tester.takeException(), isNull);
      await screenshot(tester, 'floating-padding-${size.width.toInt()}');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
