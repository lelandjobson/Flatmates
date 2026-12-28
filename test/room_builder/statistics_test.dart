import 'assignment_helpers.dart';
import 'dart:ui' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/statistics.dart';
import 'move_test.dart' show furniture;

RoomBuilderController statsWorld() {
  final w = RoomBuilderController();
  addTearDown(w.dispose);
  w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
  w.friends.clear();
  return w;
}

void cut(RoomBuilderController w, String owner, String face, Rect box) {
  final points = rectangle(box.width, box.height, origin: box.topLeft).outer;
  expect(w.draw(owner, face, [...points, points.first], cut: true), isNull);
}

void main() {
  test('moderate exterior windows help; excessive glazing loses comfort', () {
    final w = statsWorld(), owner = w.volumes.first.id;
    final baseline = calculateRoomStatistics(w).values.single;
    cut(w, owner, 'wall-0-0', const Rect.fromLTWH(.25, .3, 1, .5));
    final daylight = calculateRoomStatistics(w).values.single;
    expect(daylight.windowArea, closeTo(.5, 1e-5));
    expect(daylight.comfort, greaterThan(baseline.comfort));
    for (var i = 0; i < 4; i++) {
      cut(w, owner, 'wall-0-$i', const Rect.fromLTWH(.1, .1, 1.3, .85));
    }
    final overglazed = calculateRoomStatistics(w).values.single;
    expect(overglazed.glazingRatio, greaterThan(.6));
    expect(overglazed.comfort, lessThan(daylight.comfort));
  });

  test(
    'widening a window to the floor reclassifies it; extra doors reduce comfort',
    () {
      final w = statsWorld(), owner = w.volumes.first.id;
      cut(w, owner, 'wall-0-0', const Rect.fromLTWH(.4, .3, .5, .4));
      expect(
        calculateRoomStatistics(w).values.single.windowArea,
        closeTo(.2, 1e-5),
      );
      cut(w, owner, 'wall-0-0', const Rect.fromLTWH(.4, 0, .5, .35));
      final oneDoor = calculateRoomStatistics(w).values.single;
      expect(oneDoor.windowArea, closeTo(0, 1e-5));
      expect(oneDoor.doors, 1);
      cut(w, owner, 'wall-0-1', const Rect.fromLTWH(.2, 0, .3, .5));
      cut(w, owner, 'wall-0-2', const Rect.fromLTWH(.2, 0, .3, .5));
      final manyDoors = calculateRoomStatistics(w).values.single;
      expect(manyDoors.doors, 3);
      expect(manyDoors.noise, greaterThan(oneDoor.noise));
      expect(manyDoors.comfort, lessThan(oneDoor.comfort));
    },
  );

  test(
    'fully embedded room loses comfort; interior windows do not count as daylight',
    () {
      final w = statsWorld(), center = w.volumes.first;
      w.preset[RoomItem.square] = 9;
      w.stock[RoomItem.square] = 8;
      for (final at in [
        const Offset(.75, -.75),
        const Offset(2.25, .75),
        const Offset(.75, 2.25),
        const Offset(-.75, .75),
        const Offset(-.75, -.75),
        const Offset(2.25, -.75),
        const Offset(2.25, 2.25),
        const Offset(-.75, 2.25),
      ]) {
        expect(w.place(w.preview(RoomItem.square, at)), isNull);
      }
      for (var i = 0; i < 4; i++) {
        final wall = w.baseSurface(center.id, 'wall-0-$i')!;
        final point = wall.frame.point(
          Offset(wall.frame.region.bounds.width / 2, 0),
        );
        expect(
          w.place(w.preview(RoomItem.partition, Offset(point.x, -point.z))),
          isNull,
        );
      }
      w.friends.clear();
      final id = w.roomGraph.roomOfVolume[center.id]!;
      final stats = calculateRoomStatistics(w);
      expect(stats[id]!.embedding, closeTo(1, 1e-6));
      final outer = stats.values.firstWhere((r) => r.id != id);
      expect(stats[id]!.comfort, lessThan(outer.comfort));
      final wall = w.entities.values.firstWhere(
        (e) => e.item == RoomItem.partition,
      );
      cut(w, wall.id, 'wall-0', const Rect.fromLTWH(.3, .3, .5, .4));
      expect(calculateRoomStatistics(w)[id]!.windowArea, 0);
      expect(
        calculateRoomStatistics(w)[id]!.comfort,
        closeTo(stats[id]!.comfort, 1e-6),
      );
    },
  );

  test(
    'neighbor activity transmits noise through doors, not closed partitions',
    () {
      final w = statsWorld(), first = w.volumes.first;
      expect(
        w.place(w.preview(RoomItem.square, const Offset(2.25, .75))),
        isNull,
      );
      final second = w.volumes.last;
      final wall = w.baseSurface(first.id, w.sharedWalls(first).single)!;
      final midpoint = wall.frame.point(
        Offset(wall.frame.region.bounds.width / 2, 0),
      );
      expect(
        w.place(w.preview(RoomItem.partition, Offset(midpoint.x, -midpoint.z))),
        isNull,
      );
      final partition = w.entities.values.firstWhere(
        (e) => e.item == RoomItem.partition,
      );
      final friend = w.friends['friend-1']!;
      friend.collected = true;
      friend.homeVolume = first.id;
      friend.position = const Offset(.3, .3);
      expect(
        w.setActivityLocation(
          friend.id,
          DayPhase.morning,
          ActivityLocation(first.id, const Offset(.3, .3)),
        ),
        isNull,
      );
      assignFixtureFurniture(w, friend.id, DayPhase.morning, RoomItem.bed);
      final quiet = calculateRoomStatistics(
        w,
      )[w.roomGraph.roomOfVolume[second.id]]!.noise;
      assignFixtureFurniture(w, friend.id, DayPhase.morning, RoomItem.desk);
      expect(
        calculateRoomStatistics(w)[w.roomGraph.roomOfVolume[second.id]]!.noise,
        quiet,
      );
      cut(w, partition.id, 'wall-0', const Rect.fromLTWH(.4, 0, .4, .5));
      final loud = calculateRoomStatistics(
        w,
      )[w.roomGraph.roomOfVolume[second.id]]!.noise;
      assignFixtureFurniture(w, friend.id, DayPhase.morning, RoomItem.bed);
      final resting = calculateRoomStatistics(
        w,
      )[w.roomGraph.roomOfVolume[second.id]]!.noise;
      expect(loud, greaterThan(resting));
    },
  );

  test(
    'furnishings improve quality; schedules drive noise; inspection is read-only',
    () {
      final w = statsWorld();
      final empty = calculateRoomStatistics(w).values.single;
      furniture(w, RoomItem.bed, const Offset(1.1, .8));
      furniture(w, RoomItem.chair, const Offset(.35, 1.1));
      final furnished = calculateRoomStatistics(w).values.single;
      expect(furnished.quality, greaterThan(empty.quality));
      // The helper's edit discovers a mystery friend; collect only for this fixture.
      final friend = w.friends['friend-1']!;
      friend.collected = true;
      friend.homeVolume = w.volumes.first.id;
      assignFixtureFurniture(w, friend.id, DayPhase.morning, RoomItem.bed);
      final rest = calculateRoomStatistics(w).values.single;
      assignFixtureFurniture(w, friend.id, DayPhase.morning, RoomItem.desk);
      final before = w.encode();
      final work = calculateRoomStatistics(w).values.single;
      expect(work.noise, greaterThan(rest.noise));
      expect(w.encode(), before);
      for (final score in [work.noise, work.comfort, work.quality]) {
        expect(score, inInclusiveRange(0, 100));
      }
      final cache = RoomStatisticsCache();
      final first = cache.read(w);
      expect(identical(cache.read(w), first), true);
      expect(cache.builds, 1);
      cache.invalidate();
      expect(identical(cache.read(w), first), false);
      expect(cache.builds, 2);
    },
  );
}
