import 'editing_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/pencil_ink.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'clipping is cached until edits, then follows holes, undo and clear',
    () {
      final w = RoomBuilderController();
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
      final id = w.volumes.single.id,
          visible = {'${w.volumes.single.id}/floor'};
      expect(
        w.draw(id, 'floor', [
          const Offset(.2, .4),
          const Offset(1.2, .4),
        ], cut: false),
        isNull,
      );
      final cache = RoomPencilInk();
      final first = cache.segments(w, visible).values.single;
      expect(cache.segments(w, visible).values.single, same(first));
      expect(cache.builds, 1);
      final hole = rectangle(.5, .5, origin: const Offset(.4, .25)).outer;
      expect(w.draw(id, 'floor', [...hole, hole.first], cut: true), isNull);
      final clipped = cache.segments(w, visible).values.single;
      expect(clipped, hasLength(2));
      expect(
        clipped.fold(0.0, (sum, line) => sum + (line[1] - line[0]).distance),
        closeTo(.5, 1e-6),
      );
      expect(cache.builds, 2);
      w.history(false);
      expect(cache.segments(w, visible).values.single, hasLength(1));
      expect(cache.builds, 3);
      w.clear();
      expect(cache.segments(w, visible), isEmpty);
    },
  );

  test(
    'perspective distance fades pencil and close-up width remains capped',
    () {
      final frame = groundFrame('floor');
      final center = frame.point(frame.region.bounds.center);
      final camera = Camera(
        name: 'perspective',
        position: center + Vector3(0, 4, 1),
        target: center,
      );
      final near = pencilAppearance(camera, const Size(800, 800), frame);
      camera.setPosition(center + Vector3(0, 8, 2));
      final far = pencilAppearance(camera, const Size(800, 800), frame);
      expect(far.pixels, lessThan(near.pixels));
      expect(far.opacity, lessThan(near.opacity));
      camera.setPosition(center + Vector3(0, .2, .05));
      final close = pencilAppearance(camera, const Size(800, 800), frame);
      expect(close.pixels, 1.5);
      expect(close.opacity, closeTo(.42, 1e-9));
    },
  );

  testWidgets('pencil looks subtle near and fades in the distant view', (
    tester,
  ) async {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
    w.showGraph.value = false;
    w.fadeNearbyObjects.value = false;
    final wall = w.surface(w.volumes.single.id, 'wall-0-0')!;
    for (final y in [.3, .5, .7]) {
      expect(
        w.draw(wall.owner, wall.key, [
          Offset(.25, y),
          Offset(1.25, y),
        ], cut: false),
        isNull,
      );
    }
    await tester.pumpWidget(app(w));
    await tester.pumpAndSettle();
    await selectCutTool(tester);
    await tester.pumpAndSettle();
    final camera = tester
        .widget<SceneView>(find.byType(SceneView))
        .scene
        .camera!;
    final center = wall.frame.point(const Offset(.75, .5));
    camera.setTarget(center);
    camera.setPosition(center + wall.frame.normal * 2);
    for (final (label, scale) in [('near', .85), ('far', 3.5)]) {
      camera.orthographicScale = scale;
      // Rebuild the view with its existing camera and cached marks.
      w.showRoomColors.value = !w.showRoomColors.value;
      await tester.pump();
      await screenshot(tester, 'pencil-$label');
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
