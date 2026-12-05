import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/friend_navigation.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/store.dart';

void main() {
  RoomBuilderController world({bool furniture = false}) {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    expect(w.place(w.preview(RoomItem.square, const Offset(.75, .75))), isNull);
    if (furniture) {
      for (final entry in [
        (RoomItem.desk, const Offset(.4, .9)),
        (RoomItem.chair, const Offset(1.1, .9)),
      ]) {
        expect(
          w.place(
            w.preview(
              entry.$1,
              entry.$2,
              support: w.surface(w.volumes.single.id, 'floor'),
              snap: false,
            ),
          ),
          isNull,
        );
      }
    }
    return w;
  }

  test('three explicit phases settle once and roll into the next morning', () {
    final w = world();
    final f = w.friends['friend-1']!;
    expect(w.day, 1);
    expect(w.phase, DayPhase.morning);
    expect(f.activity!.nodeId, isNotNull);
    final xp = f.experience;
    final node = w.activityNodes.single;
    expect(w.canUndo, true);
    w.advancePhase();
    expect(w.phase, DayPhase.afternoon);
    expect(f.experience, xp + node.profile.experience);
    expect(f.visits[node.id], 1);
    expect(w.canUndo, false);
    w.history(false);
    expect(f.experience, xp + node.profile.experience);
    w.advancePhase();
    expect(w.phase, DayPhase.evening);
    w.advancePhase();
    expect(w.day, 2);
    expect(w.phase, DayPhase.morning);
  });

  test('animation never changes time, choices, XP or happiness', () {
    final w = world(furniture: true);
    w.advancePhase();
    final sim = RoomFriendSimulation();
    addTearDown(sim.dispose);
    sim.sync(w);
    final f = w.friends['friend-1']!;
    final activity = f.activity, xp = f.experience, happiness = f.happiness;
    for (var i = 0; i < 1800; i++) {
      sim.tick(w, 1 / 60);
    }
    expect(w.phase, DayPhase.afternoon);
    expect(w.day, 1);
    expect(f.activity, same(activity));
    expect(f.experience, xp);
    expect(f.happiness, happiness);
    if (activity!.target != null) {
      expect((f.position - activity.target!).distance, lessThan(1e-6));
    }
  });

  test('phase outcomes are independent of how long animations have run', () {
    final a = world(furniture: true);
    a.advancePhase();
    final b = RoomBuilderController.fromJson(jsonDecode(a.encode()));
    addTearDown(b.dispose);
    final sim = RoomFriendSimulation();
    addTearDown(sim.dispose);
    for (var phase = 0; phase < 12; phase++) {
      sim.sync(a);
      for (var i = 0; i < 150; i++) {
        sim.tick(a, 1 / 60);
      }
      a.advancePhase();
      b.advancePhase();
      expect(a.encode(), b.encode());
    }
  });

  test(
    'encouragement biases next choices without changing current commitments',
    () {
      final w = world(furniture: true);
      final f = w.friends['friend-1']!;
      final node = w.activityNodes.firstWhere((n) => n.objectId != null);
      final activity = f.activity, weight = w.activityWeight(f, node);
      w.encourageNode(node.id);
      expect(w.activityWeight(f, node), closeTo(weight * 3, 1e-9));
      expect(f.activity, same(activity));
      final loaded = RoomBuilderController.fromJson(jsonDecode(w.encode()));
      addTearDown(loaded.dispose);
      expect(loaded.encouragedNode, node.id);
      w.advancePhase();
      loaded.advancePhase();
      expect(w.encode(), loaded.encode());
      expect(w.encouragedNode, isNull);
      final nodeIds = <String?>{};
      for (var i = 0; i < 60; i++) {
        w.encourageNode(node.id);
        w.advancePhase();
        nodeIds.add(f.activity?.nodeId);
      }
      expect(nodeIds, contains(node.id));
      expect(nodeIds.length, greaterThan(1));
    },
  );

  test('exclusive furniture, distinct destinations and doing nothing', () {
    final w = world(furniture: true);
    final home = w.roomGraph.rooms.keys.single;
    for (var i = 2; i <= 4; i++) {
      w.friends['friend-$i'] = RoomFriend(
        id: 'friend-$i',
        kind: i % 3,
        level: i,
        discovery: const Offset(.3, .3),
        collected: true,
      );
      expect(w.assignFriend('friend-$i', home), isNull);
    }
    var idle = 0;
    for (var phase = 0; phase < 60; phase++) {
      w.advancePhase();
      final occupied = <String>{};
      final destinations = <Offset>[];
      for (final f in w.friends.values) {
        if (!f.collected) continue;
        final activity = f.activity!;
        if (activity.kind == RoomActivity.idle) idle++;
        if (activity.nodeId?.startsWith('object-') == true) {
          expect(occupied.add(activity.nodeId!), true);
        }
        final p = activity.target ?? f.position;
        for (final other in destinations) {
          expect(
            (other - p).distance,
            greaterThanOrEqualTo(friendClearance * 2 - 1e-6),
          );
        }
        destinations.add(p);
        expect(w.navigationFor(home).safe(p), true);
      }
    }
    expect(idle, greaterThan(0));
  });

  test('unreachable nodes across partitions are never chosen', () {
    final w = world();
    expect(
      w.place(w.preview(RoomItem.square, const Offset(2.25, .75))),
      isNull,
    );
    expect(
      w.place(w.preview(RoomItem.partition, const Offset(1.5, .75))),
      isNull,
    );
    final right = w.volumes.last.id;
    expect(
      w.place(
        w.preview(
          RoomItem.desk,
          const Offset(2.2, .8),
          support: w.surface(right, 'floor'),
        ),
      ),
      isNull,
    );
    final desk = w.entities.values.last.id;
    for (var i = 0; i < 24; i++) {
      w.encourageNode(desk);
      w.advancePhase();
      final f = w.friends['friend-1']!;
      expect(f.activity?.nodeId, isNot(desk));
      expect(f.activity?.nodeId, isNot(w.roomGraph.roomOfVolume[right]));
    }
  });

  test(
    'deleting a committed node cancels reward and undo restores the stay',
    () {
      final w = world(furniture: true);
      final f = w.friends['friend-1']!;
      for (
        var i = 0;
        i < 30 && f.activity?.nodeId?.startsWith('object-') != true;
        i++
      ) {
        w.advancePhase();
      }
      final activity = f.activity!;
      expect(activity.nodeId, startsWith('object-'));
      final xp = f.experience;
      w.encourageNode(activity.nodeId);
      expect(w.delete(activity.nodeId!), isNull);
      expect(f.activity!.kind, RoomActivity.idle);
      expect(w.encouragedNode, isNull);
      w.history(false);
      expect(w.friends[f.id]!.activity!.toJson(), activity.toJson());
      w.history(true);
      w.advancePhase();
      expect(w.friends[f.id]!.experience, xp);
    },
  );

  test(
    'legacy saves default safely and new activities survive atomic saves',
    () async {
      final w = world(furniture: true);
      final legacy = jsonDecode(w.encode()) as Map<String, dynamic>;
      legacy.remove('day');
      legacy.remove('phase');
      legacy.remove('encouragedNode');
      for (final f in legacy['friends']) {
        for (final key in ['activity', 'visits', 'experience', 'happiness']) {
          f.remove(key);
        }
      }
      final restored = RoomBuilderController.fromJson(legacy);
      addTearDown(restored.dispose);
      expect(restored.day, 1);
      expect(restored.phase, DayPhase.morning);
      expect(restored.friends['friend-1']!.experience, 0);
      expect(restored.friends['friend-1']!.activity, isNotNull);
      final dir = await Directory.systemTemp.createTemp('room-activities-');
      addTearDown(() => dir.delete(recursive: true));
      final store = RoomBuilderStore(dir);
      w.advancePhase();
      await store.save(w);
      final loaded = await store.load();
      addTearDown(loaded.dispose);
      expect(loaded.encode(), w.encode());
      loaded.advancePhase();
      w.advancePhase();
      expect(loaded.encode(), w.encode());
    },
  );

  test(
    'clear resets calendar and growth; undo restores the complete world',
    () {
      final w = world();
      for (var i = 0; i < 18; i++) {
        w.advancePhase();
      }
      expect(w.friends['friend-1']!.growthLevel, greaterThan(1));
      expect(w.friends['friend-1']!.level, 1);
      final before = w.encode();
      w.clear();
      expect(w.day, 1);
      expect(w.phase, DayPhase.morning);
      expect(w.friends['friend-1']!.experience, 0);
      w.history(false);
      expect(w.encode(), before);
    },
  );

  test('invalid saved phase and progression fail closed', () {
    final w = world();
    for (final phase in ['night', '', 7]) {
      final data = jsonDecode(w.encode()) as Map<String, dynamic>;
      data['phase'] = phase;
      expect(() => RoomBuilderController.fromJson(data), throwsFormatException);
    }
    final data = jsonDecode(w.encode()) as Map<String, dynamic>;
    data['friends'][0]['experience'] = -1;
    expect(() => RoomBuilderController.fromJson(data), throwsFormatException);
  });
}
