import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/store.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'activities_test.dart' show scheduleWorld;
import 'daytime_test.dart' show daytimeWorld;
import 'assignment_helpers.dart';

void main() {
  test(
    'locations alone choose behavior, including home sleep and cleared slots',
    () {
      final world = scheduleWorld(), friend = world.friends['friend-1']!;
      for (final (item, activity) in [
        (RoomItem.desk, ScheduledActivity.work),
        (RoomItem.chair, ScheduledActivity.play),
        (RoomItem.bed, ScheduledActivity.rest),
      ]) {
        expect(
          assignFixtureFurniture(world, friend.id, DayPhase.morning, item),
          isNull,
        );
        expect(world.scheduledActivity(friend, DayPhase.morning), activity);
        expect(world.activeActivity(friend), activity);
        expect(friend.schedule[DayPhase.morning]!.toJson().keys, ['location']);
      }
      world.setActivityLocation(
        friend.id,
        DayPhase.morning,
        const ActivityLocation.ground(Offset(5, 5)),
      );
      expect(
        world.scheduledActivity(friend, DayPhase.morning),
        ScheduledActivity.play,
      );
      world.setActivityLocation(friend.id, DayPhase.morning, null);
      expect(
        world.scheduledActivity(friend, DayPhase.morning),
        world.activityAtLocation(world.residencyLocation(friend)),
      );
      assignFixtureFurniture(world, friend.id, DayPhase.morning, RoomItem.desk);
      world.phase = DayPhase.evening;
      expect(world.activeActivity(friend), ScheduledActivity.rest);
      expect(
        world.activeLocation(friend)!.toJson(),
        world.residencyLocation(friend)!.toJson(),
      );
    },
  );

  test(
    'furniture deletion, undo and save reload reevaluate the same reference',
    () {
      final world = scheduleWorld(), friend = world.friends['friend-1']!;
      assignFixtureFurniture(world, friend.id, DayPhase.morning, RoomItem.desk);
      final desk = friend.schedule[DayPhase.morning]!.location!.entityId;
      expect(world.activeActivity(friend), ScheduledActivity.work);
      world.delete(desk);
      expect(world.activeActivity(friend), isNot(ScheduledActivity.work));
      expect(friend.activity!.kind, RoomActivity.idle);
      world.history(false);
      expect(
        world.activeActivity(world.friends[friend.id]!),
        ScheduledActivity.work,
      );
      final loaded = RoomBuilderController.fromJson(world.toJson());
      addTearDown(loaded.dispose);
      expect(
        loaded.activeActivity(loaded.friends[friend.id]!),
        ScheduledActivity.work,
      );
    },
  );

  test(
    'desk assignment starts paper production without any activity command',
    () {
      final world = daytimeWorld(paper: true),
          friend = world.friends['friend-1']!;
      assignFixtureFurniture(world, friend.id, DayPhase.morning, RoomItem.desk);
      final area = world
          .paper!
          .spaces[friend.schedule[DayPhase.morning]!.location!.entityId]!;
      area.paper['white'] = 20;
      final engine = PaperCraftEngine(world.paper!, area);
      engine.addSheet('white', Offset.zero);
      engine.addPattern('leg', const Offset(5, 5));
      world.advancePhase();
      expect(area.inventory.stacks, isNotEmpty);
      final stock = jsonEncode(area.inventory.toJson());
      world.advancePhase();
      world.setActivityLocation(
        friend.id,
        DayPhase.morning,
        world.locationAtGround(const Offset(1.2, 1.2)),
      );
      world.advancePhase();
      expect(jsonEncode(area.inventory.toJson()), stock);
    },
  );

  test(
    'v8 activity overrides are ignored, locations preserved and source backed up',
    () async {
      final world = scheduleWorld(), friend = world.friends['friend-1']!;
      assignFixtureFurniture(world, friend.id, DayPhase.morning, RoomItem.desk);
      final old = world.toJson()..['version'] = 8;
      final raw = (old['friends'] as List).first as Map;
      raw['schedule']['morning']['activity'] = 'rest';
      raw['schedule']['afternoon']['activity'] = 'work';
      final dir = await Directory.systemTemp.createTemp(
        'contextual-assignments-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final original = jsonEncode(old);
      await File('${dir.path}/world.json').writeAsString(original);
      final store = RoomBuilderStore(dir),
          loaded = await RoomBuilderStore(dir).load();
      addTearDown(loaded.dispose);
      final restored = loaded.friends[friend.id]!;
      expect(
        loaded.scheduledActivity(restored, DayPhase.morning),
        ScheduledActivity.work,
      );
      expect(
        loaded.scheduledActivity(restored, DayPhase.afternoon),
        ScheduledActivity.play,
      );
      expect(
        restored.schedule[DayPhase.morning]!.location!.toJson(),
        friend.schedule[DayPhase.morning]!.location!.toJson(),
      );
      expect(
        restored.schedule.values.every(
          (s) => !s.toJson().containsKey('activity'),
        ),
        true,
      );
      await store.save(loaded);
      expect(await File('${dir.path}/world.v8.json').readAsString(), original);
      expect(
        jsonDecode(
          await File('${dir.path}/world.json').readAsString(),
        )['version'],
        10,
      );
    },
  );
}
