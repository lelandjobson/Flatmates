part of 'controller.dart';

class FriendTraversalState {
  List<TraversalSegment> route = [];
  TraversalSegment? segment;
  SurfaceLocation? intent;
  Vector3? position;
  double elapsed = 0, wait = 0;
  int playfulCount = 0;
  bool playful = false;
  OccupancyPosture posture = OccupancyPosture.stand;
  bool get moving => segment != null;
}

extension RoomOccupancy on RoomBuilderController {
  RoomSurface? occupiedShadowSurface(RoomFriend friend) {
    final state = traversal[friend.id];
    final at = state?.segment?.kind == TraversalKind.hop
        ? (state!.elapsed / state.segment!.duration > .5
              ? state.segment!.to
              : state.segment!.from)
        : friend.supportLocation;
    final surface = at == null ? null : occupancy.surfaces[at.key];
    return surface?.shadowSurface;
  }

  OccupancyTopology get occupancy {
    final signature = (
      _navigationRevision,
      hopRise.value,
      hopDrop.value,
      hopGap.value,
    );
    if (_occupancySignature != signature) {
      _occupancySignature = signature;
      _occupancy = OccupancyTopology(
        entities: entities.values,
        surfaces: surfaces,
        profiles: {
          for (final d in craftDefinitions.values)
            if (d.occupancy != null) d.id: d.occupancy!,
          ...occupancyProfiles,
        },
        maxRise: hopRise.value,
        maxDrop: hopDrop.value,
        maxGap: hopGap.value,
      );
      occupancyBuilds++;
      traversal.clear();
    }
    return _occupancy!;
  }

  void registerOccupancyProfile(String modelId, OccupancyProfile profile) {
    occupancyProfiles[modelId] = profile;
    _navigationRevision++;
    _reconcileFriends();
    _occupancyChanged();
  }

  SurfaceLocation friendSupport(RoomFriend friend) =>
      friend.supportLocation ?? SurfaceLocation.ground(friend.position);
  Vector3 friendSupportPoint(RoomFriend friend) =>
      occupancy.point(friendSupport(friend)) ??
      Vector3(friend.position.dx, 0, -friend.position.dy);
  bool hasOccupancy(String owner) =>
      occupancy.surfaces.values.any((s) => s.owner == owner);

  List<Offset> _occupancyFloorRoute(RoomFriend friend, Offset a, Offset b) {
    final nav = navigationForActivity(friend, ActivityLocation.ground(b));
    if (nav == null || !nav.safe(a) || !nav.safe(b)) return [];
    if (nav.clearSegment(a, b)) return [a, b];
    final start = nav.nearest(a, available: (p) => nav.clearSegment(a, p));
    final end = nav.nearest(b, available: (p) => nav.clearSegment(b, p));
    if (start == null || end == null) return [];
    final path = nav.route(start, end);
    return path.isEmpty ? [] : [a, ...path.map(FriendNavigation.at), b];
  }

  bool occupancyFree(
    SurfaceLocation location,
    String except, {
    bool reservations = true,
  }) {
    final p = occupancy.point(location);
    if (p == null || !occupancy.valid(location)) return false;
    for (final other in friends.values.where(
      (f) => f.collected && f.id != except,
    )) {
      final state = traversal[other.id];
      final points = [
        state?.position ?? friendSupportPoint(other),
        if (reservations && state?.intent != null)
          ?occupancy.point(state!.intent!),
        if (reservations && state?.segment != null) state!.segment!.end,
      ];
      for (final q in points) {
        if ((p.y - q.y).abs() < friendHeight &&
            Offset(p.x - q.x, p.z - q.z).distance <
                friendClearance * 2 - geometryEpsilon) {
          return false;
        }
      }
    }
    return true;
  }

  SurfaceLocation? placementOnFurniture(String id, String friend) {
    for (final at in occupancy.placements(id)) {
      if (occupancyFree(at, friend)) return at;
    }
    return null;
  }

