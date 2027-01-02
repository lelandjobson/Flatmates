import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'snap tuning changes proposals without changing world history or save data',
    () {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      final before = world.encode();
      final target = const Offset(2.75, .5);
      expect(world.preview(RoomItem.square, target).valid, isFalse);
      world.roomSnapTolerance.value = 1.5;
      expect(world.preview(RoomItem.square, target).valid, isTrue);
      world.roomSnapTolerance.value = .25;
      expect(world.preview(RoomItem.square, target).valid, isFalse);
      expect(world.encode(), before);
      world.history(false);
      expect(world.rooms, isEmpty);
    },
  );

  testWidgets(
    'volume ghost fades each way in 100ms while placement validity changes immediately',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.roomSnapTolerance.value =
          1; // Start with a visible neighboring ghost.
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      List<double> alphas() => scene.meshes
          .where((m) => !m.id.contains('/'))
          .map((m) => m.material.color.a)
          .toList();
      final originalGeometry = scene.meshes
          .firstWhere((m) => !m.id.contains('/'))
          .geometry;
      expect(alphas(), isNotEmpty);
      expect(alphas().first, 1);
      world.roomSnapTolerance.value = .25;
      await tester.pump();
      expect(
        tester
            .widget<RoomFocusReticle>(find.byType(RoomFocusReticle))
            .selectable,
        isFalse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(alphas().first, inExclusiveRange(0, 1));
      expect(
        scene.meshes.firstWhere((m) => !m.id.contains('/')).geometry,
        same(originalGeometry),
      );
      final before = world.encode();
      await tester.tap(find.byKey(const Key('room-world')));
      expect(
        world.encode(),
        before,
      ); // The disappearing ghost is not placeable.
      await tester.pump(const Duration(milliseconds: 50));
      expect(alphas(), isEmpty);
      world.roomSnapTolerance.value = 1;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(alphas().first, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(alphas().first, 1);
      world.roomSnapTolerance.value = .25;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      world.roomSnapTolerance.value = 1;
      await tester.pumpAndSettle();
      expect(alphas().first, 1); // Interrupted fades resume smoothly.
      await tester.tap(find.byKey(const Key('room-world')));
      final placed = world.rooms.last.id;
      expect(scene.meshes.where((m) => m.id.startsWith('$placed-')), isEmpty);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('devtools slider updates snap distance live at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      final slider = find.byKey(const Key('volume-snap-distance'));
      await tester.scrollUntilVisible(
        slider,
        100,
        scrollable: find.descendant(
          of: find
              .descendant(
                of: find.byType(RoomBuilderDevTools),
                matching: find.byType(ListView),
              )
              .first,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      final rect = tester.getRect(slider);
      await tester.tapAt(Offset(rect.right - 24, rect.center.dy));
      await tester.pumpAndSettle();
      expect(world.roomSnapTolerance.value, greaterThan(2.5));
      expect(
        find.text('${world.roomSnapTolerance.value.toStringAsFixed(2)} u'),
        findsWidgets,
      );
      await screenshot(tester, 'snap-slider-${size.width.toInt()}');
      expect(world.canUndo, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
