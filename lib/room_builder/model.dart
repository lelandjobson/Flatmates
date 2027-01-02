import 'dart:math' as math;
import 'dart:ui';
import '../craft_content/definition.dart';
import '../craft_content/generated.dart';
import 'dart:collection';
import 'package:flutter/material.dart' show IconData, Icons;
import 'package:vector_math/vector_math_64.dart';
import '../protoplane/geometry.dart';
import '../crafting/paper_splitting.dart' show splitPaperByCuts;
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

class RoomItem {
  const RoomItem(
    this.name,
    this.label,
    this.icon,
    this.category,
    this.blueprint, {
    this.revision = 1,
  });
  static const square = RoomItem(
    'square',
    'Square room',
    Icons.crop_square,
    0,
    'room-square',
  );
  static const triangle = RoomItem(
    'triangle',
    'Triangular room',
    Icons.change_history,
    0,
    'room-triangle',
  );
  static const door = RoomItem(
    'door',
    'Door',
    Icons.door_front_door,
    1,
    'door',
  );
  static const window = RoomItem(
    'window',
    'Window',
    Icons.window,
    1,
    'windows',
  );
  static const column = RoomItem(
    'column',
    'Column',
    Icons.account_balance,
    1,
    'column',
  );
  static const partition = RoomItem(
    'partition',
    'Partition wall',
    Icons.view_week_outlined,
    1,
    'partition',
  );
  static const desk = RoomItem('desk', 'Desk', Icons.desk, 2, 'desk');
  static const chair = RoomItem('chair', 'Chair', Icons.chair_alt, 2, 'chair');
  static const bed = RoomItem('bed', 'Bed', Icons.bed, 2, 'bed');
  static const pillow = RoomItem(
    'pillow',
    'Pillow',
    Icons.rectangle_outlined,
    2,
    'pillow',
  );
  static const floor = RoomItem(
    'floor',
    'Floor',
    Icons.square_outlined,
    0,
    'floor',
  );
  static const leg = RoomItem(
    'leg',
    'Leg',
    Icons.view_column_outlined,
    2,
    'leg',
  );
  static const smallPanel = RoomItem(
    'smallPanel',
    'Small panel',
    Icons.crop_square,
    2,
    'smallPanel',
  );
  static const widePanel = RoomItem(
    'widePanel',
    'Wide panel',
    Icons.crop_landscape,
    2,
    'widePanel',
  );
  static const bedBase = RoomItem(
    'bedBase',
    'Bed base',
    Icons.bed_outlined,
    2,
    'bedBase',
  );
  static const twinBed = RoomItem(
    'twinBed',
    'Twin bed',
    Icons.single_bed_outlined,
    2,
    'twinBed',
  );
  static const carpetSmall = RoomItem(
    'carpetSmall',
    'Small carpet',
    Icons.texture,
    2,
    'carpetSmall',
  );
  static const carpetMedium = RoomItem(
    'carpetMedium',
    'Medium carpet',
    Icons.texture,
    2,
    'carpetMedium',
  );
  static const carpetLarge = RoomItem(
    'carpetLarge',
    'Large carpet',
    Icons.texture,
    2,
    'carpetLarge',
  );
  static const lamp = RoomItem('lamp', 'Lamp', Icons.light_outlined, 2, 'lamp');
  static const rug = RoomItem('rug', 'Rug', Icons.texture, 2, 'rug');
  final String name, label, blueprint;
  final IconData icon;
  final int category, revision;
  ContentDefinition? get content =>
      category == 2 ? contentRegistry.resolve(CraftRef(name, revision)) : null;
  String get storageKey => revision == 1 ? name : '$name@$revision';
  static RoomItem fromStorageKey(String key) {
    final split = key.lastIndexOf('@');
    if (split >= 0) {
      return craft(
        key.substring(0, split),
        int.parse(key.substring(split + 1)),
      );
    }
    return contentRegistry.latest.containsKey(key)
        ? craft(key, 1)
        : values.byName(key);
  }

