import 'dart:math' as math;
import 'dart:ui';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'model.dart';

typedef GraphEdge = (String, String);
GraphEdge orderedEdge(String a, String b) =>
    a.compareTo(b) < 0 ? (a, b) : (b, a);

/// Uniform spatial buckets are only a broad phase. Exact geometry decides
/// adjacency/distance; neighboring buckets avoid rounding-boundary misses.
class SpatialBuckets {
  SpatialBuckets(this.cellSize);
  final double cellSize;
  final Map<(int, int), Set<String>> _cells = {};
  Iterable<(int, int)> _keys(Rect b) sync* {
    for (
      var x = (b.left / cellSize).floor();
      x <= (b.right / cellSize).floor();
      x++
    ) {
      for (
        var y = (b.top / cellSize).floor();
        y <= (b.bottom / cellSize).floor();
        y++
      ) {
        yield (x, y);
      }
    }
  }

  void insert(String id, Rect bounds) {
    for (final cell in _keys(bounds)) {
      _cells.putIfAbsent(cell, () => {}).add(id);
    }
  }

  Set<String> query(Rect bounds) => {
    for (final cell in _keys(bounds)) ...?_cells[cell],
  };
}

class VolumeLink {
  const VolumeLink(
    this.a,
    this.b,
    this.faceA,
    this.faceB,
    this.start,
    this.end,
  );
  final String a, b, faceA, faceB;
  final Offset start, end;
  GraphEdge get key => orderedEdge(a, b);
}

class _VolumeEdge {
  const _VolumeEdge(this.owner, this.face, this.a, this.b);
  final String owner, face;
  final Offset a, b;
}

class VolumeGraph {
  VolumeGraph._(
    this.volumes,
    this.links,
    this.neighbors,
    this.sharedFaces,
    this.positions,
    this.index,
    this.edgeChecks,
  );
  final Map<String, RoomEntity> volumes;
  final List<VolumeLink> links;
  final Map<String, Set<String>> neighbors, sharedFaces;
  final Map<String, Vector3> positions;
  final SpatialBuckets index;
  final int edgeChecks;
  late final Set<GraphEdge> connections = Set.unmodifiable(
    links.map((e) => e.key),
  );

  factory VolumeGraph.build(
    Iterable<RoomEntity> input, {
    required double side,
  }) {
    final volumes = {for (final e in input) e.id: e};
    final links = <VolumeLink>[], edgesById = <String, _VolumeEdge>{};
    final edgeIndex = SpatialBuckets(side / 2), index = SpatialBuckets(side);
    final neighbors = {for (final id in volumes.keys) id: <String>{}};
    final faces = {for (final id in volumes.keys) id: <String>{}};
    final positions = <String, Vector3>{};
    var checks = 0;
    for (final e in volumes.values) {
      final ring = simplifyRing(e.object.region.outer);
      final center = ring.reduce((a, b) => a + b) / ring.length.toDouble();
      positions[e.id] = e.frame.point(center, .018);
      index.insert(e.id, e.object.region.bounds);
      for (var i = 0; i < ring.length; i++) {
        final a = ring[i], b = ring[(i + 1) % ring.length], face = 'wall-0-$i';
        final midpoint = (a + b) / 2;
        final bounds = Rect.fromCircle(
          center: midpoint,
          radius: geometryEpsilon,
        );
        for (final otherId in edgeIndex.query(bounds)) {
          final other = edgesById[otherId]!;
          if (other.owner == e.id) continue;
          checks++;
          if (near(a, other.b) && near(b, other.a)) {
            links.add(VolumeLink(other.owner, e.id, other.face, face, a, b));
            neighbors[e.id]!.add(other.owner);
            neighbors[other.owner]!.add(e.id);
            faces[e.id]!.add(face);
            faces[other.owner]!.add(other.face);
          }
        }
        final key = '${e.id}/$face';
        edgesById[key] = _VolumeEdge(e.id, face, a, b);
        edgeIndex.insert(key, bounds);
      }
    }
    return VolumeGraph._(
      Map.unmodifiable(volumes),
      List.unmodifiable(links),
      _freezeSets(neighbors),
      _freezeSets(faces),
      Map.unmodifiable(positions),
      index,
      checks,
    );
  }
}

Map<String, Set<String>> _freezeSets(Map<String, Set<String>> source) =>
    Map.unmodifiable(
      source.map((k, v) => MapEntry(k, Set<String>.unmodifiable(v))),
    );

class DetectedRoom {
  const DetectedRoom(this.id, this.volumes, this.colorIndex);
  final String id;
  final Set<String> volumes;
  final int colorIndex;
}

