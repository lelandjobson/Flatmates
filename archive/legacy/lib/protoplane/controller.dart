import '../user/friend_names.dart';
import 'drawing_graph.dart';
import 'surface_policy.dart';
import 'architecture.dart';
import 'room_geometry.dart';
import 'housing.dart';
import 'construction.dart';
import 'parcels.dart';
import 'sticker_program.dart';
import 'completion.dart';
import '../gestures/stroke_reversal.dart';
import 'discovery.dart';
import 'pencil.dart';
import 'graphite_eraser.dart';
import 'dart:convert';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';

import '../crafting/paper_splitting.dart';
import 'geometry.dart';
import 'collision.dart';
import 'models.dart';
import 'harvest.dart';
import 'plane_navigation.dart';
import 'surface_fusion.dart';
import 'recipes.dart';
import 'bedroom_items.dart';
import 'bedrooms.dart';

part 'pencil_controller.dart';
part 'linear_placement.dart';
part 'landscape_drawing.dart';
part 'drawing_controller.dart';
part 'construction_controller.dart';
part 'surface_construction_controller.dart';
part 'housing_controller.dart';
part 'sticker_controller.dart';

class ProtoplaneController extends ChangeNotifier {
  bool openingComplete = false;
  bool _openingHistoryReleased = false;
  List<ArchitecturalWall>? _architecturalWalls;
  final Map<String, CraftGrid> _surfaceGrids = {};
  HousingState housing = HousingState();
  List<RoomReview>? _roomReviewsCache;
  List<CraftObject> _reviewObjects = const [];
  ConstructionTool? constructionTool;
  ConstructionPaper constructionPaper = ConstructionPaper.building;
  final List<ConstructionPaper> recentPapers = [];
  List<ConstructionPaper> get paperOrder => [
    ...recentPapers,
    ...ConstructionPaper.values.where((p) => !recentPapers.contains(p)),
  ];
  FocusToolCard focusCard = FocusToolCard.drawing;
  DrawingImplement drawingImplement = DrawingImplement.pencil;
  DrawingImplement lastDrawingImplement = DrawingImplement.pencil;
  final Map<String, DrawingGraph> drawingGraphs = {};
  final Map<String, ProgramAssembly> assemblies = {};
  int drawingRevision = 0;
  String? _drawingSurfaceKey;
  DrawingSurface? _drawingSurfaceCache;
  final Map<DrawingImplement, CraftGrid> _drawingGrids = {};
  bool impliedProtoplanes = false;
  int placementSide = 1;
  bool pencilPreviewUpdate = false;
  void _notifyPencil({bool previewOnly = false}) {
    pencilPreviewUpdate = previewOnly;
    try {
      notifyListeners();
    } finally {
      pencilPreviewUpdate = false;
    }
  }

  final Map<String, List<PencilStroke>> pencilMarks = {};
  final Set<PencilMotif> discoveredMotifs = {};
  final List<PencilMotif> motifNotices = [];
  int graphiteMilli = 0, markingRevision = 0, nextStrokeId = 1;
  final List<Offset> pencilPreview = [];
  PencilMotif? selectedMotif;
  int motifTurns = 0;
  Offset? motifTile;
  final Map<String, CraftGrid> _paperGrids = {};

  // Legacy authored fixtures can retain their explicit tile editing workflow.
  // The interactive view enables in-place drawing on initialization.
  bool inPlaceDrawing = false;
  void enableInPlaceDrawing() {
    if (inPlaceDrawing) return;
    inPlaceDrawing = true;
    tool = CraftTool.lightPencil;
  }

  ProtoplaneController() {
    landscape = PaperLandscape();
    paper = paperMaterials.first;
    balances.addEntries(paperMaterials.map((m) => MapEntry(m, m.starterUnits)));
    _ground();
    _resetDiscovery();
  }

  /// Geometry-validation sandbox. Construction changes its own maps and
  /// replaces immutable objects/planes; it never edits terrain or live state.
  /// Avoid round-tripping the entire terrain and rebuilding every tile lattice
  /// for each preview and again for its atomic commit.
  ProtoplaneController._constructionStage(ProtoplaneController source) {
    openingComplete = source.openingComplete;
    landscape = source.landscape;
    paper = source.paper;
    nextId = source.nextId;
    housing = HousingState.fromJson(source.housing.toJson());
    parcels = WorldParcels(
      size: source.parcels.size,
      purchased: source.parcels.purchased,
    );
    planes.addAll(source.planes);
    objects.addAll(source.objects);
    balances.addAll(source.balances);
    drawingGraphs.addAll(source.drawingGraphs);
    assemblies.addAll(source.assemblies);
    pencilMarks.addAll({
      for (final e in source.pencilMarks.entries) e.key: List.of(e.value),
    });
  }
  WorldParcels parcels = WorldParcels();
  bool buyParcel(ParcelId id) {
    if (housing.coins < parcels.price) {
      report('Not enough coins');
      return false;
    }
    final before = _snapshot();
    if (!parcels.buy(id, landscape.terrain)) return false;
    housing.coins -= parcels.price;
    for (final tile in landscape.terrain.tiles.values) {
      if (parcels.at(tile.origin + const Offset(.5, .5)) == id &&
          revealedAreas.add(tile.sheet.island)) {
        discoveryRevision++;
        onAreaRevealed?.call(AreaRevealed(tile.sheet.island, 'parcel'));
      }
    }
    _record(before, committed: true);
    notifyListeners();
    return true;
  }

  void setParcelSize(int size) {
    if (parcels.size == size) return;
    if (activePlaneId != null) leave();
    parcels = parcels.resized(size);
    _drawingSurfaceKey = null;
    onCommitted?.call(toJson());
    notifyListeners();
  }

  bool ownsTerrainTile(String id) {
    final tile = landscape.terrain.tiles[id];
    return tile == null || parcels.owns(tile.origin + const Offset(.5, .5));
  }

  Map<String, WorldArea> areas = {};
  final Set<String> revealedAreas = {};
  ValueChanged<AreaRevealed>? onAreaRevealed;
  int discoveryRevision = 0, _discoveryEpoch = 0;
  void _resetDiscovery() {
    areas = WorldArea.fromTerrain(landscape.terrain);
    revealedAreas
      ..clear()
      ..addAll(areas.containsKey('starter') ? ['starter'] : <String>[]);
    discoveryRevision++;
  }

  bool revealArea(String areaId, {String source = 'gameplay'}) {
    if (!areas.containsKey(areaId) || !revealedAreas.add(areaId)) return false;
    discoveryRevision++;
    onCommitted?.call(toJson());
    onAreaRevealed?.call(AreaRevealed(areaId, source));
    notifyListeners();
    return true;
  }

  void discoverAt(Offset mapPoint) {
    for (final area in areas.values) {
      if (area.contains(mapPoint)) revealArea(area.id, source: 'camera');
    }
  }

  void revealAllAreas() {
    for (final id in areas.keys) {
      revealArea(id, source: 'devtools');
    }
  }

  double discoveryDistance(Offset mapPoint) =>
      distanceToDiscovered(areas.values, revealedAreas, mapPoint);

  late final Map<String, CraftPlane> planes = _WorldMap(_invalidateNavigation);
  List<PaperMaterial> get materials => paperMaterials;
  List<PaperMaterial> get craftMaterials =>
      materials.where((m) => m.craftable).toList();

  /// Focus is an editing window; terrain operations resolve their own depth.
  List<CraftPlane> get terrainColumn {
    if (editId != null) return [];
    final terrain = landscape.terrain,
        tile = landscape.terrain.tiles[activePlaneId];
    if (tile == null) return [];
    return [
      for (final t in terrain.tiles.values)
        if (t.x == tile.x &&
            t.y == tile.y &&
            t.sheet.island == tile.sheet.island)
          planes[t.id]!,
    ]..sort((a, b) => b.origin.y.compareTo(a.origin.y));
  }

  bool sameTerrainFocus(String a, String b) {
    final first = landscape.terrain.tiles[a],
        second = landscape.terrain.tiles[b];
    return first != null &&
        second != null &&
        first.x == second.x &&
        first.y == second.y &&
        first.sheet.island == second.sheet.island;
  }

  CraftPlane? resolveTerrainRegion(Region outline) {
    if (!outline.valid) return null;
    for (final plane in terrainColumn) {
      if (landscape.preview(plane, outline) != null) return plane;
    }
    return null;
  }

  String? _operationKey;
  CraftPlane? _operationTarget;
  CraftPlane? get operationPlane {
    final column = terrainColumn;
    if (column.isEmpty || !closed) return activePlane;
    final key =
        '${identityHashCode(landscape)}/$activePlaneId/${identityHashCode(grid)}/${draft.path}/${column.map((p) => landscape.revision(p.id)).join(',')}';
    if (key != _operationKey) {
      _operationKey = key;
      _operationTarget = resolveTerrainRegion(
        Region(trace.sublist(0, trace.length - 1)),
      );
    }
    return _operationTarget;
  }

