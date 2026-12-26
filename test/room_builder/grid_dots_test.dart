import 'dart:ui';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/grid_dots.dart';
import 'package:flatmates/room_builder/gpu_ink.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
  late RoomBuilderController world;
  late RoomSurface floor;
  late RoomGridDots dots;
  setUp(() {
    world = RoomBuilderController(roomSide: 1);
    world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
    floor = world.surface(world.volumes.single.id, 'floor')!;
    dots = RoomGridDots();
  });
  tearDown(() {
    dots.dispose();
    world.dispose();
  });
  double opacity(Offset at) =>
      dots.layers
          .where((l) => l.points.contains(at))
          .map((l) => l.opacity)
          .firstOrNull ??
      0;

  test(
    'refinement fades only added dots, and coarsening fades them out in 200ms',
    () {
      const coarse = Offset(.5, .5), fine = Offset(.25, .25);
      dots.update(floor, .5);
      expect(opacity(coarse), 1);
      dots.update(floor, .25);
      expect(opacity(coarse), 1);
      expect(opacity(fine), 0);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), .5);
      expect(opacity(coarse), 1);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), 1);
      expect(dots.animating, false);
      dots.update(floor, .5);
      expect(opacity(fine), 1);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), .5);
      expect(opacity(coarse), 1);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), 0);
      expect(dots.layers.expand((l) => l.points), isNot(contains(fine)));
    },
  );

  test(
    'rapid threshold reversals start from current opacity without blinking',
    () {
      const fine = Offset(.25, .25);
      dots.update(floor, .5);
      dots.update(floor, .25);
      dots.advance(const Duration(milliseconds: 80));
      expect(opacity(fine), closeTo(.4, 1e-9));
      dots.update(floor, .5);
      expect(opacity(fine), closeTo(.4, 1e-9));
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), closeTo(.2, 1e-9));
      dots.update(floor, .25);
      expect(opacity(fine), closeTo(.2, 1e-9));
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), closeTo(.6, 1e-9));
      // Rebuilding for a camera pan must not restart the transition.
      dots.update(floor, .25);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), 1);
    },
  );

  test(
    'focus changes, removed material and reduced motion leave no stale dots',
    () {
      dots.update(floor, .5);
      dots.update(floor, .25);
      dots.update(floor, .25, reducedMotion: true);
      expect(dots.animating, false);
      expect(dots.layers.every((l) => l.opacity == 1), true);
      dots.update(floor, .125);
      final changed = RoomSurface(floor.owner, floor.key, floor.frame, [
        rectangle(.5, 1),
      ]);
      dots.update(changed, .125);
      expect(
        dots.layers.expand((l) => l.points).every((p) => p.dx <= .5),
        true,
      );
      dots.update(null, .125);
      expect(dots.layers, isEmpty);
      expect(dots.animating, false);
      dots.update(floor, .125);
      expect(dots.layers.every((l) => l.opacity == 1), true);
    },
  );

  test(
    'GPU fades shared dot layers using opacity without replacing geometry',
    () {
      final camera = Camera(
        name: 'dots',
        position: Vector3(.5, 2, -.5),
        target: Vector3(.5, 0, -.5),
        up: Vector3(0, 0, -1),
        projection: ProjectionType.orthographic,
        orthographicScale: 1,
      );
      final ink = RoomGpuInk();
      dots.update(floor, .5);
      dots.update(floor, .25);
      final meshes = ink
          .build(
            world,
            camera,
            const Size(600, 600),
            {},
            focus: floor,
            gridDots: dots,
          )
          .where((m) => m.id.startsWith('@grid/'))
          .toList();
      final base = meshes.singleWhere((m) => m.material.opacity == 1);
      final fine = meshes.singleWhere((m) => m.material.opacity == 0);
      final geometry = fine.geometry;
      dots.advance(const Duration(milliseconds: 100));
      expect(ink.updateGridOpacity(dots), contains(fine));
      expect(base.material.opacity, 1);
      expect(fine.material.opacity, .5);
      expect(fine.geometry, same(geometry));
      expect(fine.material.color, isNot(Colors.transparent));
      dots.advance(const Duration(milliseconds: 100));
      ink.updateGridOpacity(dots);
      expect(fine.material.opacity, 1);
      expect(fine.geometry, same(geometry));
    },
  );
}