/// Logical room boundaries are partitions, including partitions with doors.
/// DoorwayGraph connects their floor-level openings without merging identities.
class RoomGraph {
  RoomGraph._(
    this.rooms,
    this.roomOfVolume,
    this.boundaries,
    this.blockedVolumeEdges,
    this.partitionVolumes,
  );
  final Map<String, DetectedRoom> rooms;
  final Map<String, String> roomOfVolume;
  final Map<GraphEdge, Set<String>> boundaries;
  final Set<GraphEdge> blockedVolumeEdges;
  final Map<String, Set<String>> partitionVolumes;

  factory RoomGraph.build(VolumeGraph graph, Iterable<RoomEntity> partitions) {
    final edgeAtFace = <(String, String), VolumeLink>{
      for (final e in graph.links) ...{(e.a, e.faceA): e, (e.b, e.faceB): e},
    };
    final blocked = <GraphEdge>{}, partitionVolumes = <String, Set<String>>{};
    final barriers = <String, VolumeLink>{};
    for (final p in partitions) {
      final edge = edgeAtFace[(p.support!, p.face!)];
      partitionVolumes[p.id] = edge == null ? {p.support!} : {edge.a, edge.b};
      if (edge != null) {
        blocked.add(edge.key);
        barriers[p.id] = edge;
      }
    }
    for (final link in graph.links) {
      if (graph.volumes[link.a]!.item.isVolume !=
          graph.volumes[link.b]!.item.isVolume) {
        blocked.add(link.key);
      }
    }
    final membership = <String, String>{}, groups = <String, Set<String>>{};
    // Saved entity order is creation order: adding a volume preserves the
    // room ID; splits retain the ID on the oldest surviving component.
    final ids = graph.volumes.keys.toList();
    for (final id in ids) {
      if (membership.containsKey(id)) continue;
      final room = 'room-$id', queue = [id], members = <String>{id};
      membership[id] = room;
      for (var i = 0; i < queue.length; i++) {
        final current = queue[i];
        for (final next in graph.neighbors[current]!) {
          if (!blocked.contains(orderedEdge(current, next)) &&
              !membership.containsKey(next)) {
            membership[next] = room;
            members.add(next);
            queue.add(next);
          }
        }
      }
      groups[room] = members;
    }
    final boundaries = <GraphEdge, Set<String>>{};
    final neighbors = <String, Set<String>>{
      for (final id in groups.keys) id: {},
    };
    for (final entry in barriers.entries) {
      final a = membership[entry.value.a]!, b = membership[entry.value.b]!;
      if (a == b) continue; // An alternate open path still joins these volumes.
      boundaries.putIfAbsent(orderedEdge(a, b), () => {}).add(entry.key);
      neighbors[a]!.add(b);
      neighbors[b]!.add(a);
    }
    final colors = <String, int>{};
    for (final id in groups.keys) {
      final used = {
        for (final n in neighbors[id]!)
          if (colors[n] != null) colors[n]!,
      };
      var color = 0;
      while (used.contains(color)) {
        color++;
      }
      colors[id] = color;
    }
    return RoomGraph._(
      Map.unmodifiable({
        for (final e in groups.entries)
          e.key: DetectedRoom(e.key, Set.unmodifiable(e.value), colors[e.key]!),
      }),
      Map.unmodifiable(membership),
      Map.unmodifiable(
        boundaries.map((k, v) => MapEntry(k, Set<String>.unmodifiable(v))),
      ),
      Set.unmodifiable(blocked),
      _freezeSets(partitionVolumes),
    );
  }
}

class ObjectGraphNode {
  const ObjectGraphNode(
    this.entity,
    this.footprint,
    this.position,
    this.bottom,
    this.top,
    this.rooms,
  );
  final RoomEntity entity;
  final Region footprint;
  final Vector3 position;
  final double bottom, top;
  final Set<String> rooms;
}

class ObjectGraph {
  ObjectGraph._(
    this.nodes,
    this.supports,
    this.proximity,
    this.candidateChecks,
  );
  static const proximityDistance = .35;
  final Map<String, ObjectGraphNode> nodes;

  /// Directed child -> support edges (including all floors under spanning items).
  final Set<GraphEdge> supports;
  final Set<GraphEdge> proximity;
  final int candidateChecks;

