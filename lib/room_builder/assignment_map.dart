import 'package:flutter/painting.dart' show Offset;
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'assignment_theme.dart';
import 'controller.dart';
import 'friends.dart';

ActivityLocation? explicitAssignment(
  RoomBuilderController world,
  RoomFriend friend,
  AssignmentSlot slot,
) {
  if (slot.phase case final phase?) {
    if (!friend.daytimeSlots.contains(phase)) return null;
    final location = friend.schedule[phase]!.location;
    return world.activityLocationPoint(location) == null ? null : location;
  }
  return world.residencyLocation(friend);
}

/// Stable point identity: ignore projection noise without merging nearby zones.
String occupationZoneKey(ActivityLocation location) =>
    '@assignment/${location.entityId}/${(location.local.dx * 10000).round()}/${(location.local.dy * 10000).round()}';

/// Saved assignments and graph routes, independent of camera and rendering.
class AssignmentMarker {
  AssignmentMarker(this.key, this.position, this.slots);
  final String key;
  final Vector3 position;
  final List<AssignmentSlot> slots;
}

class AssignmentRoute {
  AssignmentRoute(this.from, this.to, this.volumes, this.points);
  final AssignmentSlot from, to;
  final List<String> volumes;
  final List<Vector3> points;
}

class FriendAssignmentMap {
  FriendAssignmentMap(this.markers, this.routes, {this.divisions = 3});
  final int divisions;
  final List<AssignmentMarker> markers;
  final List<AssignmentRoute> routes;

  factory FriendAssignmentMap.build(
    RoomBuilderController world,
    RoomFriend friend, {
    Map<AssignmentSlot, ActivityLocation> overrides = const {},
  }) {
    const lift = .16;
    Vector3 raised(Vector3 point) => Vector3(point.x, point.y + lift, point.z);
    final markers = <String, AssignmentMarker>{};
    final volumeOf = <AssignmentSlot, String>{};
    final pointOf = <AssignmentSlot, Vector3>{};
    for (final slot in AssignmentSlot.values) {
      final location =
          overrides[slot] ?? explicitAssignment(world, friend, slot);
      final point = world.activityLocationPoint(location);
      if (point == null) continue;
      final floor = world.locationAtGround(Offset(point.x, -point.z));
      final volume = floor.isGround ? null : floor.entityId;
      if (volume != null) volumeOf[slot] = volume;
      pointOf[slot] = point;
      final key =
          location!.isGround ||
              world.entities[location.entityId]?.item.isRoom == true
          ? occupationZoneKey(location)
          : location.entityId;
      final center = point;
      markers
          .putIfAbsent(key, () => AssignmentMarker(key, raised(center), []))
          .slots
          .add(slot);
    }

    // Open volume links stay inside logical rooms. Crossing a room boundary
    // requires the doorway graph's floor-supported opening, never a window.
    final crossings = <GraphEdge, Vector3>{};
    for (final link in world.volumeGraph.links) {
      final a = world.roomGraph.roomOfVolume[link.a];
      final b = world.roomGraph.roomOfVolume[link.b];
      if (a == b && !world.roomGraph.blockedVolumeEdges.contains(link.key)) {
        crossings[link.key] = Vector3(
          (link.start.dx + link.end.dx) / 2,
          .018 + lift,
          -(link.start.dy + link.end.dy) / 2,
        );
      } else {
        final door = world.doorwayGraph.openings
            .where(
              (d) => d.volumes.contains(link.a) && d.volumes.contains(link.b),
            )
            .firstOrNull;
        if (door != null) {
          crossings[link.key] = raised(
            door.wall.frame.point(Offset((door.start + door.end) / 2, 0)),
          );
        }
      }
    }
    final neighbors = <String, List<String>>{};
    for (final (a, b) in crossings.keys) {
      neighbors.putIfAbsent(a, () => []).add(b);
      neighbors.putIfAbsent(b, () => []).add(a);
    }
    List<String> path(String start, String end) {
      final previous = <String, String?>{start: null}, queue = [start];
      for (var i = 0; i < queue.length; i++) {
        final current = queue[i];
        if (current == end) {
          final result = <String>[];
          for (String? at = end; at != null; at = previous[at]) {
            result.add(at);
          }
          return result.reversed.toList();
        }
        for (final next in neighbors[current] ?? <String>[]) {
          if (previous.containsKey(next)) continue;
          previous[next] = current;
          queue.add(next);
        }
      }
      return [];
    }

    final routes = <AssignmentRoute>[];
    final sequence = FriendAssignmentTheme.sequenceFor(friend.daytimeCount);
    for (var i = 1; i < sequence.length; i++) {
      final from = sequence[i - 1], to = sequence[i];
      final start = volumeOf[from], end = volumeOf[to];
      if (start == null || end == null || start == end) continue;
      final volumes = path(start, end);
      if (volumes.isEmpty) continue;
      final points = <Vector3>[raised(pointOf[from]!)];
      for (var j = 1; j < volumes.length; j++) {
        points.add(crossings[orderedEdge(volumes[j - 1], volumes[j])]!);
        points.add(
          raised(
            j == volumes.length - 1
                ? pointOf[to]!
                : world.volumeGraph.positions[volumes[j]]!,
          ),
        );
      }
      routes.add(AssignmentRoute(from, to, volumes, points));
    }
    return FriendAssignmentMap(
      markers.values.toList(),
      routes,
      divisions: friend.daytimeCount,
    );
  }
}
