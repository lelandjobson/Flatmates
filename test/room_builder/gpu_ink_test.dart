import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/gpu_ink.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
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
