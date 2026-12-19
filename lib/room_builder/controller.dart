import 'dart:convert';
import 'dart:async';
import '../gameplay/operation_event.dart';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../pipeline/model.dart';
import '../pipeline/engine.dart';
import 'friend_crafting.dart';
import '../pipeline/limits.dart';
export 'friend_crafting.dart';
import '../protoplane/room_geometry.dart';
import 'model.dart';
import 'graphs.dart';
import 'friends.dart';
import 'friend_navigation.dart';
import 'cut_effect.dart';
import 'doorways.dart';
import 'wall_visibility.dart' show PanShakeDetector;
export 'doorways.dart';
import 'activities.dart';
export 'graphs.dart';
export 'activities.dart';

part 'activities_controller.dart';
part 'move_controller.dart';
part 'friend_crafting_controller.dart';

class RoomBuilderController extends ChangeNotifier {
  RoomBuilderController({
    math.Random? random,
    double roomSide = defaultRoomSide,
  }) : _roomSide = roomSide,
       assert(roomSide > 0 && roomSide < double.infinity) {
    final rng = random ?? math.Random();
    preset = {for (final item in RoomItem.values) item: 5 + rng.nextInt(6)};
    stock = Map.of(preset);
    _discoverFriends();
  }
  final _operationEvents = StreamController<OperationEvent>.broadcast(
    sync: true,
  );
  Stream<OperationEvent> get operationEvents => _operationEvents.stream;
  final cutEffects = CutEffectSettings();
  final _cutEvents = StreamController<RoomCut>.broadcast(sync: true);
  Stream<RoomCut> get cutEvents => _cutEvents.stream;

  String _reject(OperationOpcode opcode, String reason) {
    _operationEvents.add(OperationEvent(opcode, reason: reason));
    return reason;
  }

  @override
  void dispose() {
    _operationEvents.close();
    _cutEvents.close();
    cutEffects.dispose();
    roomSnapTolerance.dispose();
    shakeTravelFraction.dispose();
    shakeDurationMs.dispose();
    fadeNearbyObjects.dispose();
    focusBackgroundOpacity.dispose();
    focusBackgroundSaturation.dispose();
    showRoomColors.dispose();
    showGraph.dispose();
    super.dispose();
  }

  double _roomSide;
  double get roomSide => _roomSide;
  late Map<RoomItem, int> preset, stock;
  final Map<String, RoomEntity> entities = {};
  final List<FaceMark> marks = [];
  final Map<String, PipelineDefinition> drafts = {};
  CraftLedger crafting = CraftLedger();
  bool productionBusy = false;
  void _craftingChanged() => notifyListeners();
  final List<Map<String, dynamic>> _undo = [], _redo = [];
  int level = 1, _serial = 0;
  final Map<String, RoomFriend> friends = {};
  int day = 1;
  DayPhase phase = DayPhase.morning;
  int get phaseNumber => (day - 1) * DayPhase.values.length + phase.index;

  void advancePhase() {
    if (productionBusy) return;
    _advanceActivities();
    notifyListeners();
  }

  final _friendNavigation = <String, (List<Object>, FriendNavigation)>{};
  int navigationBuilds = 0;
  String? friendRoom(RoomFriend friend) =>
      roomGraph.roomOfVolume[friend.homeVolume];

  FriendNavigation navigationFor(String roomId) {
    final room = roomGraph.rooms[roomId];
    if (room == null) return FriendNavigation([], []);
    final connected = doorwayGraph.connectedRooms(roomId);
    final volumes = {
      for (final id in connected) ...roomGraph.rooms[id]!.volumes,
    };
    final items = objectGraph.nodes.values
        .where(
          (n) =>
              n.rooms.any(connected.contains) &&
              !n.entity.item.isOpening &&
              n.bottom < .25,
        )
        .toList();
    final signature = <Object>[
      for (final id in volumes) entities[id]!,
      for (final item in items) item.entity,
      for (final entity in entities.values)
        if (entity.item.isOpening &&
            items.any((n) => n.entity.id == entity.support))
          entity,
      for (final mark in marks)
        if (mark.cut &&
            (volumes.contains(mark.room) ||
                items.any((n) => n.entity.id == mark.room)))
          mark,
    ];
    final old = _friendNavigation[roomId];
    if (old != null && listEquals(old.$1, signature)) return old.$2;
    final floors = [
      for (final id in volumes) ...?surface(id, 'floor')?.regions,
    ];
    final obstacles = <Region>[];
    for (final node in items) {
      if (node.entity.item == RoomItem.partition) {
        final e = node.entity;
        final bounds = e.object.region.bounds;
        final holes = [
          for (final (start, end) in doorwayGraph.spansFor(e.id))
            rectangle(end - start, 1, origin: Offset(start, 0)),
        ];
        for (final (start, end) in clearWallSpans(
          bounds.left,
          bounds.right,
          holes,
        )) {
          final a3 = e.frame.point(Offset(start, 0)),
              b3 = e.frame.point(Offset(end, 0));
          final a = Offset(a3.x, -a3.z), b = Offset(b3.x, -b3.z), v = b - a;
          final n = Offset(-v.dy, v.dx) / v.distance * .005;
          obstacles.add(Region([a + n, b + n, b - n, a - n]));
        }
      } else {
        obstacles.add(node.footprint);
      }
    }
    final passages = <(Offset, Offset)>[];
    for (final opening in doorwayGraph.openings) {
      if (entities[opening.wall.owner]!.item != RoomItem.partition ||
          !opening.rooms.any(connected.contains)) {
        continue;
      }
      final frame = opening.wall.frame;
      final center = frame.point(Offset((opening.start + opening.end) / 2, 0));
      final approach = frame.normal * (friendClearance + friendNavStep);
      final a = center + approach, b = center - approach;
      passages.add((Offset(a.x, -a.z), Offset(b.x, -b.z)));
    }
    final nav = FriendNavigation(floors, obstacles, passages: passages);
    _friendNavigation[roomId] = (signature, nav);
    navigationBuilds++;
    return nav;
  }

