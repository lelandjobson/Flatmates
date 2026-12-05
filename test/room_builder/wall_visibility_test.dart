import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/room_builder/wall_visibility.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
  late RoomBuilderController world;
  late RoomEntity room;
  late Camera camera;
  setUp(() {
    world = RoomBuilderController();
    world.place(world.preview(RoomItem.square, Offset.zero));
    room = world.rooms.single;
    // These fixtures isolate floor/furniture visibility from occupants.
    world.friends.values.single.homeVolume = null;
    camera = Camera(
      name: 'visibility',
      position: Vector3(.75, 1.5, .75),
      target: Vector3(.75, 0, -.75),
      projection: ProjectionType.orthographic,
    );
  });
  tearDown(() => world.dispose());
  RoomSurface wall(int side) => world.surface(room.id, 'wall-0-$side')!;
  double opacity(int side, {bool preserve = false}) => surfaceOpacity(
    wall(side),
    room,
    camera,
    camera.position.distanceTo(camera.target),
    revealTargets: wallRevealTargets(world, camera)[room.id] ?? [],
    preserveWalls: preserve,
  );

  test('only a wall obstructing the interior floor target fades', () {
    expect(wallRevealTargets(world, camera)[room.id], hasLength(1));
    expect(opacity(0), lessThan(.1));
    expect(opacity(1), 1);
    expect(opacity(2), 1);
    expect(opacity(3), 1);
    expect(opacity(0, preserve: true), 1);
  });

  test('a housed friend reveals a wall with the floor reticle outside', () {
    world.friends.values.single.homeVolume = room.id;
    camera.setTarget(Vector3(.75, 0, .6));
    camera.setPosition(Vector3(.75, 1.5, 2.1));
    expect(wallRevealTargets(world, camera)[room.id], hasLength(1));
    expect(
      wallObstruction(
        wall(0),
        camera,
        wallRevealTargets(world, camera)[room.id]!,
      ),
      1,
    );
    expect(opacity(0), lessThan(1));
    expect(opacity(2), 1);
  });

  test('aiming outside an empty room leaves every wall opaque', () {
    camera.setTarget(Vector3(.75, 0, .6));
    camera.setPosition(Vector3(.75, 1.5, 2.1));
    expect(wallRevealTargets(world, camera), isEmpty);
    for (var i = 0; i < 4; i++) {
      expect(opacity(i), 1);
    }
  });

  test(
    'occluded furniture is revealed even with the floor reticle outside',
    () {
      world.place(
        world.preview(
          RoomItem.bed,
          const Offset(.75, .75),
          support: world.surface(room.id, 'floor'),
        ),
      );
      camera.setTarget(Vector3(.75, 0, .1));
      camera.setPosition(Vector3(.75, 1.5, 1.6));
      expect(wallRevealTargets(world, camera)[room.id], hasLength(1));
      expect(opacity(0), lessThan(.1));
      expect(opacity(2), 1);
    },
  );

  test('holes in the floor do not count as interior content', () {
    expect(
      world.draw(room.id, 'floor', [
        const Offset(.5, .5),
        const Offset(1, .5),
        const Offset(1, 1),
        const Offset(.5, 1),
        const Offset(.5, .5),
      ], cut: true),
      isNull,
    );
    expect(wallRevealTargets(world, camera), isEmpty);
    expect(opacity(0), 1);
    world.history(false);
    expect(opacity(0), lessThan(.1));
  });

  test('rays through an existing opening do not hide the remaining wall', () {
    final target = wallRevealTargets(world, camera)[room.id]!.single;
    final original = wall(0);
    expect(wallObstruction(original, camera, [target]), 1);
    final hit = Camera.intersectPlane(
      ray: CameraRay(origin: target, direction: -camera.forward),
      point: original.frame.origin,
      normal: original.frame.normal,
    )!;
    final local = original.frame.local(hit);
    expect(
      world.draw(room.id, original.key, [
        local + const Offset(-.15, -.15),
        local + const Offset(.15, -.15),
        local + const Offset(.15, .15),
        local + const Offset(-.15, .15),
        local + const Offset(-.15, -.15),
      ], cut: true),
      isNull,
    );
    expect(wallObstruction(wall(0), camera, [target]), 0);
    expect(opacity(0), 1);
  });

  test('orthographic panning cannot turn a back wall into a cutaway', () {
    final targets = wallRevealTargets(world, camera)[room.id]!;
    camera.setPosition(camera.position + Vector3(3, 0, 0));
    camera.setTarget(camera.target + Vector3(3, 0, 0));
    expect(wallObstruction(wall(0), camera, targets), 1);
    expect(wallObstruction(wall(2), camera, targets), 0);
    expect(wallObstruction(wall(1), camera, targets), 0);
  });

  test(
    'content in front of the wall or behind the camera is not an obstruction',
    () {
      expect(wallObstruction(wall(0), camera, [Vector3(.75, .2, .3)]), 0);
      camera.setPosition(Vector3(.75, .5, -.25));
      camera.setTarget(Vector3(.75, 0, -.75));
      expect(wallObstruction(wall(0), camera, [Vector3(.75, 0, -.75)]), 0);
    },
  );

  for (final projection in ProjectionType.values) {
    test('triangle face normals and occlusion work in ${projection.name}', () {
      world.clear();
      world.place(world.preview(RoomItem.triangle, Offset.zero));
      room = world.rooms.single;
      final points = room.object.region.outer;
      final center = points.reduce((a, b) => a + b) / points.length.toDouble();
      final target = world.surface(room.id, 'floor')!.frame.point(center);
      camera.projection = projection;
      for (var side = 0; side < 3; side++) {
        final face = wall(side);
        camera.setTarget(target);
        camera.setPosition(
          target + face.frame.normal * 1.2 + Vector3(0, 1.2, 0),
        );
        expect(opacity(side), lessThan(.1));
        for (var other = 0; other < 3; other++) {
          if (other != side) expect(opacity(other), 1);
        }
      }
    });
  }
}
