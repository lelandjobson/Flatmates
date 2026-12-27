import 'dart:math' as math;
import 'controller.dart';
import 'model.dart';

enum RoomStatistic { noise, comfort, quality }

class RoomStatistics {
  const RoomStatistics({
    required this.id,
    required this.noise,
    required this.comfort,
    required this.quality,
    required this.floorArea,
    required this.doors,
    required this.windowArea,
    required this.glazingRatio,
    required this.embedding,
  });
  final String id;
  final double noise,
      comfort,
      quality,
      floorArea,
      windowArea,
      glazingRatio,
      embedding;
  final int doors;
  double value(RoomStatistic metric) => switch (metric) {
    RoomStatistic.noise => noise,
    RoomStatistic.comfort => comfort,
    RoomStatistic.quality => quality,
  };
}

/// Cached on world edits, not camera movement or friend animation frames.
class RoomStatisticsCache {
  Map<String, RoomStatistics>? _values;
  int builds = 0;
  void invalidate() => _values = null;
  Map<String, RoomStatistics> read(RoomBuilderController world) {
    if (_values != null) return _values!;
    builds++;
    return _values = calculateRoomStatistics(world);
  }
}

/// The remaining material is authoritative: merged cuts count only once, and
/// a window widened to the floor becomes a doorway rather than more daylight.
List<Region> wallWindows(RoomSurface wall) {
  if (!wall.wall) return const [];
  if (wall.regions.length == 1 &&
      identical(wall.regions.single, wall.frame.region)) {
    return const [];
  }
  var missing = [wall.frame.region];
  for (final material in wall.regions) {
    missing = [for (final region in missing) ...region.subtract(material)];
  }
  final floor = wall.frame.region.bounds.top;
  return missing
      .where(
        (r) =>
            r.area > geometryEpsilon && r.bounds.top > floor + geometryEpsilon,
      )
      .toList();
}

class _RoomInputs {
  double floor = 0, originalFloor = 0, coveredFloor = 0;
  double perimeter = 0,
      exterior = 0,
      exteriorWall = 0,
      windows = 0,
      occupied = 0;
  int doors = 0, exteriorDoors = 0, residents = 0, work = 0, play = 0;
  int beds = 0, seats = 0, desks = 0, carpets = 0;
  double localNoise = 0;
  double get embedding =>
      perimeter == 0 ? 0 : (1 - exterior / perimeter).clamp(0, 1);
  double get glazing =>
      exteriorWall == 0 ? 0 : (windows / exteriorWall).clamp(0, 1);
  double get density => residents / math.max(.25, floor);
  double get clutter =>
      (occupied / math.max(.25, floor) - .35).clamp(0, .65) / .65;
  double get damage =>
      originalFloor == 0 ? 0 : (1 - floor / originalFloor).clamp(0, 1);
}

