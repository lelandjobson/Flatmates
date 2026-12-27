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
    final location = friend.schedule[phase]!.location;
    return world.activityLocationPoint(location) == null ? null : location;
  }
  if (world.needsResidency(friend)) return null;
  final home = friend.residency!;
  if (home.bedId != null) return ActivityLocation(home.bedId!, Offset.zero);
  final floor = world.surface(home.tileId, 'floor')!;
  return ActivityLocation(
    home.tileId,
    floor.frame.local(Vector3(home.point.dx, 0, -home.point.dy)),
  );
}

/// Interior assignments cover a logical room; outdoor floor assignments cover
/// only the actual tile, even when the graph groups many tiles into one room.
Set<String> assignmentVolumes(
  RoomBuilderController world,
  ActivityLocation? location,
) {
  final point = world.activityLocationPoint(location);
  if (point == null) return {};
  final floor = world.locationAtGround(Offset(point.x, -point.z));
  if (floor.isGround) return {};
  final entity = world.entities[floor.entityId]!;
  if (!entity.item.isVolume) return {entity.id};
  return world
          .roomGraph
          .rooms[world.roomGraph.roomOfVolume[entity.id]]
          ?.volumes ??
      {};
}

/// Shared identity for coloring and reticle-based removal. Bare ground already
/// uses half-unit tiles, matching the assignment patch grid.
String? assignmentAreaKey(
  RoomBuilderController world,
  ActivityLocation? location,
) {
  final point = world.activityLocationPoint(location);
  if (point == null) return null;
  final floor = world.locationAtGround(Offset(point.x, -point.z));
  if (floor.isGround) {
    final x = (floor.local.dx / .5).floor() * .5;
    final y = (floor.local.dy / .5).floor() * .5;
    return '@assignment/$x/$y';
  }
  return world.entities[floor.entityId]!.item.isVolume
      ? world.roomGraph.roomOfVolume[floor.entityId]
      : floor.entityId;
}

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
  FriendAssignmentMap(this.markers, this.routes);
  final List<AssignmentMarker> markers;
  final List<AssignmentRoute> routes;

  factory FriendAssignmentMap.build(
    RoomBuilderController world,
    RoomFriend friend,
  ) {
    const lift = .16;
    Vector3 raised(Vector3 point) => Vector3(point.x, point.y + lift, point.z);
    final markers = <String, AssignmentMarker>{};
    final volumeOf = <AssignmentSlot, String>{};
    for (final slot in AssignmentSlot.values) {
      final location = explicitAssignment(world, friend, slot);
      final point = world.activityLocationPoint(location);
      if (point == null) continue;
      final floor = world.locationAtGround(Offset(point.x, -point.z));
      final volume = floor.isGround ? null : floor.entityId;
      if (volume != null) volumeOf[slot] = volume;
      final key = volume ?? '@outside/${point.x}/${point.z}';
      final center = volume == null
          ? point
          : world.volumeGraph.positions[volume]!;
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
    final sequence = FriendAssignmentTheme.sequence;
    for (var i = 1; i < sequence.length; i++) {
      final from = sequence[i - 1], to = sequence[i];
      final start = volumeOf[from], end = volumeOf[to];
      if (start == null || end == null || start == end) continue;
      final volumes = path(start, end);
      if (volumes.isEmpty) continue;
      final points = <Vector3>[raised(world.volumeGraph.positions[start]!)];
      for (var j = 1; j < volumes.length; j++) {
        points.add(crossings[orderedEdge(volumes[j - 1], volumes[j])]!);
        points.add(raised(world.volumeGraph.positions[volumes[j]]!));
      }
      routes.add(AssignmentRoute(from, to, volumes, points));
    }
    return FriendAssignmentMap(markers.values.toList(), routes);
  }
}
