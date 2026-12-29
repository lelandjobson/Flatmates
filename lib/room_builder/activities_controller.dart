part of 'controller.dart';

extension RoomActivities on RoomBuilderController {
  String activityLabel(RoomFriend friend) {
    final label = switch (activeActivity(friend)) {
      ScheduledActivity.play => RoomActivity.play.label,
      ScheduledActivity.work => RoomActivity.work.label,
      ScheduledActivity.rest => RoomActivity.rest.label,
    };
    return '$label · ${activityLocationLabel(activeLocation(friend))}';
  }

  Offset? _scheduledDestination(
    RoomFriend friend,
    ActivityLocation location, {
    bool requireFree = false,
  }) {
    if (hasOccupancy(location.entityId)) {
      final target = assignmentSupport(
        friend,
        location,
        requireFree: requireFree,
      );
      final p = target == null ? null : occupancy.point(target);
      return p == null ? null : Offset(p.x, -p.z);
    }
    return _floorScheduledDestination(
      friend,
      location,
      requireFree: requireFree,
    );
  }

  Offset? _floorScheduledDestination(
    RoomFriend friend,
    ActivityLocation location, {
    bool requireFree = false,
  }) {
    final target = activityLocationPoint(location);
    if (!friend.collected || target == null) return null;
    final nav = navigationForActivity(friend, location);
    if (nav == null) return null;
    final entity = entities[location.entityId];
    final start = nav.nearest(
      friend.position,
      available: (p) =>
          friend.supportLocation != null ||
          nav.clearSegment(friend.position, p),
    );
    if (start == null) return null;
    final at = Offset(target.x, -target.z);
    final footprint = objectGraph.nodes[entity?.id]?.footprint;
    final candidates =
        nav.components[nav.component[start]!].where((cell) {
          final p = FriendNavigation.at(cell);
          if (requireFree && !friendSpaceFree(p, friend.id)) return false;
          if (entity == null || entity.item.isRoom) {
            return (p - at).distance <= .15;
          }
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
    if (paper != null) {
      _paperPhase();
      return;
    }
    _reconcileActivities();
    final duration = elapsedSixths;
    for (final friend in friends.values.where((f) => f.collected)) {
      final activity = activeActivity(friend);
      if (activity == ScheduledActivity.work) {
        _completeScheduledWork(friend, duration);
      }
      if (friend.activity?.target != null) {
        // Shared destinations remain valid plans, but settlement must not
        // place two friends inside the same walking envelope.
        final location = activeLocation(friend);
        if (location != null) settleFriendAtAssignment(friend, location);
        friend.happiness =
            (friend.happiness +
                    friend.timedAmount('happiness', switch (activity) {
                      ScheduledActivity.play => 2,
                      ScheduledActivity.rest => restBenefit(
                        activeLocation(friend),
                      ),
                      ScheduledActivity.work => 0,
                    }, duration))
                .clamp(0, 100);
      }
    }
    _advanceClock(duration);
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
          friend.activity?.manualPause == true) {
        continue;
      }
      final location = activeLocation(friend);
      final destination = location == null
          ? null
          : _scheduledDestination(friend, location);
      friend.activity = !friend.collected
          ? null
          : destination == null
          ? const FriendActivity(RoomActivity.idle)
          : FriendActivity(
              switch (activeActivity(friend)) {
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
