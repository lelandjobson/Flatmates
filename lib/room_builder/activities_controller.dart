part of 'controller.dart';

extension RoomActivities on RoomBuilderController {
  String activityLabel(RoomFriend friend) {
    final slot = friend.schedule[phase]!;
    return '${slot.activity.name} · ${activityLocationLabel(scheduledLocation(friend, phase))}';
  }

  Offset? _scheduledDestination(RoomFriend friend, ActivityLocation location) {
    final room = friendRoom(friend), target = activityLocationPoint(location);
    if (!friend.collected || room == null || target == null) return null;
    final entity = entities[location.entityId]!;
    final rooms = entity.item.isRoom
        ? {roomGraph.roomOfVolume[entity.id]}
        : objectGraph.nodes[entity.id]?.rooms ?? <String>{};
    if (!rooms.any(doorwayGraph.connectedRooms(room).contains)) return null;
    final nav = navigationFor(room);
    final start = nav.nearest(
      friend.position,
      available: (p) => nav.clearSegment(friend.position, p),
    );
    if (start == null) return null;
    final at = Offset(target.x, -target.z);
    final footprint = objectGraph.nodes[entity.id]?.footprint;
    final candidates =
        nav.components[nav.component[start]!].where((cell) {
          final p = FriendNavigation.at(cell);
          if (entity.item.isRoom) return (p - at).distance <= .15;
          return footprint != null &&
              edges(
                footprint.outer,
              ).any((edge) => pointSegmentDistance(p, edge.$1, edge.$2) <= .3);
        }).toList()..sort(
          (a, b) => (FriendNavigation.at(a) - at).distanceSquared.compareTo(
            (FriendNavigation.at(b) - at).distanceSquared,
          ),
        );
    return candidates.isEmpty ? null : FriendNavigation.at(candidates.first);
  }

  void _advanceActivities() {
    _reconcileActivities();
    for (final friend in friends.values.where((f) => f.collected)) {
      final slot = friend.schedule[phase]!;
      if (slot.activity == ScheduledActivity.work) {
        _completeScheduledWork(friend);
      }
      if (friend.activity?.target case final target?) {
        friend.position = target;
        friend.happiness =
            (friend.happiness +
                    switch (slot.activity) {
                      ScheduledActivity.play => 2,
                      ScheduledActivity.rest => 3,
                      ScheduledActivity.work => 0,
                    })
                .clamp(0, 100);
      }
    }
    if (phase == DayPhase.evening) {
      day++;
      phase = DayPhase.morning;
    } else {
      phase = DayPhase.values[phase.index + 1];
    }
    _chooseActivities();
    _undo.clear();
    _redo.clear();
  }

  void _reconcileActivities() => _chooseActivities(preserveIdle: true);

  void _chooseActivities({bool preserveIdle = false}) {
    for (final friend in friends.values) {
      // Dragging a friend pauses its current travel; undo/load must preserve it.
      if (preserveIdle &&
          friend.collected &&
          friendRoom(friend) != null &&
          friend.activity?.kind == RoomActivity.idle) {
        continue;
      }
      final location = scheduledLocation(friend, phase);
      final destination = location == null
          ? null
          : _scheduledDestination(friend, location);
      friend.activity = !friend.collected || friendRoom(friend) == null
          ? null
          : destination == null
          ? FriendActivity.idle
          : FriendActivity(
              switch (friend.schedule[phase]!.activity) {
                ScheduledActivity.play => RoomActivity.play,
                ScheduledActivity.work => RoomActivity.work,
                ScheduledActivity.rest => RoomActivity.rest,
              },
              nodeId: location!.entityId,
              target: destination,
            );
    }
  }
}
