import 'assignment_helpers.dart';
import 'residency_helpers.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/store.dart';
import 'package:flatmates/pipeline/model.dart';
import 'package:flatmates/pipeline/limits.dart';
import 'move_test.dart' show furniture;

RoomBuilderController scheduleWorld() {
  final w = RoomBuilderController();
  addTearDown(w.dispose);
  expect(w.place(w.preview(RoomItem.square, const Offset(.75, .75))), isNull);
  expect(w.moveFriend('friend-1', const Offset(.25, .25)), isNull);
  assignFixtureResidencies(w);
  return w;
}

PipelineDefinition pillowPipeline({int level = 1}) => PipelineDefinition(
  cells: friendPipelineCells(level),
  nodes: [
    PipelineNode(
      id: 'paper',
      cell: (x: 0, y: 0),
      kind: ModuleKind.paper,
      width: 4,
      height: 2,
      outputs: {'paper:paper': Port.e},
    ),
    PipelineNode(
      id: 'craft',
      cell: (x: 1, y: 0),
      kind: ModuleKind.craft,
      blueprintId: 'pillow',
      assembly: {'paper:paper'},
    ),
  ],
  links: [
    const PipelineLink('paper', Port.e, 'craft'),
    const PipelineLink('craft', Port.n, null),
  ],
);
void main() {
  test(
    'default daytime activity persists and alternates with home sleep without crafting skill progression',
    () {
      final w = scheduleWorld(), f = w.friends['friend-1']!;
      expect(f.skillLevel, 1);
      expect(f.moduleCapacity, 3);
      expect(f.actionBudget, 9);
      expect(w.scheduledActivity(f, DayPhase.morning), ScheduledActivity.play);
      final copy = RoomBuilderController.fromJson(jsonDecode(w.encode()));
      addTearDown(copy.dispose);
      expect(copy.encode(), w.encode());
      for (var i = 0; i < 6; i++) {
        w.advancePhase();
      }
      expect(w.day, 4);
      expect(w.phase, DayPhase.morning);
      expect(f.skillLevel, 1);
      expect(f.experience, 0);
      expect(w.canUndo, isFalse);
    },
  );
  test(
    'rest accepts floor, chair, and bed; references follow movement and detect deletion',
    () {
      final w = scheduleWorld(), f = w.friends['friend-1']!;
      final chair = furniture(w, RoomItem.chair, const Offset(.8, .8));
      final bed = furniture(w, RoomItem.bed, const Offset(1.2, .7));
      for (final entity in [w.volumes.first, chair, bed]) {
        final location = ActivityLocation(
          entity.id,
          entity.item.isRoom ? const Offset(.3, .3) : Offset.zero,
        );
        expect(w.setActivityLocation(f.id, DayPhase.evening, location), isNull);
      }
      final location = f.schedule[DayPhase.evening]!.location!;
      expect(w.delete(bed.id), isNull);
      expect(w.activityLocationPoint(location), isNull);
      w.history(false);
      expect(w.activityLocationPoint(location), isNotNull);
      final restored = w.friends[f.id]!;
      expect(restored.schedule[DayPhase.evening]!.location!.entityId, bed.id);
    },
  );
  test('budgets are shared across nodes; operation types cannot be mixed', () {
    for (var level = 1; level <= 4; level++) {
      final friend = RoomFriend(
        id: 'friend-1',
        kind: 0,
        level: 1,
        discovery: Offset.zero,
        skillLevel: level,
      );
      expect(friend.moduleCapacity, [3, 6, 9, 16][level - 1]);
      expect(friend.actionBudget, [9, 18, 27, 48][level - 1]);
      final d = PipelineDefinition(
        cells: friendPipelineCells(level),
        nodes: [
          for (var i = 0; i < 2; i++)
            PipelineNode(
              id: 'm$i',
              cell: (x: i, y: 0),
              kind: ModuleKind.move,
              commands: [
                for (var j = 0; j < friend.actionBudget ~/ 2; j++)
                  PipelineCommand(
                    id: '$i-$j',
                    kind: CommandKind.move,
                    targets: ['paper'],
                    points: [const Offset(1, 0)],
                  ),
              ],
            ),
        ],
      );
      expect(friendPipelineIssue(d, level), isNull);
      while (pipelineActions(d) <= friend.actionBudget) {
        d.nodes.first.commands.add(
          PipelineCommand(
            id: 'extra-${pipelineActions(d)}',
            kind: CommandKind.move,
            targets: ['paper'],
            points: [Offset.zero],
          ),
        );
      }
      expect(friendPipelineIssue(d, level), contains('across all modules'));
      d.nodes.first.commands.clear();
      d.nodes.first.commands.add(
        PipelineCommand(
          id: 'cut',
          kind: CommandKind.cut,
          targets: ['paper'],
          points: [Offset.zero, const Offset(1, 1)],
        ),
      );
      expect(friendPipelineIssue(d, level), contains('own operation'));
    }
  });
  test(
    'desk assignments produce with furniture throughput; floor assignments do not craft',
    () {
      for (final deskWork in [false, true]) {
        final w = scheduleWorld(), f = w.friends['friend-1']!;
        final desk = furniture(w, RoomItem.desk, const Offset(.9, .9));
        expect(w.saveFriendPipeline(f.id, pillowPipeline()), isNull);
        expect(
          assignFixtureFurniture(w, f.id, DayPhase.morning, RoomItem.desk),
          isNull,
        );
        expect(
          w.setActivityLocation(
            f.id,
            DayPhase.morning,
            deskWork
                ? ActivityLocation(desk.id, Offset.zero)
                : ActivityLocation(w.volumes.first.id, const Offset(.3, .3)),
          ),
          isNull,
        );
        final result = w.evaluateFriendWork(f.id, DayPhase.morning);
        expect(result.valid, deskWork);
        final money = w.crafting.account.money,
            stock = w.stock[RoomItem.pillow]!;
        w.advancePhase();
        expect(w.stock[RoomItem.pillow], stock + (deskWork ? 2 : 0));
        expect(
          w.crafting.account.money,
          deskWork ? money - result.cost + result.refund : money,
        );
        if (deskWork) {
          final record = w.crafting.records.single;
          expect(record.quality, 1.25);
          expect(record.products['pillow'], 2);
        } else {
          expect(w.crafting.records, isEmpty);
        }
        final copy = RoomBuilderController.fromJson(jsonDecode(w.encode()));
        addTearDown(copy.dispose);
        expect(copy.encode(), w.encode());
        expect(w.canUndo, isFalse);
      }
    },
  );
  test(
    'failed save leaves time and materials intact; successful commit cannot replay',
    () async {
      final w = scheduleWorld(), f = w.friends['friend-1']!;
      w.saveFriendPipeline(f.id, pillowPipeline());
      assignFixtureFurniture(w, f.id, DayPhase.morning, RoomItem.desk);
      final before = w.encode();
      await expectLater(
        w.advancePhasePersisted(
          (_) async => throw const FileSystemException('offline'),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(w.encode(), before);
      expect(w.productionBusy, isFalse);
      String? saved;
      await w.advancePhasePersisted((staged) async {
        saved = staged.encode();
      });
      expect(w.encode(), saved);
      expect(w.crafting.records.length, 1);
      expect(w.crafting.account.settledRuns.length, 1);
      w.history(false);
      expect(w.encode(), saved);
    },
  );
  test(
    'daily crafting retains completed output after the schedule or pipeline changes',
    () {
      final w = scheduleWorld(), friend = w.friends['friend-1']!;
      w.saveFriendPipeline(friend.id, pillowPipeline());
      assignFixtureFurniture(w, friend.id, DayPhase.morning, RoomItem.desk);
      final location = friend.schedule[DayPhase.morning]!.location!;
      w.setActivityLocation(friend.id, DayPhase.morning, location);
      w.advancePhase();
      assignFixtureFurniture(w, friend.id, DayPhase.morning, RoomItem.bed);
      final changed = pillowPipeline();
      changed.node('craft')!.blueprintId = 'desk';
      w.saveFriendPipeline(friend.id, changed);
      final jobs = w.dailyCrafting.toList();
      final completed = jobs.singleWhere(
        (j) => j.work.phase == DayPhase.morning,
      );
      expect(completed.complete, isTrue);
      expect(completed.work.products, {'pillow': 2});
      expect(completed.work.location!.toJson(), location.toJson());
      expect(jobs, hasLength(1));
      friend.progressionLevel = 2;
      w.setDaytimeDivisions(friend.id, 2);
      assignFixtureFurniture(w, friend.id, DayPhase.afternoon, RoomItem.desk);
      final planned = w.dailyCrafting.singleWhere(
        (j) => j.work.phase == DayPhase.afternoon,
      );
      expect(planned.complete, isFalse);
      expect(planned.work.products, {'desk': 2});
    },
  );
  test(
    'invalid work consumes no materials and records an actionable issue',
    () {
      final w = scheduleWorld(), f = w.friends['friend-1']!;
      assignFixtureFurniture(w, f.id, DayPhase.morning, RoomItem.desk);
      final money = w.crafting.account.money;
      w.advancePhase();
      expect(w.crafting.account.money, money);
      expect(w.crafting.records.single.issue, isNotNull);
      expect(w.crafting.records.single.products, isEmpty);
    },
  );
  test(
    'v5 upgrade drops spatial designations, backs up world, and keeps earned inventory',
    () async {
      final w = scheduleWorld();
      final old = w.toJson()..['version'] = 5;
      old['workshop'] = old.remove('crafting');
      old['workshop']['account']['money'] = 137;
      old['workshop']['craftedStock']['pillow'] = 2;
      old['stock']['pillow'] += 2;
      (old['workshop'] as Map)['areas'] = [
        {'obsolete': true},
      ];
      for (final f in old['friends']) {
        f.remove('schedule');
        f.remove('pipeline');
        f.remove('skillLevel');
      }
      final dir = await Directory.systemTemp.createTemp('friend-schedule-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/world.json').writeAsString(jsonEncode(old));
      final store = RoomBuilderStore(dir),
          loaded = await RoomBuilderStore(dir).load();
      addTearDown(loaded.dispose);
      expect(loaded.toJson()['version'], 10);
      expect(loaded.toJson().containsKey('workshop'), isFalse);
      expect(loaded.crafting.account.money, 137);
      expect(loaded.stock[RoomItem.pillow], w.stock[RoomItem.pillow]! + 2);
      expect(loaded.friends['friend-1']!.schedule.length, 3);
      expect(await File('${dir.path}/world.v5.json').exists(), isTrue);
      await store.save(loaded);
    },
  );
}
