import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart' show itemMeshes;
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/friend_navigation.dart';

void main() {
  late RoomBuilderController world;
  setUp(() {
    world = RoomBuilderController();
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
  });
  tearDown(() => world.dispose());
  RoomSurface floor() => world.surface(world.rooms.first.id, 'floor')!;

  test(
    'moving furniture snaps flush without colliding with its old footprint',
    () {
      expect(
        world.place(
          world.preview(
            RoomItem.desk,
            const Offset(.75, .2),
            support: floor(),
            snap: false,
          ),
        ),
        isNull,
      );
      final desk = world.entities.values.last;
      final before = world.encode();
      final wall = world.surface(world.rooms.first.id, 'wall-0-0')!;
      final move = world.previewMoveAgainstWall(
        desk.id,
        wall,
        .75,
        Vector3(.75, 2, 2),
      );
      expect(move.valid, true);
      expect(move.entity!.id, desk.id);
      expect(move.entity!.object.region.bounds.top, closeTo(.01, 1e-8));
      expect(world.encode(), before);
    },
  );

  test(
    'friends at wall bases keep navigation clearance and never jump through a blocked wall',
    () {
      final wall = world.surface(world.rooms.first.id, 'wall-0-0')!;
      final anchor = world.wallFloorTarget(
        wall,
        .75,
        Vector3(.75, 2, 2),
        halfAlong: friendWallClearance,
        halfDepth: friendWallClearance,
      )!;
      final point = anchor.floor.frame.point(anchor.point);
      final ground = Offset(point.x, -point.z);
      expect(ground.dy, closeTo(.01 + friendWallClearance, 1e-6));
      expect(world.friendDropIssue('friend-1', ground), isNull);
      expect(
        world.place(
          world.preview(
            RoomItem.desk,
            const Offset(.75, .2),
            support: floor(),
            snap: false,
          ),
        ),
        isNull,
      );
      expect(world.friendDropIssue('friend-1', ground), isNotNull);
      expect(
        world
            .wallFloorTarget(
              wall,
              .75,
              Vector3(.75, 2, 2),
              halfAlong: friendWallClearance,
              halfDepth: friendWallClearance,
            )!
            .point,
        anchor.point,
      );
    },
  );

  test(
    'wall aiming places flush on the available floor, without grid drift',
    () {
      final wall = world.surface(world.rooms.first.id, 'wall-0-0')!;
      for (final along in [0.0, .75, 1.5]) {
        final p = world.previewAgainstWall(
          RoomItem.desk,
          wall,
          along,
          Vector3(.75, 2, 2),
        );
        expect(p.valid, true);
        expect(p.entity!.object.region.bounds.top, closeTo(.01, 1e-8));
        expect(world.place(p), isNull);
        expect(world.delete(world.entities.values.last.id), isNull);
      }
    },
  );

  test(
    'shared edges with objects are allowed, but actual overlap is rejected',
    () {
      final a = world.preview(
        RoomItem.desk,
        const Offset(.5, .75),
        support: floor(),
        snap: false,
      );
      expect(world.place(a), isNull);
      final touching = world.preview(
        RoomItem.desk,
        const Offset(.98, .75),
        support: floor(),
        snap: false,
      );
      expect(touching.valid, true);
      expect(
        world
            .preview(
              RoomItem.desk,
              const Offset(.97, .75),
              support: floor(),
              snap: false,
            )
            .valid,
        false,
      );
      final snapped = world.preview(
        RoomItem.desk,
        const Offset(1, .75),
        support: floor(),
      );
      expect(snapped.valid, true);
      expect(
        snapped.entity!.object.region.bounds.left,
        closeTo(a.entity!.object.region.bounds.right, 1e-8),
      );
      expect(world.place(snapped), isNull);
      expect(
        world.entities.values.last.object.region.bounds.left,
        closeTo(.74, 1e-8),
      );
    },
  );

  test('wall contact is valid while wall penetration is rejected', () {
    expect(
      world
          .preview(
            RoomItem.desk,
            const Offset(.75, .135),
            support: floor(),
            snap: false,
          )
          .valid,
      true,
    );
    expect(
      world
          .preview(
            RoomItem.desk,
            const Offset(.75, .13),
            support: floor(),
            snap: false,
          )
          .valid,
      false,
    );
    final snapped = world.preview(
      RoomItem.desk,
      const Offset(.75, .125),
      support: floor(),
    );
    expect(snapped.valid, true);
    expect(snapped.entity!.object.region.bounds.top, closeTo(.01, 1e-8));
  });

  test(
    'internal walls choose the camera side and permit placement on both sides',
    () {
      world.place(world.preview(RoomItem.square, const Offset(2.25, .75)));
      world.place(world.preview(RoomItem.partition, const Offset(1.5, .75)));
      final partition = world.entities.values.last;
      final wall = world.surface(partition.id, 'wall-0')!;
      final left = world.previewAgainstWall(
        RoomItem.desk,
        wall,
        .75,
        Vector3(0, 2, -.75),
      );
      final right = world.previewAgainstWall(
        RoomItem.desk,
        wall,
        .75,
        Vector3(3, 2, -.75),
      );
      expect(left.valid, true);
      expect(right.valid, true);
      expect(left.entity!.object.region.bounds.right, closeTo(1.49, 1e-8));
      expect(right.entity!.object.region.bounds.left, closeTo(1.5, 1e-8));
      expect(world.place(left), isNull);
      expect(world.place(right), isNull);
    },
  );

  test(
    'diagonal wall alignment rotates the actual item and survives reload',
    () {
      world.clear();
      world.place(world.preview(RoomItem.triangle, Offset.zero));
      final wall = world.surface(world.rooms.first.id, 'wall-0-1')!;
      final outside = wall.frame.point(const Offset(.75, .5), 2);
      final p = world.previewAgainstWall(RoomItem.desk, wall, .75, outside);
      expect(p.valid, true);
      expect(p.entity!.alignment.abs(), greaterThan(.1));
      final frame = p.entity!.frame;
      final closest = p.entity!.object.region.outer
          .map(
            (point) =>
                (frame.point(point) - wall.frame.origin).dot(wall.frame.normal),
          )
          .reduce(math.max);
      expect(closest, closeTo(0, 1e-8));
      expect(world.place(p), isNull);
      final saved = RoomBuilderController.fromJson(jsonDecode(world.encode()));
      addTearDown(saved.dispose);
      final loaded = saved.entities.values.last;
      expect(loaded.alignment, p.entity!.alignment);
      final top = itemMeshes(loaded).last;
      for (final point in top.geometry.vertices) {
        expect(loaded.object.region.contains(loaded.frame.local(point)), true);
      }
    },
  );

  testWidgets('devtools no longer offers automatic wall fading', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RoomBuilderDevTools(
            world: world,
            onClose: () {},
            onClear: () {},
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('wall-fade-distance')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