  CraftPlane? get eraserPlane => planes[_eraserPlane];
  CraftPlane? get graphitePlane => terrainColumn
      .where(
        (p) =>
            landscape.terrain.tiles[p.id]!.sheet.material ==
            PaperMaterial.graphite,
      )
      .firstOrNull;

  bool get graphiteSelected =>
      editId == null &&
      landscape.terrain.tiles[activePlaneId]?.sheet.material ==
          PaperMaterial.graphite;
  GraphiteBrush? _eraserBrush;
  String? _eraserPlane;
  bool get erasing => _eraserPlane != null;

  bool beginErasing() {
    final target = graphitePlane;
    if (tool != CraftTool.eraser || (target == null && !paperSurface)) {
      return false;
    }
    beginGesture();
    _eraserPlane = (target ?? activePlane!).id;
    _eraserBrush = null;
    if (target != null) {
      final terrain = landscape.terrain;
      _eraserBrush = GraphiteBrush(
        terrain.remainingInTile(target.id),
        terrain.exposed(target.id),
        [
          for (final o in objects.values.where((o) => o.planeId == target.id))
            ...occupancy(o),
        ],
      );
    }
    return true;
  }

  /// A single eraser stroke clears drawn marks and exposed graphite together.
  /// UI callers can supply separately projected mark samples for sloped views.
  List<Region> eraseStroke(
    List<(Offset, Offset)> segments, {
    List<(Offset, Offset)>? markSegments,
  }) {
    if (!erasing || tool != CraftTool.eraser) return [];
    final revision = markingRevision;
    if (paperSurface) {
      final source = eraserPlane!, target = activePlane!;
      final marks =
          markSegments ??
          segments
              .map(
                (s) => (
                  target.local(source.point(s.$1)),
                  target.local(source.point(s.$2)),
                ),
              )
              .toList();
      for (final (a, b) in marks) {
        eraseMarks(a, b, notify: false);
      }
    }
    final pieces = eraseGraphite(segments);
    if (markingRevision != revision && pieces.isEmpty) _notifyPencil();
    return pieces;
  }

  /// One frame's swept samples. The gesture snapshot/history is taken only once.
  List<Region> eraseGraphite(List<(Offset, Offset)> segments) {
    final id = _eraserPlane, brush = _eraserBrush;
    if (id == null ||
        brush == null ||
        !sameTerrainFocus(activePlaneId ?? '', id) ||
        tool != CraftTool.eraser) {
      return [];
    }
    final tile = landscape.terrain.tiles[id]!;
    final mask = tile.sheet.erased[tile.maskKey];
    final cells = <int>{};
    for (final (a, b) in segments) {
      for (final i in brush.touched(a, b)) {
        if (mask?.removed(i) != true) cells.add(i);
      }
    }
    if (cells.isEmpty) return [];
    final area = cells.fold<double>(0, (a, i) => a + brush.areas[i]);
    final credit = landscape.eraseGraphite(id, cells.toList(), area);
    balances[PaperMaterial.graphite] =
        balances[PaperMaterial.graphite]! + credit;
    lastHarvest = {
      PaperMaterial.graphite:
          (lastHarvest?[PaperMaterial.graphite] ?? 0) + credit,
    };
    harvestPending = true;
    _invalidateNavigation();
    notifyListeners();
    return [for (final i in cells) ...brush.regions(i)];
  }

  void finishErasing() {
    final id = _eraserPlane;
    if (id == null) return;
    _eraserPlane = null;
    _eraserBrush = null;
    // Keep the tile focus and tool stable when its material is depleted.
    finishGesture();
  }

  bool get terrainScissors =>
      tool == CraftTool.scissors &&
      editId == null &&
      landscape.terrain.tiles.containsKey(activePlaneId);
  List<Region> surfaceRegions(CraftPlane plane) =>
      landscape.terrain.tiles.containsKey(plane.id) == true
      ? landscape.terrain.exposed(plane.id)
      : [plane.region];
  late PaperLandscape landscape;
  Map<PaperColor, int>? lastHarvest;
  bool harvestPending = false;
  int presentationEpoch = 0;
  String? _harvestPreviewKey;
  HarvestResult? _harvestPreview;
  HarvestResult? get harvestPreview {
    final plane = operationPlane;
    if (plane == null ||
        tool != CraftTool.scissors ||
        !plane.id.startsWith('ground-') ||
        ((tool != CraftTool.scissors ||
            landscape.terrain.tiles[plane.id]?.sheet.material ==
                PaperMaterial.graphite)) ||
        editId != null ||
        !closed) {
      return null;
    }
    final key =
        '${identityHashCode(landscape)}/${plane.id}/${landscape.revision(plane.id)}/${draft.path.join(',')}';
    if (_harvestPreviewKey == key) return _harvestPreview;
    _harvestPreviewKey = key;
    final outline = Region(trace.sublist(0, trace.length - 1));
    _harvestPreview = outline.valid && plane.region.containsRegion(outline)
        ? landscape.preview(plane, outline)
        : null;
    return _harvestPreview;
  }

  bool _harvest(HarvestResult result) {
    if (_harvestBlocked(result)) {
      report('Cutout overlaps placed paper');
      return false;
    }
    final before = _gestureBefore ?? _snapshot();
    final completedDraftKey = draftKey;
    final credits = landscape.collect(result);
    _refreshPaperGrids();
    for (final entry in credits.entries) {
      balances[entry.key] = balances[entry.key]! + entry.value;
    }
    drafts.remove(completedDraftKey);
    _invalidateNavigation();
    lastHarvest = credits;
    if (_gestureBefore != null) {
      harvestPending = true;
    } else {
      _record(before, committed: true);
    }
    notifyListeners();
    return true;
  }

  late final Map<String, CraftObject> objects = _WorldMap(
    _invalidateNavigation,
  );
  PlaneNavigationGraph? _navigationGraph;
  PlaneNavigationGraph get navigationGraph =>
      _navigationGraph ??= PlaneNavigationGraph(
        planes,
        objects,
        surfaceRegions: (surfaceRegions),
        terrain: landscape.terrain,
        aliases: surfaceFusion.canonical,
        excluded: {
          for (final p in planes.values)
            if (!planeAvailable(p)) p.id,
        },
      );

  void _invalidateNavigation() {
    _navigationGraph = null;
    _roomReviewsCache = null;
    _architecturalWalls = null;
    _surfaceGrids.clear();
  }

  final surfaceFusion = CraftSurfaceFusion();
  final Map<String, CraftDraft> drafts = {};
  List<Bedroom> bedrooms = [];
  Bedroom? get activeBedroom {
    final floorId = supportingFloor(
      editId ?? activePlane?.owner,
      objects,
      planes,
    );
    return bedrooms.where((b) => b.floorId == floorId).firstOrNull;
  }

  final Map<PaperMaterial, int> balances = {};
  final List<String> _undo = [], _redo = [];
  int nextId = 1;
  String? activePlaneId, editId, error;
  int gridIndex = 0;
  late PaperMaterial paper;
  CraftTool tool = CraftTool.scissors;
  String? _gestureBefore;
  void Function(Map<String, dynamic>)? onCommitted;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  CraftPlane? get activePlane => planes[activePlaneId];
  CraftGrid? get grid => _drawingGrid == null
      ? null
      : (inPlaceDrawing ? orthogonalGrid(_drawingGrid!) : _drawingGrid!);
  CraftGrid? get _drawingGrid => sharedLandscapeFocus
      ? orthogonalDrawingGrid
      : paperSurface
      ? paperGrid
      : activePlane == null
      ? null
      : activePlane!.grids[gridIndex.clamp(0, activePlane!.grids.length - 1)];
  String get draftKey =>
      '${activePlaneId ?? ''}/${grid?.id ?? ''}/${editId ?? ''}';
  CraftDraft get draft =>
      drafts[draftKey] ?? CraftDraft(depth: objects[editId]?.depth ?? 0);
  List<Offset> get trace => grid?.trace(draft.path) ?? [];
  bool get closed =>
      draft.path.length >= 4 && draft.path.first == draft.path.last;
  bool isPlane(String id) => objects.values.any((o) => o.planeId == id);

  int? protoplaneCells;
  GridConnections? protoplaneConnections;
  void setProtoplaneConnections(GridConnections value) {
    if (protoplaneConnections == value) return;
    if (_gestureBefore != null) cancelGesture();
    protoplaneConnections = value;
    _applyProtoplaneConnections();
    _discardInvalidDrafts();
    presentationEpoch++;
    notifyListeners();
  }

