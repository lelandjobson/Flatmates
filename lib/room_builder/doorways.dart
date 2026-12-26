import 'dart:math' as math;
import 'dart:ui';
import 'model.dart';
import '../protoplane/room_geometry.dart' show mapRegion;
import 'graphs.dart';
import 'friend_navigation.dart' show friendClearance, friendHeadroom;

const doorwayWidth = friendClearance * 2;
const doorwayHeight = friendHeadroom;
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
  if (!wall.wall) return [];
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
  const WallDoorway(this.wall, this.start, this.end, this.rooms, this.volumes);
  final RoomSurface wall;
  final double start, end;
  final Set<String> rooms;
  final Set<String> volumes;
  double get width => end - start;
}

/// Doorways connect logical rooms without merging their identities or colors.
/// Exterior holes have one room and never add outside floor to navigation.
class DoorwayGraph {
  DoorwayGraph(
    List<RoomSurface> surfaces,
    RoomGraph rooms,
    Map<String, RoomEntity> entities,
    VolumeGraph topology,
  ) {
    for (final id in rooms.rooms.keys) {
      neighbors[id] = {};
    }
    final floors = {
      for (final s in surfaces.where((s) => s.key == 'floor')) s.owner: s,
    };
    final links = <(String, String), VolumeLink>{
      for (final link in topology.links) ...{
        (link.a, link.faceA): link,
        (link.b, link.faceB): link,
      },
    };
    final replaced = {
      for (final e in entities.values.where(
        (e) => e.item == RoomItem.partition,
      ))
        (e.support!, e.face!),
    };
    for (final wall in surfaces.where((s) => s.wall)) {
      final owner = entities[wall.owner]!;
      final link = links[(wall.owner, wall.key)];
      // Empty shared skins are derived open space, not cuts through a wall.
      if (owner.item != RoomItem.partition &&
          (replaced.contains((wall.owner, wall.key)) ||
              (link != null &&
                  entities[link.a]!.item.isVolume ==
                      entities[link.b]!.item.isVolume))) {
        continue;
      }
      final volumes = owner.item == RoomItem.partition
          ? rooms.partitionVolumes[owner.id] ?? <String>{}
          : {
              owner.id,
              if (link != null) ...[link.a, link.b],
            };
      walls.add(wall);
      _volumes[wall] = Set.unmodifiable(volumes);
      var spans = wallDoorwaySpans(wall);
      if (spans.isEmpty) continue;
      final adjacent = {for (final id in volumes) ?rooms.roomOfVolume[id]};
      if (volumes.length > 1) {
        // Require continuous floor across the threshold, with approach clearance
        // on both sides. A missing floor cannot become a room connection.
        final supported = <WallSpan>[];
        final frame = wall.frame;
        final floorRegions = [
          for (final id in volumes)
            if (floors[id] case final floor?)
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
      _spans[wall] = List.unmodifiable(spans);
      for (final (start, end) in spans) {
        final opening = WallDoorway(
          wall,
          start,
          end,
          Set.unmodifiable(adjacent),
          _volumes[wall]!,
        );
        openings.add(opening);
        if (volumes.length == 2) {
          volumeConnections.add(orderedEdge(volumes.first, volumes.last));
        }
        for (final a in adjacent) {
          for (final b in adjacent) {
            if (a != b) {
              neighbors[a]!.add(b);
              if (a.compareTo(b) < 0) {
                connections
                    .putIfAbsent(orderedEdge(a, b), () => [])
                    .add(opening);
              }
            }
          }
        }
      }
    }
  }

  final openings = <WallDoorway>[];

  /// All physical walls, even when they have no opening at all.
  final walls = <RoomSurface>[];
  final _volumes = <RoomSurface, Set<String>>{};
  final _spans = <RoomSurface, List<WallSpan>>{};
  final connections = <GraphEdge, List<WallDoorway>>{};
  Set<String> volumesFor(RoomSurface wall) => _volumes[wall] ?? const {};
  List<WallSpan> spansForWall(RoomSurface wall) => _spans[wall] ?? const [];
  final volumeConnections = <GraphEdge>{};
  final neighbors = <String, Set<String>>{};
  final _components = <String, Set<String>>{};

  Set<String> connectedRooms(String room) {
    if (_components[room] case final cached?) return cached;
    final found = <String>{room}, queue = [room];
    for (var i = 0; i < queue.length; i++) {
      for (final next in neighbors[queue[i]] ?? <String>{}) {
        if (found.add(next)) queue.add(next);
      }
    }
    final shared = Set<String>.unmodifiable(found.toList()..sort());
    for (final id in shared) {
      _components[id] = shared;
    }
    return shared;
  }

  Iterable<WallSpan> spansFor(String owner) => openings
      .where((opening) => opening.wall.owner == owner)
      .map((opening) => (opening.start, opening.end));
}
