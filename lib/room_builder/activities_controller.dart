part of 'controller.dart';

extension RoomActivities on RoomBuilderController {
  List<ActivityNode> get activityNodes => [
    for (final room in roomGraph.rooms.values)
      ActivityNode(
        id: room.id,
        label: 'Room ${roomGraph.rooms.keys.toList().indexOf(room.id) + 1}',
        rooms: {room.id},
        profile: ActivityProfile.room,
      ),
    for (final object in objectGraph.nodes.values)
      if (ActivityProfile.furniture[object.entity.item] case final profile?)
        ActivityNode(
          id: object.entity.id,
          label: object.entity.item.label,
          rooms: object.rooms,
          profile: profile,
          objectId: object.entity.id,
        ),
  ];

  String activityLabel(RoomFriend friend) {
    final activity = friend.activity;
    if (activity == null || activity.nodeId == null) {
      return RoomActivity.idle.label;
    }
    final node = activityNodes
        .where((n) => n.id == activity.nodeId)
        .firstOrNull;
    return node == null
        ? RoomActivity.idle.label
        : '${activity.kind.label} · ${node.label}';
  }

  /// One household-wide invitation for the next phase; it never assigns a friend.
  void encourageNode(String? id) {
    if (id != null && !activityNodes.any((n) => n.id == id)) return;
    if (id == encouragedNode) return;
    _change(() => encouragedNode = id, geometryChanged: false);
  }

  void _advanceActivities() {
    _reconcileActivities();
    final nodes = {for (final n in activityNodes) n.id: n};
    for (final friend in friends.values) {
      final activity = friend.activity;
      final node = nodes[activity?.nodeId];
      if (!friend.collected || friendRoom(friend) == null || node == null) {
        continue;
      }
      friend.experience += node.profile.experience;
      friend.happiness = (friend.happiness + node.profile.happiness).clamp(
        0,
        100,
      );
      friend.visits.update(node.id, (v) => v + 1, ifAbsent: () => 1);
      // A phase represents the whole stay, regardless of animation progress.
      friend.position = activity!.target!;
    }
    if (phase == DayPhase.evening) {
      day++;
      phase = DayPhase.morning;
    } else {
      phase = DayPhase.values[phase.index + 1];
    }
    _chooseActivities();
    encouragedNode = null;
    // Match the original housing clock: construction undo cannot rewind time
    // or pay the same phase twice.
    _undo.clear();
    _redo.clear();
  }

  bool _validActivity(RoomFriend friend, ActivityNode? node) {
    final room = friendRoom(friend), activity = friend.activity;
    if (!friend.collected ||
        room == null ||
        node == null ||
        !node.rooms.any(doorwayGraph.connectedRooms(room).contains) ||
        activity?.kind != node.profile.activity) {
      return false;
    }
    final target = activity?.target;
    if (target == null) return false;
    final nav = navigationFor(room);
    final start = nav.nearest(
      friend.position,
      available: (p) => nav.clearSegment(friend.position, p),
    );
    final end = nav.nearest(target);
    return start != null &&
        end != null &&
        (FriendNavigation.at(end) - target).distance < 1e-6 &&
        nav.component[start] == nav.component[end] &&
        _atNode(node, target);
  }

  bool _atNode(ActivityNode node, Offset point) {
    if (!node.rooms.any(
      (id) => roomGraph.rooms[id]!.volumes.any(
        (v) => entities[v]!.object.region.contains(point),
      ),
    )) {
      return false;
    }
    if (node.objectId == null) return true;
    final object = objectGraph.nodes[node.objectId];
    if (object == null) return false;
    // Use the existing navigation distance primitive and clearance grid.
    return edges(
      object.footprint.outer,
    ).any((edge) => pointSegmentDistance(point, edge.$1, edge.$2) <= .3);
  }