  List<TraversalSegment>? routeToSupport(
    RoomFriend friend,
    SurfaceLocation target,
  ) {
    final p = occupancy.point(target);
    if (p == null) return null;
    final fromRoom = locationRoom(locationAtGround(friend.position));
    final toRoom = locationRoom(locationAtGround(Offset(p.x, -p.z)));
    if (fromRoom != null &&
        toRoom != null &&
        !doorwayGraph.connectedRooms(fromRoom).contains(toRoom)) {
      return null;
    }
    return occupancy.route(
      friendSupport(friend),
      target,
      (a, b) => _occupancyFloorRoute(friend, a, b),
    );
  }

  SurfaceLocation? assignmentSupport(
    RoomFriend friend,
    ActivityLocation location, {
    bool requireFree = false,
  }) {
    if (!hasOccupancy(location.entityId)) return null;
    final choices = occupancy.placements(location.entityId);
    // Prefer the resting/placement anchor, but entry edges are chosen by route
    // cost independently. Full surfaces may offer another safe spot.
    for (final at in choices) {
      if (requireFree && !occupancyFree(at, friend.id)) continue;
      if (routeToSupport(friend, at) != null) return at;
    }
    return null;
  }

  void _setFriendSupport(
    RoomFriend friend,
    SurfaceLocation at, {
    OccupancyPosture? posture,
  }) {
    final p = occupancy.point(at);
    if (p == null) return;
    friend.supportLocation = at.isGround ? null : at;
    friend.position = Offset(p.x, -p.z);
    friend.posture =
        posture ??
        (at.isGround
            ? OccupancyPosture.stand
            : occupancy.surfaces[at.key]!.definition.posture);
    final volume = volumes
        .where((v) => v.object.region.contains(friend.position))
        .firstOrNull;
    if (volume != null) friend.homeVolume = volume.id;
  }

  String? moveFriendToSupport(String id, SurfaceLocation at) {
    final f = friends[id];
    if (f == null || !f.collected) return 'Choose a collected friend';
    if (at.isGround) return moveFriend(id, at.local);
    if (!occupancyFree(at, id)) return 'Choose a free supported spot';
    _change(() {
      traversal.remove(id);
      _setFriendSupport(f, at);
      f.activity = FriendActivity.idle;
    }, geometryChanged: false);
    return null;
  }

  bool settleFriendAtAssignment(RoomFriend friend, ActivityLocation location) {
    if (hasOccupancy(location.entityId)) {
      final target = assignmentSupport(friend, location, requireFree: true);
      if (target == null) return false;
      traversal.remove(friend.id);
      _setFriendSupport(friend, target);
      return true;
    }
    final target = _floorScheduledDestination(
      friend,
      location,
      requireFree: true,
    );
    if (target == null) return false;
    final at = SurfaceLocation.ground(target);
    if (friend.supportLocation != null && routeToSupport(friend, at) == null) {
      return false;
    }
    traversal.remove(friend.id);
    _setFriendSupport(friend, at);
    return true;
  }