  void _discardInvalidDrafts() {
    drafts.removeWhere((key, draft) {
      final parts = key.split('/');
      if (parts.length < 2) return true;
      final plane = planes[parts[0]];
      final grid =
          parts[0] == activePlaneId &&
              paperSurface &&
              parts[1].endsWith('-paper')
          ? paperGrid
          : plane?.grids.where((g) => g.id == parts[1]).firstOrNull;
      if (grid == null ||
          draft.path.any((n) => n < 0 || n >= grid.nodes.length)) {
        return true;
      }
      for (var i = 1; i < draft.path.length; i++) {
        if (grid.connection(draft.path[i - 1], draft.path[i]) == null) {
          return true;
        }
      }
      return false;
    });
  }

  void _applyProtoplaneConnections() {
    final style = protoplaneConnections;
    if (style == null) return;
    for (final plane in planes.values.toList()) {
      if (!plane.id.startsWith('ground-') &&
          !plane.wallCandidate &&
          !plane.id.startsWith('upper-')) {
        continue;
      }
      planes[plane.id] = plane.withGrids([
        for (final grid in plane.grids)
          lattice(
            grid.id,
            plane.region,
            existingNodes: grid.nodes,
            recipes: grid.recipes,
            name: grid.name,
            connections: style,
          ),
      ]);
    }
  }

  void setProtoplaneCells(int cells) {
    if (cells < 1 || cells > 5) throw RangeError.range(cells, 1, 5);
    if (protoplaneCells == cells) return;
    if (_gestureBefore != null) cancelGesture();
    protoplaneCells = cells;
    _resizeProtoplaneGrids();
    // Draft node IDs refer to the old lattice, so discard them on resolution changes.
    drafts.clear();
    _undo.clear();
    _redo.clear();
    notifyListeners();
  }

  void _resizeProtoplaneGrids() {
    final cells = protoplaneCells;
    if (cells == null) {
      _applyProtoplaneConnections();
      return;
    }
    for (final p in planes.values.toList()) {
      if (p.id.startsWith('ground-') ||
          p.wallCandidate ||
          p.id.startsWith('upper-')) {
        planes[p.id] = p.withGrids(
          p.grids
              .map(
                (g) => lattice(
                  g.id,
                  p.region,
                  count: cells + 1,
                  connections:
                      protoplaneConnections ??
                      g.connectionStyle ??
                      GridConnections.orthogonal,
                  recipes: g.recipes,
                  name: g.name,
                ),
              )
              .toList(),
        );
      }
    }
  }

  void _ground() {
    for (final tile in landscape.terrain.tiles.values) {
      planes[tile.id] = tile.plane(
        count: protoplaneCells == null ? 2 : protoplaneCells! + 1,
      );
    }
    _applyProtoplaneConnections();
  }

  void clearWorld() {
    cancelPencil();
    if (erasing) cancelGesture();
    presentationEpoch++;
    final before = _snapshot();
    _gestureBefore = null;
    surfaceFusion.retired.clear();
    surfaceFusion.canonical.clear();
    surfaceFusion.members.clear();
    pencilMarks.clear();
    discoveredMotifs.clear();
    motifNotices.clear();
    graphiteMilli = 0;
    selectedMotif = null;
    _marksChanged();
    objects.clear();
    landscape = PaperLandscape();
    harvestPending = false;
    lastHarvest = null;
    drawingGraphs.clear();
    assemblies.clear();
    _drawingSurfaceKey = null;
    drawingRevision++;
    planes.clear();
    drafts.clear();
    bedrooms = [];
    housing = HousingState();
    openingComplete = false;
    _openingHistoryReleased = false;
    for (final color in materials) {
      balances[color] = color.starterUnits;
    }
    nextId = 1;
    activePlaneId = editId = error = null;
    gridIndex = 0;
    _ground();
    _discoveryEpoch++;
    parcels = WorldParcels(size: parcels.size);
    _resetDiscovery();
    _record(before, committed: true);
    notifyListeners();
  }

  void enter(String planeId, {String? editObject}) {
    cancelPencil();
    if (erasing) cancelGesture();
    if (inPlaceDrawing && !ownsTerrainTile(planeId)) return;
    if (!planes.containsKey(planeId) ||
        (editObject == null && !planeAvailable(planes[planeId]!))) {
      return;
    }
    lastHarvest = null;
    activePlaneId = planeId;
    if (editObject == null &&
        [
          CraftTool.lightPencil,
          CraftTool.place,
          CraftTool.volume,
        ].contains(tool)) {
      _enterLandscapeDrawing(planeId);
    }
    editId = editObject;
    if (editObject != null) tool = CraftTool.scissors;
    if (editObject == null &&
        planeId.startsWith('surface-') &&
        objects[activePlane!.owner]?.linear != null &&
        tool == CraftTool.scissors) {
      editId = activePlane!.owner;
    }
    if (!paperSurface && tool == CraftTool.pencil) tool = CraftTool.scissors;
    if (graphiteSelected && tool == CraftTool.scissors) tool = CraftTool.eraser;
    if (!graphiteSelected && tool == CraftTool.eraser) {
      tool = CraftTool.scissors;
    }
    gridIndex = 0;
    error = null;
    notifyListeners();
  }

  void leave() {
    cancelPencil();
    if (erasing) cancelGesture();
    activePlaneId = null;
    editId = null;
    error = null;
    notifyListeners();
  }

  void selectGrid(int index) {
    gridIndex = index.clamp(0, activePlane!.grids.length - 1);
    error = null;
    notifyListeners();
  }

  void selectPaper(PaperMaterial color) {
    if (!materials.contains(color) || !color.craftable) return;
    paper = color;
    notifyListeners();
  }

  void selectTool(CraftTool value) {
    cancelPencil();
    if (_gestureBefore != null) cancelGesture();
    tool = value;
    final active = activePlane;
    if (editId == null && active != null) {
      if ([
        CraftTool.lightPencil,
        CraftTool.place,
        CraftTool.volume,
      ].contains(value)) {
        _enterLandscapeDrawing(active.id);
      } else if (sharedLandscapeFocus) {
        activePlaneId = active.supports.first;
      }
    }
    if (activePlaneId?.startsWith('surface-') == true &&
        objects[activePlane?.owner]?.linear != null) {
      editId = value == CraftTool.scissors || value == CraftTool.volume
          ? activePlane!.owner
          : null;
    }
    notifyListeners();
  }