  void _reconcileActivities() {
    final nodes = {for (final n in activityNodes) n.id: n};
    if (!nodes.containsKey(encouragedNode)) encouragedNode = null;
    for (final friend in friends.values) {
      friend.visits.removeWhere((id, _) => !nodes.containsKey(id));
      if (!friend.collected || friendRoom(friend) == null) {
        friend.activity = null;
      } else if (friend.activity?.nodeId != null &&
          !_validActivity(friend, nodes[friend.activity!.nodeId])) {
        // Removing a node cancels its reward; edits never reroll a commitment.
        friend.activity = FriendActivity.idle;
      }
    }
    _chooseActivities(onlyUnplanned: true);
  }

  /// Weight is inspectable and deliberately independent of animation time.
  double activityWeight(RoomFriend friend, ActivityNode node) {
    final preference =
        .8 +
        (activitySeed('${friend.id}:${node.profile.activity.name}') % 5) * .15;
    final novelty = 1 / (1 + (friend.visits[node.id] ?? 0) * .15);
    final repetition = friend.activity?.nodeId == node.id ? .6 : 1;
    final mood = friend.happiness < 40 && node.profile.happiness > 0 ? 1.5 : 1;
    return node.profile.weights[phase.index] *
        preference *
        novelty *
        repetition *
        mood *
        (encouragedNode == node.id ? 3 : 1);
  }

  void _chooseActivities({bool onlyUnplanned = false}) {
    final nodes = activityNodes;
    final occupiedNodes = <String>{};
    final destinations = <String, Offset>{};
    final eligible =
        friends.values
            .where((f) => f.collected && friendRoom(f) != null)
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    // Rotate first choice each phase so a scarce desk is not always claimed by
    // the first friend. Already committed friends keep their node after edits.
    final ordered = eligible.isEmpty
        ? eligible
        : [
            ...eligible.skip(phaseNumber % eligible.length),
            ...eligible.take(phaseNumber % eligible.length),
          ];
    for (final friend in eligible) {
      destinations[friend.id] = onlyUnplanned
          ? friend.activity?.target ?? friend.position
          : friend.position;
      if (onlyUnplanned) {
        if (friend.activity?.nodeId case final String id) {
          if (nodes.any((n) => n.id == id && n.exclusive)) {
            occupiedNodes.add(id);
          }
        }
      }
    }
    for (final friend in ordered) {
      if (onlyUnplanned && friend.activity != null) continue;
      final room = friendRoom(friend)!;
      final nav = navigationFor(room);
      final start = nav.nearest(
        friend.position,
        available: (p) => nav.clearSegment(friend.position, p),
      );
      if (start == null) {
        friend.activity = FriendActivity.idle;
        continue;
      }
      final rng = math.Random(activitySeed('$phaseNumber:${friend.id}'));
      final choices = <(ActivityNode, Offset, double)>[];
      for (final node in nodes) {
        if (!node.rooms.any(doorwayGraph.connectedRooms(room).contains) ||
            occupiedNodes.contains(node.id)) {
          continue;
        }
        final cells = nav.components[nav.component[start]!].where((cell) {
          final point = FriendNavigation.at(cell);
          return _atNode(node, point) &&
              destinations.entries.every(
                (entry) =>
                    entry.key == friend.id ||
                    (entry.value - point).distance >= friendClearance * 2,
              );
        }).toList();
        if (cells.isEmpty) continue;
        final target = FriendNavigation.at(cells[rng.nextInt(cells.length)]);
        choices.add((node, target, activityWeight(friend, node)));
      }
      const idleWeight = .35;
      var roll =
          rng.nextDouble() * choices.fold(idleWeight, (sum, c) => sum + c.$3);
      var chosen = FriendActivity.idle;
      for (final (node, target, weight) in choices) {
        roll -= weight;
        if (roll < 0) {
          chosen = FriendActivity(
            node.profile.activity,
            nodeId: node.id,
            target: target,
          );
          if (node.exclusive) occupiedNodes.add(node.id);
          break;
        }
      }
      friend.activity = chosen;
      destinations[friend.id] = chosen.target ?? friend.position;
    }
  }
}
