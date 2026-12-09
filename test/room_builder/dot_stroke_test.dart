import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dot_stroke.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app;

void main() {
  final targets = [
    for (var x = 0; x <= 4; x++)
      for (var y = 0; y <= 4; y++)
        (
          local: Offset(x.toDouble(), y.toDouble()),
          screen: Offset(x * 40.0, y * 40.0),
        ),
  ];
  test(
    'jitter between dots adds no vertices, straight movement simplifies and retracing undoes',
    () {
      final points = <Offset>[];
      final stroke = DotStroke(points: points, dots: targets, cutting: false);
      stroke.add(Offset.zero);
      for (var i = 0; i < 40; i++) {
        stroke.add(Offset(i.isEven ? 19 : 21, 0));
      }
      expect(points, [Offset.zero]);
      for (var i = 1; i <= 4; i++) {
        stroke.add(Offset(i * 40.0, 1));
      }
      expect(points, [Offset.zero, const Offset(4, 0)]);
      stroke.add(const Offset(120, 0));
      expect(points, [Offset.zero, const Offset(3, 0)]);
      stroke.add(Offset.zero);
      expect(points, [Offset.zero]);
      stroke.add(const Offset(40, 40));
      stroke.add(const Offset(80, 80));
      expect(points, [Offset.zero, const Offset(2, 2)]);
    },
  );
  test('cuts reject crossing segments and stop when the outline closes', () {
    final points = <Offset>[];
    final stroke = DotStroke(points: points, dots: targets, cutting: true);
    for (final p in [
      Offset.zero,
      const Offset(80, 0),
      const Offset(80, 80),
      const Offset(0, 80),
    ]) {
      stroke.add(p);
    }
    stroke.add(const Offset(40, 0)); // Crosses the first edge.
    expect(points, hasLength(4));
    stroke.add(Offset.zero);
    expect(points, hasLength(5));
    stroke.add(const Offset(40, 40));
    stroke.add(const Offset(0, 80));
    expect(points, hasLength(5));
    expect(points.first, points.last);
  });
  test(
    'diagonal boundary dots are discrete and removed material has no targets',
    () {
      final region = Region([
        Offset.zero,
        const Offset(1.3, 0),
        const Offset(0, 1.3),
      ]);
      final frame = CraftPlane(
        id: 'triangle',
        origin: Vector3.zero(),
        u: Vector3(1, 0, 0),
        v: Vector3(0, 1, 0),
        region: region,
        grids: [],
      );
      final hole = rectangle(.2, .2, origin: const Offset(.4, .4));
      final dots = faceDots(
        RoomSurface('room', 'wall-0', frame, region.subtract(hole)),
        .25,
      );
      expect(dots.any((p) => near(p, const Offset(.25, 1.05))), true);
      expect(dots.any((p) => near(p, const Offset(.5, .5))), false);
      expect(dots.where((p) => near(p, Offset.zero)), hasLength(1));
      expect(dots.every(region.contains), true);
    },
  );

  for (final cutting in [false, true]) {
    testWidgets(
      'noisy ${cutting ? 'scissors' : 'pencil'} drag connects a simple rectangle of visible dots',
      (tester) async {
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
        final wall = world.surface(world.volumes.single.id, 'wall-0-0')!;
        final center = wall.frame.point(const Offset(.75, .5));
        camera.setPosition(center + wall.frame.normal * 2);
        camera.setTarget(center);
        camera.setUp(Vector3(0, 1, 0));
        camera.orthographicScale = .75;
        Offset at(Offset p) =>
            tester.getTopLeft(view) +
            camera.projectToScreen(
              wall.frame.point(p, faceInkOffset(camera, wall.frame)),
              tester.getSize(view),
            )!;
        await tester.tapAt(tester.getCenter(view));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(tester.getCenter(view));
        await tester.pumpAndSettle();
        if (cutting) {
          await tester.tap(find.byTooltip('scissors'));
          await tester.pumpAndSettle();
        }
        final corners = [
          const Offset(.25, 0),
          const Offset(.75, 0),
          const Offset(.75, .75),
          const Offset(.25, .75),
          const Offset(.25, 0),
        ];
        final gesture = await tester.startGesture(at(corners.first));
        for (var edge = 1; edge < corners.length; edge++) {
          final a = corners[edge - 1], b = corners[edge];
          for (var step = 1; step <= 30; step++) {
            final jitter = step == 30 ? 0.0 : (step.isEven ? .006 : -.006);
            final p = Offset(
              lerpDouble(a.dx, b.dx, step / 30)! + jitter,
              lerpDouble(a.dy, b.dy, step / 30)! + jitter,
            );
            await gesture.moveTo(at(p));
            await tester.pump(const Duration(milliseconds: 8));
          }
        }
        if (cutting) await gesture.moveTo(at(const Offset(.5, .5)));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(world.marks, hasLength(1));
        expect(world.marks.single.cut, cutting);
        expect(world.marks.single.points, hasLength(cutting ? 4 : 5));
        if (cutting) expect(world.doorwayGraph.openings, hasLength(1));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