  bool friendSpaceFree(Offset p, String except) => friends.values.every(
    (f) =>
        f.id == except ||
        !f.collected ||
        f.homeVolume == null ||
        (f.position - p).distance >= friendClearance * 2,
  );

  String? assignFriend(String id, String roomId) {
    final friend = friends[id], room = roomGraph.rooms[roomId];
    if (friend == null || !friend.collected || room == null) {
      return _reject(
        OperationOpcode.assignmentRejected,
        'Choose a collected friend and room',
      );
    }
    final cell = navigationFor(roomId).nearest(
      friend.position,
      available: (p) =>
          room.volumes.any((v) => entities[v]!.object.region.contains(p)) &&
          friendSpaceFree(p, id),
    );
    if (cell == null) {
      return _reject(OperationOpcode.assignmentRejected, 'No free floor space');
    }
    _change(() {
      friend.position = FriendNavigation.at(cell);
      friend.homeVolume = room.volumes.firstWhere(
        (v) => entities[v]!.object.region.contains(friend.position),
        orElse: () => room.volumes.first,
      );
      // Housing remains separate from choosing an activity.
      friend.activity = null;
      _reconcileActivities();
    }, geometryChanged: false);
    return null;
  }

  void _discoverFriends() {
    for (var earned = 1; earned <= level; earned++) {
      final id = 'friend-$earned';
      if (friends.containsKey(id)) continue;
      var point = Offset(roomSide / 2, roomSide * math.sqrt(3) / 6);
      if (earned > 1 && volumes.isNotEmpty) {
        final candidates = [
          ..._candidates(RoomItem.square),
          ..._candidates(RoomItem.triangle),
        ].where((r) => !_overlapsRoom(r)).toList();
        candidates.sort(
          (a, b) => a.bounds.center.dx != b.bounds.center.dx
              ? a.bounds.center.dx.compareTo(b.bounds.center.dx)
              : a.bounds.center.dy.compareTo(b.bounds.center.dy),
        );
        final available = candidates
            .map(
              (r) =>
                  r.outer.reduce((a, b) => a + b) / r.outer.length.toDouble(),
            )
            .where(
              (p) =>
                  friends.values.every((f) => (f.discovery - p).distance > .3),
            )
            .toList();
        if (available.isEmpty) continue;
        point = available[(earned * 7) % available.length];
      }
      friends[id] = RoomFriend(
        id: id,
        kind: (earned - 1) % 3,
        level: earned,
        discovery: point,
      );
    }
  }

  void _reconcileFriends({RoomEntity? capture}) {
    _friendNavigation.removeWhere((id, _) => !roomGraph.rooms.containsKey(id));
    for (final friend in friends.values) {
      if (!friend.collected &&
          capture != null &&
          capture.object.region.contains(friend.position)) {
        friend.collected = true;
        friend.homeVolume = capture.id;
        _operationEvents.add(
          OperationEvent(OperationOpcode.friendCollected, entityId: friend.id),
        );
      }
      if (!friend.collected || friend.homeVolume == null) continue;
      // A split follows the component containing the actual occupant.
      final oldRoom = friendRoom(friend);
      final at = volumes
          .where((v) => v.object.region.contains(friend.position))
          .firstOrNull;
      if (at != null &&
          (oldRoom == null || roomGraph.roomOfVolume[at.id] != oldRoom)) {
        friend.homeVolume = at.id;
      }
      final roomId = friendRoom(friend);
      if (roomId == null) {
        friend.homeVolume = null;
        continue;
      }
      final nav = navigationFor(roomId);
      if (!nav.safe(friend.position) ||
          !friendSpaceFree(friend.position, friend.id)) {
        final cell = nav.nearest(
          friend.position,
          available: (p) => friendSpaceFree(p, friend.id),
        );
        if (cell == null) {
          friend.homeVolume = null;
          continue;
        }
        friend.position = FriendNavigation.at(cell);
      }
      final home = roomGraph.rooms[roomId]!.volumes
          .where((id) => entities[id]!.object.region.contains(friend.position))
          .firstOrNull;
      if (home != null) friend.homeVolume = home;
    }
    _discoverFriends();
    _reconcileActivities();
  }

  /// Maximum ground-plane distance from the reticle to a snapped room center.
  /// The default reaches 0.85 world units, independently of room size.
  static const roomSnapDistance = .85;

  /// Session-only tuning; changing this does not create history or save writes.
  final roomSnapTolerance = ValueNotifier<double>(roomSnapDistance);
  final shakeTravelFraction = ValueNotifier<double>(
    PanShakeDetector.defaultTravelFraction,
  );
  final shakeDurationMs = ValueNotifier<int>(
    PanShakeDetector.defaultDuration.inMilliseconds,
  );
  final fadeNearbyObjects = ValueNotifier<bool>(true);
  final focusBackgroundOpacity = ValueNotifier<double>(.15);
  final focusBackgroundSaturation = ValueNotifier<double>(1);
  final showRoomColors = ValueNotifier<bool>(true);
  final showGraph = ValueNotifier<bool>(true);
  VolumeGraph? _volumeGraph;
  RoomGraph? _roomGraph;
  ObjectGraph? _objectGraph;
  DoorwayGraph? _doorwayGraph;
  DoorwayGraph get doorwayGraph =>
      _doorwayGraph ??= DoorwayGraph(surfaces, roomGraph, entities);
  VolumeGraph get volumeGraph =>
      _volumeGraph ??= VolumeGraph.build(volumes, side: roomSide);
  RoomGraph get roomGraph => _roomGraph ??= RoomGraph.build(
    volumeGraph,
    entities.values.where((e) => e.item == RoomItem.partition),
  );
  ObjectGraph get objectGraph => _objectGraph ??= ObjectGraph.build(
    entities: entities,
    objects: [
      ...visibleItems,
      ...entities.values.where((e) => e.item == RoomItem.partition),
    ],
    volumes: volumeGraph,
    rooms: roomGraph,
  );

