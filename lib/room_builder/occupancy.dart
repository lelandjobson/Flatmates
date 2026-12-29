import 'dart:math' as math;
import 'dart:ui';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'model.dart';
import '../protoplane/room_geometry.dart' show mapRegion;
import 'friend_navigation.dart';
import 'furniture_parts.dart';

enum OccupancyPosture { stand, sit, rest }

enum TraversalKind { walk, hop }

/// Stable support-relative position. Ground points retain the legacy XY axes.
class SurfaceLocation {
  const SurfaceLocation(this.owner, this.surface, this.local);
  const SurfaceLocation.ground(this.local)
    : owner = '@ground',
      surface = 'floor';
  final String owner, surface;
  final Offset local;
  bool get isGround => owner == '@ground';
  String get key => '$owner/$surface';
  Map<String, dynamic> toJson() => {
    'owner': owner,
    'surface': surface,
    'point': [local.dx, local.dy],
  };
  factory SurfaceLocation.fromJson(dynamic json) {
    final p = json['point'] as List;
    final point = Offset((p[0] as num).toDouble(), (p[1] as num).toDouble());
    if (!point.dx.isFinite ||
        !point.dy.isFinite ||
        json['owner'] is! String ||
        json['surface'] is! String) {
      throw const FormatException('Invalid occupied surface');
    }
    return SurfaceLocation(json['owner'], json['surface'], point);
  }
  @override
  bool operator ==(Object other) =>
      other is SurfaceLocation &&
      owner == other.owner &&
      surface == other.surface &&
      local == other.local;
  @override
  int get hashCode => Object.hash(owner, surface, local);
}

/// Model-local, horizontal occupancy geometry. Authored in model units, never
/// inferred from a bounding box or a rendered pixel. Boundary indices address
/// the outer ring; holes never become implicit jump portals.
class OccupancySurfaceDefinition {
  const OccupancySurfaceDefinition({
    required this.id,
    required this.region,
    required this.height,
    required this.placement,
    this.entries = const [],
    this.anchors = const [],
    this.posture = OccupancyPosture.stand,
    this.roam = true,
  });
  final String id;
  final Region region;
  final double height;
  final Offset placement;
  final List<Offset> anchors;
  final List<int> entries;
  final OccupancyPosture posture;
  final bool roam;
  Map<String, dynamic> toJson() => {
    'id': id,
    'region': region.toJson(),
    'height': height,
    'placement': [placement.dx, placement.dy],
    'anchors': [
      for (final p in anchors) [p.dx, p.dy],
    ],
    'entries': entries,
    'posture': posture.name,
    'roam': roam,
  };
  factory OccupancySurfaceDefinition.fromJson(dynamic j) {
    Offset point(dynamic p) {
      final result = Offset((p[0] as num).toDouble(), (p[1] as num).toDouble());
      if (!result.dx.isFinite || !result.dy.isFinite) {
        throw const FormatException('Invalid occupancy anchor');
      }
      return result;
    }

    final region = Region.fromJson(j['region']);
    final height = (j['height'] as num).toDouble();
    final placement = j['placement'] == null
        ? region.bounds.center
        : point(j['placement']);
    final entries = List<int>.from(j['entries'] ?? []);
    final anchors = [for (final p in j['anchors'] ?? []) point(p)];
    if (!region.valid ||
        !height.isFinite ||
        height < 0 ||
        !region.contains(placement) ||
        anchors.any((p) => !region.contains(p)) ||
        entries.any((i) => i < 0 || i >= region.outer.length)) {
      throw const FormatException('Invalid occupancy surface');
    }
    return OccupancySurfaceDefinition(
      id: j['id'],
      region: region,
      height: height,
      placement: placement,
      entries: entries,
      anchors: anchors,
      posture: OccupancyPosture.values.byName(j['posture'] ?? 'stand'),
      roam: j['roam'] ?? true,
    );
  }
}