/// Provisional gameplay estimates (0–100), deliberately independent of rent,
/// happiness, pathfinding and turn settlement. See room-builder.md for weights.
Map<String, RoomStatistics> calculateRoomStatistics(
  RoomBuilderController world,
) {
  final rooms = world.roomGraph,
      topology = world.volumeGraph,
      doors = world.doorwayGraph;
  final inputs = {for (final id in rooms.rooms.keys) id: _RoomInputs()};
  final floors = {
    for (final floor in world.surfaces.where((s) => s.key == 'floor'))
      floor.owner: floor,
  };
  final neighbors = <(String, String), String>{
    for (final link in topology.links) ...{
      (link.a, link.faceA): link.b,
      (link.b, link.faceB): link.a,
    },
  };
  for (final tile in world.volumes) {
    final id = rooms.roomOfVolume[tile.id]!;
    final data = inputs[id]!;
    final floor = floors[tile.id];
    final area = floor?.regions.fold(0.0, (a, r) => a + r.area) ?? 0;
    data.floor += area;
    data.originalFloor += tile.object.region.area;
    if (tile.item.isVolume) data.coveredFloor += area;
    final ring = simplifyRing(tile.object.region.outer);
    for (var i = 0; i < ring.length; i++) {
      final adjacent = neighbors[(tile.id, 'wall-0-$i')];
      if (adjacent != null && rooms.roomOfVolume[adjacent] == id) continue;
      final length = (ring[i] - ring[(i + 1) % ring.length]).distance;
      data.perimeter += length;
      if (adjacent == null || world.entities[adjacent]?.item.isVolume != true) {
        data.exterior += length;
      }
    }
  }
  for (final wall in doors.walls) {
    final volumes = doors.volumesFor(wall);
    final outside =
        volumes.length == 1 ||
        volumes.any((id) => world.entities[id]?.item.isVolume != true);
    if (!outside) continue;
    final area = wallWindows(wall).fold(0.0, (a, r) => a + r.area);
    for (final room in volumes.map((v) => rooms.roomOfVolume[v]).toSet()) {
      final data = inputs[room];
      if (data == null) continue;
      data.exteriorWall += wall.frame.region.area;
      data.windows += area;
    }
  }
  for (final opening in doors.openings) {
    final outside =
        opening.volumes.length == 1 ||
        opening.volumes.any((id) => world.entities[id]?.item.isVolume != true);
    for (final room in opening.rooms) {
      inputs[room]!.doors++;
      if (outside) inputs[room]!.exteriorDoors++;
    }
  }
  for (final node in world.objectGraph.nodes.values) {
    final item = node.entity.item;
    if (item.category != 2) continue;
    for (final room in node.rooms) {
      final data = inputs[room];
      if (data == null) continue;
      if (item.isCarpet) {
        data.carpets++;
        continue;
      }
      data.occupied += node.footprint.area / math.max(1, node.rooms.length);
      if (item == RoomItem.bed || item == RoomItem.twinBed) data.beds++;
      if (item == RoomItem.chair) data.seats++;
      if (item == RoomItem.desk) data.desks++;
    }
  }
  for (final friend in world.friends.values.where((f) => f.collected)) {
    final home =
        inputs[rooms.roomOfVolume[friend.residency?.tileId] ??
            world.friendRoom(friend)];
    if (home != null) home.residents++;
    final location = world.scheduledLocation(friend, world.phase);
    final active =
        inputs[world.locationRoom(location) ?? world.friendRoom(friend)];
    if (active == null) continue;
    switch (friend.schedule[world.phase]!.activity) {
      case ScheduledActivity.work:
        active.work++;
      case ScheduledActivity.play:
        active.play++;
      case ScheduledActivity.rest:
        break;
    }
  }
  for (final d in inputs.values) {
    d.localNoise =
        (8 +
                d.doors * 3 +
                d.exteriorDoors * 4 +
                d.glazing * 14 +
                d.work * 12 +
                d.play * 10 +
                d.desks * 3 +
                d.density * 6 -
                math.min(d.carpets, 3) * 3)
            .clamp(0, 100);
  }
  final result = <String, RoomStatistics>{};
  for (final entry in inputs.entries) {
    final d = entry.value;
    var transmitted = 0.0;
    for (final neighbor in doors.neighbors[entry.key] ?? <String>{}) {
      transmitted += inputs[neighbor]!.localNoise * .12;
    }
    final noise = (d.localNoise + math.min(24, transmitted)).clamp(0.0, 100.0);
    final daylight = math.min(1.0, d.glazing / .18) * 20;
    final excessGlass = math.max(0.0, d.glazing - .30) * 70;
    final furnishings =
        math.min(2, d.beds) * 4 +
        math.min(2, d.seats) * 3 +
        math.min(2, d.carpets) * 3;
    final covered = d.floor == 0 ? 0.0 : d.coveredFloor / d.floor;
    final comfort =
        (58 +
                daylight +
                furnishings -
                excessGlass -
                math.max(0, d.doors - 1) * 7 -
                d.embedding * 20 -
                noise * .18 -
                d.clutter * 25 -
                math.max(0.0, d.density - 1.25) * 8 -
                d.damage * 25 -
                (1 - covered) * 12)
            .clamp(0.0, 100.0);
    final variety = [
      d.beds,
      d.seats,
      d.desks,
      d.carpets,
    ].where((n) => n > 0).length;
    final space = math.min(1.0, d.floor / math.max(1, d.residents));
    final quality =
        (18 +
                comfort * .4 +
                covered * 8 +
                variety * 6 +
                space * 8 -
                d.clutter * 20 -
                d.damage * 30)
            .clamp(0.0, 100.0);
    result[entry.key] = RoomStatistics(
      id: entry.key,
      noise: noise,
      comfort: comfort,
      quality: quality,
      floorArea: d.floor,
      doors: d.doors,
      windowArea: d.windows,
      glazingRatio: d.glazing,
      embedding: d.embedding,
    );
  }
  return Map.unmodifiable(result);
}
