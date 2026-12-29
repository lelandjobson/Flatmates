import 'dart:ui';
import 'controller.dart';
import 'model.dart';

const assignmentOccupationRadius = .3;

class _FloorIndex {
  _FloorIndex(this.source)
    : floors = {
        for (final s in source)
          if (s.key == 'floor') s.owner: s,
      };
  final List<RoomSurface> source;
  final Map<String, RoomSurface> floors;
}

final _floorIndexes = Expando<_FloorIndex>();

/// A local multipolygon clip, not the owner tile's outline. Floor tiles have
/// disjoint interiors, so retaining their rings forms their union under the
/// painters' even-odd fill rule, preserving holes without per-frame booleans.
RoomSurface? assignmentZoneSupport(
  RoomBuilderController world,
  ActivityLocation location,
) {
  if (location.isGround) {
    return RoomSurface(
      location.entityId,
      'floor',
      groundFrame(location.entityId),
      [rectangle(.6, .6, origin: location.local - const Offset(.3, .3))],
    );
  }
  if (world.entities[location.entityId]?.item.isRoom != true) return null;
  var index = _floorIndexes[world];
  if (index == null || !identical(index.source, world.surfaces)) {
    index = _floorIndexes[world] = _FloorIndex(world.surfaces);
  }
  final anchor = index.floors[location.entityId];
  if (anchor == null) return null;
  final frame = anchor.frame;
  final point = frame.point(location.local);
  // Include the glow margin as well as the circle itself. The spatial index
  // limits this to neighboring tiles, even in a large room.
  final bounds = Rect.fromCircle(
    center: Offset(point.x, -point.z),
    radius: assignmentOccupationRadius + .1,
  );
  final graph = world.volumeGraph;
  final roomGraph = world.roomGraph;
  final room = roomGraph.roomOfVolume[location.entityId];
  final nearby = graph.index
      .query(bounds)
      .where(
        (id) =>
            roomGraph.roomOfVolume[id] == room &&
            graph.volumes[id]!.object.region.bounds.overlaps(bounds),
      )
      .toSet();
  // A room can loop around a partition. Reach support locally, rather than
  // leaking across that wall just because both tiles share a logical room.
  final reached = <String>{anchor.owner}, pending = [anchor.owner];
  while (pending.isNotEmpty) {
    final id = pending.removeLast();
    for (final next in graph.neighbors[id] ?? <String>{}) {
      if (nearby.contains(next) &&
          !roomGraph.blockedVolumeEdges.contains(orderedEdge(id, next)) &&
          reached.add(next)) {
        pending.add(next);
      }
    }
  }
  final regions = <Region>[];
  for (final id in reached) {
    final floor = index.floors[id];
    if (floor == null ||
        (floor.frame.origin - frame.origin).dot(frame.normal).abs() >
            geometryEpsilon ||
        floor.frame.normal.dot(frame.normal) < 1 - geometryEpsilon) {
      continue;
    }
    if (id == anchor.owner) {
      regions.addAll(floor.regions);
    } else {
      List<Offset> map(List<Offset> ring) => [
        for (final p in ring) frame.local(floor.frame.point(p)),
      ];
      regions.addAll(
        floor.regions.map(
          (r) => Region(map(r.outer), [for (final hole in r.holes) map(hole)]),
        ),
      );
    }
  }
  return RoomSurface(anchor.owner, anchor.key, frame, regions);
}