class OccupancyProfile {
  const OccupancyProfile(this.surfaces);
  final List<OccupancySurfaceDefinition> surfaces;
  OccupancyProfile scaled(double scale) {
    if (!scale.isFinite || scale <= 0) {
      throw const FormatException('Invalid occupancy scale');
    }
    return OccupancyProfile([
      for (final s in surfaces)
        OccupancySurfaceDefinition(
          id: s.id,
          region: mapRegion(s.region, (p) => p * scale),
          height: s.height * scale,
          placement: s.placement * scale,
          anchors: [for (final p in s.anchors) p * scale],
          entries: s.entries,
          posture: s.posture,
          roam: s.roam,
        ),
    ]);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'surfaces': [for (final s in surfaces) s.toJson()],
  };
  factory OccupancyProfile.fromJson(dynamic j) {
    if (j['version'] != 1) {
      throw const FormatException('Unsupported occupancy profile');
    }
    final surfaces = [
      for (final s in j['surfaces']) OccupancySurfaceDefinition.fromJson(s),
    ];
    if (surfaces.map((s) => s.id).toSet().length != surfaces.length) {
      throw const FormatException('Duplicate occupancy surface');
    }
    return OccupancyProfile(
      surfaces,
    ).scaled((j['scale'] as num? ?? 1).toDouble());
  }

  static final _builtins = <RoomItem, OccupancyProfile?>{};
  static OccupancyProfile? forItem(RoomItem item) =>
      _builtins.putIfAbsent(item, () {
        final partId = switch (item) {
          RoomItem.chair => 'seat',
          RoomItem.bed || RoomItem.twinBed => 'mattress',
          RoomItem.bedBase => 'platform',
          RoomItem.pillow => 'body',
          _ => null,
        };
        if (partId == null) return null;
        final region = rectangle(
          item.size.width,
          item.size.height,
          origin: Offset(-item.size.width / 2, -item.size.height / 2),
        );
        final e = RoomEntity(
          item,
          CraftObject(
            id: 'profile',
            planeId: 'profile',
            kind: CraftKind.solidVolume,
            region: region,
            depth: item.height,
          ),
          groundFrame('profile'),
        );
        final part = furnitureParts(e).firstWhere((p) => p.id == partId);
        final seat = item == RoomItem.chair;
        final placement = seat ? const Offset(0, .035) : Offset.zero;
        return OccupancyProfile([
          OccupancySurfaceDefinition(
            id: partId,
            region: part.region,
            height: part.base + part.height,
            placement: placement,
            anchors: [placement],
            entries: seat ? [2] : [1, 2, 3],
            roam: !seat,
            posture: seat ? OccupancyPosture.sit : OccupancyPosture.rest,
          ),
        ]);
      });
}

const occupancyContactRadius = .045;
const occupancyBodyRadius = friendRadius;

class OccupancySurface {
  OccupancySurface(this.owner, this.definition, this.frame, this.regions);
  final String owner;
  final OccupancySurfaceDefinition definition;
  final CraftPlane frame;
  final List<Region> regions;
  String get key => '$owner/${definition.id}';
  late final RoomSurface shadowSurface = RoomSurface(
    owner,
    definition.id,
    frame,
    regions,
  );
  SurfaceLocation at(Offset p) => SurfaceLocation(owner, definition.id, p);
  Vector3 point(Offset p) => frame.point(p);
  bool supports(Offset p) => regions.any(
    (r) =>
        r.contains(p) &&
        r.rings.every(
          (ring) => edges(ring).every(
            (e) =>
                pointSegmentDistance(p, e.$1, e.$2) >=
                occupancyContactRadius - geometryEpsilon,
          ),
        ),
  );
  bool clearSegment(Offset a, Offset b) =>
      supports(a) &&
      supports(b) &&
      regions.any(
        (r) =>
            r.contains(a) &&
            r.contains(b) &&
            r.rings.every(
              (ring) => edges(ring).every(
                (e) =>
                    segmentDistance(a, b, e.$1, e.$2) >=
                    occupancyContactRadius - geometryEpsilon,
              ),
            ),
      );
  late final List<Offset> candidates = () {
    final result = <Offset>[definition.placement, ...definition.anchors];
    if (definition.roam) {
      for (final r in regions) {
        for (
          double x = r.bounds.left + occupancyContactRadius;
          x <= r.bounds.right && result.length < 2048;
          x += friendNavStep
        ) {
          for (
            double y = r.bounds.top + occupancyContactRadius;
            y <= r.bounds.bottom && result.length < 2048;
            y += friendNavStep
          ) {
            result.add(Offset(x, y));
          }
        }
      }
    }
    return result.toSet().where(supports).take(2048).toList();
  }();
}