  void _invalidateGraphs() {
    _doorwayGraph = null;
    _volumeGraph = null;
    _roomGraph = null;
    _objectGraph = null;
  }

  // Geometry changes invalidate this cache; panning only ranks cached candidates.
  final Map<RoomItem, List<Region>> _roomCandidates = {};
  List<RoomSurface>? _surfaces, _partitionEdges;

  bool _overlapsRoom(Region region) => rooms.any(
    (room) =>
        region.bounds.overlaps(room.object.region.bounds) &&
        region.overlaps(room.object.region),
  );

  List<Region> _candidates(RoomItem item) => _roomCandidates.putIfAbsent(
    item,
    () {
      final existing = rooms;
      if (existing.isEmpty) {
        return [
          item == RoomItem.square
              ? rectangle(roomSide, roomSide)
              : Region([
                  Offset.zero,
                  Offset(roomSide, 0),
                  Offset(roomSide / 2, roomSide * math.sqrt(3) / 2),
                ]),
        ];
      }
      final all = [
        for (final room in existing)
          ...attachedFootprints(room.object.region, item),
      ];
      final available = all.where((region) => !_overlapsRoom(region)).toList();
      // Keep a candidate for validation even when no fitting attachment exists.
      // The view uses its invalid result for an X reticle without rendering it.
      return available.isEmpty ? all : available;
    },
  );

