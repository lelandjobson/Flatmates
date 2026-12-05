import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/gpu_ink.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/render_cache.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
  test(
    'wall dots, ink and cut previews stay outside the camera-facing slab',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final wall = world.surface(world.rooms.single.id, 'wall-0-0')!;
      expect(
        world.draw(wall.owner, wall.key, [
          const Offset(.25, .5),
          const Offset(1, .5),
        ], cut: false),
        isNull,
      );
      final center = wall.frame.point(const Offset(.75, .5));
      final camera = Camera(
        name: 'wall ink',
        position: center + wall.frame.normal * 2,
        target: center,
        projection: ProjectionType.orthographic,
        orthographicScale: 1,
      );
      final ink = RoomGpuInk();
      final slab =
          RoomRenderCache()
              .surfaceGeometry(wall)
              .expand((g) => g.vertices)
              .map((v) => (v - wall.frame.origin).dot(wall.frame.normal))
              .toList()
            ..sort();
      final stroke = rectangle(.5, .75, origin: const Offset(.25, 0)).outer;
      Object? frontGeometry;
      for (final side in [1.0, -1.0, 1.0]) {
        camera.setPosition(center + wall.frame.normal * 2 * side);
        final meshes = ink.build(
          world,
          camera,
          const Size(800, 800),
          {'${wall.owner}/${wall.key}'},
          focus: wall,
          stroke: [...stroke, stroke.first],
          cutting: true,
        );
        expect(
          meshes.map((m) => m.id.split('/').first).toSet(),
          containsAll(['@ink', '@grid', '@vertices', '@stroke', '@cut']),
        );
        for (final mesh in meshes) {
          for (final vertex in mesh.geometry.vertices) {
            final offset = (vertex - wall.frame.origin).dot(wall.frame.normal);
            expect(
              offset,
              side > 0 ? greaterThan(slab.last) : lessThan(slab.first),
            );
          }
        }
        final geometry = meshes.first.geometry;
        if (frontGeometry != null) expect(geometry, isNot(same(frontGeometry)));
        frontGeometry = geometry;
        expect(
          ink
              .build(world, camera, const Size(800, 800), {
                '${wall.owner}/${wall.key}',
              }, focus: wall)
              .first
              .geometry,
          same(geometry),
        );
      }
    },
  );

  test('zoom updates ink width without replacing endpoint geometry', () {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    expect(
      world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
      isNull,
    );
    final id = world.rooms.single.id;
    expect(
      world.draw(id, 'floor', [
        const Offset(.2, .2),
        const Offset(.6, .2),
      ], cut: false),
      isNull,
    );
    final camera = Camera(
      name: 'ink',
      position: Vector3(3, 4, 5),
      target: Vector3.zero(),
      projection: ProjectionType.orthographic,
      orthographicScale: 2,
    );
    final ink = RoomGpuInk();
    final first = ink.build(world, camera, const Size(800, 800), {
      '$id/floor',
    }).single;
    final geometry = first.geometry, width = first.gpuLineWidth!;
    camera.orthographicScale = 4;
    final second = ink.build(world, camera, const Size(800, 800), {
      '$id/floor',
    }).single;
    expect(second.geometry, same(geometry));
    expect(second.gpuLineWidth, closeTo(width * 2, 1e-6));
    expect(second.geometry.faces.every((face) => face.length == 2), isTrue);
    world.clear();
    expect(ink.build(world, camera, const Size(800, 800), {}), isEmpty);
  });
}