class OccupancyObstacle {
  OccupancyObstacle(this.region, this.bottom, this.top);
  final Region region;
  final double bottom, top;
  bool hits(Vector3 p, double radius, double height) {
    if (p.y >= top - 1e-6 || p.y + height <= bottom + 1e-6) return false;
    final xy = Offset(p.x, -p.z);
    if (!region.bounds.inflate(radius).contains(xy)) return false;
    return region.contains(xy) ||
        region.rings.any(
          (r) => edges(r).any(
            (e) =>
                pointSegmentDistance(xy, e.$1, e.$2) < radius - geometryEpsilon,
          ),
        );
  }
}

class TraversalSegment {
  const TraversalSegment(
    this.from,
    this.to,
    this.start,
    this.end,
    this.kind, {
    this.apex = 0,
  });
  final SurfaceLocation from, to;
  final Vector3 start, end;
  final TraversalKind kind;
  final double apex;
  double get length => (end - start).length;
  double get duration => kind == TraversalKind.walk
      ? math.max(.03, length / .2)
      : math.max(.45, length / .7);
  Vector3 point(double t) {
    final p = start + (end - start) * t;
    if (kind == TraversalKind.hop) p.y += 4 * apex * t * (1 - t);
    return p;
  }
}

typedef FloorRoute = List<Offset> Function(Offset a, Offset b);

/// Immutable topology and collision geometry. No widgets, scenes, or meshes.
class OccupancyTopology {
  OccupancyTopology({
    required Iterable<RoomEntity> entities,
    required List<RoomSurface> surfaces,
    Map<String, OccupancyProfile> profiles = const {},
    this.maxRise = .35,
    this.maxDrop = .5,
    this.maxGap = .45,
  }) {
    final all = entities.toList();
    walls = surfaces.where((s) => s.wall).toList();
    for (final ceiling in surfaces.where((s) => s.key == 'roof')) {
      for (final region in ceiling.regions) {
        obstacles.add(
          OccupancyObstacle(
            mapRegion(region, (p) {
              final v = ceiling.frame.point(p);
              return Offset(v.x, -v.z);
            }),
            ceiling.frame.origin.y,
            ceiling.frame.origin.y + .02,
          ),
        );
      }
    }

    for (final e in all) {
      if (!e.item.isWallStructure && !e.item.isOpening) {
        for (final part in furnitureParts(e)) {
          final r = mapRegion(part.region, (p) {
            final v = e.frame.point(p);
            return Offset(v.x, -v.z);
          });
          obstacles.add(
            OccupancyObstacle(
              r,
              e.frame.origin.y + part.base,
              e.frame.origin.y + part.base + part.height,
            ),
          );
        }
      }
      final profile =
          profiles[e.id] ??
          profiles[e.item.name] ??
          OccupancyProfile.forItem(e.item);
      if (profile == null) continue;
      if (e.frame.normal.y < .999) continue;
      final center = e.object.region.bounds.center;
      Offset rotated(Offset p) =>
          rotatePlacementPoint(center + p, center, e.quarterTurns, e.alignment);
      final origin = e.frame.point(center);
      for (final def in profile.surfaces) {
        final frame = CraftPlane(
          id: '@occupancy/${e.id}/${def.id}',
          origin: origin + e.frame.normal * def.height,
          u: e.frame.point(rotated(const Offset(1, 0))) - origin,
          v: e.frame.point(rotated(const Offset(0, 1))) - origin,
          region: def.region,
          grids: [],
          owner: e.id,
        );
        // Cuts on the craft top also remove support from occupancy surfaces.
        var regions = <Region>[def.region];
        final top = surfaces
            .where((s) => s.owner == e.id && s.key == 'top')
            .firstOrNull;
        if (top != null) {
          final allowed = [
            for (final r in top.regions)
              mapRegion(r, (p) => frame.local(top.frame.point(p))),
          ];
          regions = [for (final r in regions) ...r.clipTo(allowed)];
        }
        final surface = OccupancySurface(e.id, def, frame, regions);
        this.surfaces[surface.key] = surface;
      }
    }
  }
  final double maxRise, maxDrop, maxGap;
  final surfaces = <String, OccupancySurface>{};
  final obstacles = <OccupancyObstacle>[];
  late final List<RoomSurface> walls;
  final rejected = <(Vector3, Vector3)>[];
  Vector3? point(SurfaceLocation at) => at.isGround
      ? Vector3(at.local.dx, 0, -at.local.dy)
      : surfaces[at.key]?.point(at.local);
  bool bodyClear(
    Vector3 p, {
    double radius = occupancyBodyRadius,
    double height = friendHeight,
  }) {
    if (obstacles.any((o) => o.hits(p, radius, height))) return false;
    for (final wall in walls) {
      if ((p - wall.frame.origin).dot(wall.frame.normal).abs() > radius + .01) {
        continue;
      }
      final local = wall.frame.local(p);
      final body = rectangle(
        2 * radius,
        height,
        origin: Offset(local.dx - radius, local.dy),
      );
      if (wall.regions.any((r) => r.overlaps(body))) return false;
    }
    return true;
  }

