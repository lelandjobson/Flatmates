import 'dart:convert';
import 'dart:async';
import '../gameplay/operation_event.dart';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import '../pipeline/model.dart' show PipelineDefinition;
import '../protoplane/room_geometry.dart';
import 'model.dart';

class RoomBuilderController extends ChangeNotifier {
  RoomBuilderController({math.Random? random, this.roomSide = defaultRoomSide})
    : assert(roomSide > 0 && roomSide < double.infinity) {
    final rng = random ?? math.Random();
    preset = {for (final item in RoomItem.values) item: 5 + rng.nextInt(6)};
    stock = Map.of(preset);
  }
  final _operationEvents = StreamController<OperationEvent>.broadcast(
    sync: true,
  );
  Stream<OperationEvent> get operationEvents => _operationEvents.stream;

  String _reject(OperationOpcode opcode, String reason) {
    _operationEvents.add(OperationEvent(opcode, reason: reason));
    return reason;
  }

  @override
  void dispose() {
    _operationEvents.close();
    roomSnapTolerance.dispose();
    super.dispose();
  }

  final double roomSide;
  late Map<RoomItem, int> preset, stock;
  final Map<String, RoomEntity> entities = {};
  final List<FaceMark> marks = [];
  final Map<String, PipelineDefinition> drafts = {};
  final List<Map<String, dynamic>> _undo = [], _redo = [];
  int level = 1, _serial = 0;

  /// Maximum ground-plane distance from the reticle to a snapped room center.
  /// The default reaches 0.85 world units, independently of room size.
  static const roomSnapDistance = .85;

  /// Session-only tuning; changing this does not create history or save writes.
  final roomSnapTolerance = ValueNotifier<double>(roomSnapDistance);

  // Geometry changes invalidate this cache; panning only ranks cached candidates.
  final Map<RoomItem, List<Region>> _roomCandidates = {};
  List<RoomSurface>? _surfaces;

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
  List<RoomEntity> get rooms =>
      entities.values.where((e) => e.item.isRoom).toList();
  RoomEntity? get lastRoom => rooms.lastOrNull;
  Set<(String, String)> get adjacency {
    final result = <(String, String)>{}, list = rooms;
    for (var i = 0; i < list.length; i++) {
      for (var j = i + 1; j < list.length; j++) {
        if (sharesFace(list[i].object.region, list[j].object.region)) {
          result.add((list[i].id, list[j].id));
        }
      }
    }
    return result;
  }

  Rect get bounds => rooms.isEmpty
      ? Rect.fromLTWH(0, 0, roomSide, roomSide)
      : rooms
            .map((e) => e.object.region.bounds)
            .reduce((a, b) => a.expandToInclude(b));