  RoomPlacement _roomPlacement(RoomItem item, Region region) {
    final id = 'object-$_serial', frame = groundFrame('frame-object-$_serial');
    String? issue;
    if (!region.valid ||
        (rooms.isNotEmpty &&
            !rooms.any((room) => sharesFace(room.object.region, region)))) {
      issue = 'Connect the room to an existing face';
    } else if (_overlapsRoom(region)) {
      issue = 'Rooms cannot overlap';
    } else if (stock[item]! == 0) {
      issue = 'No ${item.label.toLowerCase()} left';
    }
    return RoomPlacement(
      RoomEntity(
        item,
        CraftObject(
          id: id,
          planeId: frame.id,
          kind: CraftKind.room,
          region: region,
          depth: 1,
        ),
        frame,
      ),
      issue,
    );
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  List<RoomEntity> get volumes =>
      entities.values.where((e) => e.item.isRoom).toList();
  // Legacy API name: these are volume tiles; roomGraph.rooms are logical rooms.
  List<RoomEntity> get rooms => volumes;
  RoomEntity? get lastRoom => volumes.lastOrNull;
  Set<(String, String)> get adjacency => volumeGraph.connections;

  Rect get bounds => rooms.isEmpty
      ? Rect.fromLTWH(0, 0, roomSide, roomSide)
      : rooms
            .map((e) => e.object.region.bounds)
            .reduce((a, b) => a.expandToInclude(b));

  RoomSurface? baseSurface(String room, String key) {
    final e = entities[room];
    if (e == null) return null;
    if (e.item == RoomItem.partition) {
      return key == 'wall-0'
          ? RoomSurface(e.id, key, e.frame, [e.object.region])
          : null;
    }
    if (!e.item.isRoom) {
      if (key != 'top' || e.item.isOpening || e.item == RoomItem.column) {
        return null;
      }
      final f = e.frame;
      return RoomSurface(
        e.id,
        'top',
        CraftPlane(
          id: '${e.id}-top',
          origin: f.origin + f.normal * e.item.height,
          u: f.u,
          v: f.v,
          region: e.object.region,
          grids: [],
          owner: e.id,
        ),
        [e.object.region],
      );
    }
    final p = roomPanels(
      e.object,
      e.frame,
    ).where((p) => p.key == key).firstOrNull;
    return p == null ? null : RoomSurface(room, key, p.frame, [p.frame.region]);
  }

  Iterable<(CraftPlane, Region, String)> get _cuts => _cutsFor(null);

  Iterable<(CraftPlane, Region, String)> _cutsFor(String? owner) sync* {
    for (final mark in marks.where(
      (m) => m.cut && (owner == null || m.room == owner),
    )) {
      final s = baseSurface(mark.room, mark.face);
      if (s != null) yield (s.frame, Region(mark.points), mark.id);
    }
    for (final e in entities.values.where(
      (e) => e.item.isOpening && (owner == null || e.support == owner),
    )) {
      yield (e.frame, e.object.region, e.id);
    }
  }

  /// Mapping for overlap checks must retain regions crossing the target's
  /// boundary. Containment is a separate requirement for wall opening edits.
  Region? _mapCoplanar(CraftPlane source, Region region, CraftPlane target) {
    if (source.normal.cross(target.normal).length > geometryEpsilon ||
        (source.origin - target.origin).dot(target.normal).abs() > .021) {
      return null;
    }
    return mapRegion(region, (p) => target.local(source.point(p)));
  }

  Region? mappedCut(CraftPlane source, Region cut, CraftPlane target) {
    final mapped = _mapCoplanar(source, cut, target);
    return mapped != null && target.region.containsRegion(mapped)
        ? mapped
        : null;
  }

  List<Region> _placementSupport(RoomSurface support, Region footprint) {
    if (support.key != 'floor') return support.regions;
    return [
      for (final floor in surfaces.where((s) => s.key == 'floor'))
        for (final region in floor.regions)
          if (_mapCoplanar(floor.frame, region, support.frame)
              case final Region mapped)
            if (mapped.bounds.overlaps(footprint.bounds)) mapped,
    ];
  }

  /// Project intact wall material within the item's height onto its support
  /// plane. This includes the paper thickness and respects door/cut openings.
  Iterable<Region> _wallStrips(RoomSurface wall, RoomEntity item) sync* {
    if (!wall.wall ||
        wall.regions.isEmpty ||
        item.item.isWallStructure ||
        item.item.isOpening) {
      return;
    }
    final bounds = wall.frame.region.bounds;
    Region strip(double left, double right) => Region([
      for (final (x, depth) in [
        (left, 0.0),
        (right, 0.0),
        (right, roomThickness),
        (left, roomThickness),
      ])
        item.frame.local(wall.frame.point(Offset(x, 0), depth)),
    ]);
    if (!item.object.region.bounds
        .inflate(.07)
        .overlaps(strip(bounds.left, bounds.right).bounds)) {
      return;
    }
    final bottom = wall.frame.local(item.frame.origin).dy;
    final height = item.item == RoomItem.bed ? .3 : item.item.height;
    final band = rectangle(
      bounds.width,
      height,
      origin: Offset(bounds.left, bottom),
    );
    for (final region in wall.regions) {
      for (final part in region.clipTo([band])) {
        final b = part.bounds;
        yield strip(b.left, b.right);
      }
    }
  }

  bool _wallIntersectsItem(RoomSurface wall, RoomEntity item) =>
      _wallStrips(wall, item).any(item.object.region.overlaps);

  /// The saved support is an anchor. A floor item can also depend on other
  /// room floors under its footprint, derived from geometry after every edit.
  Set<String> supportingRooms(RoomEntity item) => {
    if (item.face == 'floor')
      for (final room in rooms)
        if (baseSurface(room.id, 'floor') case final RoomSurface floor)
          if (_mapCoplanar(item.frame, item.object.region, floor.frame)
              case final Region mapped)
            if (mapped.overlaps(floor.frame.region)) room.id,
  };

  /// Use the same full reversed-edge match as room adjacency. Panel indices
  /// follow the simplified footprint ring used by roomPanels.
  Set<String> sharedWalls(RoomEntity e) =>
      volumeGraph.sharedFaces[e.id] ?? const {};

  CraftObject renderedRoom(RoomEntity e) {
    final shared = sharedWalls(e);
    final partitions = {
      for (final part in entities.values)
        if (part.item == RoomItem.partition && part.support == e.id) part.face,
    };
    return e.object.copyWith(
      openings: [
        for (final p in roomPanels(e.object, e.frame))
          if (shared.contains(p.key) || partitions.contains(p.key))
            // Derived openings remove both wall skins from rendering and
            // picking, without destroying saved cuts or exterior-wall items.
            RoomOpening(p.key, p.frame.region, 'opening', id: 'shared-${p.key}')
          else
            for (final (source, cut, id) in _cuts)
              if (mappedCut(source, cut, p.frame) case final Region r)
                RoomOpening(p.key, r, 'opening', id: id),
      ],
    );
  }

  /// Keep wall attachments in the save/history, but don't leave floating
  /// door/window frames where neighboring rooms have opened up the wall.
  Iterable<RoomEntity> get visibleItems => entities.values.where(
    (e) =>
        !e.item.isWallStructure &&
        (!e.item.isOpening ||
            (surface(e.support!, e.face!)?.regions.isNotEmpty ?? false)),
  );
  List<RoomSurface> get surfaces => _surfaces ??= List.unmodifiable([
    for (final e in entities.values)
      if (e.item.isRoom)
        for (final p in roomPanels(renderedRoom(e), e.frame))
          RoomSurface(e.id, p.key, p.frame, p.regions)
      else if (e.item == RoomItem.partition)
        _partitionSurface(e)
      else if (baseSurface(e.id, 'top') case final RoomSurface s)
        s,
  ]);
  RoomSurface? surface(String owner, String key) =>
      surfaces.where((s) => s.owner == owner && s.key == key).firstOrNull;

  RoomSurface _partitionSurface(RoomEntity e) {
    var regions = [e.object.region];
    for (final (source, cut, _) in _cutsFor(e.id)) {
      final mapped = mappedCut(source, cut, e.frame);
      if (mapped != null) {
        regions = regions.expand((r) => r.subtract(mapped)).toList();
      }
    }
    return RoomSurface(e.id, 'wall-0', e.frame, regions);
  }

  RoomPlacement _partitionPlacement(RoomSurface edge) {
    String? issue;
    if (!sharedWalls(entities[edge.owner]!).contains(edge.key)) {
      issue = 'Choose an open edge between rooms';
    }
    if (entities.values.any(
      (e) =>
          e.item == RoomItem.partition &&
          mappedCut(e.frame, e.object.region, edge.frame) != null,
    )) {
      issue = 'This edge already has a partition';
    }
    if (issue == null &&
        entities.values.any((item) => _wallIntersectsItem(edge, item))) {
      issue = 'Remove the intersecting item first';
    }
    final id = 'object-$_serial';
    return RoomPlacement(
      RoomEntity(
        RoomItem.partition,
        CraftObject(
          id: id,
          planeId: edge.frame.id,
          kind: CraftKind.solidVolume,
          region: edge.frame.region,
          depth: .01,
        ),
        edge.frame,
        support: edge.owner,
        face: edge.key,
      ),
      stock[RoomItem.partition] == 0 ? 'No partition walls left' : issue,
    );
  }

  /// Rank full edges by ground distance, retaining invalid candidates for the
  /// footprint guide. Only shared edges without a partition can be committed.
  RoomPlacement _previewPartition(Offset point) {
    RoomSurface? nearest;
    var distance = roomSnapTolerance.value * roomSnapTolerance.value;
    final candidates = _partitionEdges ??= [
      for (final room in rooms)
        for (final key in sharedWalls(room)) baseSurface(room.id, key)!,
    ];
    final groundPoint = groundFrame('partition-picking').point(point);
    void rank(Iterable<RoomSurface> edges) {
      for (final edge in edges) {
        final local = edge.frame.local(groundPoint);
        final onEdge = edge.frame.point(
          Offset(local.dx.clamp(0.0, edge.frame.region.bounds.width), 0),
        );
        final next = (onEdge - groundPoint).length2;
        if (next < distance - geometryEpsilon) {
          distance = next;
          nearest = edge;
        }
      }
    }

    rank(candidates);
    // Retain the existing open-edge snap behavior. Exterior edges are only an
    // invalid guide when there is no shared edge in range.
    if (nearest == null) {
      rank([
        for (final room in rooms)
          for (final panel in roomPanels(room.object, room.frame))
            if (panel.key.startsWith('wall-')) baseSurface(room.id, panel.key)!,
      ]);
    }
    return nearest == null
        ? const RoomPlacement(null, 'Move closer to an open room edge')
        : _partitionPlacement(nearest!);
  }

  RoomPlacement previewAgainstWall(
    RoomItem item,
    RoomSurface wall,
    double along,
    Vector3 eye, {
    int quarterTurns = 0,
  }) {
    if (!wall.wall || item.isWallStructure || item.isOpening) {
      return const RoomPlacement(null, 'Choose a floor item');
    }
    final side = (eye - wall.frame.origin).dot(wall.frame.normal) >= 0
        ? 1.0
        : -1.0;
    final halfAlong =
        (quarterTurns.isOdd ? item.size.height : item.size.width) / 2;
    final halfDepth =
        (quarterTurns.isOdd ? item.size.width : item.size.height) / 2;
    final width = wall.frame.region.bounds.width;
    final x = width < 2 * (halfAlong + roomThickness)
        ? width / 2
        : along.clamp(
            halfAlong + roomThickness,
            width - halfAlong - roomThickness,
          );
    for (final direction in [side, -side]) {
      final center = wall.frame.point(
        Offset(x, 0),
        direction > 0 ? roomThickness + halfDepth : -halfDepth,
      );
      for (final floor in surfaces.where((s) => s.key == 'floor')) {
        final local = floor.frame.local(center);
        // Exterior walls only have floor on one side. On an internal wall,
        // retain the camera-facing side even if furniture makes it invalid.
        if (!floor.frame.region.contains(local)) continue;
        final u = floor.frame.local(center + wall.frame.u) - local;
        final angle = math.atan2(u.dy, u.dx) + (direction > 0 ? math.pi : 0);
        return preview(
          item,
          local,
          support: floor,
          quarterTurns: quarterTurns,
          alignment: angle,
          snap: false,
        );
      }
    }
    return const RoomPlacement(null, 'Choose a supporting floor');
  }

  Iterable<Offset> _contactOffsets(
    RoomEntity item, [
    Set<String> ignored = const {},
  ]) sync* {
    final obstacles = [
      for (final other in entities.values)
        if (!ignored.contains(other.id) &&
            other.support != null &&
            !other.item.isWallStructure &&
            !other.item.isOpening)
          if (_mapCoplanar(other.frame, other.object.region, item.frame)
              case final Region r)
            r,
      for (final wall in surfaces) ..._wallStrips(wall, item),
    ];
    final shifts = <Offset>[];
    for (final obstacle in obstacles) {
      if (!item.object.region.bounds.inflate(.065).overlaps(obstacle.bounds)) {
        continue;
      }
      for (final (a, b) in edges(item.object.region.outer)) {
        final tangent = (b - a) / (b - a).distance;
        final normal = Offset(-tangent.dy, tangent.dx);
        double dot(Offset p, Offset q) => p.dx * q.dx + p.dy * q.dy;
        for (final (c, d) in edges(obstacle.outer)) {
          if (cross(tangent, d - c).abs() > geometryEpsilon) {
            continue;
          }
          final low = math.min(dot(c - a, tangent), dot(d - a, tangent));
          final high = math.max(dot(c - a, tangent), dot(d - a, tangent));
          if (high <= geometryEpsilon ||
              low >= (b - a).distance - geometryEpsilon) {
            continue;
          }
          final gap = dot(c - a, normal);
          if (gap.abs() > geometryEpsilon && gap.abs() <= .065) {
            shifts.add(normal * gap);
          }
        }
      }
    }
    shifts.sort((a, b) => a.distanceSquared.compareTo(b.distanceSquared));
    yield* shifts;
  }

  RoomPlacement preview(
    RoomItem item,
    Offset point, {
    RoomSurface? support,
    int quarterTurns = 0,
    double alignment = 0,
    bool snap = true,
    Set<String> ignoredEntities = const {},
    bool consumeStock = true,
  }) {
    final id = 'object-$_serial';
    if (item == RoomItem.partition) return _previewPartition(point);
    if (item.isRoom) {
      final options = _candidates(item);
      // Preserve generation order for ties to avoid jitter along snap boundaries.
      var nearest = options.first;
      var distance = (nearest.bounds.center - point).distanceSquared;
      for (final candidate in options.skip(1)) {
        final next = (candidate.bounds.center - point).distanceSquared;
        if (next < distance - geometryEpsilon) {
          nearest = candidate;
          distance = next;
        }
      }
      if (rooms.isNotEmpty &&
          distance >
              roomSnapTolerance.value * roomSnapTolerance.value +
                  geometryEpsilon) {
        return const RoomPlacement(null, 'Move closer to a connecting face');
      }
      return _roomPlacement(item, nearest);
    }

    final host = support == null ? null : entities[support.owner];
    String? issue;
    if (host == null) {
      issue = 'Choose a supporting surface';
    } else if (item.isOpening
        ? !support!.wall
        : !(support!.key == 'floor' ||
              (item == RoomItem.pillow && support.key == 'top'))) {
      issue = 'Choose a compatible surface';
    }
    final turns = item.placementActions.contains(PlacementAction.rotate)
        ? quarterTurns % 4
        : 0;
    final size = item.size;
    final center = snap
        ? Offset((point.dx * 16).round() / 16, (point.dy * 16).round() / 16)
        : point;
    final origin = item == RoomItem.door
        ? Offset(center.dx - size.width / 2, 0)
        : center - Offset(size.width / 2, size.height / 2);
    final unrotated = rectangle(size.width, size.height, origin: origin);
    final r = turns == 0 && alignment == 0
        ? unrotated
        : mapRegion(
            unrotated,
            (p) => rotatePlacementPoint(
              p,
              unrotated.bounds.center,
              turns,
              alignment,
            ),
          );
    final f = support?.frame ?? groundFrame('unsupported-preview');
    final e = RoomEntity(
      item,
      CraftObject(
        id: id,
        planeId: f.id,
        kind: CraftKind.solidVolume,
        region: r,
        depth: item.height,
      ),
      f,
      support: host?.id,
      face: support?.key,
      quarterTurns: turns,
      alignment: alignment,
    );
    final intact = r
        .clipTo(support == null ? [] : _placementSupport(support, r))
        .fold(0.0, (n, r) => n + r.area);
    if (issue == null && intact < r.area - geometryEpsilon) {
      issue = 'The item needs intact support';
    }
    for (final other in entities.values.where(
      (e) =>
          e.support != null &&
          e.item != RoomItem.partition &&
          !ignoredEntities.contains(e.id),
    )) {
      final mapped = _mapCoplanar(other.frame, other.object.region, f);
      if (issue == null && mapped != null && r.overlaps(mapped)) {
        issue = 'Items cannot overlap';
      }
    }
    if (issue == null && surfaces.any((wall) => _wallIntersectsItem(wall, e))) {
      issue = 'The item intersects a wall';
    }
    if (consumeStock && stock[item]! == 0) {
      issue = 'No ${item.label.toLowerCase()} left';
    }
    if (snap &&
        support != null &&
        !item.isOpening &&
        (support.key == 'floor' ||
            (support.key == 'top' && item == RoomItem.pillow)) &&
        (stock[item]! > 0 || !consumeStock)) {
      for (final offset in _contactOffsets(e, ignoredEntities)) {
        final contact = preview(
          item,
          center + offset,
          support: support,
          quarterTurns: turns,
          alignment: alignment,
          snap: false,
          ignoredEntities: ignoredEntities,
          consumeStock: consumeStock,
        );
        if (contact.valid) return contact;
      }
    }
    return RoomPlacement(e, issue);
  }

  String? place(RoomPlacement proposal) {
    final e = proposal.entity;
    if (e == null) {
      return _reject(
        OperationOpcode.placementRejected,
        proposal.issue ?? 'Choose a location',
      );
    }
    // Revalidate this exact footprint, not whichever snap now happens to rank
    // first. Adding an unrelated room must not invalidate an earlier preview.
    final fresh = e.item.isRoom
        ? _roomPlacement(e.item, e.object.region)
        : e.item == RoomItem.partition
        ? (entities[e.support] == null
              ? const RoomPlacement(null, 'The supporting room was removed')
              : _partitionPlacement(baseSurface(e.support!, e.face!)!))
        : preview(
            e.item,
            e.object.region.bounds.center,
            support: e.support == null ? null : surface(e.support!, e.face!),
            quarterTurns: e.quarterTurns,
            alignment: e.alignment,
            snap: false,
          );
    if (!fresh.valid) {
      return _reject(
        OperationOpcode.placementRejected,
        fresh.issue ?? 'Choose a location',
      );
    }
    final nextRegion = fresh.entity!.object.region;
    if (!nextRegion.containsRegion(e.object.region) ||
        !e.object.region.containsRegion(nextRegion)) {
      return _reject(
        OperationOpcode.placementRejected,
        'The placement changed; choose a location again',
      );
    }
    _change(
      () {
        final placed = fresh.entity!;
        entities[placed.id] = placed;
        _serial++;
        stock[placed.item] = stock[placed.item]! - 1;
        final b = bounds, span = math.max(b.width, b.height) / roomSide;
        level = math.max(level, 1 + ((span - 1 - geometryEpsilon) / 2).ceil());
      },
      captureVolume: fresh.entity!.item.isRoom ? fresh.entity : null,
      volumesChanged: fresh.entity!.item.isRoom,
      partitionsChanged: fresh.entity!.item == RoomItem.partition,
    );
    if (fresh.entity!.item.isRoom) {
      _operationEvents.add(
        OperationEvent(
          OperationOpcode.volumeCreated,
          entityId: fresh.entity!.id,
        ),
      );
    }
    return null;
  }

  Set<String> dependents(String id) {
    final result = {id};
    var changed = true;
    while (changed) {
      changed = false;
      for (final e in entities.values) {
        if ((result.contains(e.support) ||
                supportingRooms(e).any(result.contains)) &&
            result.add(e.id)) {
          changed = true;
        }
      }
    }
    return result;
  }

  String? delete(String id) {
    if (!entities.containsKey(id)) return null;
    final removed = dependents(id),
        remaining = rooms
            .where((r) => !removed.contains(r.id))
            .map((r) => r.id)
            .toSet();
    if (remaining.isNotEmpty) {
      final reached = {remaining.first};
      var changed = true;
      while (changed) {
        changed = false;
        for (final (a, b) in adjacency) {
          if (!remaining.contains(a) || !remaining.contains(b)) continue;
          if (reached.contains(a) && reached.add(b)) changed = true;
          if (reached.contains(b) && reached.add(a)) changed = true;
        }
      }
      if (reached.length != remaining.length) {
        return _reject(
          OperationOpcode.deletionRejected,
          'Keep the remaining rooms connected',
        );
      }
    }
    _change(
      () {
        for (final key in removed) {
          final e = entities.remove(key)!;
          stock[e.item] = stock[e.item]! + 1;
        }
        marks.removeWhere((m) => removed.contains(m.room));
      },
      volumesChanged: removed.any((id) => entities[id]!.item.isRoom),
      partitionsChanged: removed.any(
        (id) => entities[id]!.item == RoomItem.partition,
      ),
    );
    return null;
  }

  String? draw(
    String room,
    String face,
    List<Offset> points, {
    required bool cut,
    double spacing = .125,
  }) {
    final opcode = cut
        ? OperationOpcode.cuttingRejected
        : OperationOpcode.drawingRejected;
    final s = surface(room, face);
    if (s == null || !entities[room]!.item.isWallStructure) {
      return _reject(opcode, 'Choose a room face');
    }
    if (points.length < 2) return _reject(opcode, 'Draw a longer stroke');
    final region = cut ? contourCut(points, s.frame.region, spacing) : null;
    if (cut && region == null) {
      return _reject(opcode, 'Close the cut or end it on the face boundary');
    }
    final removedRegions = cut ? region!.clipTo(s.regions) : <Region>[];
    if (cut) {
      final removed = removedRegions.fold(0.0, (n, r) => n + r.area);
      final intact = s.regions.fold(0.0, (n, r) => n + r.area);
      if (removed < geometryEpsilon || removed >= intact - geometryEpsilon) {
        return _reject(opcode, 'Keep part of the face intact');
      }
      for (final e in entities.values.where(
        (e) => e.support != null && e.item != RoomItem.partition,
      )) {
        final mapped = _mapCoplanar(s.frame, region!, e.frame);
        if (mapped != null && mapped.overlaps(e.object.region)) {
          return _reject(opcode, 'Remove the supported item first');
        }
      }
    } else if (List.generate(points.length - 1, (i) => i).any((i) {
      final a = points[i], b = points[i + 1];
      final supported = intactSegments(
        a,
        b,
        s.regions,
      ).fold(0.0, (n, e) => n + (e.$2 - e.$1).distance);
      return supported < (b - a).distance - geometryEpsilon;
    })) {
      return _reject(opcode, 'Draw on an intact face');
    }
    final mark = FaceMark(
      'mark-$_serial',
      room,
      face,
      List.of(cut ? region!.outer : points),
      cut: cut,
    );
    _change(() {
      _serial++;
      marks.add(mark);
    }, geometryChanged: cut);
    if (cut) _cutEvents.add(RoomCut(mark.id, s, removedRegions));
    return null;
  }

  void clear() => _change(
    () {
      entities.clear();
      marks.clear();
      crafting = CraftLedger();
      stock = Map.of(preset);
      level = 1;
      friends.clear();
      day = 1;
      phase = DayPhase.morning;
      _friendNavigation.clear();
    },
    volumesChanged: true,
    partitionsChanged: true,
  );
  void saveDraft(RoomItem item, PipelineDefinition draft) {
    drafts[item.name] = draft.clone();
    notifyListeners();
  }

  void _change(
    VoidCallback body, {
    bool volumesChanged = false,
    bool partitionsChanged = false,
    bool geometryChanged = true,
    RoomEntity? captureVolume,
  }) {
    if (productionBusy) return;
    _undo.add(_worldJson());
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    body();
    // Pencil strokes change ink only. Retain geometry identities and graph
    // caches so finishing a stroke does not re-upload every room on mobile.
    if (geometryChanged || volumesChanged || partitionsChanged) {
      _roomCandidates.clear();
      _surfaces = null;
      _partitionEdges = null;
      _objectGraph = null;
      _doorwayGraph = null;
    }
    if (volumesChanged) _volumeGraph = null;
    if (volumesChanged || partitionsChanged) _roomGraph = null;
    if (geometryChanged || volumesChanged || partitionsChanged) {
      _reconcileFriends(capture: captureVolume);
    }
    notifyListeners();
  }

  void history(bool redo) {
    if (productionBusy) return;
    final from = redo ? _redo : _undo, to = redo ? _undo : _redo;
    if (from.isEmpty) return;
    to.add(_worldJson());
    final oldLevel = level;
    _restoreWorld(from.removeLast());
    if (entities.isNotEmpty) level = math.max(level, oldLevel);
    _reconcileFriends();
    notifyListeners();
  }

  Map<String, dynamic> _worldJson() => {
    'crafting': crafting.toJson(),
    'entities': entities.values.map((e) => e.toJson()).toList(),
    'marks': marks.map((m) => m.toJson()).toList(),
    'stock': stock.map((k, v) => MapEntry(k.name, v)),
    'serial': _serial,
    'level': level,
    'friends': friends.values.map((f) => f.toJson()).toList(),
    'day': day,
    'phase': phase.name,
  };
  Map<String, dynamic> toJson() => {
    'version': 6,
    'roomSide': roomSide,
    ..._worldJson(),
    'preset': preset.map((k, v) => MapEntry(k.name, v)),
    'drafts': drafts.map((k, v) => MapEntry(k, v.toJson())),
  };
  void _restoreWorld(Map<String, dynamic> j) {
    crafting = CraftLedger.fromJson(j['crafting'] ?? j['workshop']);
    _roomCandidates.clear();
    _surfaces = null;
    _partitionEdges = null;
    _invalidateGraphs();
    entities.clear();
    for (final value in j['entities']) {
      final e = RoomEntity.fromJson(value);
      if (entities.containsKey(e.id) || !e.object.region.valid) {
        throw const FormatException('Invalid room entity');
      }
      entities[e.id] = e;
    }
    marks
      ..clear()
      ..addAll((j['marks'] as List).map((m) => FaceMark.fromJson(m)));
    stock = {
      for (final item in RoomItem.values)
        item:
            (j['stock'][item.name] ??
                    (item == RoomItem.partition ? preset[item] : null))
                as int,
    };
    _serial = j['serial'];
    level = j['level'];
    day = (j['day'] ?? 1) as int;
    final savedPhase = j['phase'] ?? 'morning';
    if (day < 1 || !DayPhase.values.any((p) => p.name == savedPhase)) {
      throw const FormatException('Invalid day phase');
    }
    phase = DayPhase.values.byName(savedPhase);
    friends.clear();
    for (final raw in (j['friends'] as List? ?? [])) {
      final f = RoomFriend.fromJson(Map<String, dynamic>.from(raw));
      if (friends.containsKey(f.id)) {
        throw const FormatException('Duplicate friend');
      }
      friends[f.id] = f;
    }
    _friendNavigation.clear();
  }

  /// Version 1 used one-unit rooms. Grow the connected footprint and its
  /// annotations, then re-anchor fixed-size items on their expanded supports.
  void _expandLegacyWorld() {
    final previous = Map<String, RoomEntity>.of(entities);
    for (final e in previous.values.where((e) => e.item.isRoom)) {
      entities[e.id] = RoomEntity(
        e.item,
        e.object.copyWith(
          region: mapRegion(e.object.region, (p) => p * roomSide),
        ),
        e.frame,
        support: e.support,
        face: e.face,
        quarterTurns: e.quarterTurns,
        alignment: e.alignment,
      );
    }
    final pending = previous.values.where((e) => !e.item.isRoom).toList();
    final done = rooms.map((e) => e.id).toSet();
    while (pending.isNotEmpty) {
      final ready = pending.where((e) => done.contains(e.support)).toList();
      if (ready.isEmpty) {
        throw const FormatException('Invalid room support graph');
      }
      for (final e in ready) {
        final parent = previous[e.support]!;
        final support = baseSurface(e.support!, e.face!);
        if (support == null) {
          throw const FormatException('Missing room support');
        }
        final center = e.object.region.bounds.center;
        final anchor = parent.item.isRoom
            ? Offset(
                center.dx * roomSide,
                e.face == 'floor' || e.face == 'roof'
                    ? center.dy * roomSide
                    : center.dy,
              )
            : center +
                  (entities[parent.id]!.object.region.bounds.center -
                      parent.object.region.bounds.center);
        final region = mapRegion(e.object.region, (p) => p + anchor - center);
        entities[e.id] = RoomEntity(
          e.item,
          e.object.copyWith(region: region, planeId: support.frame.id),
          support.frame,
          support: e.support,
          face: e.face,
          quarterTurns: e.quarterTurns,
          alignment: e.alignment,
        );
        done.add(e.id);
        pending.remove(e);
      }
    }
    for (var i = 0; i < marks.length; i++) {
      final m = marks[i];
      marks[i] = FaceMark(m.id, m.room, m.face, [
        for (final p in m.points)
          Offset(
            p.dx * roomSide,
            m.face == 'floor' || m.face == 'roof' ? p.dy * roomSide : p.dy,
          ),
      ], cut: m.cut);
    }
    _surfaces = null;
    _partitionEdges = null;
    _invalidateGraphs();
    _roomCandidates.clear();
  }

  factory RoomBuilderController.fromJson(
    Map<String, dynamic> j, {
    bool expandedDemoInventory = false,
  }) {
    if (![1, 2, 3, 4, 5, 6].contains(j['version'])) {
      throw const FormatException('Unsupported room world');
    }
    final side = j['version'] == 1
        ? defaultRoomSide
        : (j['roomSide'] as num).toDouble();
    if (!side.isFinite || side <= 0) {
      throw const FormatException('Invalid room size');
    }
    final c = RoomBuilderController(roomSide: side);
    c.preset = {
      for (final item in RoomItem.values)
        item:
            (j['preset'][item.name] ?? (item == RoomItem.partition ? 8 : null))
                as int,
    };
    c._restoreWorld(j);
    if (j['version'] == 1) c._expandLegacyWorld();
    for (final item in RoomItem.values) {
      final count = c.entities.values.where((e) => e.item == item).length;
      if (c.preset[item]! < 5 ||
          (!expandedDemoInventory && c.preset[item]! > 10) ||
          c.stock[item]! < 0 ||
          c.stock[item]! + count !=
              c.preset[item]! + (c.crafting.craftedStock[item.name] ?? 0)) {
        throw const FormatException('Invalid room inventory');
      }
    }
    if (c.level < 1 ||
        c.entities.values.any(
          (e) => e.support != null && !c.entities.containsKey(e.support),
        )) {
      throw const FormatException('Invalid room graph');
    }
    for (final door
        in c.entities.values.where((e) => e.item == RoomItem.door).toList()) {
      final wall = c.baseSurface(door.support!, door.face!);
      if (wall == null) throw const FormatException('Missing door support');
      final cut = mapRegion(
        door.object.region,
        (p) => wall.frame.local(door.frame.point(p)),
      );
      c.marks.add(
        FaceMark(
          'mark-${c._serial++}',
          wall.owner,
          wall.key,
          cut.outer,
          cut: true,
        ),
      );
      c.entities.remove(door.id);
      c.stock[RoomItem.door] = c.stock[RoomItem.door]! + 1;
    }
    c._surfaces = null;
    c._invalidateGraphs();
    (j['drafts'] as Map).forEach(
      (k, v) => c.drafts[k] = PipelineDefinition.fromJson(v),
    );
    c._discoverFriends();
    if ((j['version'] as int) < 3 && c.volumes.isNotEmpty) {
      final f = c.friends['friend-1']!;
      f.collected = true;
      f.homeVolume = c.volumes.first.id;
      f.position = c.volumes.first.object.region.bounds.center;
    }
    c._reconcileFriends();
    return c;
  }
  String encode() => jsonEncode(toJson());

  /// Adopt a separately decoded, validated save while retaining view listeners
  /// and session-only Dev Tools tuning. No mutable scene data is shared.
  void restoreSavedWorld(RoomBuilderController saved) {
    if (productionBusy) {
      throw StateError('Finish the current production step first.');
    }
    final snapshot = saved.toJson();
    _roomSide = saved.roomSide;
    preset = Map.of(saved.preset);
    _restoreWorld(snapshot);
    drafts
      ..clear()
      ..addAll(saved.drafts.map((key, value) => MapEntry(key, value.clone())));
    _undo.clear();
    _redo.clear();
    notifyListeners();
  }
}