  bool valid(SurfaceLocation at) {
    final p = point(at);
    return p != null &&
        (at.isGround || surfaces[at.key]?.supports(at.local) == true) &&
        bodyClear(p);
  }

  List<SurfaceLocation> placements(String owner) => [
    for (final s in surfaces.values.where((s) => s.owner == owner))
      for (final p in s.candidates)
        if (valid(s.at(p))) s.at(p),
  ];

  TraversalSegment? jump(SurfaceLocation from, SurfaceLocation to) {
    final a = point(from), b = point(to);
    if (a == null || b == null || !valid(from) || !valid(to)) return null;
    final rise = b.y - a.y;
    if (rise > maxRise + geometryEpsilon ||
        -rise > maxDrop + geometryEpsilon ||
        (Offset(a.x, a.z) - Offset(b.x, b.z)).distance > maxGap) {
      return null;
    }
    final segment = TraversalSegment(
      from,
      to,
      a,
      b,
      TraversalKind.hop,
      apex: .08 + rise.abs() * .8,
    );
    // Subdivide the curve into short swept intervals. Expanded envelopes bound
    // every point between samples, including the parabola's vertical curvature.
    const steps = 48;
    for (var i = 0; i < steps; i++) {
      final p = segment.point(i / steps), q = segment.point((i + 1) / steps);
      final mid = (p + q) * .5;
      final horizontal = Offset(q.x - p.x, q.z - p.z).distance / 2;
      mid.y = math.min(p.y, q.y);
      if (!bodyClear(
        mid,
        radius: occupancyBodyRadius + horizontal,
        height:
            friendHeight + (p.y - q.y).abs() + segment.apex / (steps * steps),
      )) {
        if (rejected.length < 256) rejected.add((a, b));
        return null;
      }
    }
    return segment;
  }

  List<TraversalSegment>? surfaceRoute(
    SurfaceLocation from,
    SurfaceLocation to,
  ) {
    final s = surfaces[from.key];
    if (s == null || from.key != to.key || !valid(from) || !valid(to)) {
      return null;
    }
    final points = <Offset>{from.local, to.local, ...s.candidates}.toList();
    final todo = <Offset>[from.local],
        parent = <Offset, Offset?>{from.local: null};
    while (todo.isNotEmpty) {
      final p = todo.removeAt(0);
      if (p == to.local) {
        final path = <Offset>[];
        Offset? cursor = p;
        while (cursor != null) {
          path.add(cursor);
          cursor = parent[cursor];
        }
        final ordered = path.reversed.toList();
        return [
          for (var i = 1; i < ordered.length; i++)
            TraversalSegment(
              s.at(ordered[i - 1]),
              s.at(ordered[i]),
              s.point(ordered[i - 1]),
              s.point(ordered[i]),
              TraversalKind.walk,
            ),
        ];
      }
      for (final q in points) {
        if (parent.containsKey(q) || !s.clearSegment(p, q)) continue;
        final a = s.point(p), b = s.point(q);
        final n = math.max(1, ((b - a).length / .025).ceil());
        var clear = true;
        for (var i = 0; i < n; i++) {
          final start = a + (b - a) * (i / n);
          final end = a + (b - a) * ((i + 1) / n);
          if (!bodyClear(
            (start + end) * .5,
            radius: occupancyBodyRadius + (end - start).length / 2,
          )) {
            clear = false;
            break;
          }
        }
        if (!clear) continue;
        parent[q] = p;
        todo.add(q);
      }
    }
    return null;
  }

