import 'residency_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_navigation.dart';
import 'activities_test.dart' show scheduleWorld;
import 'move_test.dart' show furniture;

void main() {
  test(
    'locations and activities are independent; outdoor spots persist and partitions are rejected',
    () {
      final w = scheduleWorld(), f = w.friends['friend-1']!;
      final bed = furniture(w, RoomItem.bed, const Offset(1.1, .7));
      final floor = w.locationAtGround(const Offset(.25, .25));
      expect(w.locationRoom(floor), w.friendRoom(f));
      final outside = w.locationAtGround(const Offset(-2, -2));
      expect(outside.isGround, true);
      expect(w.setActivityLocation(f.id, DayPhase.morning, outside), isNull);
      expect(
        w.setFriendActivity(f.id, DayPhase.morning, ScheduledActivity.rest),
        isNull,
      );
      expect(f.schedule[DayPhase.morning]!.location, same(outside));
      final onBed = ActivityLocation(bed.id, Offset.zero);
      expect(w.setActivityLocation(f.id, DayPhase.evening, onBed), isNull);
      expect(w.locationRoom(onBed), w.friendRoom(f));
      expect(w.restBenefit(onBed), greaterThan(w.restBenefit(floor)));
      expect(w.restBenefit(floor), greaterThan(w.restBenefit(outside)));
      w.place(w.preview(RoomItem.square, const Offset(2.25, .75)));
      final first = w.volumes.first;
      final seam = w.baseSurface(first.id, w.sharedWalls(first).single)!;
      final p = seam.frame.point(Offset(seam.frame.region.bounds.width / 2, 0));
      expect(w.place(w.preview(RoomItem.partition, Offset(p.x, -p.z))), isNull);
      final partition = w.entities.values.last;
      expect(
        w.setActivityLocation(
          f.id,
          DayPhase.morning,
          ActivityLocation(partition.id, Offset.zero),
        ),
        isNotNull,
      );
      final copy = RoomBuilderController.fromJson(w.toJson());
      addTearDown(copy.dispose);
      expect(
        copy.friends[f.id]!.schedule[DayPhase.morning]!.location!.toJson(),
        outside.toJson(),
      );
      expect(
        copy.friends[f.id]!.schedule[DayPhase.evening]!.location!.entityId,
        bed.id,
      );
    },
  );

  test(
    'outdoor plans wait for a door, then use a wall-safe route and survive load outside',
    () {
      final w = scheduleWorld(), f = w.friends['friend-1']!;
      final wall = w.surface(w.volumes.single.id, 'wall-0-0')!;
      var outsidePoint =
          wall.frame.point(const Offset(.75, 0)) + wall.frame.normal * .8;
      if (!w
          .locationAtGround(Offset(outsidePoint.x, -outsidePoint.z))
          .isGround) {
        outsidePoint =
            wall.frame.point(const Offset(.75, 0)) - wall.frame.normal * .8;
      }
      final outside = ActivityLocation.ground(
        Offset(outsidePoint.x, -outsidePoint.z),
      );
      expect(w.setActivityLocation(f.id, DayPhase.morning, outside), isNull);
      expect(f.activity!.kind, RoomActivity.idle);
      expect(f.activity!.manualPause, false);
      expect(
        w.draw(wall.owner, wall.key, const [
          Offset(.4, 0),
          Offset(.4, .8),
          Offset(1.1, .8),
          Offset(1.1, 0),
        ], cut: true),
        isNull,
      );
      expect(f.activity!.kind, RoomActivity.play);
      final nav = w.navigationForActivity(f, outside)!;
      final path = nav.route(
        nav.nearest(f.position)!,
        nav.nearest(f.activity!.target!)!,
      );
      expect(path, isNotEmpty);
      for (var i = 1; i < path.length; i++) {
        expect(
          nav.clearSegment(
            FriendNavigation.at(path[i - 1]),
            FriendNavigation.at(path[i]),
          ),
          true,
        );
      }
      assignFixtureResidencies(w);
      w.advancePhase();
      expect(w.locationAtGround(f.position).isGround, true);
      final position = f.position;
      final copy = RoomBuilderController.fromJson(w.toJson());
      addTearDown(copy.dispose);
      expect(
        (copy.friends[f.id]!.position - position).distance,
        lessThan(.001),
      );
    },
  );

  for (final paper in [false, true]) {
    test('bed rest earns more happiness than floor rest (paper $paper)', () {
      final w = scheduleWorld(), f = w.friends['friend-1']!;
      if (paper) w.activatePaperEconomy();
      final bed = furniture(w, RoomItem.bed, const Offset(1.1, .7));
      w.phase = DayPhase.evening;
      expect(
        w.setActivityLocation(
          f.id,
          DayPhase.evening,
          ActivityLocation(bed.id, Offset.zero),
        ),
        isNull,
      );
      final before = f.happiness;
      assignFixtureResidencies(w);
      w.advancePhase();
      expect(f.happiness - before, 6);
    });
  }
}