  static final values = RoomItems();
  static final buildable = List<RoomItem>.unmodifiable(
    values.where((i) => i != door),
  );
  static RoomItem craft(String id, [int? revision]) {
    final d = revision == null
        ? contentRegistry.latest[id]!
        : contentRegistry.resolve(CraftRef(id, revision));
    final builtIn = _builtIns
        .where((i) => i.name == id && i.revision == d.revision)
        .firstOrNull;
    return builtIn ??
        RoomItem(
          id,
          d.metadata['label'],
          Icons.category_outlined,
          2,
          id,
          revision: d.revision,
        );
  }

  String get categoryLabel =>
      ['Volumes', 'Architecture', 'Furniture'][category];
  static const _legacyRoles = <String, Set<String>>{
    'desk': {'work', 'catalog'},
    'chair': {'seat', 'catalog'},
    'bed': {'bed', 'rest', 'catalog'},
    'twinBed': {'bed', 'rest'},
    'bedBase': {'rest'},
    'pillow': {'rest', 'cushion', 'catalog'},
    'lamp': {'light'},
  };
  bool hasRole(String role) =>
      ((content?.room['roles'] as List?)?.contains(role) ??
      (_legacyRoles[name]?.contains(role) ?? false));
  bool get showInCatalog =>
      content?.room['catalog'] as bool? ??
      (hasRole('catalog') || content?.metadata['legacy'] == false);
  String get assignmentActivity =>
      content?.room['activity'] as String? ??
      (hasRole('work')
          ? 'work'
          : hasRole('rest')
          ? 'rest'
          : 'play');
  double get collisionHeight =>
      (content?.room['collisionHeight'] as num?)?.toDouble() ??
      (name == 'bed' ? 0.3 : height);
  int? get restBenefit =>
      content?.room['restBenefit'] as int? ??
      (hasRole('bed')
          ? 6
          : hasRole('rest')
          ? 4
          : null);
  int get workThroughput =>
      content?.room['throughput'] as int? ?? (hasRole('work') ? 2 : 1);
  double get workQuality =>
      (content?.room['quality'] as num?)?.toDouble() ??
      (hasRole('work')
          ? 1.25
          : name == 'bed'
          ? 0.8
          : 1);
  bool get isRoom => category == 0;
  bool get isVolume => isRoom && this != floor;
  bool get isCarpet => content?.room['category'] == 'carpet';
  bool get isWallStructure => isRoom || this == partition;
  bool get isOpening => this == door || this == window;
  Set<PlacementAction> get placementActions =>
      category == 2 ? const {PlacementAction.rotate} : const {};
  Size get size {
    final c = content;
    if (c != null) {
      final s = c.room['size'];
      return Size((s[0] as num).toDouble(), (s[1] as num).toDouble());
    }
    return switch (this) {
      door => const Size(.3, .7),
      window => const Size(.35, .35),
      column => const Size(.12, .12),
      _ => const Size(defaultRoomSide, defaultRoomSide),
    };
  }

  double get height => content != null
      ? (content!.room['height'] as num).toDouble()
      : switch (this) {
          floor => 0,
          partition => .01,
          door || window => .025,
          _ => 1,
        };
  @override
  bool operator ==(Object other) =>
      other is RoomItem && name == other.name && revision == other.revision;
  @override
  int get hashCode => Object.hash(name, revision);
  static const _builtIns = [
    square,
    triangle,
    door,
    window,
    column,
    partition,
    desk,
    chair,
    bed,
    pillow,
    floor,
    leg,
    smallPanel,
    widePanel,
    bedBase,
    twinBed,
    carpetSmall,
    carpetMedium,
    carpetLarge,
    lamp,
    rug,
  ];
}