  late final List<TraversalSegment> portals = _portals();
  List<TraversalSegment> _portals() {
    final result = <TraversalSegment>[];
    for (final s in surfaces.values) {
      final ring = s.definition.region.outer;
      for (final edge in s.definition.entries) {
        final a = ring[edge], b = ring[(edge + 1) % ring.length];
        final tangent = (b - a) / (b - a).distance;
        var inward = Offset(-tangent.dy, tangent.dx);
        if (!s.definition.region.contains((a + b) * .5 + inward * .001)) {
          inward = -inward;
        }
        for (final t in [.25, .5, .75]) {
          final edgePoint = a + (b - a) * t;
          final landing = s.definition.roam
              ? edgePoint + inward * (occupancyContactRadius + .01)
              : s.definition.placement;
          final to = s.at(landing);
          for (final gap in [.14, .22, .30]) {
            final p = s.point(edgePoint - inward * gap);
            final floor = SurfaceLocation.ground(Offset(p.x, -p.z));
            final up = jump(floor, to), down = jump(to, floor);
            if (up != null) result.add(up);
            if (down != null) result.add(down);
            // Authored elevated platforms may also connect via these edges.
            for (final other in surfaces.values.where((o) => o.key != s.key)) {
              final local = other.frame.local(p);
              final at = other.at(local);
              if (!other.supports(local)) continue;
              final up = jump(at, to), down = jump(to, at);
              if (up != null) result.add(up);
              if (down != null) result.add(down);
            }
          }
        }
      }
    }
    return result;
  }

  List<TraversalSegment>? route(
    SurfaceLocation from,
    SurfaceLocation to,
    FloorRoute floorRoute,
  ) {
    if (from == to) return [];
    final nodes = <SurfaceLocation>{
      from,
      to,
      for (final p in portals) ...[p.from, p.to],
    }.toList();
    final costs = <SurfaceLocation, double>{from: 0};
    final paths = <SurfaceLocation, List<TraversalSegment>>{from: []};
    final visited = <SurfaceLocation>{};
    while (true) {
      final available = costs.keys.where((p) => !visited.contains(p)).toList()
        ..sort((a, b) => costs[a]!.compareTo(costs[b]!));
      if (available.isEmpty) return null;
      final here = available.first;
      if (here == to) return paths[here];
      visited.add(here);
      void add(SurfaceLocation next, List<TraversalSegment>? path) {
        if (path == null || visited.contains(next)) return;
        final cost = costs[here]! + path.fold(0.0, (n, s) => n + s.duration);
        if (cost >= (costs[next] ?? double.infinity)) return;
        costs[next] = cost;
        paths[next] = [...paths[here]!, ...path];
      }

      for (final edge in portals.where((p) => p.from == here)) {
        add(edge.to, [edge]);
      }
      for (final next in nodes.where(
        (p) => p != here && p.key == here.key && !visited.contains(p),
      )) {
        if (here.isGround) {
          final path = floorRoute(here.local, next.local);
          if (path.isEmpty) continue;
          add(next, [
            for (var i = 1; i < path.length; i++)
              TraversalSegment(
                SurfaceLocation.ground(path[i - 1]),
                SurfaceLocation.ground(path[i]),
                Vector3(path[i - 1].dx, 0, -path[i - 1].dy),
                Vector3(path[i].dx, 0, -path[i].dy),
                TraversalKind.walk,
              ),
          ]);
        } else {
          add(next, surfaceRoute(here, next));
        }
      }
    }
  }
}
