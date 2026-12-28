import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'move_test.dart' show furniture;

RoomBuilderController homeWorld() {
  final world = RoomBuilderController();
  addTearDown(world.dispose);
  expect(
    world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
    isNull,
  );
  return world;
}

void main() {
  test(
    'explicit floor occupation stays a zone through beds, save/load and undo',
    () {
      final world = homeWorld();
      final friend = world.friends['friend-1']!;
      final floor = world.volumes.first.id;
      world.assignResidency(
        friend.id,
        floor,
        const Offset(.3, .3),
        floorOnly: true,
      );
      final bed = furniture(world, RoomItem.bed, const Offset(.9, .9));
      expect(friend.residency!.bedId, isNull);
      expect(world.residencyLocation(friend)!.entityId, floor);
      final loaded = RoomBuilderController.fromJson(world.toJson());
      addTearDown(loaded.dispose);
      expect(loaded.friends[friend.id]!.residency!.floorOnly, true);
      expect(loaded.friends[friend.id]!.residency!.bedId, isNull);
      world.assignResidency(
        friend.id,
        floor,
        const Offset(.9, .9),
        bedId: bed.id,
      );
      expect(friend.residency!.bedId, bed.id);
      world.history(false);
      expect(world.friends[friend.id]!.residency!.floorOnly, true);
      expect(world.friends[friend.id]!.residency!.bedId, isNull);
    },
  );

  test(
    'discovery alerts and blocks both phase entry points without side effects',
    () async {
      final w = homeWorld();
      final friend = w.friends['friend-1']!;
      expect(friend.collected, true);
      expect(friend.residency, isNull);
      expect(w.alerts.single.friendId, friend.id);
      expect(w.alerts.single.severity, RoomAlertSeverity.urgent);
      final before = w.encode();
      w.advancePhase();
      var saved = false;
      await w.advancePhasePersisted((_) async {
        saved = true;
      });
      expect(saved, false);
      expect(w.encode(), before);
      expect(w.productionBusy, false);
      expect(
        w.assignResidency(friend.id, w.volumes.first.id, const Offset(.9, .9)),
        isNull,
      );
      expect(w.canAdvancePhase, true);
      await w.advancePhasePersisted((staged) async {
        saved = true;
        expect(staged.phase, DayPhase.evening);
      });
      expect(saved, true);
      expect(w.phase, DayPhase.evening);
    },
  );

  test(
    'residency is independent of position, schedule and happiness, saved and undoable',
    () {
      final w = homeWorld();
      final friend = w.friends['friend-1']!;
      final position = friend.position, happiness = friend.happiness;
      final schedules = friend.toJson()['schedule'];
      final before = w.encode();
      expect(
        w.assignResidency(friend.id, w.volumes.first.id, const Offset(.9, .9)),
        isNull,
      );
      expect(friend.residency!.sleepsOnFloor, true);
      expect(friend.position, position);
      expect(friend.happiness, happiness);
      expect(friend.toJson()['schedule'], schedules);
      final assigned = w.encode();
      final loaded = RoomBuilderController.fromJson(w.toJson());
      addTearDown(loaded.dispose);
      expect(loaded.encode(), assigned);
      w.history(false);
      expect(w.encode(), before);
      expect(w.alerts, hasLength(1));
      w.history(true);
      expect(w.encode(), assigned);
      w.setActivityLocation(
        friend.id,
        DayPhase.evening,
        ActivityLocation.ground(const Offset(3, 3)),
      );
      expect(w.friends[friend.id]!.residency!.point, const Offset(.9, .9));
      expect(w.moveFriend(friend.id, const Offset(1.2, 1.2)), isNull);
      expect(w.friends[friend.id]!.residency!.point, const Offset(.9, .9));
      final legacy = w.toJson();
      for (final raw in legacy['friends'] as Iterable) {
        (raw as Map).remove('residency');
      }
      final old = RoomBuilderController.fromJson(legacy);
      addTearDown(old.dispose);
      expect(old.friends[friend.id]!.residency, isNull);
      expect(old.alerts, hasLength(1));
    },
  );

  test(
    'beds have one resident, become floor when removed, and homes invalidate on deletion',
    () {
      final w = homeWorld();
      final tile = w.volumes.first.id;
      final first = w.friends['friend-1']!;
      final second = RoomFriend(
        id: 'friend-2',
        kind: 1,
        level: 2,
        discovery: const Offset(1.2, 1.2),
        collected: true,
        homeVolume: tile,
      );
      w.friends[second.id] = second;
      final bed = furniture(w, RoomItem.bed, const Offset(.9, .9));
      expect(w.assignResidency(first.id, tile, const Offset(.6, .6)), isNull);
      expect(first.residency!.bedId, bed.id);
      expect(w.canAdvancePhase, false);
      expect(
        w.assignResidency(
          second.id,
          tile,
          const Offset(1.2, 1.2),
          bedId: bed.id,
        ),
        'Bed already assigned',
      );
      expect(second.residency, isNull);
      expect(
        w.assignResidency(second.id, tile, const Offset(1.2, 1.2)),
        isNull,
      );
      expect(second.residency!.sleepsOnFloor, true);
      expect(w.delete(bed.id), isNull);
      expect(first.residency!.sleepsOnFloor, true);
      expect(w.canAdvancePhase, true);
      w.history(false);
      expect(w.friends[first.id]!.residency!.bedId, bed.id);
      expect(w.delete(tile), isNull);
      expect(w.friends[first.id]!.residency, isNull);
      expect(w.friends[second.id]!.residency, isNull);
      expect(w.alerts, hasLength(2));
    },
  );

  test(
    'moving a bed to another tile preserves residency and falls back to floor',
    () {
      final w = homeWorld();
      final tile = w.volumes.first.id;
      final friend = w.friends['friend-1']!;
      expect(w.assignResidency(friend.id, tile, const Offset(.7, .7)), isNull);
      final bed = furniture(w, RoomItem.bed, const Offset(.9, .9));
      expect(friend.residency!.bedId, bed.id);
      expect(
        w.place(w.preview(RoomItem.square, const Offset(2.25, .75))),
        isNull,
      );
      final destination = w.volumes.last;
      expect(
        w.moveFurniture(
          bed.id,
          w.previewMove(
            bed.id,
            const Offset(2.2, .9),
            support: w.surface(destination.id, 'floor'),
            snap: false,
          ),
        ),
        isNull,
      );
      expect(friend.residency!.tileId, tile);
      expect(friend.residency!.point, const Offset(.7, .7));
      expect(friend.residency!.sleepsOnFloor, true);
    },
  );

  test('invalid floor and non-bed assignments leave the world unchanged', () {
    final w = homeWorld();
    final desk = furniture(w, RoomItem.desk, const Offset(.9, .9));
    final before = w.encode();
    final tile = w.volumes.first.id;
    expect(w.assignResidency('friend-1', tile, const Offset(3, 3)), isNotNull);
    expect(
      w.assignResidency('friend-1', desk.id, const Offset(.9, .9)),
      isNotNull,
    );
    expect(
      w.assignResidency('friend-1', tile, const Offset(.9, .9), bedId: desk.id),
      isNotNull,
    );
    expect(w.assignResidency('missing', tile, const Offset(.9, .9)), isNotNull);
    expect(w.encode(), before);
  });
}
