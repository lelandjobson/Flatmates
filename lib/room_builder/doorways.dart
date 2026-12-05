import 'dart:math' as math;
import 'dart:ui';
import 'model.dart';
import '../protoplane/room_geometry.dart' show mapRegion;
import 'graphs.dart';
import 'friend_navigation.dart' show friendClearance;

const doorwayWidth = .3;
const doorwayHeight = .7;
typedef WallSpan = (double, double);

/// Project material in a vertical clearance band, then take its complement.
/// A connected polygon projects to one interval; disconnected fragments remain
/// separate. Region clipping/subtraction uses the existing Boost-style overlay
/// implementation, so overlapping cuts and nonrectangular holes are handled by
/// their actual remaining material, not their bounding boxes or stroke count.
List<WallSpan> clearWallSpans(
  double left,
  double right,
  Iterable<Region> material,
) {
  final blocked = [
    for (final region in material)
      (
        math.max(left, region.bounds.left),
        math.min(right, region.bounds.right),
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final result = <WallSpan>[];
  var cursor = left;
  for (final (start, end) in blocked) {
    if (end <= start + geometryEpsilon || end <= cursor) continue;
    if (start > cursor + geometryEpsilon) result.add((cursor, start));
    cursor = math.max(cursor, end);
  }
  if (cursor < right - geometryEpsilon) result.add((cursor, right));
  return result;
}

List<WallSpan> wallDoorwaySpans(RoomSurface wall) {
  if (!wall.wall || wall.regions.isEmpty) return [];
  final frame = wall.frame;
  if (wall.regions.length == 1 &&
      identical(wall.regions.single, frame.region)) {
    return [];
  }
  // Wall coordinates use horizontal u and vertical v, in world units.
  if ((frame.v.y - 1).abs() > geometryEpsilon ||
      frame.u.y.abs() > geometryEpsilon) {
    return [];
  }
  final bounds = frame.region.bounds;
  // roomPanels lifts floors and wall origins together by .002 for rendering.
  // The wall's lower edge, rather than world y=0, is the floor threshold.
  final bottom = bounds.top;
  if (bounds.bottom < bottom + doorwayHeight - geometryEpsilon) {
    return [];
  }
  final band = rectangle(
    bounds.width,
    doorwayHeight,
    origin: Offset(bounds.left, bottom),
  );
  return clearWallSpans(bounds.left, bounds.right, [
        ...band.subtract(frame.region),
        for (final region in wall.regions) ...region.clipTo([band]),
      ])
      .where((span) => span.$2 - span.$1 >= doorwayWidth - geometryEpsilon)
      .toList();
}

class WallDoorway {
  const WallDoorway(this.wall, this.start, this.end, this.rooms);
  final RoomSurface wall;
  final double start, end;
  final Set<String> rooms;
  double get width => end - start;
}

/// Doorways connect logical rooms without merging their identities or colors.
/// Exterior holes have one room and never add outside floor to navigation.
class DoorwayGraph {
  DoorwayGraph(
    List<RoomSurface> surfaces,
    RoomGraph rooms,
    Map<String, RoomEntity> entities,
  ) {
    for (final id in rooms.rooms.keys) {
      neighbors[id] = {};
    }
    final floors = surfaces.where((s) => s.key == 'floor').toList();
    for (final wall in surfaces.where((s) => s.wall)) {
      var spans = wallDoorwaySpans(wall);
      if (spans.isEmpty) continue;
      final owner = entities[wall.owner]!;
      final volumes = owner.item == RoomItem.partition
          ? rooms.partitionVolumes[owner.id] ?? <String>{}
          : {owner.id};
      final adjacent = {for (final id in volumes) ?rooms.roomOfVolume[id]};
      if (owner.item == RoomItem.partition) {
        // Require continuous floor across the threshold, with approach clearance
        // on both sides. A missing floor cannot become a room connection.
        final supported = <WallSpan>[];
        final frame = wall.frame;
        final floorRegions = [
          for (final floor in floors)
            for (final region in floor.regions)
              mapRegion(region, (p) {
                final world = floor.frame.point(p);
                return Offset(
                  frame.local(world).dx,
                  (world - frame.origin).dot(frame.normal),
                );
              }),
        ];
        const approach = friendClearance + .01;
        for (final (start, end) in spans) {
          var missing = [
            rectangle(
              end - start,
              approach * 2,
              origin: Offset(start, -approach),
            ),
          ];
          for (final floor in floorRegions) {
            missing = [
              for (final part in missing)
                if (part.bounds.overlaps(floor.bounds))
                  ...part.subtract(floor)
                else
                  part,
            ];
            if (missing.isEmpty) break;
          }
          supported.addAll(
            clearWallSpans(start, end, missing).where(
              (span) => span.$2 - span.$1 >= doorwayWidth - geometryEpsilon,
            ),
          );
        }
        spans = supported;
      }
      for (final (start, end) in spans) {
        openings.add(WallDoorway(wall, start, end, Set.unmodifiable(adjacent)));
        if (volumes.length == 2) {
          volumeConnections.add(orderedEdge(volumes.first, volumes.last));
        }
        for (final a in adjacent) {
          for (final b in adjacent) {
            if (a != b) neighbors[a]!.add(b);
          }
        }
      }
    }
  }

  final openings = <WallDoorway>[];
  final volumeConnections = <GraphEdge>{};
  final neighbors = <String, Set<String>>{};
  final _components = <String, Set<String>>{};

  Set<String> connectedRooms(String room) => _components.putIfAbsent(room, () {
    final found = <String>{room}, queue = [room];
    for (var i = 0; i < queue.length; i++) {
      for (final next in neighbors[queue[i]] ?? <String>{}) {
        if (found.add(next)) queue.add(next);
      }
    }
    return Set.unmodifiable(found);
  });

  Iterable<WallSpan> spansFor(String owner) => openings
      .where((opening) => opening.wall.owner == owner)
      .map((opening) => (opening.start, opening.end));
}
