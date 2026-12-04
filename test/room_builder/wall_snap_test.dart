import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/room_builder/wall_visibility.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
  late RoomBuilderController world;
  setUp(() {
    world = RoomBuilderController();
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
  });
  tearDown(() => world.dispose());
  RoomSurface floor() => world.surface(world.rooms.first.id, 'floor')!;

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

  test(
    'fade distance works on either side of an internal wall and can be disabled',
    () {
      world.place(world.preview(RoomItem.square, const Offset(2.25, .75)));
      world.place(world.preview(RoomItem.partition, const Offset(1.5, .75)));
      final partition = world.entities.values.last;
      final wall = world.surface(partition.id, 'wall-0')!;
      for (final sign in [-1.0, 1.0]) {
        final camera = Camera(
          name: 'partition',
          position: Vector3(1.5 + sign * 1.5, 1, -.75),
          target: Vector3(1.5 - sign * .5, 0, -.75),
          projection: ProjectionType.orthographic,
        );
        final targets = wallRevealTargets(world, camera)[partition.id]!;
        double opacity(double threshold) => surfaceOpacity(
          wall,
          partition,
          camera,
          2,
          revealTargets: targets,
          fadeDistance: threshold,
        );
        expect(opacity(0), 1);
        expect(opacity(1), 1);
        expect(opacity(8), lessThan(.4));
      }
    },
  );

  testWidgets(
    'devtools fade control updates session settings without world history',
    (tester) async {
      final before = world.encode();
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
      final slider = find.byKey(const Key('wall-fade-distance'));
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      tester.widget<Slider>(slider).onChanged!(8);
      await tester.pump();
      expect(world.wallFadeDistance.value, 8);
      expect(world.encode(), before);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