  /// The headless 30 Hz runtime. Persistent locations stay on the departure
  /// support while airborne; saves and edit interruption therefore never strand
  /// a friend halfway through an arc. Returns IDs owned by this runtime.
  Set<String> stepOccupancy(double dt) {
    final graph = occupancy;
    final handled = <String>{};
    for (final friend in friends.values.where((f) => f.collected)) {
      final assignment = activeLocation(friend);
      final elevatedGoal =
          assignment != null && hasOccupancy(assignment.entityId);
      if (friend.supportLocation == null && !elevatedGoal) {
        traversal.remove(friend.id);
        continue;
      }
      handled.add(friend.id);
      final state = traversal.putIfAbsent(friend.id, FriendTraversalState.new);
      state.position ??= friendSupportPoint(friend);
      final goalOwner = friend.activity?.manualPause == true
          ? null
          : assignment?.entityId;
      if (state.intent != null &&
          !state.playful &&
          (goalOwner == null ||
              (!state.intent!.isGround && state.intent!.owner != goalOwner))) {
        state.route.clear();
        state.segment = null;
        state.intent = null;
        state.position = friendSupportPoint(friend);
        state.elapsed = 0;
      }
      state.wait -= dt;
      if (state.segment == null && state.route.isEmpty && state.wait <= 0) {
        SurfaceLocation? target;
        if (goalOwner != null) {
          target = elevatedGoal
              ? assignmentSupport(friend, assignment, requireFree: true)
              : switch (_floorScheduledDestination(
                  friend,
                  assignment!,
                  requireFree: true,
                )) {
                  final p? => SurfaceLocation.ground(p),
                  _ => null,
                };
        }
        if (target != null && target != friendSupport(friend)) {
          state.route = routeToSupport(friend, target) ?? [];
          state.intent = target;
          state.playful = false;
        } else if (friend.supportLocation != null &&
            friend.happiness >= happyHopThreshold.value &&
            !isNight &&
            activeActivity(friend) != ScheduledActivity.work) {
          final surface = graph.surfaces[friend.supportLocation!.key];
          if (surface != null) {
            final choices = surface.definition.roam
                ? graph
                      .placements(surface.owner)
                      .where(
                        (p) =>
                            p.key == surface.key && occupancyFree(p, friend.id),
                      )
                      .toList()
                : <SurfaceLocation>[];
            final selected = choices.isEmpty
                ? friend.supportLocation!
                : choices[(state.playfulCount * 7 + friend.level) %
                      choices.length];
            final path = graph.surfaceRoute(friend.supportLocation!, selected);
            final bounce = graph.jump(
              friend.supportLocation!,
              friend.supportLocation!,
            );
            if (path != null && path.isNotEmpty) {
              state.route = [
                for (final step in path) graph.jump(step.from, step.to) ?? step,
              ];
            } else if (bounce != null) {
              state.route = [bounce];
            }
            state.intent = selected;
            state.playful = true;
            state.playfulCount++;
          }
        }
        state.wait =
            3 + ((friend.level * 17 + state.playfulCount * 13) % 31) / 10;
      }
      if (state.segment == null && state.route.isNotEmpty) {
        final next = state.route.first;
        if (!occupancyFree(next.to, friend.id)) {
          state.wait = .3;
          continue;
        }
        state.segment = state.route.removeAt(0);
        state.elapsed = 0;
      }
      final segment = state.segment;
      if (segment != null) {
        if (!occupancyFree(segment.to, friend.id)) {
          state.segment = null;
          state.route.clear();
          state.intent = null;
          state.position = friendSupportPoint(friend);
          state.wait = .4;
          continue;
        }
        final nextT = ((state.elapsed + dt) / segment.duration).clamp(0.0, 1.0);
        final nextPosition = segment.point(nextT);
        var free = true;
        for (final other in friends.values.where(
          (f) => f.collected && f.id != friend.id,
        )) {
          final p = traversal[other.id]?.position ?? friendSupportPoint(other);
          if ((nextPosition.y - p.y).abs() < friendHeight &&
              Offset(nextPosition.x - p.x, nextPosition.z - p.z).distance <
                  friendClearance * 2 - geometryEpsilon) {
            free = false;
            break;
          }
        }
        if (!free) continue;
        state.elapsed += dt;
        state.position = nextPosition;
        state.posture = OccupancyPosture.stand;
        if (nextT == 1) {
          _setFriendSupport(friend, segment.to);
          state.segment = null;
          if (state.route.isEmpty) {
            state.intent = null;
            state.playful = false;
          }
        } else if (segment.kind == TraversalKind.walk) {
          final local = Offset.lerp(
            segment.from.local,
            segment.to.local,
            nextT,
          )!;
          _setFriendSupport(
            friend,
            SurfaceLocation(segment.from.owner, segment.from.surface, local),
            posture: OccupancyPosture.stand,
          );
        }
      } else {
        state.position = friendSupportPoint(friend);
        state.posture = friend.posture;
      }
    }
    return handled;
  }

