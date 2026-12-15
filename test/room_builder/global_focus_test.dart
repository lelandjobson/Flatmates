import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/presentation.dart' show faceInkOffset;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/gameplay/operation_event.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

RoomFocusReticlePainter painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is RoomFocusReticlePainter,
              ),
            )
            .painter!
        as RoomFocusReticlePainter;

void main() {
  setUpAll(loadScreenshotFonts);
  testWidgets(
    'square expands in 300ms and returns in 150ms with cubic easing',
    (tester) async {
      const events = Stream<OperationEvent>.empty();
      Widget reticle(bool focused, {bool reduced = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: SizedBox.expand(
            child: RoomFocusReticle(
              focused: focused,
              selectable: true,
              events: events,
            ),
          ),
        ),
      );
      await tester.pumpWidget(reticle(false));
      expect(painter(tester).strokeWidth, 2);
      expect(
        painter(tester).rectFor(const Size(400, 600)).center,
        const Offset(200, 300),
      );
      await tester.pumpWidget(reticle(true));
      await tester.pump(const Duration(milliseconds: 75));
      expect(
        painter(tester).progress,
        closeTo(Curves.easeInOutCubic.transform(.25), .001),
      );
      await tester.pump(const Duration(milliseconds: 225));
      expect(painter(tester).progress, 1);
      expect(painter(tester).strokeWidth, 6);
      expect(
        painter(tester).rectFor(const Size(400, 600)),
        const Rect.fromLTRB(6, 6, 394, 594),
      );
      await tester.pumpWidget(reticle(false));
      await tester.pump(const Duration(milliseconds: 75));
      expect(
        painter(tester).progress,
        closeTo(Curves.easeInOutCubic.transform(.5), .001),
      );
      await tester.pump(const Duration(milliseconds: 75));
      expect(painter(tester).progress, 0);
      await tester.pumpWidget(reticle(true, reduced: true));
      expect(painter(tester).progress, 1);
      await tester.pumpWidget(reticle(false, reduced: true));
      expect(painter(tester).progress, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'isolated focus edits successive rooms and supports trash selection',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      world.place(world.preview(RoomItem.square, const Offset(1.5, .5)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit controls'));
      await tester.pumpAndSettle();
      final view = find.byKey(const Key('room-world'));
      final origin = tester.getTopLeft(view), size = tester.getSize(view);
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final camera = scene.camera!;
      final eye = camera.position.clone(), target = camera.target.clone();
      final walls = [
        for (final room in world.rooms)
          world.surfaces.firstWhere(
            (s) =>
                s.owner == room.id &&
                s.wall &&
                (s.frame.point(const Offset(.5, .5)).z + 1).abs() < .02,
          ),
      ];
      Offset at(RoomSurface s, Offset point) =>
          origin + camera.projectToScreen(s.frame.point(point), size)!;
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(location: at(walls.first, const Offset(.5, .5)));
      Future<void> doubleTap(Offset p) async {
        await tester.tapAt(p);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(p);
        await tester.pumpAndSettle();
      }

      for (final wall in walls) {
        await pointer.moveTo(
          at(wall, const Offset(.5, .5)) + const Offset(1, 0),
        );
        await tester.pumpAndSettle();
        await doubleTap(at(wall, const Offset(.5, .5)));
        final contour = [
          Offset.zero,
          const Offset(.5, 0),
          const Offset(.5, .5),
          const Offset(0, .5),
          Offset.zero,
        ];
        final g = await tester.startGesture(at(wall, contour.first));
        for (final p in contour.skip(1)) {
          await g.moveTo(at(wall, p));
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
        if (wall != walls.last) await doubleTap(at(wall, const Offset(.5, .5)));
      }
      expect(
        world.marks.map((m) => m.room).toSet(),
        world.rooms.map((r) => r.id).toSet(),
      );
      expect(camera.position, eye);
      expect(camera.target, target);
      await tester.tap(find.byTooltip('trash'));
      await tester.pumpAndSettle();
      final point = at(walls.last, const Offset(.5, .6));
      final drag = await tester.startGesture(point - const Offset(25, 0));
      await drag.moveTo(point);
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${walls.last.owner}/'))
            .any((m) => m.material.color == const Color(0xffe07b70)),
        isTrue,
      );
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(world.rooms.length, 1);
      expect(painter(tester).progress, 1);
      expect(camera.position, eye);
      await pointer.removePointer();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('scissors work on either side of the same wall', (tester) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit controls'));
    await tester.pumpAndSettle();
    final view = find.byKey(const Key('room-world'));
    final camera = tester
        .widget<SceneView>(find.byType(SceneView))
        .scene
        .camera!;
    final wall = world.surface(world.rooms.single.id, 'wall-0-0')!;
    final center = wall.frame.point(const Offset(.75, .5));
    Offset at(Offset p) =>
        tester.getTopLeft(view) +
        camera.projectToScreen(
          wall.frame.point(p, faceInkOffset(camera, wall.frame)),
          tester.getSize(view),
        )!;
    var count = 0;
    for (final side in [1.0, -1.0]) {
      camera.setPosition(center + wall.frame.normal * .6 * side);
      camera.setTarget(center);
      camera.setUp(Vector3(0, 1, 0));
      camera.orthographicScale = .75;
      if (count == 0) {
        await tester.tapAt(at(const Offset(.75, .5)));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at(const Offset(.75, .5)));
        await tester.pumpAndSettle();
      }
      final contour = [
        const Offset(.25, .25),
        const Offset(.5, .25),
        const Offset(.5, .5),
        const Offset(.25, .5),
        const Offset(.25, .25),
      ];
      final gesture = await tester.startGesture(at(contour.first));
      for (final p in contour.skip(1)) {
        await gesture.moveTo(at(p));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(world.marks, hasLength(1));
      expect(world.marks.last.face, wall.key);
      expect(world.marks.last.cut, true);
      count++;
      world.history(false);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('scissors'));
    await tester.pumpAndSettle();
    final points = [
      const Offset(.25, .5),
      const Offset(.25, .75),
      const Offset(.75, .75),
      const Offset(.75, 0),
      const Offset(.25, 0),
      const Offset(.25, .5),
    ];
    final cut = await tester.startGesture(at(points.first));
    for (final p in points.skip(1)) {
      await cut.moveTo(at(p));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await cut.up();
    await tester.pumpAndSettle();
    expect(world.marks.last.cut, true);
    expect(world.doorwayGraph.openings, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'focus isolates the reticle surface and pinch restores the scene without a jump at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final world = RoomBuilderController(roomSide: 1);
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
        world.place(world.preview(RoomItem.square, const Offset(1.5, .5)));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Edit controls'));
        await tester.pumpAndSettle();
        expect(painter(tester).progress, 0);
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final camera = scene.camera!;
        final eye = camera.position.clone(), target = camera.target.clone();
        final scale = camera.orthographicScale;
        final ids = scene.meshes.map((m) => m.id).toSet();
        final view = find.byKey(const Key('room-world'));
        final origin = tester.getTopLeft(view);
        // Touch focus selects the architecture under the center reticle.
        final entry = origin + const Offset(25, 25);
        await tester.tapAt(entry);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(entry);
        await tester.pumpAndSettle();
        expect(painter(tester).progress, 1);
        expect(
          scene.meshes.where((m) => m.visible && m.material.opacity == 1),
          isNotEmpty,
        );
        expect(
          scene.meshes.where((m) => m.visible && m.material.opacity == .15),
          isNotEmpty,
        );
        expect(
          scene.meshes
              .where((m) => m.material.opacity < 1)
              .every((m) => !m.castsShadow),
          true,
        );
        expect(camera.position, eye);
        expect(camera.target, target);
        expect(camera.orthographicScale, scale);
        await screenshot(tester, 'global-focus-${size.width.toInt()}');
        final at = tester.getCenter(view);
        final first = await tester.startGesture(
          at - const Offset(50, 0),
          pointer: 1,
        );
        await first.moveBy(const Offset(0, 25));
        await tester.pump();
        expect(painter(tester).pointer, at - origin + const Offset(-50, 25));
        expect(camera.position, eye);
        final second = await tester.startGesture(
          at + const Offset(50, 25),
          pointer: 2,
        );
        await tester.pump();
        await first.moveTo(at + const Offset(-20, 25));
        await second.moveTo(at + const Offset(20, 25));
        await tester.pump();
        await first.up();
        await second.up();
        await tester.pumpAndSettle();
        expect(painter(tester).progress, 0);
        expect(painter(tester).pointer, isNull);
        expect(scene.meshes.map((m) => m.id).toSet(), ids);
        expect(world.marks, isEmpty);
        expect(camera.position, eye);
        expect(camera.target, target);
        expect(camera.orthographicScale, scale);
        await tester.drag(view, const Offset(30, 0));
        await tester.pumpAndSettle();
        expect((camera.target - target).length, greaterThan(.01));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
