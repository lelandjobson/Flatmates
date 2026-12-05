import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart' show IconData, Icons;
import 'package:vector_math/vector_math_64.dart';
import '../protoplane/geometry.dart';
import '../protoplane/models.dart';

export '../protoplane/geometry.dart';
export '../protoplane/models.dart'
    show CraftPlane, CraftObject, CraftKind, RoomOpening, rectangle;

const defaultRoomSide = 1.5;

enum PlacementAction {
  rotate('Rotate', Icons.rotate_right);

  const PlacementAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum RoomItem {
  square('Square room', Icons.crop_square, 0, 'room-square'),
  triangle('Triangular room', Icons.change_history, 0, 'room-triangle'),
  // Retained for decoding legacy saves; new doorways are wall cuts.
  door('Door', Icons.door_front_door, 1, 'door'),
  window('Window', Icons.window, 1, 'windows'),
  column('Column', Icons.account_balance, 1, 'column'),
  partition('Partition wall', Icons.view_week_outlined, 1, 'partition'),
  desk('Desk', Icons.desk, 2, 'desk'),
  chair('Chair', Icons.chair_alt, 2, 'chair'),
  bed('Bed', Icons.bed, 2, 'bed'),
  pillow('Pillow', Icons.rectangle_outlined, 2, 'pillow');

  const RoomItem(this.label, this.icon, this.category, this.blueprint);
  static final buildable = List<RoomItem>.unmodifiable(
    values.where((item) => item != door),
  );

  final String label, blueprint;
  final IconData icon;
  final int category;
  String get categoryLabel => switch (category) {
    0 => 'Volumes',
    1 => 'Architecture',
    2 => 'Furniture',
    _ => throw StateError('Unknown catalog category: $category'),
  };
  bool get isRoom => category == 0;
  bool get isWallStructure => isRoom || this == partition;
  bool get isOpening => this == door || this == window;
  Set<PlacementAction> get placementActions => switch (this) {
    desk || chair || bed || pillow => const {PlacementAction.rotate},
    _ => const {},
  };
  Size get size => switch (this) {
    door => const Size(.3, .7),
    window => const Size(.35, .35),
    column => const Size(.12, .12),
    desk => const Size(.48, .25),
    chair => const Size(.2, .2),
    bed => const Size(.4, .7),
    pillow => const Size(.2, .12),
    _ => const Size(defaultRoomSide, defaultRoomSide),
  };
  double get height => switch (this) {
    column => 1,
    desk => .35,
    chair => .4,
    bed => .22,
    pillow => .06,
    partition => .01,
    door || window => .025,
    _ => 1,
  };
}

CraftPlane groundFrame(String id) => CraftPlane(
  id: id,
  origin: Vector3.zero(),
  u: Vector3(1, 0, 0),
  v: Vector3(0, 0, -1),
  region: rectangle(1, 1),
  grids: [],
);

Offset rotatePlacementPoint(
  Offset point,
  Offset center,
  int quarterTurns, [
  double alignment = 0,
]) {
  final p = point - center;
  final q = switch (quarterTurns % 4) {
    1 => Offset(-p.dy, p.dx),
    2 => -p,
    3 => Offset(p.dy, -p.dx),
    _ => p,
  };
  if (alignment == 0) return center + q;
  final c = math.cos(alignment), s = math.sin(alignment);
  return center + Offset(q.dx * c - q.dy * s, q.dx * s + q.dy * c);
}

class RoomEntity {
  const RoomEntity(
    this.item,
    this.object,
    this.frame, {
    this.support,
    this.face,
    this.quarterTurns = 0,
    this.alignment = 0,
  });
  final RoomItem item;
  final CraftObject object;
  final CraftPlane frame;
  final String? support, face;
  final int quarterTurns;
  final double alignment;
  String get id => object.id;
  Map<String, dynamic> toJson() => {
    'item': item.name,
    'object': object.toJson(),
    'frame': frame.toJson(),
    'support': support,
    'face': face,
    'quarterTurns': quarterTurns,
    'alignment': alignment,
  };
  factory RoomEntity.fromJson(Map<String, dynamic> j) => RoomEntity(
    RoomItem.values.byName(j['item']),
    CraftObject.fromJson(j['object']),
    CraftPlane.fromJson(j['frame']),
    support: j['support'],
    face: j['face'],
    quarterTurns: (j['quarterTurns'] as int? ?? 0) % 4,
    alignment: (j['alignment'] as num? ?? 0).toDouble(),
  );
}

class FaceMark {
  const FaceMark(
    this.id,
    this.room,
    this.face,
    this.points, {
    this.cut = false,
  });
  final String id, room, face;
  final List<Offset> points;
  final bool cut;
  Map<String, dynamic> toJson() => {
    'id': id,
    'room': room,
    'face': face,
    'points': encodePoints(points),
    'cut': cut,
  };
  factory FaceMark.fromJson(Map<String, dynamic> j) => FaceMark(
    j['id'],
    j['room'],
    j['face'],
    decodePoints(j['points']),
    cut: j['cut'],
  );
}

class RoomSurface {
  const RoomSurface(this.owner, this.key, this.frame, this.regions);
  final String owner, key;
  final CraftPlane frame;
  final List<Region> regions;
  bool get wall => key.startsWith('wall-');
}

class RoomPlacement {
  const RoomPlacement(this.entity, [this.issue]);
  final RoomEntity? entity;
  final String? issue;
  bool get valid => entity != null && issue == null;
}

/// Full edge equality: collinear point contact or a partial overlap is not a face.
/// Uses the existing Boost-derived numerical tolerance, not proximity welding.
bool sharesFace(Region a, Region b) => edges(
  a.outer,
).any((e) => edges(b.outer).any((f) => near(e.$1, f.$2) && near(e.$2, f.$1)));

List<Region> attachedFootprints(Region anchor, RoomItem item) {
  final shape = item == RoomItem.square
      ? rectangle(1, 1).outer
      : [Offset.zero, const Offset(1, 0), Offset(.5, math.sqrt(3) / 2)];
  return [
    for (final (a, b) in edges(anchor.outer))
      Region(
        shape.map((p) {
          final u = a - b;
          return b + u * p.dx + Offset(-u.dy, u.dx) * p.dy;
        }).toList(),
      ),
  ];
}

/// Closed contours, or boundary-to-boundary cuts closed along each boundary arc.
/// Both alternatives use the same polygon validation and subtraction as rooms.
Region? contourCut(List<Offset> raw, Region face, double spacing) {
  final points = <Offset>[];
  for (final p in raw) {
    if (points.isEmpty || !near(points.last, p)) points.add(p);
  }
  if (points.length < 3) return null;
  if ((points.first - points.last).distance < spacing * .55) {
    points.removeLast();
    final r = Region(simplifyRing(points));
    return r.valid && face.containsRegion(r) ? r : null;
  }
  final ring = face.outer;
  int edgeAt(Offset p) => List.generate(ring.length, (i) => i).firstWhere(
    (i) => onSegment(p, ring[i], ring[(i + 1) % ring.length]),
    orElse: () => -1,
  );
  final start = edgeAt(points.first), end = edgeAt(points.last);
  if (start < 0 || end < 0) return null;
  List<Offset> arc(int from, int to) {
    final result = <Offset>[];
    var i = (from + 1) % ring.length;
    for (var count = 0; count < ring.length; count++) {
      result.add(ring[i]);
      if (i == to) break;
      i = (i + 1) % ring.length;
    }
    return result;
  }

  final candidates =
      [
            Region(
              simplifyRing([...points, if (start != end) ...arc(end, start)]),
            ),
            Region(simplifyRing([...points.reversed, ...arc(start, end)])),
          ]
          .where(
            (r) =>
                r.valid &&
                face.containsRegion(r) &&
                r.area < face.area - geometryEpsilon,
          )
          .toList()
        ..sort((a, b) => a.area.compareTo(b.area));
  return candidates.firstOrNull;
}

/// Partition a segment at Boost-derived boundary intersections, then keep only
/// intervals lying on intact material. Ink and validation share this operation.
List<(Offset, Offset)> intactSegments(
  Offset a,
  Offset b,
  List<Region> regions,
) {
  final d = b - a;
  if (d.distanceSquared < geometryEpsilon * geometryEpsilon) return [];
  final stops = <double>[0, 1];
  for (final r in regions) {
    for (final ring in r.rings) {
      for (final (p, q) in edges(ring)) {
        final hit = crossing(a, b, p, q);
        if (hit != null) {
          stops.add(
            ((hit - a).dx * d.dx + (hit - a).dy * d.dy) / d.distanceSquared,
          );
        }
        for (final vertex in [p, q]) {
          if (onSegment(vertex, a, b)) {
            stops.add(
              ((vertex - a).dx * d.dx + (vertex - a).dy * d.dy) /
                  d.distanceSquared,
            );
          }
        }
      }
    }
  }
  stops.sort();
  return [
    for (var i = 1; i < stops.length; i++)
      if (stops[i] - stops[i - 1] > geometryEpsilon &&
          regions.any(
            (r) => r.contains(a + d * ((stops[i] + stops[i - 1]) / 2)),
          ))
        (a + d * stops[i - 1], a + d * stops[i]),
  ];
}