  /// Preflight destructive edits on an isolated world. Only friends losing
  /// their occupied support need relocation, within their existing room component.
  String? occupiedEditIssue(
    void Function(RoomBuilderController copy) edit, {
    Map<String, (Offset, String)>? recovery,
  }) {
    final riders = friends.values
        .where((f) => f.supportLocation != null)
        .toList();
    if (riders.isEmpty) return null;
    final copy = RoomBuilderController.fromJson(
      toJson(),
      expandedDemoInventory: true,
    );
    try {
      edit(copy);
      copy._surfaces = null;
      copy._partitionEdges = null;
      copy._invalidateGraphs();
      final chosen = <Offset>[];
      for (final rider in riders) {
        if (copy.occupancy.valid(rider.supportLocation!)) continue;
        final originalRoom = friendRoom(rider);
        final reachable = originalRoom == null
            ? <String>{}
            : doorwayGraph.connectedRooms(originalRoom);
        final permitted = {
          for (final room in reachable) ...roomGraph.rooms[room]!.volumes,
        };
        final candidateRooms = {
          for (final volume in permitted) ?copy.roomGraph.roomOfVolume[volume],
        };
        Offset? safe;
        var distance = double.infinity;
        for (final room in candidateRooms) {
          final nav = copy.navigationFor(room);
          final cell = nav.nearest(
            rider.position,
            available: (p) =>
                permitted.any(
                  (v) => copy.entities[v]?.object.region.contains(p) == true,
                ) &&
                chosen.every((q) => (p - q).distance >= friendClearance * 2) &&
                copy.friendSpaceFree(p, rider.id),
          );
          if (cell == null) continue;
          final p = FriendNavigation.at(cell),
              d = (p - rider.position).distance;
          if (d < distance) {
            distance = d;
            safe = p;
          }
        }
        if (safe == null) return 'Move the occupied friend to safe floor first';
        chosen.add(safe);
        final volume = copy.volumes.firstWhere(
          (v) => permitted.contains(v.id) && v.object.region.contains(safe!),
        );
        recovery?[rider.id] = (safe, volume.id);
      }
      return null;
    } finally {
      copy.dispose();
    }
  }

  void _applyOccupancyRecovery(Map<String, (Offset, String)> recovery) {
    for (final entry in recovery.entries) {
      final friend = friends[entry.key]!;
      friend.supportLocation = null;
      friend.posture = OccupancyPosture.stand;
      friend.position = entry.value.$1;
      friend.homeVolume = entry.value.$2;
    }
  }

  /// Validate riders against candidate furniture geometry, without modifying the
  /// live graph or render state. Used for both preview and final move checks.
  bool ridersFit(Map<String, RoomEntity> moved) {
    final riders = friends.values
        .where(
          (f) =>
              f.supportLocation != null &&
              moved.containsKey(f.supportLocation!.owner),
        )
        .toList();
    if (riders.isEmpty) return true;
    final candidate = OccupancyTopology(
      entities: {...entities, ...moved}.values,
      surfaces: surfaces.where((s) => !moved.containsKey(s.owner)).toList(),
      profiles: {
        for (final d in craftDefinitions.values)
          if (d.occupancy != null) d.id: d.occupancy!,
        ...occupancyProfiles,
      },
    );
    for (final rider in riders) {
      if (!candidate.valid(rider.supportLocation!)) return false;
      final p = candidate.point(rider.supportLocation!)!;
      for (final other in friends.values.where(
        (f) => f.collected && f.id != rider.id,
      )) {
        final q = moved.containsKey(other.supportLocation?.owner)
            ? candidate.point(other.supportLocation!)!
            : friendSupportPoint(other);
        if ((p.y - q.y).abs() < friendHeight &&
            Offset(p.x - q.x, p.z - q.z).distance <
                friendClearance * 2 - geometryEpsilon) {
          return false;
        }
      }
    }
    return true;
  }
}