  void report(String message) {
    error = message;
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  void beginGesture() {
    lastHarvest = null;
    _gestureBefore = _snapshot();
    error = null;
  }

  void finishGesture({bool resetDrawing = false}) {
    if (resetDrawing) {
      drafts.remove(draftKey);
      error = null;
    }
    final before = _gestureBefore;
    _gestureBefore = null;
    if (before != null && before != _snapshot()) {
      _record(before, committed: harvestPending);
    }
    harvestPending = false;
    notifyListeners();
  }

  void cancelGesture() {
    cancelPencil();
    _eraserBrush = null;
    _eraserPlane = null;
    harvestPending = false;
    final before = _gestureBefore;
    _gestureBefore = null;
    if (before != null) _restore(before);
    notifyListeners();
  }

  void cancelDrawingStroke() {
    cancelGesture();
    drafts.remove(draftKey);
    notifyListeners();
  }

  bool appendNode(int node) {
    final g = grid;
    if (g == null || node < 0 || node >= g.nodes.length) return false;
    final reverse = reversedTail(
      draft.path.map((n) => g.nodes[n]).toList(),
      g.nodes[node],
    );
    if (reverse != null) {
      drafts[draftKey] = draft.copyWith(
        path: draft.path.take(reverse + 1).toList(),
      );
      error = null;
      notifyListeners();
      return true;
    }
    if (closed) return false;
    final path = List<int>.of(draft.path);
    if (path.isNotEmpty && path.last == node) return false;
    if (path.isNotEmpty && g.connection(path.last, node) == null) {
      final route = g.collinearRoute(path.last, node);
      if (route == null) return false;
      // Validate the whole expansion before exposing any partial mutation.
      final expanded = [...path, ...route];
      for (var i = path.length; i < expanded.length; i++) {
        if (expanded.take(i).contains(expanded[i]) &&
            !(i == expanded.length - 1 &&
                expanded[i] == expanded.first &&
                i >= 3)) {
          return false;
        }
      }
      final trace = g.trace(expanded);
      final loop = expanded.first == expanded.last;
      if (!simplePath(
        loop ? trace.sublist(0, trace.length - 1) : trace,
        closed: loop,
      )) {
        return false;
      }
      drafts[draftKey] = CraftDraft(path: expanded, depth: draft.depth);
      error = null;
      notifyListeners();
      return true;
    }
    if (path.contains(node) && !(node == path.first && path.length >= 3)) {
      error = 'Lines cannot cross themselves';
      notifyListeners();
      return false;
    }
    path.add(node);
    if (path.length > 1) {
      final p = g.trace(path);
      final loop = path.first == path.last;
      if (!simplePath(loop ? p.sublist(0, p.length - 1) : p, closed: loop)) {
        error = 'Lines cannot cross themselves';
        notifyListeners();
        return false;
      }
    }
    drafts[draftKey] = CraftDraft(path: path, depth: draft.depth);
    error = null;
    notifyListeners();
    return true;
  }

  void removeDraftEdge(int index) {
    if (index < 0 || index >= draft.path.length - 1) return;
    _change(() {
      drafts[draftKey] = CraftDraft(path: draft.path.take(index + 1).toList());
    });
  }

  /// Step back without creating a nested transaction during an active drag.
  bool removeLastDraftNode({bool continuous = false}) {
    if (activePlane == null || draft.path.isEmpty) return false;
    void remove() {
      drafts[draftKey] = CraftDraft(
        path: draft.path.take(draft.path.length - 1).toList(),
        depth: draft.depth,
      );
      error = null;
    }

    if (continuous) {
      remove();
      notifyListeners();
    } else {
      _change(remove);
    }
    return true;
  }

  bool rewindDraftTo(int node, {bool continuous = false}) {
    final path = draft.path;
    final index = path.indexOf(node);
    // The starting node is always reserved for loop closure.
    if (activePlane == null || index <= 0 || index >= path.length - 1) {
      return false;
    }
    void rewind() {
      drafts[draftKey] = CraftDraft(
        path: path.take(index + 1).toList(),
        depth: draft.depth,
      );
      error = null;
    }

    if (continuous) {
      rewind();
      notifyListeners();
    } else {
      _change(rewind);
    }
    return true;
  }

  void clearDraft() => _change(() {
    drafts.remove(draftKey);
  });
  List<CraftKind> get matches {
    if (activePlane == null || grid == null || editId != null) return [];
    if (linearPlacement) {
      return [
        supportKind(linearSource!) == CraftKind.wall
            ? CraftKind.floor
            : CraftKind.wall,
      ];
    }
    final target = operationPlane;
    final drawingGrid = grid!;
    final effectiveGrid =
        landscapePaperPlanes.isNotEmpty &&
            target != null &&
            !isLandscapePaper(target.id)
        ? CraftGrid(
            id: drawingGrid.id,
            name: drawingGrid.name,
            nodes: drawingGrid.nodes,
            edges: drawingGrid.edges,
            recipes: target.grids.expand((g) => g.recipes).toSet().toList(),
          )
        : drawingGrid;
    return recognize(activePlane!, effectiveGrid, draft.path);
  }

  CraftKind? get chosen {
    final found = matches;
    return found.contains(draft.choice) ? draft.choice : found.firstOrNull;
  }

  void choose(CraftKind kind) {
    if (!matches.contains(kind)) return;
    _change(() {
      drafts[draftKey] = draft.copyWith(
        choice: kind,
        depth: recipes[kind]!.defaultDepth,
      );
    });
  }

  double get previewDepth {
    if (editId != null) {
      return drafts.containsKey(draftKey)
          ? draft.depth
          : objects[editId]?.depth ?? 0;
    }
    final kind = chosen;
    if (kind == null) return draft.depth;
    return draft.choice == null && draft.depth == 0
        ? recipes[kind]!.defaultDepth
        : draft.depth;
  }

  void setDepth(double depth, {bool continuous = false}) {
    void change() {
      drafts[draftKey] = draft.copyWith(
        depth: depth.clamp(0, 1),
        choice: chosen,
      );
    }

    if (continuous) {
      change();
      notifyListeners();
    } else {
      _change(change);
    }
  }

  String? _placementKey;
  List<CraftObject> _placementParts = [];
  List<CraftObject> get previewObjects {
    if (linearPlacement) return linearPreviewObjects;
    final raw = _unclippedPreviewObject;
    if (raw == null) return [];
    if (editId != null ||
        terrainColumn.isEmpty ||
        (raw.kind != CraftKind.floor && raw.kind != CraftKind.rug)) {
      return [raw];
    }
    final target = operationPlane;
    if (target == null) return [];
    final key = '$_operationKey/${raw.kind}/${raw.depth}/${raw.material.id}';
    if (key != _placementKey) {
      _placementKey = key;
      _placementParts = [
        for (final r in raw.region.clipTo(surfaceRegions(target)))
          raw.copyWith(region: r),
      ];
    }
    return _placementParts;
  }

  CraftObject? get previewObject => previewObjects.firstOrNull;

  CraftObject? get _unclippedPreviewObject {
    if (harvestPreview != null ||
        (tool == CraftTool.scissors && editId == null) ||
        tool == CraftTool.eraser) {
      return null;
    }
    if (editId != null) return objects[editId]?.copyWith(depth: previewDepth);
    final kind = chosen;
    if (kind == null || trace.length < 2) return null;
    Region region;
    final path = trace;
    if (kind == CraftKind.screen) {
      // Narrow occupancy strip; sheet area is length × height, not this strip.
      final quads = <Region>[];
      for (var i = 1; i < path.length; i++) {
        final d = path[i] - path[i - 1];
        final n = Offset(-d.dy, d.dx) / d.distance * .004;
        quads.add(
          Region([path[i - 1] + n, path[i] + n, path[i] - n, path[i - 1] - n]),
        );
      }
      // A screen may bend; occupancy validation checks every strip separately.
      region = quads.first;
    } else {
      region = Region(trace.sublist(0, trace.length - 1));
      if (kind == CraftKind.planter || kind == CraftKind.window) {
        region = hollowRegion(region);
      }
    }
    return CraftObject(
      id: 'preview',
      planeId: (operationPlane ?? activePlane!).id,
      kind: kind,
      region: region,
      color: paper,
      depth: previewDepth,
      path: kind == CraftKind.screen ? path : [],
    );
  }

  int get quote {
    if (editingMembers.length > 1 && cutObjects != null) return 0;
    final p = previewObject;
    if (p == null) return 0;
    final old = objects[editId];
    if (old != null) {
      final screenPieces = screenCutPreview;
      if (screenPieces != null) {
        return (math.max(0, previewDepth - old.depth) *
                    screenPieces.fold(
                      0.0,
                      (sum, o) => sum + pathLength(o.path),
                    ) *
                    128 -
                1e-8)
            .ceil();
      }
      final cuts = cutPreview;
      if (cuts != null) {
        return (math.max(0, previewDepth - old.depth) *
                    cuts.fold(0.0, (sum, r) => sum + r.perimeter) *
                    128 -
                1e-8)
            .ceil();
      }
      return (math.max(0, p.materialArea - old.materialArea) * 128 - 1e-8)
          .ceil();
    }
    return (previewObjects.fold<double>(0, (sum, o) => sum + o.materialArea) *
                128 -
            1e-8)
        .ceil();
  }

  String? validateObject(CraftObject object, {String? replacing}) {
    final attachmentError = _attachmentError(object);
    if (attachmentError != null) return attachmentError;
    final plane = object.linear != null
        ? objectPlane(object)
        : planes[object.planeId];
    if (plane == null) return 'Missing support plane';
    final item = bedroomItems[object.kind];
    if (item != null && !item.supports.contains(supportKind(plane))) {
      return '${object.kind.label} needs its supporting furniture';
    }
    if (!object.region.valid) return 'Invalid outline';
    if (object.kind != CraftKind.screen &&
        !plane.region.containsRegion(object.region)) {
      return 'Outside the plane';
    }
    if (object.kind == CraftKind.window || object.kind == CraftKind.door) {
      final wall = objects[plane.owner];
      if (replacing == null &&
          (wall == null ||
              !wall.region.containsRegion(Region(object.region.outer)))) {
        return 'Opening must lie in remaining wall paper';
      }
    }
    if (replacing == null &&
        !recipes[object.kind]!.depthAllowed(object.depth)) {
      return 'Depth does not match ${object.kind.label}';
    }
    if (!object.color.craftable) return 'Select white paper';
    for (final part in occupancy(object)) {
      if (landscape.terrain.tiles.containsKey(plane.id) == true &&
          !landscape.terrain.supports(plane.id, part)) {
        return 'Placement needs exposed support beneath its entire footprint';
      }
      if (plane.id.startsWith('landscape-drawing-') &&
          !_landscapeSupports(plane, part)) {
        return 'Placement needs exposed support beneath its entire footprint';
      }
      if (!plane.region.containsRegion(part)) return 'Outside the plane';
      for (final other in objects.values) {
        if (other.id == replacing || other.planeId != object.planeId) continue;
        if (occupancy(other).any(part.overlaps)) {
          return 'Overlaps an existing piece';
        }
      }
    }
    if (replacing != null && _hasDependents(replacing)) {
      final old = objects[replacing]!;
      if ((old.depth - object.depth).abs() > geometryEpsilon ||
          !object.region.containsRegion(old.region)) {
        return 'Attached objects need this support';
      }
    }
    // Check volume across differently oriented support planes as well.
    for (final other in objects.values) {
      if (other.id == replacing ||
          other.planeId == object.planeId ||
          other.id == plane.owner ||
          _ancestor(other.id, plane.owner) ||
          (object.linear?.supports.contains(other.id) ?? false)) {
        continue;
      }
      final op = planes[other.planeId]!;
      // Wall thicknesses may meet at a shared construction corner. Their
      // planar endpoints must coincide; crossings through wall interiors
      // still use the normal collision test.
      if (object.kind == CraftKind.wall &&
          other.kind == CraftKind.wall &&
          ((object.linear == null && other.linear == null) ||
              plane.normal.cross(op.normal).length > geometryEpsilon)) {
        final ends = [
          plane.point(Offset(object.region.bounds.left, 0)),
          plane.point(Offset(object.region.bounds.right, 0)),
        ];
        final otherEnds = [
          op.point(Offset(other.region.bounds.left, 0)),
          op.point(Offset(other.region.bounds.right, 0)),
        ];
        if (ends.any(
          (a) => otherEnds.any((b) => a.distanceTo(b) < geometryEpsilon),
        )) {
          continue;
        }
      }
      if (object.linear != null && _sharedSheetEdge(object, other)) continue;
      if (solidsOverlap(object, plane, other, op)) {
        return 'Intersects another object';
      }
      if (plane.normal.dot(op.normal).abs() < .999) continue;
      final base = (op.origin - plane.origin).dot(plane.normal);
      if (math.min(object.depth, base + other.depth) - math.max(0, base) <=
          geometryEpsilon) {
        continue;
      }
      final projected = Region(
        other.region.outer.map((p) => plane.local(op.point(p))).toList(),
        other.region.holes
            .map((h) => h.map((p) => plane.local(op.point(p))).toList())
            .toList(),
      );
      if (object.region.overlaps(projected)) return 'Intersects another object';
    }
    return null;
  }

  Iterable<Region> occupancy(CraftObject object) sync* {
    if (object.kind != CraftKind.screen) {
      yield object.region;
      return;
    }
    for (var i = 1; i < object.path.length; i++) {
      final a = object.path[i - 1], b = object.path[i];
      final d = b - a, n = Offset(-d.dy, d.dx) / d.distance * .004;
      yield Region([a + n, b + n, b - n, a - n]);
    }
  }

  bool _ancestor(String objectId, String? descendant) {
    var cursor = descendant;
    final seen = <String>{};
    while (cursor != null && seen.add(cursor)) {
      if (cursor == objectId) return true;
      cursor = planes[objects[cursor]?.planeId]?.owner;
    }
    return false;
  }

  bool _hasDependents(String id) => planes.values.any(
    (p) =>
        (p.owner == id || p.supports.contains(id)) &&
        objects.values.any((o) => o.planeId == p.id),
  );

  /// Shared readiness validation: never reports errors or changes world state.
  String? completionError({bool allowOpen = true}) {
    if (activePlane == null || trace.length < 2) return 'Complete a drawing';
    final harvest = harvestPreview;
    if (harvest != null) {
      return _harvestBlocked(harvest) ? 'Cutout overlaps placed paper' : null;
    }
    if (editId == null &&
        tool == CraftTool.scissors &&
        landscape.terrain.tiles[operationPlane?.id]?.sheet.material ==
            PaperMaterial.graphite) {
      return 'Select the eraser for graphite';
    }
    if (tool == CraftTool.eraser) return 'Scrub exposed graphite';
    if (terrainScissors) return 'Select exposed material and close a cutout';
    if (editId != null) {
      if (tool != CraftTool.scissors) return 'Select scissors to cut';
      if (cutObjects == null) return 'Complete a cut between boundaries';
      return _editError();
    }
    if (tool == CraftTool.scissors) return 'Select paper to cut';
    if ((!closed && !allowOpen) || matches.isEmpty) return 'Complete a drawing';
    if (linearPlacement) {
      final message = _linearError(linearPreviewObjects);
      return message ??
          (balances[paper]! < quote ? 'Not enough ${paper.label} paper' : null);
    }
    final candidate = previewObject;
    if (candidate == null) return 'Complete a drawing';
    for (final part in previewObjects) {
      final error = validateObject(part);
      if (error != null) return error;
    }
    if (balances[paper]! < quote) return 'Not enough ${paper.label} paper';
    if (candidate.kind == CraftKind.window ||
        candidate.kind == CraftKind.door) {
      final owner = objects[activePlane!.owner];
      if (owner == null || owner.kind != CraftKind.wall) return 'Select a wall';
      final remaining = owner.region.subtract(Region(candidate.region.outer));
      if (remaining.length != 1 || !remaining.single.valid) {
        return 'Opening must leave one connected wall';
      }
    }
    return null;
  }

  bool get drawingReady => completionError() == null;

  PaperCompletion? commitDrawing({bool allowOpen = true}) {
    final error = completionError(allowOpen: allowOpen);
    if (error != null) {
      report(error);
      return null;
    }
    final plane = operationPlane ?? activePlane!;
    final path = List<Offset>.of(trace);
    final harvest = harvestPreview;
    final member = objects[editId];
    final original = editingMembers.length > 1
        ? member?.copyWith(region: activePlane!.region)
        : member;
    final candidates = previewObjects;
    final originalFrame = original == null ? null : objectPlane(original);
    final removed = <CraftObject>[];
    if (original != null && closed && original.kind == CraftKind.screen) {
      final paths =
          cutPolyline(original.path, path, true, keepInside: true) ?? [];
      removed.addAll(paths.map((p) => original.copyWith(path: p)));
    } else if (original != null && closed) {
      // Difference against the actual retained pieces preserves holes/concavity.
      var regions = [original.region];
      for (final retained in cutObjects!) {
        regions = regions.expand((r) => r.subtract(retained.region)).toList();
      }
      removed.addAll(regions.map((r) => original.copyWith(region: r)));
    }
    final placementIds = {
      for (var i = 0; i < candidates.length; i++) 'object-${nextId + i}',
    };
    final success = original != null
        ? applyEdit()
        : completeCraft(allowOpen: allowOpen);
    if (!success) return null;
    finishGesture();
    final action = harvest != null || removed.isNotEmpty
        ? PaperAction.removal
        : original != null
        ? PaperAction.split
        : PaperAction.placement;
    return PaperCompletion(
      action: action,
      plane: plane,
      trace: path,
      harvest: harvest,
      paper: List.unmodifiable(
        original != null
            ? removed
            : harvest != null
            ? <CraftObject>[]
            : [for (final objectId in placementIds) objects[objectId]!],
      ),
      paperFrames: {
        if (original != null && originalFrame != null)
          original.id: originalFrame,
        if (action == PaperAction.placement)
          for (final id in placementIds) id: objectPlane(objects[id]!),
      },
      placedIds: action == PaperAction.placement ? placementIds : {},
      affectedIds: original != null
          ? {original.id}
          : action == PaperAction.placement
          ? placementIds
          : {},
    );
  }

  /// Explicit completion API; pointer drawing invokes it only on release.
  bool completeCraft({bool allowOpen = false}) {
    final harvest = harvestPreview;
    if (harvest != null) return _harvest(harvest);
    if (tool == CraftTool.scissors || tool == CraftTool.eraser) return false;
    if (editId != null || (!closed && !allowOpen) || matches.isEmpty) {
      return false;
    }
    return create();
  }

  bool create() {
    if (linearPlacement) return _createLinear();
    lastHarvest = null;
    final harvest = harvestPreview;
    if (harvest != null) return _harvest(harvest);
    if (tool == CraftTool.scissors || tool == CraftTool.eraser) return false;
    final candidate = previewObject;
    if (candidate == null || editId != null) return false;
    final parts = previewObjects;
    for (final part in parts) {
      final message = validateObject(part);
      if (message != null) {
        report(message);
        return false;
      }
    }
    final cost = quote;
    if (balances[paper]! < cost) {
      report('Not enough ${paper.name} paper');
      return false;
    }
    final before = _gestureBefore ?? _snapshot();
    final object = candidate.copyWith(id: 'object-${nextId++}');
    final plane = planes[object.planeId]!;
    if (object.kind == CraftKind.window || object.kind == CraftKind.door) {
      final owner = objects[plane.owner];
      if (owner == null || owner.kind != CraftKind.wall) return false;
      final remaining = owner.region.subtract(Region(object.region.outer));
      if (remaining.length != 1 || !remaining.single.valid) {
        nextId--;
        report('Opening must leave one connected wall');
        return false;
      }
      objects[owner.id] = owner.copyWith(
        region: remaining.single,
        attachmentIds: [...owner.attachmentIds, object.id],
      );
    }
    objects[object.id] = object;
    for (final part in parts.skip(1)) {
      final extra = part.copyWith(id: 'object-${nextId++}');
      objects[extra.id] = extra;
    }
    balances[paper] = balances[paper]! - cost;
    drafts.remove(draftKey);
    _derivePlanes();
    _gestureBefore = null;
    _record(before, committed: true);
    notifyListeners();
    return true;
  }

  List<String> get editingMembers => editId == null
      ? []
      : (activePlaneId?.startsWith('surface-') == true
                ? surfaceFusion.members[activePlaneId]
                : null) ??
            [editId!];

  List<Region>? get cutPreview {
    final original = objects[editId];
    final object = editingMembers.length > 1
        ? original?.copyWith(region: activePlane!.region)
        : original;
    if (object == null || trace.length < 2) return null;
    if (object.kind == CraftKind.screen) return null;
    if (closed) {
      return object.region.subtract(Region(trace.sublist(0, trace.length - 1)));
    }
    final p = trace;
    bool onBoundary(Offset point) => object.region.rings.any(
      (ring) => edges(ring).any((e) => onSegment(point, e.$1, e.$2)),
    );
    if (!onBoundary(p.first) || !onBoundary(p.last)) return null;
    final pieces = splitPaperByCuts(object.region.outer, [
      for (var i = 1; i < p.length; i++) (p[i - 1], p[i]),
    ], holes: object.region.holes).map((p) => Region(p.$1, p.$2)).toList();
    return pieces.length > 1 ? pieces : null;
  }

  List<CraftObject>? get screenCutPreview {
    final object = objects[editId];
    if (object?.kind != CraftKind.screen || trace.length < 2) return null;
    final paths = cutPolyline(object!.path, trace, closed);
    if (paths == null) return null;
    return paths.map((path) {
      final d = path[1] - path[0], n = Offset(-d.dy, d.dx) / d.distance * .004;
      final region = Region([
        path[0] + n,
        path[1] + n,
        path[1] - n,
        path[0] - n,
      ]);
      return object.copyWith(path: path, region: region, depth: previewDepth);
    }).toList();
  }

  List<CraftObject>? get cutObjects {
    final object = objects[editId];
    if (object == null) return null;
    return screenCutPreview ??
        cutPreview
            ?.map((r) => object.copyWith(region: r, depth: previewDepth))
            .toList();
  }

  List<CraftKind> transformations(String id) {
    final object = objects[id], plane = planes[objects[id]?.planeId];
    if (object == null ||
        plane == null ||
        _hasDependents(id) ||
        [
          CraftKind.floor,
          CraftKind.wall,
          CraftKind.window,
          CraftKind.door,
          CraftKind.screen,
        ].contains(object.kind)) {
      return [];
    }
    final found = <CraftKind>{};
    final grids = isLandscapePaper(plane.id)
        ? [
            CraftGrid(
              id: '${plane.id}-recipes',
              name: 'Paper',
              nodes: [],
              edges: [],
              recipes: landscapeRecipes,
            ),
          ]
        : plane.grids;
    for (final grid in grids) {
      final curved = grid.edges
          .where((e) => e.control != null)
          .any(
            (e) => e
                .points(grid.nodes)
                .skip(1)
                .any((p) => object.region.outer.any((v) => near(p, v))),
          );
      found.addAll(recognizeRegion(plane, grid, object.region, curved: curved));
    }
    return found
        .where(
          (kind) =>
              kind != object.kind &&
              ![
                CraftKind.floor,
                CraftKind.wall,
                CraftKind.window,
                CraftKind.door,
                CraftKind.screen,
              ].contains(kind),
        )
        .toList()
      ..sort((a, b) => recipes[a]!.priority.compareTo(recipes[b]!.priority));
  }

  CraftObject _transformed(CraftObject object, CraftKind kind) =>
      object.copyWith(
        kind: kind,
        depth: recipes[kind]!.depthAllowed(object.depth)
            ? object.depth
            : recipes[kind]!.defaultDepth,
      );
  int transformationQuote(String id, CraftKind kind) {
    final object = objects[id]!;
    return (math.max(
                  0,
                  _transformed(object, kind).materialArea - object.materialArea,
                ) *
                128 -
            1e-8)
        .ceil();
  }

  bool transformObject(String id, CraftKind kind) {
    if (!transformations(id).contains(kind)) {
      report('This object cannot transform to that type');
      return false;
    }
    final object = objects[id]!, next = _transformed(objects[id]!, kind);
    final message = validateObject(next, replacing: id);
    if (message != null) {
      report(message);
      return false;
    }
    final cost = transformationQuote(id, kind);
    if (balances[object.color]! < cost) {
      report('Not enough paper');
      return false;
    }
    final before = _snapshot();
    objects[id] = next;
    planes.remove('surface-$id');
    balances[object.color] = balances[object.color]! - cost;
    drafts.clear();
    _derivePlanes();
    _record(before, committed: true);
    notifyListeners();
    return true;
  }

  String? _editError() {
    final original = objects[editId];
    if (original == null) return 'Select paper to edit';
    final cuts = cutObjects;
    if (editingMembers.length > 1) {
      if (previewDepth != original.depth) {
        return 'Select an individual piece to change thickness';
      }
      if (cuts == null || cuts.isEmpty) {
        return 'Complete a cut between boundaries';
      }
      if (editingMembers.any(_hasDependents)) {
        return 'Attached objects need this support';
      }
      return cuts.every((o) => o.region.valid)
          ? null
          : 'Cut must leave valid paper';
    }
    if (draft.path.isNotEmpty && cuts == null) {
      return 'Complete a cut between boundaries';
    }
    if (_hasDependents(original.id) &&
        (cuts != null || previewDepth != original.depth)) {
      return 'Attached objects need this support';
    }
    final edited = cuts ?? [original.copyWith(depth: previewDepth)];
    if (edited.isEmpty || edited.any((o) => !o.region.valid)) {
      return 'Cut must leave valid paper';
    }
    for (final o in edited) {
      final message = validateObject(o, replacing: original.id);
      if (message != null) {
        return message;
      }
    }
    final cost = quote;
    if (balances[original.color]! < cost) {
      return 'Not enough ${original.color.name} paper';
    }
    return null;
  }

  bool applyEdit() {
    final message = _editError();
    if (message != null) {
      report(message);
      return false;
    }
    if (editingMembers.length > 1) return _applyFusedCut();
    final original = objects[editId]!;
    final edited = cutObjects ?? [original.copyWith(depth: previewDepth)];
    final cost = quote;
    final before = _gestureBefore ?? _snapshot();
    _gestureBefore = null;
    final oldMarks = pencilMarks.remove(original.id) ?? <PencilStroke>[];
    objects[original.id] = edited.first;
    pencilMarks[original.id] = _clipStrokes(oldMarks, edited.first.region);
    for (final piece in edited.skip(1)) {
      final id = 'object-${nextId++}';
      objects[id] = piece.copyWith(
        id: id,
        planeId: piece.linear == null ? null : 'construction-$id',
      );
      pencilMarks[id] = _clipStrokes(oldMarks, piece.region);
    }
    balances[original.color] = balances[original.color]! - cost;
    drafts.remove(draftKey);
    _derivePlanes();
    _record(before, committed: true);
    notifyListeners();
    return true;
  }

  void _derivePlanes() {
    _roomReviewsCache = null;
    _paperGrids.clear();
    final old = Map<String, CraftPlane>.of(planes);
    planes.removeWhere(
      (id, p) =>
          !id.startsWith('ground-') &&
          !id.startsWith('landscape-drawing-') &&
          !id.startsWith('sticker-frame-'),
    );
    // Objects are inserted parent-first and IDs remain stable through saves.
    for (final object in objects.values) {
      if (object.linear != null) {
        final attachment = object.linear!;
        final support =
            planes[attachment.sourcePlaneId] ?? old[attachment.sourcePlaneId];
        if (support == null) {
          throw const FormatException('Missing linear support');
        }
        planes[object.planeId] = attachment.frame(object.planeId, support);
      }
      final source = planes[object.planeId] ?? old[object.planeId];
      if (source == null) continue;
      if (object.kind == CraftKind.room) {
        for (final p in roomSurfaces(object, source)) {
          planes[p.id] = p;
        }
        continue;
      }
      final ownId = 'surface-${object.id}';
      final isWall = object.kind == CraftKind.wall;
      final available = surfaceRecipes(object.kind);
      final prior = old[ownId];
      final sameOutline =
          prior != null &&
          jsonEncode(prior.region.toJson()) ==
              jsonEncode(object.region.toJson());
      // Wall crafting boundary retains its original extent: holes are occupancy
      // constraints, not a shrinking coordinate system for its attachment grid.
      final workRegion =
          isWall &&
              object.linear == null &&
              prior != null &&
              prior.supports.isEmpty
          ? prior.region
          : object.region;
      planes[ownId] = CraftPlane(
        id: ownId,
        origin: source.origin + source.normal * (object.depth + .002),
        u: source.u,
        v: source.v,
        region: workRegion,
        owner: object.id,
        roomId: source.roomId,
        roomFace: source.roomFace,
        interior: source.interior,
        grids: sameOutline || (isWall && prior != null)
            ? prior.grids
            : [
                lattice(
                  ownId,
                  workRegion,
                  count: 5,
                  recipes: available,
                  name: isWall ? 'Openings' : 'Surface',
                ),
              ],
      );
      if ((object.kind == CraftKind.solidVolume ||
          object.kind == CraftKind.inflatedCloth)) {
        _deriveVolumeSides(object, source);
      }
      if (object.kind == CraftKind.floor) {
        final ring = simplifyRing(object.region.outer);
        for (var i = 0; i < ring.length; i++) {
          final a = ring[i], b = ring[(i + 1) % ring.length];
          final edge = source.point(b) - source.point(a);
          final id = 'wall-${object.id}-$i';
          final region = rectangle(edge.length, 1);
          planes[id] = CraftPlane(
            id: id,
            origin: source.point(a, object.depth + .003),
            u: edge.normalized(),
            v: source.normal,
            region: region,
            owner: object.id,
            wallCandidate: true,
            grids: [
              lattice(id, region, recipes: [CraftKind.wall], name: 'Wall'),
            ],
          );
        }
      }
      if (object.kind == CraftKind.wall) {
        final floor = objects[source.owner];
        final floorSource = floor == null ? null : planes[floor.planeId];
        if (floor == null || floorSource == null) continue;
        final id = 'upper-${floor.id}';
        final existing = planes[id];
        planes[id] = CraftPlane(
          id: id,
          origin: floorSource.origin + Vector3(0, floor.depth + 1.003, 0),
          u: floorSource.u,
          v: floorSource.v,
          region: floor.region,
          owner: floor.id,
          supports: [...?existing?.supports, object.id],
          grids:
              old[id]?.grids ??
              [lattice(id, floor.region, name: 'Upper floor')],
        );
      }
    }
    drafts.removeWhere(
      (key, value) => !planes.keys.any((id) => key.startsWith('$id/')),
    );
    if (!planes.containsKey(activePlaneId)) {
      activePlaneId = null;
      editId = null;
    }
    for (final object in objects.values) {
      final prior = old[object.planeId];
      if (prior != null && !planes.containsKey(prior.id)) {
        planes[prior.id] = prior;
      }
    }
    _resizeProtoplaneGrids();
    surfaceFusion.rebuild(planes, objects);
    _refreshPaperGrids();
    // Fusion can expand a generated grid. Preserve stored strokes by position
    // rather than letting changed node indices move a draft to different dots.
    for (final entry in drafts.entries.toList()) {
      final parts = entry.key.split('/');
      if (parts.length < 2) continue;
      final before = old[parts[0]], after = planes[parts[0]];
      if (before == null ||
          after == null ||
          (before.supports.isEmpty && after.supports.isEmpty)) {
        continue;
      }
      final previousGrid = before.grids
          .where((g) => g.id == parts[1])
          .firstOrNull;
      final nextGrid = after.grids.where((g) => g.id == parts[1]).firstOrNull;
      if (previousGrid == null || nextGrid == null) continue;
      final path = <int>[];
      for (final node in entry.value.path) {
        if (node < 0 || node >= previousGrid.nodes.length) break;
        final index = nextGrid.nodes.indexWhere(
          (p) => (p - previousGrid.nodes[node]).distance < geometryEpsilon,
        );
        if (index < 0) break;
        path.add(index);
      }
      if (path.length == entry.value.path.length) {
        drafts[entry.key] = entry.value.copyWith(path: path);
      } else {
        drafts.remove(entry.key);
      }
    }
    _deriveSharedSurfaces();
    bedrooms = evaluateBedrooms(objects, planes);
  }

  void _change(VoidCallback action) {
    final before = _snapshot();
    action();
    if (before != _snapshot()) _record(before);
    error = null;
    notifyListeners();
  }

  void _record(String before, {bool committed = false}) {
    syncHousing();
    if (committed &&
        !_openingHistoryReleased &&
        openingComplete &&
        (jsonDecode(before)['world']['openingComplete'] == true)) {
      _openingHistoryReleased = true;
      // Once another action has been committed, undo may remove the room but
      // must not replay the introductory restriction.
      for (var i = 0; i < _undo.length; i++) {
        final prior = jsonDecode(_undo[i]) as Map<String, dynamic>;
        prior['world']['openingComplete'] = true;
        _undo[i] = jsonEncode(prior);
      }
    }
    _undo.add(before);
    _redo.clear();
    error = null;
    if (committed) onCommitted?.call(toJson());
  }

  void undo() {
    if (erasing) {
      cancelGesture();
      return;
    }
    presentationEpoch++;
    if (_undo.isEmpty) return;
    _redo.add(_snapshot());
    _restore(_undo.removeLast());
    onCommitted?.call(toJson());
    notifyListeners();
  }

  void redo() {
    cancelPencil();
    if (erasing) cancelGesture();
    presentationEpoch++;
    if (_redo.isEmpty) return;
    _undo.add(_snapshot());
    _restore(_redo.removeLast());
    onCommitted?.call(toJson());
    notifyListeners();
  }

  String _snapshot() => jsonEncode({
    'discoveryEpoch': _discoveryEpoch,
    'world': toJson(),
    'drafts': {for (final e in drafts.entries) e.key: e.value.toJson()},
    'active': activePlaneId,
    'edit': editId,
    'grid': gridIndex,
  });
  void _restore(String snapshot) {
    final j = jsonDecode(snapshot) as Map<String, dynamic>;
    final knownAreas = Set<String>.of(revealedAreas);
    final knownParcels = parcels;
    final retainAreas = _discoveryEpoch == (j['discoveryEpoch'] ?? 0);
    _discoveryEpoch = j['discoveryEpoch'] ?? 0;
    final knowledge = Set<PencilMotif>.of(discoveredMotifs);
    _load(j['world']);
    discoveredMotifs.addAll(knowledge);
    if (retainAreas) {
      revealedAreas.addAll(knownAreas.where(areas.containsKey));
      parcels = knownParcels;
    }
    drafts
      ..clear()
      ..addAll({
        for (final e in (j['drafts'] as Map).entries)
          e.key: CraftDraft.fromJson(e.value),
      });
    activePlaneId = j['active'];
    editId = j['edit'];
    gridIndex = j['grid'];
    _discardInvalidDrafts();
    error = null;
  }

  Map<String, dynamic> toJson() => {
    'version': 13,
    'openingComplete': openingComplete,
    'walls': [
      for (final wall in walls)
        {'id': wall.id, 'rooms': wall.sides.map((s) => s.room).toList()},
    ],
    'recentPapers': recentPapers.map((p) => p.name).toList(),
    'housing': housing.toJson(),
    'parcels': parcels.toJson(),
    'drawingGraphs': drawingGraphs.values.map((g) => g.toJson()).toList(),
    'assemblies': assemblies.values.map((a) => a.toJson()).toList(),
    'revealedAreas': revealedAreas.toList()..sort(),
    'pencilMarks': {
      for (final e in pencilMarks.entries)
        e.key: e.value.map((s) => s.toJson()).toList(),
    },
    'motifs': discoveredMotifs.map((m) => m.name).toList(),
    'graphiteMilli': graphiteMilli,
    'nextStrokeId': nextStrokeId,
    'preset': 'paper',
    'paper': paper.id,
    'landscape': landscape.toJson(),
    'nextId': nextId,
    'planes': planes.values.map((p) => p.toJson()).toList(),
    'objects': objects.values.map((o) => o.toJson()).toList(),
    'balances': {for (final e in balances.entries) e.key.id: e.value},
  };
  void load(Map<String, dynamic> json) {
    presentationEpoch++;
    final validated = ProtoplaneController();
    try {
      validated._load(json);
      validated._validateLoaded();
      _eraserBrush = null;
      _eraserPlane = null;
      _load(validated.toJson());
    } finally {
      validated.dispose();
    }
    _undo.clear();
    _redo.clear();
    drafts.clear();
    activePlaneId = null;
    editId = null;
    notifyListeners();
  }

  void _load(Map<String, dynamic> j) {
    if (![3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13].contains(j['version'])) {
      throw const FormatException('Unsupported world version');
    }
    if (j['version'] >= 12 && j['housing'] is! Map) {
      throw const FormatException('Missing housing state');
    }
    recentPapers.clear();
    for (final name in (j['recentPapers'] as List? ?? const [])) {
      final paper = ConstructionPaper.values
          .where((p) => p.name == name)
          .firstOrNull;
      if (paper != null && !recentPapers.contains(paper)) {
        recentPapers.add(paper);
      }
    }
    openingComplete = j['version'] >= 13 ? j['openingComplete'] == true : true;
    housing = HousingState.fromJson(j['version'] >= 12 ? j['housing'] : null);
    parcels = WorldParcels.fromJson(j['parcels']);
    _drawingSurfaceKey = null;
    drawingGraphs.clear();
    assemblies.clear();
    if (j['version'] >= 10) {
      for (final raw in j['drawingGraphs'] as List) {
        final graph = DrawingGraph.fromJson(raw);
        if (drawingGraphs.containsKey(graph.key)) {
          throw const FormatException('Duplicate graph');
        }
        drawingGraphs[graph.key] = graph;
      }
      for (final raw in j['assemblies'] as List) {
        final assembly = ProgramAssembly.fromJson(raw);
        if (assemblies.containsKey(assembly.id)) {
          throw const FormatException('Duplicate assembly');
        }
        assemblies[assembly.id] = assembly;
      }
    }
    drawingRevision++;
    if (j['preset'] != 'paper') {
      throw const FormatException('Only Paper worlds are supported');
    }
    paper = j['paper'] != null
        ? PaperMaterial.decode(j['paper'])
        : materials.first;
    if (!materials.contains(paper) || !paper.craftable) {
      throw const FormatException('Invalid selected material');
    }
    pencilMarks
      ..clear()
      ..addAll({
        for (final e in ((j['pencilMarks'] ?? {}) as Map).entries)
          e.key as String: (e.value as List)
              .map((s) => PencilStroke.fromJson(s))
              .toList(),
      });
    discoveredMotifs
      ..clear()
      ..addAll(
        ((j['motifs'] ?? []) as List).map((m) => PencilMotif.values.byName(m)),
      );
    graphiteMilli = j['graphiteMilli'] ?? 0;
    nextStrokeId = j['nextStrokeId'] ?? 1;
    if (graphiteMilli < 0 || graphiteMilli >= 1000 || nextStrokeId < 1) {
      throw const FormatException('Invalid graphite balance');
    }
    cancelPencil();
    motifNotices.clear();
    selectedMotif = null;
    _marksChanged();
    balances.clear();
    planes
      ..clear()
      ..addEntries(
        (j['planes'] as List).map((p) {
          final plane = CraftPlane.fromJson(p);
          return MapEntry(plane.id, plane);
        }),
      );
    objects
      ..clear()
      ..addEntries(
        (j['objects'] as List).map((o) {
          final object = CraftObject.fromJson(o);
          return MapEntry(object.id, object);
        }),
      );
    nextId = j['nextId'];
    for (final color in materials) {
      final value =
          j['balances'][color.id] ??
          (color == PaperMaterial.paperGreen && j['version'] < 11 ? 0 : null);
      if (value is! int || value < 0) {
        throw const FormatException('Invalid paper balance');
      }
      balances[color] = value;
    }
    _resizeProtoplaneGrids();
    landscape = PaperLandscape.fromJson(j['landscape'], planes);
    _resetDiscovery();
    if (j['version'] >= 7) {
      final ids = j['revealedAreas'];
      if (ids is! List ||
          ids.any((id) => id is! String || !areas.containsKey(id)) ||
          ids.toSet().length != ids.length ||
          (areas.containsKey('starter') && !ids.contains('starter'))) {
        throw const FormatException('Invalid area discovery');
      }
      revealedAreas
        ..clear()
        ..addAll(ids.cast<String>());
    } else {
      for (final sheet in landscape.terrain.sheets) {
        if (sheet.cuts.isNotEmpty || sheet.erased.isNotEmpty) {
          revealedAreas.add(sheet.island);
        }
      }
      for (final object in objects.values) {
        final plane = planes[object.planeId];
        if (plane == null) continue;
        final p = plane.point(object.region.bounds.center);
        for (final area in areas.values) {
          if (area.contains(Offset(p.x, -p.z))) revealedAreas.add(area.id);
        }
      }
    }
    lastHarvest = null;
    harvestPending = false;
    _harvestPreviewKey = null;
    _resizeProtoplaneGrids();
    surfaceFusion.rebuild(planes, objects);
    _refreshPaperGrids();
    bedrooms = evaluateBedrooms(objects, planes);
  }

  void _validateLoaded() {
    if (nextId < 1 || balances.values.any((b) => b < 0)) {
      throw const FormatException('Invalid world data');
    }
    for (final graph in drawingGraphs.values) {
      final frame = graph.frame;
      if (graph.surfaceId.isEmpty ||
          !frame.region.valid ||
          [
            ...frame.origin.storage,
            ...frame.u.storage,
            ...frame.v.storage,
          ].any((n) => !n.isFinite) ||
          (frame.u.length - 1).abs() > 1e-5 ||
          (frame.v.length - 1).abs() > 1e-5 ||
          frame.u.dot(frame.v).abs() > 1e-5) {
        throw const FormatException('Invalid drawing frame');
      }
    }
    for (final assembly in assemblies.values) {
      if (!assembly.footprint.valid ||
          assembly.components.isEmpty ||
          assembly.components.values.any((id) => !objects.containsKey(id)) ||
          assembly.parameters.values.any((v) => !v.isFinite)) {
        throw const FormatException('Invalid sticker assembly');
      }
    }
    for (final p in planes.values) {
      if (!p.region.valid ||
          p.grids.isEmpty ||
          [
            p.origin.x,
            p.origin.y,
            p.origin.z,
            ...p.u.storage,
            ...p.v.storage,
          ].any((v) => !v.isFinite) ||
          (p.u.length - 1).abs() > 1e-5 ||
          (p.v.length - 1).abs() > 1e-5 ||
          p.u.dot(p.v).abs() > 1e-5 ||
          (p.owner != null && !objects.containsKey(p.owner)) ||
          p.supports.any(
            (s) => p.id.startsWith('landscape-drawing-')
                ? !landscape.terrain.tiles.containsKey(s)
                : !objects.containsKey(s),
          )) {
        throw const FormatException('Invalid plane');
      }
      for (final g in p.grids) {
        if (g.nodes.any((n) => !n.dx.isFinite || !n.dy.isFinite) ||
            g.edges.any(
              (e) =>
                  e.a < 0 ||
                  e.b < 0 ||
                  e.a >= g.nodes.length ||
                  e.b >= g.nodes.length,
            )) {
          throw const FormatException('Invalid crafting grid');
        }
      }
    }
    for (final o in objects.values) {
      if (!materials.contains(o.material) ||
          !o.material.craftable ||
          !planes.containsKey(o.planeId) ||
          !o.region.valid ||
          !o.depth.isFinite ||
          o.depth < 0 ||
          o.depth > 1 ||
          ((o.kind == CraftKind.room ||
                  o.kind == CraftKind.solidVolume ||
                  o.kind == CraftKind.inflatedCloth ||
                  o.kind == CraftKind.paperSheet) &&
              o.drawingSpacing == null) ||
          (o.drawingSpacing != null &&
              ![1.0, .25].contains(o.drawingSpacing)) ||
          o.attachmentIds.any((id) => !objects.containsKey(id)) ||
          (o.linear != null &&
              (!planes.containsKey(o.linear!.sourcePlaneId) ||
                  o.linear!.sourcePlaneId == o.planeId ||
                  o.linear!.supports.contains(o.id) ||
                  o.linear!.supports.any((id) => !objects.containsKey(id))))) {
        throw const FormatException('Invalid object');
      }
    }
    validateHousing();
  }
}

/// Catch every entity replacement, including fixtures, loading and undo/redo.
/// Draft/camera updates never touch these maps, so graph access stays O(1).
/// Entity geometry is replaced as a unit, not mutated through its vectors.
class _WorldMap<T> extends MapBase<String, T> {
  _WorldMap(this.changed);
  final VoidCallback changed;
  final _values = <String, T>{};
  @override
  Iterable<String> get keys => _values.keys;
  @override
  T? operator [](Object? key) => _values[key];
  @override
  void operator []=(String key, T value) {
    if (identical(_values[key], value)) return;
    _values[key] = value;
    changed();
  }

  @override
  T? remove(Object? key) {
    if (!_values.containsKey(key)) return null;
    final value = _values.remove(key);
    changed();
    return value;
  }

  @override
  void clear() {
    if (_values.isEmpty) return;
    _values.clear();
    changed();
  }
}
