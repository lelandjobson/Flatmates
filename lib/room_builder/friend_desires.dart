import 'controller.dart';
import 'friends.dart';
import 'model.dart';

class CraftDesire {
  const CraftDesire(this.kind, this.strength);
  final String kind;
  final double strength;
}

/// Desires refer to real craft IDs, so preview, crafting and shopping agree.
List<CraftDesire> friendDesires(
  RoomBuilderController world,
  RoomFriend friend,
) {
  if (!friend.collected) return const [];
  final home = world.roomGraph.roomOfVolume[friend.residency?.tileId];
  final furniture = world.objectGraph.nodes.values.where(
    (node) => home != null && node.rooms.contains(home),
  );
  final bed = world.entities[friend.residency?.bedId];
  return [
    if (bed == null ||
        (bed.item != RoomItem.bed && bed.item != RoomItem.twinBed))
      const CraftDesire('bed', 1),
    if (!furniture.any((node) => node.entity.item == RoomItem.lamp))
      const CraftDesire('lamp', .65),
    if (!furniture.any((node) => node.entity.item.isCarpet))
      const CraftDesire('rug', .45),
  ];
}

/// Recompute on world changes, not on every camera or actor-animation frame.
class FriendDesireCache {
  final _values = <String, List<CraftDesire>>{};
  List<CraftDesire> read(RoomBuilderController world, RoomFriend friend) =>
      _values.putIfAbsent(friend.id, () => friendDesires(world, friend));
  void invalidate() => _values.clear();
}

enum FriendEmoteStyle { single, batch, auto }

/// A bounded number of live particles, even for explicitly looping emotes.
class FriendEmoteSequence {
  const FriendEmoteSequence(this.icons, {this.style = FriendEmoteStyle.single});
  final List<String> icons;
  final FriendEmoteStyle style;
  double get lifetime => style == FriendEmoteStyle.single ? 3 : 1.5;
  double get interval => style == FriendEmoteStyle.single ? 3 : .85;
  double get duration => icons.isEmpty
      ? 0
      : style == FriendEmoteStyle.single
      ? lifetime
      : (icons.length - 1) * interval + lifetime;
  Iterable<({String icon, double progress, int index})> particles(
    double time,
  ) sync* {
    if (icons.isEmpty || !time.isFinite || time < 0) return;
    final last = style == FriendEmoteStyle.single
        ? 0
        : (time / interval).floor();
    final first = ((time - lifetime) / interval).floor().clamp(0, last);
    for (var i = first; i <= last; i++) {
      if (style != FriendEmoteStyle.auto && i >= icons.length) break;
      final age = time - i * interval;
      if (age >= 0 && age < lifetime) {
        yield (
          icon: icons[i % icons.length],
          progress: age / lifetime,
          index: i,
        );
      }
    }
  }
}

/// Session-only cooldown survives overlay remounts and brief camera excursions.
class FriendSignalSessions {
  final _last = <String, Duration>{};
  final _clock = Stopwatch()..start();
  bool enter(String id, {Duration? now, bool force = false}) {
    final at = now ?? _clock.elapsed;
    final previous = _last[id];
    if (!force &&
        previous != null &&
        at - previous < const Duration(seconds: 30)) {
      return false;
    }
    _last[id] = at;
    return true;
  }

  void clear() => _last.clear();
}
