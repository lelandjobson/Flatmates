import 'dart:math' as math;
import 'dart:ui';
import 'controller.dart';
import 'friends.dart';
import 'model.dart';

/// Shared, deterministic configurations for Devtools, native tests and reels.
enum RoomDemo {
  discovery('First friend'),
  assignment('Room assignment'),
  wandering('Furnished room'),
  frontier('Frontier friends'),
  household1('Household · 1 friend', friends: 1),
  household8('Household · 8 friends', friends: 8),
  household32('Household · 32 friends', friends: 32);

  const RoomDemo(this.label, {this.friends});
  final String label;
  final int? friends;
  bool get properties => this != discovery;
  double get distance => friends != null
      ? 10
      : this == wandering
      ? 3.2
      : 4.8;
  Offset cameraTarget(RoomBuilderController world) => friends != null
      ? const Offset(3, 3)
      : this == frontier
      ? world.friends.values.firstWhere((f) => !f.collected).position
      : this == wandering
      ? const Offset(2.25, .75)
      : const Offset(.75, .75);

  RoomBuilderController createWorld() {
    final snapshot = _snapshots.putIfAbsent(this, () {
      final world = _build();
      try {
        return world.toJson();
      } finally {
        world.dispose();
      }
    });
    // Reloading gives each session independent entities, stock and empty history.
    final world = RoomBuilderController.fromJson(
      snapshot,
      expandedDemoInventory: friends != null,
    );
    if (friends case final count?) {
      // These synthetic crowd fixtures measure an exact population. Loading
      // normally also discovers wild encounters for the world's earned levels.
      world.friends.removeWhere((_, friend) => friend.level > count);
    }
    return world;
  }

  RoomBuilderController _build() {
    final w = RoomBuilderController(random: math.Random(1729));
    // Demo layouts are versioned fixtures: their explicit furniture constants
    // still name revision 1, even when new worlds stock newer catalog revisions.
    for (final item in [RoomItem.desk, RoomItem.chair]) {
      final current = RoomItem.craft(item.name);
      if (current == item) continue;
      w.preset[item] = w.preset.remove(current) ?? 0;
      w.stock[item] = w.stock.remove(current) ?? 0;
    }
    try {
      if (friends case final count?) {
        for (final item in {
          ...RoomItem.values,
          RoomItem.desk,
          RoomItem.chair,
        }) {
          w.preset[item] = 1000;
          w.stock[item] = 1000;
        }
        for (var i = 0; i < 16; i++) {
          final p = Offset((i % 4 + .5) * 1.5, (i ~/ 4 + .5) * 1.5);
          _check(w.place(w.preview(RoomItem.square, p)));
          final floor = w.surface(w.volumes.last.id, 'floor');
          for (final (item, offset) in [
            (RoomItem.desk, const Offset(-.4, -.35)),
            (RoomItem.chair, const Offset(-.4, 0)),
            (RoomItem.bed, const Offset(.35, .15)),
          ]) {
            _check(w.place(w.preview(item, p + offset, support: floor)));
          }
        }
        w.friends.clear();
        for (var i = 0; i < count; i++) {
          final f = RoomFriend(
            id: 'friend-${i + 1}',
            kind: i % 3,
            level: i + 1,
            discovery: Offset((i % 4 + .5) * 1.5, (i ~/ 4 % 4 + .5) * 1.5),
            collected: true,
          );
          w.friends[f.id] = f;
          _check(w.assignFriend(f.id, w.roomGraph.rooms.keys.single));
        }
      } else if (this != discovery) {
        for (final p in [const Offset(.75, .75), const Offset(2.25, .75)]) {
          _check(w.place(w.preview(RoomItem.square, p)));
        }
        _check(w.place(w.preview(RoomItem.partition, const Offset(1.5, .75))));
        if (this == wandering || this == frontier) {
          final right = w.volumes.last.id;
          _check(w.assignFriend('friend-1', w.roomGraph.roomOfVolume[right]!));
          furnishFriendRoom(w, right);
        }
      }
      return w;
    } catch (_) {
      w.dispose();
      rethrow;
    }
  }
}

final _snapshots = <RoomDemo, Map<String, dynamic>>{};
void _check(String? error) {
  if (error != null) throw StateError('Invalid room demo: $error');
}

/// The same furnished-room stage used by the paced walkthrough.
void furnishFriendRoom(RoomBuilderController w, String volume) {
  for (final (item, p) in [
    (RoomItem.desk, const Offset(2.25, .5)),
    (RoomItem.chair, const Offset(2.25, .95)),
  ]) {
    _check(w.place(w.preview(item, p, support: w.surface(volume, 'floor'))));
  }
}
