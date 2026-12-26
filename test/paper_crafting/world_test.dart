import '../room_builder/residency_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/paper_crafting/engine.dart';

void main() {
  test('starter supplies can be used, saved and reset without duplication', () {
    final w = RoomBuilderController(paperGame: true);
    addTearDown(w.dispose);
    expect(w.availableStock[RoomItem.desk], 1);
    expect(w.availableStock[RoomItem.bed], 2);
    expect(w.paper!.personal.paper, {'white': 36, 'sage': 2, 'rose': 2});
    w.paper!.personal.paper['sage'] = 0;
    w.paper!.personal.paper.remove('rose');
    expect(w.place(w.preview(RoomItem.floor, const Offset(.75, .75))), isNull);
    expect(
      w.place(
        w.preview(
          RoomItem.desk,
          const Offset(.7, .9),
          support: w.surface(w.volumes.single.id, 'floor'),
        ),
      ),
      isNull,
    );
    expect(w.availableStock[RoomItem.desk], 0);
    final saved = RoomBuilderController.fromJson(w.toJson());
    addTearDown(saved.dispose);
    expect(saved.availableStock[RoomItem.desk], 0);
    expect(saved.availableStock[RoomItem.bed], 2);
    expect(saved.paper!.personal.paper['sage'], 0);
    expect(saved.paper!.personal.paper['rose'], isNull);
    expect(
      saved.entities.values.where((e) => e.item == RoomItem.desk),
      hasLength(1),
    );
    saved.clear();
    expect(saved.availableStock[RoomItem.desk], 1);
    expect(saved.availableStock[RoomItem.bed], 2);
    expect(saved.paper!.personal.paper['white'], 36);
    expect(saved.paper!.personal.paper['sage'], 2);
    expect(saved.paper!.personal.paper['rose'], 2);
  });
  test(
    'partitions preview on bare floors, divide them, and survive saving',
    () {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      expect(w.preview(RoomItem.partition, Offset.zero).valid, false);
      expect(
        w.place(w.preview(RoomItem.floor, const Offset(.75, .75))),
        isNull,
      );
      expect(
        w.preview(RoomItem.partition, const Offset(1.5, .75)).valid,
        false,
      );
      expect(w.surfaces.every((s) => s.key == 'floor'), true);
      expect(
        w.place(w.preview(RoomItem.floor, const Offset(2.25, .75))),
        isNull,
      );
      expect(w.roomGraph.rooms.length, 1);
      final proposal = w.preview(RoomItem.partition, const Offset(1.5, .75));
      expect(proposal.valid, true);
      expect(w.place(proposal), isNull);
      expect(w.paper!.personal.paper['white'], 33);
      expect(w.roomGraph.rooms.length, 2);
      expect(
        w.preview(RoomItem.partition, const Offset(1.5, .75)).valid,
        false,
      );
      final copy = RoomBuilderController.fromJson(w.toJson());
      addTearDown(copy.dispose);
      final wall = copy.entities.values.singleWhere(
        (e) => e.item == RoomItem.partition,
      );
      expect(copy.surface(wall.id, 'wall-0')!.regions, isNotEmpty);
      expect(copy.roomGraph.rooms.length, 2);
      expect(copy.delete(wall.id), isNull);
      expect(copy.paper!.personal.paper['white'], 34);
      expect(copy.roomGraph.rooms.length, 1);
      expect(copy.surfaces.every((s) => s.key == 'floor'), true);
    },
  );
  test(
    'bare floor collects and houses a friend, costs paper, and has no walls',
    () {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      expect(w.place(w.preview(RoomItem.floor, Offset.zero)), isNull);
      expect(w.paper!.personal.paper['white'], 35);
      expect(w.surfaces.every((s) => s.key == 'floor'), true);
      expect(w.friends['friend-1']!.collected, true);
      expect(w.friendRoom(w.friends['friend-1']!), isNotNull);
      final floor = w.rooms.single;
      final upgrade = w.preview(
        RoomItem.square,
        floor.object.region.bounds.center,
      );
      expect(upgrade.valid, true);
      expect(upgrade.entity!.id, 'upgrade-${floor.id}');
      expect(w.place(upgrade), isNull);
      expect(w.paper!.personal.paper['white'], 31);
      expect(w.rooms.single.item, RoomItem.square);
      expect(w.paper!.paidArchitecture[floor.id], 5);
      expect(w.delete(floor.id), isNull);
      expect(w.paper!.personal.paper['white'], 36);
    },
  );
  test('an exterior doorway connects only the floor sharing its wall', () {
    final w = RoomBuilderController(paperGame: true);
    addTearDown(w.dispose);
    expect(w.place(w.preview(RoomItem.square, const Offset(.75, .75))), isNull);
    final volume = w.rooms.single;
    expect(w.place(w.preview(RoomItem.floor, const Offset(2.25, .75))), isNull);
    expect(w.place(w.preview(RoomItem.floor, const Offset(-.75, .75))), isNull);
    final east = w.rooms.firstWhere(
      (e) => e.object.region.bounds.center.dx > 1.5,
    );
    final west = w.rooms.firstWhere(
      (e) => e.object.region.bounds.center.dx < 0,
    );
    final wall = w.surfaces.firstWhere(
      (s) =>
          s.owner == volume.id &&
          s.wall &&
          (s.frame.point(s.frame.region.bounds.center).x - 1.5).abs() < .1,
    );
    final cut = rectangle(.5, .8, origin: const Offset(.5, 0)).outer;
    expect(w.draw(volume.id, wall.key, [...cut, cut.first], cut: true), isNull);
    final room = w.roomGraph.roomOfVolume[volume.id]!;
    expect(
      w.doorwayGraph.connectedRooms(room),
      contains(w.roomGraph.roomOfVolume[east.id]),
    );
    expect(
      w.doorwayGraph.connectedRooms(room),
      isNot(contains(w.roomGraph.roomOfVolume[west.id])),
    );
  });
  test(
    'version six migration preserves world, stock, wallet, and archives programs once',
    () {
      final old = RoomDemo.wandering.createWorld();
      addTearDown(old.dispose);
      final json = old.toJson()
        ..['version'] = 6
        ..remove('paperEconomy');
      final w = RoomBuilderController.fromJson(json);
      addTearDown(w.dispose);
      expect(w.entities.length, old.entities.length);
      expect(w.paper!.coins, old.crafting.account.money);
      expect(w.paper!.archivedPrograms.length, w.friends.length);
      expect(w.paper!.spaces.length, 2);
      final again = RoomBuilderController.fromJson(w.toJson());
      addTearDown(again.dispose);
      expect(again.toJson(), w.toJson());
    },
  );
  test(
    'phase settlement awards XP, rent and tips once and failed saves publish nothing',
    () async {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.floor, Offset.zero));
      final f = w.friends['friend-1']!, room = w.friendRoom(f)!;
      w.setFriendActivity(f.id, DayPhase.afternoon, ScheduledActivity.play);
      w.setRent(room, 1);
      assignFixtureResidencies(w);
      final before = w.toJson();
      await expectLater(
        w.advancePhasePersisted((_) async => throw StateError('disk')),
        throwsStateError,
      );
      expect(w.toJson(), before);
      expect(w.productionBusy, false);
      await w.advancePhasePersisted((_) async {});
      expect(w.paper!.coins, 21);
      expect(w.friends[f.id]!.experience, 10);
      w.advancePhase();
      w.advancePhase();
      expect(w.paper!.coins, 28);
      expect(w.paper!.work, 1200);
      expect(w.day, 2);
      final copy = RoomBuilderController.fromJson(w.toJson());
      addTearDown(copy.dispose);
      expect(copy.paper!.coins, 28);
    },
  );
  test(
    'high rent refuses activities and causes recoverable departures preserving XP',
    () {
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.floor, Offset.zero));
      final f = w.friends['friend-1']!, room = w.friendRoom(f)!;
      f.happiness = 10;
      f.experience = 30;
      w.setRent(room, 20);
      assignFixtureResidencies(w);
      for (var i = 0; i < 9; i++) {
        w.advancePhase();
      }
      expect(f.collected, false);
      expect(f.departedDay, 3);
      expect(f.experience, 30);
      w.setRent(room, 0);
      for (var i = 0; i < 3; i++) {
        w.advancePhase();
      }
      expect(w.inviteFriend(f.id, room), isNull);
      expect(f.collected, true);
      expect(f.happiness, 40);
    },
  );
  test(
    'staffed areas spend shared paper and work without running old friend programs',
    () {
      final w = RoomDemo.wandering.createWorld();
      addTearDown(w.dispose);
      w.activatePaperEconomy();
      final desk = w.entities.values.firstWhere((e) => e.item == RoomItem.desk);
      final area = w.paper!.spaces[desk.id]!;
      area.paper['white'] = 3;
      final g = PaperCraftEngine(w.paper!, area);
      g.addSheet('white', Offset.zero);
      g.addPattern('leg', const Offset(5, 5));
      final f = w.friends.values.firstWhere((f) => f.collected);
      w.setFriendActivity(f.id, DayPhase.morning, ScheduledActivity.work);
      expect(
        w.setActivityLocation(
          f.id,
          DayPhase.morning,
          ActivityLocation(desk.id, Offset.zero),
        ),
        isNull,
      );
      final money = w.paper!.coins;
      assignFixtureResidencies(w);
      w.advancePhase();
      expect(area.inventory.stacks, isNotEmpty);
      expect(w.paper!.coins, money);
      expect(f.experience, 10);
    },
  );
}