  factory ObjectGraph.build({
    required Map<String, RoomEntity> entities,
    required Iterable<RoomEntity> objects,
    required VolumeGraph volumes,
    required RoomGraph rooms,
  }) {
    final membership = <String, Set<String>>{}, supports = <GraphEdge>{};
    final visiting = <String>{};
    Set<String> findRooms(RoomEntity e) {
      if (membership[e.id] case final known?) return known;
      if (!visiting.add(e.id)) return {}; // Defensive against malformed saves.
      final result = <String>{};
      if (e.item.isRoom) {
        if (rooms.roomOfVolume[e.id] case final room?) result.add(room);
      } else if (e.item == RoomItem.partition) {
        for (final volume in rooms.partitionVolumes[e.id] ?? <String>{}) {
          supports.add((e.id, volume));
          if (rooms.roomOfVolume[volume] case final room?) result.add(room);
        }
      } else if (e.face == 'floor') {
        final footprint = Region(
          e.object.region.outer.map((p) {
            final v = e.frame.point(p);
            return Offset(v.x, -v.z);
          }).toList(),
        );
        for (final id in volumes.index.query(footprint.bounds)) {
          if (volumes.volumes[id]!.object.region.overlaps(footprint)) {
            supports.add((e.id, id));
            result.add(rooms.roomOfVolume[id]!);
          }
        }
      } else if (entities[e.support] case final parent?) {
        result.addAll(findRooms(parent));
      }
      if (e.support != null) supports.add((e.id, e.support!));
      visiting.remove(e.id);
      return membership[e.id] = result;
    }

    final nodes = <String, ObjectGraphNode>{};
    final index = SpatialBuckets(.75),
        partitions = <String, (Offset, Offset)>{};
    final partitionIndex = SpatialBuckets(.75);
    for (final e in entities.values.where(
      (e) => e.item == RoomItem.partition,
    )) {
      final a = e.frame.point(Offset.zero),
          b = e.frame.point(Offset(e.object.region.bounds.width, 0));
      partitions[e.id] = (Offset(a.x, -a.z), Offset(b.x, -b.z));
      partitionIndex.insert(
        e.id,
        Rect.fromPoints(
          partitions[e.id]!.$1,
          partitions[e.id]!.$2,
        ).inflate(.011),
      );
      findRooms(e);
    }
    for (final e in objects) {
      final points = [for (final p in e.object.region.outer) e.frame.point(p)];
      final bottom = points.map((p) => p.y).reduce(math.min);
      final top =
          points.map((p) => p.y).reduce(math.max) +
          (e.item.isOpening
              ? 0
              : e.item == RoomItem.bed
              ? .3
              : e.item.height);
      final polygon = Region(points.map((p) => Offset(p.x, -p.z)).toList());
      final center = points.reduce((a, b) => a + b) / points.length.toDouble();
      center.y = (bottom + top) / 2;
      nodes[e.id] = ObjectGraphNode(
        e,
        polygon,
        center,
        bottom,
        top,
        Set.unmodifiable(findRooms(e)),
      );
      index.insert(e.id, polygon.bounds.inflate(proximityDistance));
    }
    final links = <GraphEdge>{};
    var checks = 0;
    for (final a in nodes.values) {
      if (a.entity.item.isWallStructure) continue;
      for (final id in index.query(a.footprint.bounds)) {
        if (a.entity.id.compareTo(id) >= 0) continue;
        final b = nodes[id]!;
        if (b.entity.item.isWallStructure) continue;
        if (!a.rooms.any(b.rooms.contains)) continue;
        if (a.bottom > b.top + proximityDistance ||
            b.bottom > a.top + proximityDistance) {
          continue;
        }
        checks++;
        if (footprintDistance(a.footprint, b.footprint) >
            proximityDistance + geometryEpsilon) {
          continue;
        }
        final start = Offset(a.position.x, -a.position.z),
            end = Offset(b.position.x, -b.position.z);
        if (partitionIndex.query(Rect.fromPoints(start, end)).any((id) {
          if ((a.entity.item.isOpening && a.entity.support == id) ||
              (b.entity.item.isOpening && b.entity.support == id)) {
            return false;
          }
          final barrier = partitions[id]!;
          return segmentsTouch(start, end, barrier.$1, barrier.$2);
        })) {
          continue;
        }
        links.add(orderedEdge(a.entity.id, id));
      }
    }
    return ObjectGraph._(
      Map.unmodifiable(nodes),
      Set.unmodifiable(supports),
      Set.unmodifiable(links),
      checks,
    );
  }
}

/// Exact planar polygon distance: intersecting boundaries or containment yield
/// zero; otherwise use clamped point-to-segment projections. Segment crossings
/// use the existing Boost.Geometry-based Cartesian intersection primitive.
double footprintDistance(Region a, Region b) {
  if (a.area > geometryEpsilon && a.contains(b.outer.first) ||
      b.area > geometryEpsilon && b.contains(a.outer.first)) {
    return 0;
  }
  var distance = double.infinity;
  double pointSegment(Offset p, Offset x, Offset y) {
    final d = y - x;
    if (d.distanceSquared < geometryEpsilon * geometryEpsilon) {
      return (p - x).distance;
    }
    final t = (((p - x).dx * d.dx + (p - x).dy * d.dy) / d.distanceSquared)
        .clamp(0.0, 1.0);
    return (p - x - d * t).distance;
  }

  for (final (x, y) in edges(a.outer)) {
    for (final (u, v) in edges(b.outer)) {
      if (segmentsTouch(x, y, u, v)) return 0;
      distance = math.min(
        distance,
        math.min(
          math.min(pointSegment(x, u, v), pointSegment(y, u, v)),
          math.min(pointSegment(u, x, y), pointSegment(v, x, y)),
        ),
      );
    }
  }
  return distance;
}
