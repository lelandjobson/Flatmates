import 'assignment_helpers.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/store.dart';
import 'package:flatmates/room_builder/assignment_map.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'activities_test.dart' show scheduleWorld, pillowPipeline;
import 'move_test.dart' show furniture;
import 'residency_helpers.dart';

RoomBuilderController daytimeWorld({bool paper = false, int divisions = 1}) {
  final world = RoomBuilderController(paperGame: paper);
  addTearDown(world.dispose);
  world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
  final friend = world.friends['friend-1']!;
  friend.progressionLevel = divisions;
  world.setDaytimeDivisions(friend.id, divisions);
  assignFixtureResidencies(world);
  for (final slot in friend.daytimeSlots) {
    world.setActivityLocation(
      friend.id,
      slot,
      world.locationAtGround(const Offset(.3, .3)),
    );
  }
  return world;
}

void main() {
  test('defaults to daytime and home sleep; level gates halves and thirds', () {
    final world = scheduleWorld(), friend = world.friends['friend-1']!;
    expect(friend.daytimeCount, 1);
    expect(friend.maxDaytimeDivisions, 1);
    expect(world.setDaytimeDivisions(friend.id, 2), isNotNull);
    friend.progressionLevel = 2;
    expect(world.setDaytimeDivisions(friend.id, 2), isNull);
    expect(world.setDaytimeDivisions(friend.id, 3), isNotNull);
    friend.progressionLevel = 3;
    expect(world.setDaytimeDivisions(friend.id, 3), isNull);
    expect(world.setDaytimeDivisions(friend.id, 0), isNotNull);
    expect(world.setDaytimeDivisions(friend.id, 4), isNotNull);
    expect(friend.skillLevel, 1);
    expect(friend.actionBudget, 9);
  });

  test(
    'level-up appends active slots with independent copies of the previous plan',
    () {
      final world = scheduleWorld(), friend = world.friends['friend-1']!;
      assignFixtureFurniture(world, friend.id, DayPhase.morning, RoomItem.desk);
      world.setActivityLocation(
        friend.id,
        DayPhase.morning,
        world.locationAtGround(const Offset(.3, .3)),
      );
      friend.gainXp(50);
      expect(friend.progressionLevel, 2);
      expect(friend.daytimeCount, 2);
      expect(
        friend.schedule[DayPhase.afternoon]!.toJson(),
        friend.schedule[DayPhase.morning]!.toJson(),
      );
      world.setDaytimeDivisions(friend.id, 2);
      expect(
        identical(
          friend.schedule[DayPhase.morning],
          friend.schedule[DayPhase.afternoon],
        ),
        false,
      );
      assignFixtureFurniture(
        world,
        friend.id,
        DayPhase.afternoon,
        RoomItem.bed,
      );
      expect(
        world.scheduledActivity(friend, DayPhase.morning),
        ScheduledActivity.play,
      );
      friend.gainXp(100);
      expect(friend.progressionLevel, 3);
      expect(friend.daytimeCount, 3);
      expect(
        friend.schedule[DayPhase.evening]!.toJson(),
        friend.schedule[DayPhase.afternoon]!.toJson(),
      );
      final loaded = RoomBuilderController.fromJson(world.toJson());
      addTearDown(loaded.dispose);
      loaded.setActivityLocation(
        friend.id,
        DayPhase.afternoon,
        loaded.locationAtGround(const Offset(1.2, 1.2)),
      );
      loaded.setDaytimeDivisions(friend.id, 3);
      final copy = loaded.friends[friend.id]!;
      expect(
        copy.schedule[DayPhase.evening]!.toJson(),
        isNot(copy.schedule[DayPhase.afternoon]!.toJson()),
      );
      expect(
        copy.schedule[DayPhase.morning]!.location!.local,
        isNot(copy.schedule[DayPhase.evening]!.location!.local),
      );
      assignFixtureFurniture(loaded, copy.id, DayPhase.evening, RoomItem.chair);
      loaded.setDaytimeDivisions(copy.id, 1);
      loaded.setDaytimeDivisions(copy.id, 3);
      expect(
        loaded.scheduledActivity(copy, DayPhase.evening),
        ScheduledActivity.play,
      );
      expect(
        loaded.scheduledActivity(copy, DayPhase.afternoon),
        ScheduledActivity.play,
      );
    },
  );

  test(
    'multiple levels append independent plans and fresh legacy slots migrate',
    () {
      final world = scheduleWorld(), friend = world.friends['friend-1']!;
      world.setActivityLocation(
        friend.id,
        DayPhase.morning,
        world.locationAtGround(const Offset(.3, .3)),
      );
      final plan = friend.schedule[DayPhase.morning]!.toJson();
      final saved = friend.toJson();
      saved['progressionLevel'] = 3;
      final migrated = RoomFriend.fromJson(saved);
      expect(migrated.daytimeCount, 3);
      expect(
        migrated.schedule.values.map((slot) => slot.toJson()),
        everyElement(plan),
      );
      friend.gainXp(150);
      expect(friend.progressionLevel, 3);
      expect(friend.daytimeCount, 3);
      expect(
        friend.schedule.values.map((slot) => slot.toJson()),
        everyElement(plan),
      );
      expect(
        identical(
          friend.schedule[DayPhase.afternoon],
          friend.schedule[DayPhase.evening],
        ),
        false,
      );
      friend.gainXp(150);
      expect(friend.progressionLevel, 4);
      expect(friend.daytimeCount, 3);
    },
  );

  test('fresh thirds copy the last plan; older saved slots remain intact', () {
    final world = scheduleWorld(), friend = world.friends['friend-1']!;
    assignFixtureFurniture(world, friend.id, DayPhase.morning, RoomItem.desk);
    world.setActivityLocation(
      friend.id,
      DayPhase.morning,
      world.locationAtGround(const Offset(.3, .3)),
    );
    friend.progressionLevel = 3;
    world.setDaytimeDivisions(friend.id, 3);
    expect(
      friend.schedule.values.map((slot) => slot.toJson()),
      everyElement(friend.schedule[DayPhase.morning]!.toJson()),
    );
    final saved = friend.toJson()..remove('initializedDaytimeSlots');
    saved['daytimeDivisions'] = 1;
    saved['schedule']['evening']['activity'] = 'rest';
    final old = RoomFriend.fromJson(saved);
    old.prepareDaytimeSlots(3);
    expect(
      old.schedule[DayPhase.evening]!.toJson().containsKey('activity'),
      false,
    );
  });

  test('collapse retains dormant plans, hides their routes, and undoes', () {
    final world = daytimeWorld(divisions: 3);
    final friend = world.friends['friend-1']!;
    assignFixtureFurniture(world, friend.id, DayPhase.evening, RoomItem.desk);
    final saved = friend.schedule[DayPhase.evening]!.toJson();
    world.setDaytimeDivisions(friend.id, 1);
    expect(friend.schedule[DayPhase.evening]!.toJson(), saved);
    expect(explicitAssignment(world, friend, AssignmentSlot.evening), isNull);
    expect(
      FriendAssignmentMap.build(world, friend).markers.expand((m) => m.slots),
      isNot(contains(AssignmentSlot.evening)),
    );
    final loaded = RoomBuilderController.fromJson(world.toJson());
    addTearDown(loaded.dispose);
    expect(loaded.friends[friend.id]!.daytimeCount, 3);
    loaded.setDaytimeDivisions(friend.id, 3);
    expect(
      loaded.friends[friend.id]!.schedule[DayPhase.evening]!.toJson(),
      saved,
    );
    world.history(false);
    expect(world.friends[friend.id]!.daytimeCount, 3);
  });

  test('palette samples one midpoint, two endpoints, or three stops', () {
    final colors = [
      for (var count = 1; count <= 3; count++)
        [
          for (final slot in AssignmentSlot.values.skip(1).take(count))
            friendAssignmentTheme.color(slot, divisions: count),
        ],
    ];
    expect(colors[0], [colors[2][1]]);
    expect(colors[1], [colors[2][0], colors[2][2]]);
    expect(colors[2].map((c) => c.toARGB32()), [
      0xfff3d65b,
      0xfff0a65d,
      0xffed765f,
    ]);
  });

  test('mixed halves and thirds advance exact boundaries and roundtrip', () {
    final world = daytimeWorld(divisions: 2);
    final first = world.friends['friend-1']!;
    final second = RoomFriend(
      id: 'friend-2',
      kind: 1,
      level: 2,
      discovery: const Offset(1.2, 1.2),
      collected: true,
      homeVolume: first.homeVolume,
      progressionLevel: 3,
      daytimeDivisions: 3,
    );
    world.friends[second.id] = second;
    assignFixtureResidencies(world);
    final expected = [
      (0, DayPhase.morning, DayPhase.morning),
      (2, DayPhase.morning, DayPhase.afternoon),
      (3, DayPhase.afternoon, DayPhase.afternoon),
      (4, DayPhase.afternoon, DayPhase.evening),
    ];
    var elapsed = 0;
    for (final (tick, a, b) in expected) {
      expect(world.dayTick, tick);
      expect(world.activeDaytimeSlot(first), a);
      expect(world.activeDaytimeSlot(second), b);
      final copy = RoomBuilderController.fromJson(world.toJson());
      addTearDown(copy.dispose);
      expect(copy.dayTick, tick);
      expect(copy.nextDayTick, world.nextDayTick);
      elapsed += world.elapsedSixths;
      world.advancePhase();
    }
    expect(elapsed, 6);
    expect(world.isNight, true);
    expect(world.activeActivity(first), ScheduledActivity.rest);
    expect(
      world.activeLocation(first)!.toJson(),
      world.residencyLocation(first)!.toJson(),
    );
    world.advancePhase();
    expect(world.day, 2);
    expect(world.dayTick, 0);
  });

  test(
    'sleep uses residency bed even when third daytime slot works elsewhere',
    () {
      final world = daytimeWorld(divisions: 3),
          friend = world.friends['friend-1']!;
      final bed = furniture(world, RoomItem.bed, const Offset(1.1, .8));
      world.assignResidency(
        friend.id,
        world.volumes.first.id,
        const Offset(.75, .75),
        bedId: bed.id,
      );
      assignFixtureFurniture(world, friend.id, DayPhase.evening, RoomItem.desk);
      world.dayTick = 4;
      expect(world.activeActivity(friend), ScheduledActivity.work);
      world.advancePhase();
      expect(world.isNight, true);
      expect(world.activeActivity(friend), ScheduledActivity.rest);
      expect(world.activeLocation(friend)!.entityId, bed.id);
      expect(world.restBenefit(world.activeLocation(friend)), 6);
    },
  );

  test('one, half and third day schedules conserve happiness, XP and rent', () {
    final totals = <Object>[];
    for (var divisions = 1; divisions <= 3; divisions++) {
      final world = daytimeWorld(paper: true, divisions: divisions);
      final friend = world.friends['friend-1']!;
      world.setRent(world.friendRoom(friend)!, 1);
      final money = world.paper!.coins;
      while (world.day == 1) {
        world.advancePhase();
      }
      totals.add((
        friend.happiness,
        friend.experience,
        world.paper!.coins - money,
      ));
      expect(friend.experience, 20);
      expect(friend.happiness, 55);
    }
    expect(totals.toSet(), hasLength(1));
  });

  test('paper work conserves progress and materials across subdivisions', () {
    final totals = <Object>[];
    for (var divisions = 1; divisions <= 3; divisions++) {
      final world = daytimeWorld(paper: true, divisions: divisions);
      final friend = world.friends['friend-1']!;
      final desk = furniture(world, RoomItem.desk, const Offset(.7, .9));
      world.paper!.balance.friendWork = 601;
      final area = world.paper!.spaces[desk.id]!;
      area.paper['white'] = 20;
      final engine = PaperCraftEngine(world.paper!, area);
      engine.addSheet('white', Offset.zero);
      engine.addPattern('leg', const Offset(5, 5));
      for (final slot in friend.daytimeSlots) {
        assignFixtureFurniture(world, friend.id, slot, RoomItem.desk);
        world.setActivityLocation(
          friend.id,
          slot,
          ActivityLocation(desk.id, Offset.zero),
        );
      }
      while (!world.isNight) {
        world.advancePhase();
      }
      totals.add((
        area.paper['white'],
        area.inventory.stacks.fold<int>(0, (n, s) => n + s.count),
        area.nodes.last.progress.round(),
      ));
      expect(area.inventory.stacks, isNotEmpty);
    }
    expect(totals.toSet(), hasLength(1));
  });

  test('pipeline partial work survives saves and earns one batch per day', () {
    var world = daytimeWorld(divisions: 3);
    final id = world.friends['friend-1']!.id;
    world.saveFriendPipeline(id, pillowPipeline());
    for (final slot in world.friends[id]!.daytimeSlots) {
      assignFixtureFurniture(world, id, slot, RoomItem.desk);
    }
    world.advancePhase();
    expect(world.crafting.records, isEmpty);
    expect(world.friends[id]!.timeRemainders['pipelineWork'], 2);
    world = RoomBuilderController.fromJson(world.toJson());
    addTearDown(world.dispose);
    world.advancePhase();
    expect(world.crafting.records, isEmpty);
    world.advancePhase();
    expect(world.crafting.records.single.products, {'pillow': 2});
    expect(world.friends[id]!.timeRemainders['pipelineWork'], 0);
    world.advancePhase();
    expect(world.crafting.records, hasLength(1));
  });

  test('resplitting midday preserves elapsed time and total rewards', () {
    final world = daytimeWorld(paper: true, divisions: 3);
    final friend = world.friends['friend-1']!;
    world.advancePhase();
    expect(world.dayTick, 2);
    world.setDaytimeDivisions(friend.id, 2);
    expect(world.dayTick, 2);
    world.advancePhase();
    expect(world.dayTick, 3);
    world.setDaytimeDivisions(friend.id, 1);
    world.advancePhase();
    expect(world.dayTick, 6);
    expect(friend.experience, 10);
    expect(friend.happiness, 52);
  });

  test('partial settlement is atomic and v7 loads keep a backup', () async {
    final world = daytimeWorld(paper: true, divisions: 3);
    world.advancePhase();
    expect(world.dayTick, 2);
    final before = world.encode();
    await expectLater(
      world.advancePhasePersisted((_) async => throw StateError('disk')),
      throwsStateError,
    );
    expect(world.encode(), before);
    await world.advancePhasePersisted((_) async {});
    expect(world.dayTick, 4);
    expect(world.friends['friend-1']!.experience, 6);
    expect(world.friends['friend-1']!.timeRemainders['experience'], 4);
    final loaded = RoomBuilderController.fromJson(world.toJson());
    addTearDown(loaded.dispose);
    loaded.advancePhase();
    expect(loaded.isNight, true);
    expect(loaded.friends['friend-1']!.experience, 10);
    expect(loaded.paper!.settled, hasLength(3));
    final directory = await Directory.systemTemp.createTemp('daytime-save-');
    addTearDown(() => directory.delete(recursive: true));
    final legacy = world.toJson()..['version'] = 7;
    legacy.remove('dayTick');
    for (final raw in legacy['friends'] as List) {
      (raw as Map).remove('daytimeDivisions');
      raw.remove('timeRemainders');
    }
    final original = jsonEncode(legacy);
    await File('${directory.path}/world.json').writeAsString(original);
    final store = RoomBuilderStore(directory);
    final migrated = await store.load();
    addTearDown(migrated.dispose);
    await store.save(migrated);
    expect(
      await File('${directory.path}/world.v7.json').readAsString(),
      original,
    );
    expect(
      jsonDecode(
        await File('${directory.path}/world.json').readAsString(),
      )['version'],
      10,
    );
    expect(migrated.friends['friend-1']!.daytimeCount, 3);
  });

  test(
    'v7 migrates without losing dormant assignments; invalid time rejected',
    () {
      final world = daytimeWorld(divisions: 3);
      final json = world.toJson()..['version'] = 7;
      json.remove('dayTick');
      final raw = (json['friends'] as List).first as Map;
      final schedule = raw['schedule'];
      raw.remove('daytimeDivisions');
      raw.remove('timeRemainders');
      final migrated = RoomBuilderController.fromJson(json);
      addTearDown(migrated.dispose);
      expect(migrated.friends['friend-1']!.daytimeCount, 3);
      expect(migrated.friends['friend-1']!.toJson()['schedule'], schedule);
      for (final bad in [-1, 7]) {
        expect(
          () =>
              RoomBuilderController.fromJson(world.toJson()..['dayTick'] = bad),
          throwsFormatException,
        );
      }
      raw['daytimeDivisions'] = 4;
      expect(
        () => RoomFriend.fromJson(Map<String, dynamic>.from(raw)),
        throwsFormatException,
      );
      raw['daytimeDivisions'] = 1;
      raw['timeRemainders'] = {'experience': 6};
      expect(
        () => RoomFriend.fromJson(Map<String, dynamic>.from(raw)),
        throwsFormatException,
      );
    },
  );
}