  RoomSurface? baseSurface(String room, String key) {
    final e = entities[room];
    if (e == null) return null;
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

  Iterable<(CraftPlane, Region, String)> get _cuts sync* {
    for (final mark in marks.where((m) => m.cut)) {
      final s = baseSurface(mark.room, mark.face);
      if (s != null) yield (s.frame, Region(mark.points), mark.id);
    }
    for (final e in entities.values.where((e) => e.item.isOpening)) {
      yield (e.frame, e.object.region, e.id);
    }
  }

  Region? mappedCut(CraftPlane source, Region cut, CraftPlane target) {
    if (source.normal.cross(target.normal).length > geometryEpsilon) {
      return null;
    }
    // Opposing walls are separated by the renderer's paper thickness.
    if ((source.origin - target.origin).dot(target.normal).abs() > .021) {
      return null;
    }
    final r = mapRegion(cut, (p) => target.local(source.point(p)));
    return target.region.containsRegion(r) ? r : null;
  }

  /// Use the same full reversed-edge match as room adjacency. Panel indices
  /// follow the simplified footprint ring used by roomPanels.
  Set<String> sharedWalls(RoomEntity e) {
    final ring = simplifyRing(e.object.region.outer);
    final neighbors = rooms.where((other) => other.id != e.id).toList();
    return {
      for (var i = 0; i < ring.length; i++)
        if (neighbors.any(
          (other) => edges(other.object.region.outer).any(
            (edge) =>
                near(ring[i], edge.$2) &&
                near(ring[(i + 1) % ring.length], edge.$1),
          ),
        ))
          'wall-0-$i',
    };
  }

  CraftObject renderedRoom(RoomEntity e) {
    final shared = sharedWalls(e);
    return e.object.copyWith(
      openings: [
        for (final p in roomPanels(e.object, e.frame))
          if (shared.contains(p.key))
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
        !e.item.isRoom &&
        (!e.item.isOpening ||
            (surface(e.support!, e.face!)?.regions.isNotEmpty ?? false)),
  );
  List<RoomSurface> get surfaces => _surfaces ??= List.unmodifiable([
    for (final e in entities.values)
      if (e.item.isRoom)
        for (final p in roomPanels(renderedRoom(e), e.frame))
          RoomSurface(e.id, p.key, p.frame, p.regions)
      else if (baseSurface(e.id, 'top') case final RoomSurface s)
        s,
  ]);
  RoomSurface? surface(String owner, String key) =>
      surfaces.where((s) => s.owner == owner && s.key == key).firstOrNull;

  RoomPlacement preview(RoomItem item, Offset point, {RoomSurface? support}) {
    final id = 'object-$_serial';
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

    if (support == null) {
      return const RoomPlacement(null, 'Choose a supporting surface');
    }
    final host = entities[support.owner]!;
    if (item.isOpening
        ? !support.wall
        : !(support.key == 'floor' ||
              (item == RoomItem.pillow && support.key == 'top'))) {
      return const RoomPlacement(null, 'Choose a compatible surface');
    }
    final size = item.size;
    final center = Offset(
      (point.dx * 16).round() / 16,
      (point.dy * 16).round() / 16,
    );
    final origin = item == RoomItem.door
        ? Offset(center.dx - size.width / 2, 0)
        : center - Offset(size.width / 2, size.height / 2);
    final r = rectangle(size.width, size.height, origin: origin);
    final f = support.frame;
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
      support: host.id,
      face: support.key,
    );
    final intact = r.clipTo(support.regions).fold(0.0, (n, r) => n + r.area);
    String? issue;
    if (intact < r.area - geometryEpsilon) {
      issue = 'The item needs intact support';
    }
    for (final other in entities.values.where((e) => e.support != null)) {
      final mapped = mappedCut(other.frame, other.object.region, f);
      if (mapped != null && r.overlaps(mapped)) issue = 'Items cannot overlap';
    }
    if (stock[item]! == 0) issue = 'No ${item.label.toLowerCase()} left';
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
        : preview(
            e.item,
            e.object.region.bounds.center,
            support: e.support == null ? null : surface(e.support!, e.face!),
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
    _change(() {
      final placed = fresh.entity!;
      entities[placed.id] = placed;
      _serial++;
      stock[placed.item] = stock[placed.item]! - 1;
      final b = bounds, span = math.max(b.width, b.height) / roomSide;
      level = math.max(level, 1 + ((span - 1 - geometryEpsilon) / 2).ceil());
    });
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
        if (result.contains(e.support) && result.add(e.id)) changed = true;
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
    _change(() {
      for (final key in removed) {
        final e = entities.remove(key)!;
        stock[e.item] = stock[e.item]! + 1;
      }
      marks.removeWhere((m) => removed.contains(m.room));
    });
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
    if (s == null || !entities[room]!.item.isRoom) {
      return _reject(opcode, 'Choose a room face');
    }
    if (points.length < 2) return _reject(opcode, 'Draw a longer stroke');
    final region = cut ? contourCut(points, s.frame.region, spacing) : null;
    if (cut && region == null) {
      return _reject(opcode, 'Close the cut or end it on the face boundary');
    }
    if (cut) {
      final removed = region!.clipTo(s.regions).fold(0.0, (n, r) => n + r.area);
      final intact = s.regions.fold(0.0, (n, r) => n + r.area);
      if (removed < geometryEpsilon || removed >= intact - geometryEpsilon) {
        return _reject(opcode, 'Keep part of the face intact');
      }
      for (final e in entities.values.where((e) => e.support != null)) {
        final mapped = mappedCut(s.frame, region, e.frame);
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
    _change(
      () => marks.add(
        FaceMark(
          'mark-${_serial++}',
          room,
          face,
          List.of(cut ? region!.outer : points),
          cut: cut,
        ),
      ),
    );
    return null;
  }

  void clear() => _change(() {
    entities.clear();
    marks.clear();
    stock = Map.of(preset);
    level = 1;
  });
  void saveDraft(RoomItem item, PipelineDefinition draft) {
    drafts[item.name] = draft.clone();
    notifyListeners();
  }

  void _change(VoidCallback body) {
    _undo.add(_worldJson());
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    body();
    _roomCandidates.clear();
    _surfaces = null;
    notifyListeners();
  }

  void history(bool redo) {
    final from = redo ? _redo : _undo, to = redo ? _undo : _redo;
    if (from.isEmpty) return;
    to.add(_worldJson());
    final oldLevel = level;
    _restoreWorld(from.removeLast());
    if (entities.isNotEmpty) level = math.max(level, oldLevel);
    notifyListeners();
  }

  Map<String, dynamic> _worldJson() => {
    'entities': entities.values.map((e) => e.toJson()).toList(),
    'marks': marks.map((m) => m.toJson()).toList(),
    'stock': stock.map((k, v) => MapEntry(k.name, v)),
    'serial': _serial,
    'level': level,
  };
  Map<String, dynamic> toJson() => {
    'version': 2,
    'roomSide': roomSide,
    ..._worldJson(),
    'preset': preset.map((k, v) => MapEntry(k.name, v)),
    'drafts': drafts.map((k, v) => MapEntry(k, v.toJson())),
  };
  void _restoreWorld(Map<String, dynamic> j) {
    _roomCandidates.clear();
    _surfaces = null;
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
      for (final item in RoomItem.values) item: j['stock'][item.name] as int,
    };
    _serial = j['serial'];
    level = j['level'];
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
    _roomCandidates.clear();
  }

  factory RoomBuilderController.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1 && j['version'] != 2) {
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
      for (final item in RoomItem.values) item: j['preset'][item.name] as int,
    };
    c._restoreWorld(j);
    if (j['version'] == 1) c._expandLegacyWorld();
    for (final item in RoomItem.values) {
      final count = c.entities.values.where((e) => e.item == item).length;
      if (c.preset[item]! < 5 ||
          c.preset[item]! > 10 ||
          c.stock[item]! < 0 ||
          c.stock[item]! + count != c.preset[item]) {
        throw const FormatException('Invalid room inventory');
      }
    }
    if (c.level < 1 ||
        c.entities.values.any(
          (e) => e.support != null && !c.entities.containsKey(e.support),
        )) {
      throw const FormatException('Invalid room graph');
    }
    (j['drafts'] as Map).forEach(
      (k, v) => c.drafts[k] = PipelineDefinition.fromJson(v),
    );
    return c;
  }
  String encode() => jsonEncode(toJson());
}
