import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/assignment_map.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'move_test.dart' show furniture;

RoomBuilderController assignmentRouteWorld() {
  final world = RoomBuilderController();
  addTearDown(world.dispose);
  for (final at in [
    const Offset(.75, .75),
    const Offset(2.25, .75),
    const Offset(2.25, 2.25),
  ]) {
    expect(world.place(world.preview(RoomItem.square, at)), isNull);
  }
  final friend = world.friends['friend-1']!;
  friend.progressionLevel = 3;
  friend.daytimeDivisions = 3;
  world.assignResidency(
    friend.id,
    world.volumes.first.id,
    const Offset(.75, .75),
  );
  world.setActivityLocation(
    friend.id,
    DayPhase.morning,
    world.locationAtGround(const Offset(2.25, 2.25)),
  );
  world.setActivityLocation(
    friend.id,
    DayPhase.afternoon,
    world.locationAtGround(const Offset(2.25, .75)),
  );
  world.setActivityLocation(
    friend.id,
    DayPhase.evening,
    world.locationAtGround(const Offset(2.25, 2.25)),
  );
  return world;
}

void main() {
  test('daily routes follow volume hops and preserve directed return legs', () {
    final world = assignmentRouteWorld();
    final before = world.encode();
    final map = FriendAssignmentMap.build(world, world.friends['friend-1']!);
    final ids = world.volumes.map((v) => v.id).toList();
    expect(map.routes.map((r) => r.volumes), [
      ids,
      [ids[2], ids[1]],
      [ids[1], ids[2]],
      ids.reversed.toList(),
    ]);
    expect(map.routes.map((r) => (r.from, r.to)), [
      (AssignmentSlot.residency, AssignmentSlot.morning),
      (AssignmentSlot.morning, AssignmentSlot.afternoon),
      (AssignmentSlot.afternoon, AssignmentSlot.evening),
      (AssignmentSlot.evening, AssignmentSlot.residency),
    ]);
    expect(map.routes.first.points, hasLength(5));
    expect(map.markers, hasLength(3));
    expect(map.markers.last.slots, [AssignmentSlot.afternoon]);
    for (final marker in map.markers) {
      final center = world.activityLocationPoint(
        explicitAssignment(
          world,
          world.friends['friend-1']!,
          marker.slots.first,
        ),
      )!;
      expect(marker.position.x, center.x);
      expect(marker.position.z, center.z);
      expect(marker.position.y, greaterThan(center.y));
    }
    expect(world.encode(), before);
  });

  test(
    'walls and windows block arrows; floor-level doors and undo update routes',
    () {
      final world = assignmentRouteWorld();
      final friend = world.friends['friend-1']!;
      friend.progressionLevel = 3;
      friend.daytimeDivisions = 3;
      final target = const Offset(2.25, 1.5);
      expect(world.place(world.preview(RoomItem.partition, target)), isNull);
      final wall = world.entities.values.last;
      expect(wall.item, RoomItem.partition);
      expect(world.roomGraph.rooms, hasLength(2));
      FriendAssignmentMap map() =>
          FriendAssignmentMap.build(world, world.friends[friend.id]!);
      expect(map().routes, isEmpty);
      void cut(double bottom, double height) {
        final ring = rectangle(.4, height, origin: Offset(.35, bottom)).outer;
        expect(
          world.draw(wall.id, 'wall-0', [...ring, ring.first], cut: true),
          isNull,
        );
      }

      cut(.4, .3);
      expect(map().routes, isEmpty);
      cut(0, .7);
      expect(map().routes, hasLength(4));
      final door = world.doorwayGraph.openings.single;
      final point = door.wall.frame.point(
        Offset((door.start + door.end) / 2, 0),
      );
      expect(
        map().routes.first.points.any(
          (p) => (p.x - point.x).abs() < 1e-8 && (p.z - point.z).abs() < 1e-8,
        ),
        true,
      );
      world.history(false);
      expect(map().routes, isEmpty);
      world.history(true);
      expect(map().routes, hasLength(4));
      final loaded = RoomBuilderController.fromJson(world.toJson());
      addTearDown(loaded.dispose);
      expect(
        FriendAssignmentMap.build(loaded, loaded.friends[friend.id]!).routes,
        hasLength(4),
      );
    },
  );

  test('furniture anchors to its exact object; floor zones stay distinct', () {
    final world = assignmentRouteWorld();
    final friend = world.friends['friend-1']!;
    friend.progressionLevel = 3;
    friend.daytimeDivisions = 3;
    final desk = furniture(world, RoomItem.desk, const Offset(.4, .6));
    for (final phase in DayPhase.values) {
      world.setActivityLocation(
        friend.id,
        phase,
        ActivityLocation(desk.id, Offset.zero),
      );
    }
    final map = FriendAssignmentMap.build(world, friend);
    expect(map.markers, hasLength(2));
    final marker = map.markers.singleWhere((m) => m.key == desk.id);
    expect(marker.slots, AssignmentSlot.values.skip(1).toList());
    expect(marker.position.x, closeTo(.4, .001));
    expect(map.routes, isEmpty);
    world.delete(desk.id);
    expect(
      FriendAssignmentMap.build(
        world,
        world.friends[friend.id]!,
      ).markers.single.slots,
      [AssignmentSlot.residency],
    );
  });

  test('unset and outdoor slots never produce invented connections', () {
    final world = assignmentRouteWorld();
    final friend = world.friends['friend-1']!;
    friend.progressionLevel = 3;
    friend.daytimeDivisions = 3;
    final desk = furniture(world, RoomItem.desk, const Offset(.4, .6));
    world.setActivityLocation(
      friend.id,
      DayPhase.afternoon,
      ActivityLocation(desk.id, Offset.zero),
    );
    expect(world.delete(desk.id), isNull);
    world.setActivityLocation(
      friend.id,
      DayPhase.morning,
      const ActivityLocation.ground(Offset(9, 9)),
    );
    var map = FriendAssignmentMap.build(world, friend);
    expect(map.routes.map((r) => r.to), [AssignmentSlot.residency]);
    expect(
      map.markers.expand((m) => m.slots),
      isNot(contains(AssignmentSlot.afternoon)),
    );
    world.setActivityLocation(
      friend.id,
      DayPhase.evening,
      const ActivityLocation.ground(Offset(9, 9)),
    );
    map = FriendAssignmentMap.build(world, friend);
    expect(map.routes, isEmpty);
    expect(
      map.markers
          .where((m) => m.key.startsWith('@assignment/@ground/'))
          .single
          .slots,
      [AssignmentSlot.morning, AssignmentSlot.evening],
    );
  });
}