class RoomItems extends IterableBase<RoomItem> {
  @override
  Iterator<RoomItem> get iterator => [
    for (final i in RoomItem._builtIns)
      i.category == 2 ? RoomItem.craft(i.name) : i,
    for (final id in contentRegistry.latest.keys.where(
      (id) => !RoomItem._builtIns.any((i) => i.name == id),
    ))
      RoomItem.craft(id),
  ].iterator;
  RoomItem byName(String name) =>
      RoomItem._builtIns
          .where((i) => i.name == name && i.category != 2)
          .firstOrNull ??
      RoomItem.craft(name);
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
    'contentRevision': item.revision,
    'object': object.toJson(),
    'frame': frame.toJson(),
    'support': support,
    'face': face,
    'quarterTurns': quarterTurns,
    'alignment': alignment,
  };
  factory RoomEntity.fromJson(Map<String, dynamic> j) => RoomEntity(
    contentRegistry.latest.containsKey(j['item'])
        ? RoomItem.craft(j['item'], j['contentRevision'] ?? 1)
        : RoomItem.values.byName(j['item']),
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
    this.meshFrame,
  });
  final String id, room, face;
  final List<Offset> points;
  final bool cut;
  final CraftPlane? meshFrame;
  Map<String, dynamic> toJson() => {
    'id': id,
    'room': room,
    'face': face,
    'points': encodePoints(points),
    'cut': cut,
    if (meshFrame != null) 'meshFrame': meshFrame!.toJson(),
  };
  factory FaceMark.fromJson(Map<String, dynamic> j) => FaceMark(
    j['id'],
    j['room'],
    j['face'],
    decodePoints(j['points']),
    cut: j['cut'],
    meshFrame: j['meshFrame'] == null
        ? null
        : CraftPlane.fromJson(j['meshFrame']),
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
  final shape = item != RoomItem.triangle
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

/// Closed contours remove their interior. Open cuts follow the actual material
/// boundaries (including previous holes), removing the smaller detached piece.
/// Finite segment overlay never extends an unfinished stroke across the face.
Region? contourCut(
  List<Offset> raw,
  Region face,
  double spacing, {
  List<Region>? material,
}) {
  final points = <Offset>[];
  for (final p in raw) {
    if (points.isEmpty || !near(points.last, p)) points.add(p);
  }
  if (points.length < 2) return null;
  if (points.length >= 3 &&
      (points.first - points.last).distance < spacing * .55) {
    points.removeLast();
    final r = Region(simplifyRing(points));
    return r.valid && face.containsRegion(r) ? r : null;
  }
  if (!simplePath(points, closed: false)) return null;
  final candidates = <(Region, double)>[];
  for (final part in material ?? [face]) {
    bool onBoundary(Offset p) => part.rings.any(
      (ring) => edges(ring).any((edge) => onSegment(p, edge.$1, edge.$2)),
    );
    if (!onBoundary(points.first) || !onBoundary(points.last)) continue;
    final pieces = [
      for (final (outer, holes) in splitPaperByCuts(
        part.outer,
        [for (var i = 1; i < points.length; i++) (points[i - 1], points[i])],
        holes: part.holes,
        finiteSegments: true,
      ))
        Region(simplifyRing(outer), holes),
    ];
    if (pieces.length < 2 || pieces.any((r) => !r.valid)) continue;
    final area = pieces.fold(0.0, (sum, r) => sum + r.area);
    if ((area - part.area).abs() > geometryEpsilon * math.max(1, part.area)) {
      continue;
    }
    for (final piece in pieces) {
      // Saved cuts are simple contours. Existing empty holes remain empty;
      // don't enclose a different intact island while dropping a hole ring.
      final cut = Region(piece.outer);
      if (!face.containsRegion(cut) ||
          piece.area >= part.area - geometryEpsilon) {
        continue;
      }
      final removed = cut
          .clipTo(material ?? [face])
          .fold(0.0, (sum, r) => sum + r.area);
      if ((removed - piece.area).abs() <=
          geometryEpsilon * math.max(1, removed)) {
        candidates.add((cut, removed));
      }
    }
  }
  candidates.sort((a, b) => a.$2.compareTo(b.$2));
  return candidates.firstOrNull?.$1;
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
