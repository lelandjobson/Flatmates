import 'dart:ui';
import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart' show Vector3;

import 'package:flutter/foundation.dart';

import '../protoplane/geometry.dart' show inRing;
import 'geometry.dart';
import 'model.dart';
import 'net.dart';
import 'settings.dart';
import 'snapping.dart';
import 'volumes.dart';

class StackCandidate {
  const StackCandidate(this.target, this.position);
  final int target;
  final Offset position;
}

class FoldHit {
  const FoldHit(this.pieceId, this.hinge, this.edge);
  final int pieceId;
  final NetHinge hinge;
  final CutSegment edge;
}

class FoldSeparation {
  const FoldSeparation(this.movedId, this.displacement);
  final int movedId;
  final Offset displacement;
}

class UnfoldSession extends ChangeNotifier {
  UnfoldSession(UnfoldCraft craft, {UnfoldSettings? settings})
    : this.fromModel(UnfoldModel.furniture(craft), settings: settings);
  UnfoldSession.fromModel(this.model, {UnfoldSettings? settings})
    : settings = settings ?? UnfoldSettings();
  final UnfoldModel model;
  final UnfoldSettings settings;
  List<PaperPiece> _pieces = [];
  List<PaperPiece> get pieces => List.unmodifiable(_pieces);
  final selectedFaces = <String>{};
  late final graph = FaceGraph(model.faces);
  String? _currentFace;
  String? get currentFace =>
      selectedFaces.contains(_currentFace) ? _currentFace : null;
  String? get lastAddedFace => selectedFaces.lastOrNull;
  String? get cursorFace => currentFace ?? lastAddedFace;
  String? _pinnedFace;
  String? get pinnedFace =>
      selectedFaces.contains(_pinnedFace) ? _pinnedFace : null;

  /// One reusable pin. Release it before moving it to another current face.
  void togglePin() {
    if (currentFace == null) return;
    _pinnedFace = pinnedFace == null ? currentFace : null;
    notifyListeners();
  }

  bool isPeeled(String id) =>
      currentFace != null &&
      selectedFaces.contains(id) &&
      id != currentFace &&
      id != pinnedFace;
  final selectionParents = <String, String>{};
  bool visitFace(String id) {
    if (!model.byId.containsKey(id) || unloaded.contains(id)) {
      return false;
    }
    final current = currentFace;
    if (selectedFaces.contains(id) && id != current && id != pinnedFace) {
      return false;
    }
    if (current != null &&
        !selectedFaces.contains(id) &&
        !graph.neighbors[current]!.containsKey(id)) {
      return false;
    }
    if (!selectedFaces.contains(id) &&
        selectedFaces.length >= settings.maxFaces) {
      error = 'Selection limit: ${settings.maxFaces} faces.';
      notifyListeners();
      return false;
    }
    if (current == null) {
      selectedFaces.clear();
      _currentFace = null;
      _pinnedFace = null;
      selectionParents.clear();
    }
    if (selectedFaces.add(id) && current != null) {
      selectionParents[id] = current;
    }
    _currentFace = id;
    error = null;
    notifyListeners();
    return true;
  }

  /// New faces determine whether the walk has reached a dead end.
  Set<String> get unselectedAdjacentFaces {
    final current = currentFace;
    if (current == null) return {};
    final removed = unloaded;
    return {
      for (final id in graph.neighbors[current]!.keys)
        if (!removed.contains(id) && !selectedFaces.contains(id)) id,
    };
  }

  /// Peeled faces are spent; the pin is the sole return point, even across a branch.
  Set<String> get candidateFaces {
    final current = currentFace;
    if (current == null) return {};
    final removed = unloaded;
    return {
      for (final id in graph.neighbors[current]!.keys)
        if (!removed.contains(id) &&
            !selectedFaces.contains(id) &&
            selectedFaces.length < settings.maxFaces)
          id,
      if (pinnedFace != null && pinnedFace != current) pinnedFace!,
    };
  }

  bool get shouldAutoUnload =>
      currentFace != null &&
      (selectedFaces.length >= settings.maxFaces ||
          (unselectedAdjacentFaces.isEmpty &&
              (pinnedFace == null ||
                  graph.neighbors[pinnedFace]!.keys.every(
                    (id) => unloaded.contains(id) || selectedFaces.contains(id),
                  ))));

  List<String> get isolatedFaces {
    final removed = unloaded;
    return [
      for (final face in model.faces)
        if (!removed.contains(face.id) &&
            !selectedFaces.contains(face.id) &&
            graph.neighbors[face.id]!.keys.every(removed.contains))
          face.id,
    ];
  }

  late final List<CraftVolume> volumes = closedVolumes(model.faces);

  List<Set<String>> matchingVolumes(Iterable<String> selection) =>
      volumeMatches(selection).map((match) => match.targetIds).toList();

  List<VolumeMatch> volumeMatches(Iterable<String> selection) {
    if (!settings.volumetricCombos) return [];
    final ids = selection.toSet(), removed = unloaded;
    final sources = closedVolumes([
      for (final id in ids)
        if (model.byId.containsKey(id) && !removed.contains(id))
          model.byId[id]!,
    ]);
    final matches = <VolumeMatch>[];
    for (final volume in volumes) {
      if (volume.ids.any((id) => ids.contains(id) || removed.contains(id))) {
        continue;
      }
      for (final source in sources) {
        final match = source.match(volume);
        if (match != null) {
          matches.add(match);
          break;
        }
      }
    }
    return matches;
  }

  /// Automatic departures do not select faces or move the selection cursor.
  List<PaperPiece> unloadFaces(Set<String> ids, {List<UnfoldPattern>? layout}) {
    final removed = unloaded;
    if (ids.isEmpty ||
        ids.any(
          (id) =>
              !model.byId.containsKey(id) ||
              removed.contains(id) ||
              selectedFaces.contains(id),
        )) {
      return [];
    }
    if (layout != null) {
      final faces = layout.expand((p) => p.faces).map((f) => f.id).toList();
      if (faces.length != ids.length || !setEquals(faces.toSet(), ids)) {
        return [];
      }
    }
    final added = previewPlacement(
      layout ?? unfoldSelection([for (final id in ids) model.byId[id]!]),
    );
    if (added.isEmpty) return [];
    _remember();
    _pieces = [..._pieces, ...added];
    _nextId += added.length;
    selectedPiece = added.last.id;
    _changed();
    return added;
  }

  int get remainingFaces => model.faces.length - unloaded.length;

  // Score the actual connected patterns, so return/undo/split cannot farm points.
  static int patternPoints(UnfoldPattern pattern) =>
      10 * pattern.faces.length * pattern.faces.length;
  int get joinPoints => pieces.fold(
    0,
    (sum, piece) =>
        sum +
        piece.layers.fold(0, (value, layer) => value + patternPoints(layer)),
  );
  int get pendingPoints =>
      preview().fold(0, (sum, p) => sum + patternPoints(p));

  /// Current furniture faces are convex, so vertex means lie on each face.
  List<SourceFace> get navigationFaces {
    final current = currentFace;
    if (current == null) return const [];
    return [
      model.byId[current]!,
      for (final id in candidateFaces) model.byId[id]!,
    ];
  }

  Vector3 get navigationTarget {
    final faces = navigationFaces;
    return faces.isEmpty
        ? model.center
        : faces.map((f) => f.center).reduce((a, b) => a + b) /
              faces.length.toDouble();
  }

  Map<String, double> get faceOpacities {
    final current = currentFace;
    if (current == null) return const {};
    final root = selectedFaces.first;
    final distances = graph.distances(current, excluded: unloaded);
    final original = graph.distances(root, excluded: unloaded);
    final neighborhood = navigationFaces.map((f) => f.id).toSet();
    final radius = math.max(.001, (model.max - model.min).length * .55);
    double opacity(SourceFace face) {
      if (isPeeled(face.id)) {
        final age =
            selectedFaces.length - selectedFaces.toList().indexOf(face.id) - 1;
        return math.max(.08, .42 * math.pow(.62, math.max(0, age - 1)));
      }
      if (selectedFaces.contains(face.id) || neighborhood.contains(face.id)) {
        return 1;
      }
      final hops = math.min(
        distances[face.id] ?? settings.focusRange,
        original[face.id] ?? settings.focusRange,
      );
      final connected = (1 - hops / settings.focusRange).clamp(0.0, 1.0);
      final nearby =
          settings.contextOpacity *
          (1 - (face.center - model.byId[root]!.center).length / radius).clamp(
            0.0,
            1.0,
          );
      return math.max(connected, nearby);
    }

    return {for (final face in model.faces) face.id: opacity(face)};
  }

  int? selectedPiece;
  bool gridSnap = true, geometrySnap = true, stackSnap = true;
  bool completed = false;
  double? bestCost;
  String? error;
  int _nextId = 1;
  final _undo = <List<PaperPiece>>[], _redo = <List<PaperPiece>>[];
  List<PaperPiece>? _gesture;
  PaperSnap? _snapLock;
  int? _snapPiece;
  bool get editing => _gesture != null;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  PaperPiece? get selection =>
      pieces.where((p) => p.id == selectedPiece).firstOrNull;
  Set<String> get unloaded => {
    for (final p in pieces)
      for (final layer in p.layers)
        for (final f in layer.faces) f.id,
  };
  CraftScore get score => CraftScore.measure(_pieces);
  bool get canCraft => unloaded.length == model.faces.length && !_hasOverlap();

  void selectFace(String? id) {
    error = null;
    if (id == null) {
      selectedFaces.clear();
      _currentFace = null;
      _pinnedFace = null;
      selectionParents.clear();
    } else if (selectedFaces.contains(id)) {
      selectedFaces.remove(id);
      if (_pinnedFace == id) _pinnedFace = null;
    } else if (model.byId.containsKey(id) && !unloaded.contains(id)) {
      if (selectedFaces.length < settings.maxFaces) {
        selectedFaces.add(id);
      } else {
        error = 'Selection limit: ${settings.maxFaces} faces.';
      }
    }
    notifyListeners();
  }

  void selectFaces(Iterable<String> ids) {
    error = null;
    final removed = unloaded;
    for (final id in ids) {
      if (!model.byId.containsKey(id) ||
          removed.contains(id) ||
          selectedFaces.contains(id)) {
        continue;
      }
      if (selectedFaces.length >= settings.maxFaces) {
        error = 'Selection limit: ${settings.maxFaces} faces.';
        break;
      }
      selectedFaces.add(id);
    }
    notifyListeners();
  }

  void applySelectionLimit() {
    final walking = _currentFace != null;
    while (selectedFaces.length > settings.maxFaces) {
      selectedFaces.remove(selectedFaces.last);
    }
    selectionParents.removeWhere(
      (child, parent) =>
          !selectedFaces.contains(child) || !selectedFaces.contains(parent),
    );
    if (walking && currentFace == null) _currentFace = selectedFaces.lastOrNull;
    _pinnedFace = pinnedFace;
    error = null;
    notifyListeners();
  }

  void selectPiece(int? id) {
    selectedPiece = id;
    error = null;
    notifyListeners();
  }

  int? hitPiece(Offset p) {
    for (final piece in pieces.reversed) {
      if (piece.rings.any((r) => inRing(p, r))) return piece.id;
    }
    return null;
  }

  List<UnfoldPattern> preview({int variant = 0}) {
    if (currentFace != null) {
      return unfoldWalk([
        for (final id in selectedFaces) model.byId[id]!,
      ], selectionParents);
    }
    return unfoldSelection(
      model.faces
          .where(
            (f) => selectedFaces.contains(f.id) && !unloaded.contains(f.id),
          )
          .toList(),
      variant: variant,
    );
  }

  List<PaperPiece> unload({int variant = 0}) {
    final added = previewPlacement(preview(variant: variant));
    if (added.isEmpty) {
      error = 'Select faces to unload.';
      notifyListeners();
      return [];
    }
    _remember();
    _pieces = [..._pieces, ...added];
    _nextId += added.length;
    selectedFaces.clear();
    _currentFace = null;
    _pinnedFace = null;
    selectionParents.clear();
    selectedPiece = added.last.id;
    _changed();
    return added;
  }

  /// Pure staging: previews and committed unloads use the exact same positions.
  List<PaperPiece> previewPlacement(List<UnfoldPattern> patterns) {
    final added = <PaperPiece>[];
    for (final pattern in patterns) {
      final piece = PaperPiece(
        id: _nextId + added.length,
        layers: [pattern],
        position: _freePosition(pattern.bounds, among: [..._pieces, ...added]),
      );
      added.add(piece);
    }
    return added;
  }

  Offset _freePosition(Rect bounds, {List<PaperPiece>? among}) {
    final placed = among ?? _pieces;
    if (placed.isEmpty) return -bounds.center;
    final stocks = paperStocks(placed);
    final boxes = [
      for (final p in placed) p.bounds,
      for (final s in stocks) s.bounds,
    ];
    final singles = stocks.where((s) => s.count == 1).firstOrNull?.bounds;
    final occupied = boxes.reduce((a, b) => a.expandToInclude(b));
    Offset? best;
    var bestExtent = double.infinity;
    // A spaced landing area, not an automatic nesting solution. Choose a
    // compact shelf arrangement so unloading furniture stays legible on phones.
    for (final box in boxes) {
      for (final origin in [
        Offset(box.right + 4, box.top),
        Offset(box.left, box.bottom + 4),
        Offset(box.left - bounds.width - 4, box.top),
        Offset(box.left, box.top - bounds.height - 4),
      ]) {
        final candidate = Rect.fromLTWH(
          origin.dx,
          origin.dy,
          bounds.width,
          bounds.height,
        );
        if (placed.any((p) => p.bounds.inflate(1).overlaps(candidate))) {
          continue;
        }
        final stockBounds = singles?.expandToInclude(candidate) ?? candidate;
        if (stocks.any(
          (s) => s.count != 1 && s.bounds.inflate(1).overlaps(stockBounds),
        )) {
          continue;
        }
        final all = occupied.expandToInclude(candidate);
        final extent = all.longestSide + all.shortestSide * .15;
        if (extent < bestExtent) {
          bestExtent = extent;
          best = origin - bounds.topLeft;
        }
      }
    }
    return best ??
        Offset(occupied.right + 4 - bounds.left, occupied.top - bounds.top);
  }

  void beginEdit() {
    if (_gesture == null) _snapLock = null;
    _gesture ??= List.of(_pieces);
    completed = false;
  }

  void place(int id, {Offset? position, int? turns, bool? mirrored}) {
    if (_gesture == null) beginEdit();
    _pieces = [
      for (final p in _pieces)
        if (p.id == id)
          p.copyWith(position: position, turns: turns, mirrored: mirrored)
        else
          p,
    ];
    error = null;
    notifyListeners();
  }

  void cancelEdit() {
    _snapLock = null;
    if (_gesture != null) _pieces = _gesture!;
    _gesture = null;
    notifyListeners();
  }

  bool finishEdit({StackCandidate? stack}) {
    _snapLock = null;
    final before = _gesture;
    if (before == null) return false;
    _gesture = null;
    if (stack != null && selection != null) {
      final moving = selection!.copyWith(position: stack.position);
      final target = _pieces.where((p) => p.id == stack.target).firstOrNull;
      if (target != null &&
          target.id != moving.id &&
          target.count + moving.count <= 4 &&
          sameCuts(moving.cuts, target.cuts)) {
        final layers = [
          ...target.layers,
          for (final layer in moving.layers)
            layer.transformed((p) => target.inverse(moving.transform(p))),
        ];
        _pieces = [
          for (final p in _pieces)
            if (p.id == target.id)
              target.copyWith(layers: layers)
            else if (p.id != moving.id)
              p,
        ];
        selectedPiece = target.id;
      }
    }
    if (!listEquals(before, _pieces)) {
      _undo.add(before);
      _redo.clear();
    }
    _changed();
    return true;
  }

  bool _hasOverlap() => invalidPieceIds.isNotEmpty;

  /// Positive-area intersections are invalid; shared cutting edges are valid.
  /// Members of a proper stack are one paper piece and are not compared here.
  Set<int> get invalidPieceIds {
    final invalid = overlappingStockIds(_pieces);
    for (var i = 0; i < _pieces.length; i++) {
      for (var j = i + 1; j < _pieces.length; j++) {
        if (!_pieces[i].bounds.overlaps(_pieces[j].bounds)) continue;
        for (final a in _pieces[i].rings) {
          for (final b in _pieces[j].rings) {
            if (ringsOverlap(a, b)) {
              invalid.addAll([_pieces[i].id, _pieces[j].id]);
            }
          }
        }
      }
    }
    return invalid;
  }

  StackCandidate? stackCandidate(PaperPiece moving, double reach) {
    if (!stackSnap) return null;
    for (final target in pieces.reversed) {
      if (target.id == moving.id || target.count + moving.count > 4) continue;
      final shift = target.bounds.center - moving.bounds.center;
      if (shift.distance > reach) continue;
      final position = moving.position + shift;
      if (sameCuts(moving.copyWith(position: position).cuts, target.cuts)) {
        return StackCandidate(target.id, position);
      }
    }
    return null;
  }

  Offset snappedPosition(PaperPiece moving, Offset desired, double reach) {
    final moved = moving.copyWith(position: desired);
    if (geometrySnap) {
      if (_snapPiece != moving.id) _snapLock = null;
      _snapPiece = moving.id;
      _snapLock = snapPaper(moving, pieces, desired, reach, lock: _snapLock);
      if (_snapLock != null) return _snapLock!.position;
    } else {
      _snapLock = null;
    }
    if (!gridSnap) return desired;
    final corner = moved.rings.first.first;
    final spacing = settings.gridSpacing;
    return desired +
        Offset(
          (corner.dx / spacing).round() * spacing - corner.dx,
          (corner.dy / spacing).round() * spacing - corner.dy,
        );
  }

  void rotate(int delta) {
    final piece = selection;
    if (piece == null) return;
    beginEdit();
    place(piece.id, turns: piece.turns + delta);
    finishEdit();
  }

  FoldHit? hitFold(Offset point, double reach) {
    FoldHit? best;
    var distance = reach;
    for (final piece in pieces.reversed) {
      for (final hinge in piece.layers.first.hinges) {
        final face = piece.layers.first.faces.firstWhere(
          (f) => f.id == hinge.a,
        );
        final edge = CutSegment(
          piece.transform(face.ring[hinge.edgeA]),
          piece.transform(face.ring[(hinge.edgeA + 1) % face.ring.length]),
        );
        final d = (closestOnCut(point, edge) - point).distance;
        if (d < distance) {
          distance = d;
          best = FoldHit(piece.id, hinge, edge);
        }
      }
    }
    return best;
  }

  FoldSeparation? cutFold(FoldHit hit, {required double separation}) {
    final piece = pieces.where((p) => p.id == hit.pieceId).firstOrNull;
    if (piece == null || !piece.layers.first.hinges.contains(hit.hinge)) {
      return null;
    }
    final firstFace = piece.layers.first.faces.firstWhere(
      (f) => f.id == hit.hinge.a,
    );
    final a = firstFace.ring[hit.hinge.edgeA],
        b = firstFace.ring[(hit.hinge.edgeA + 1) % firstFace.ring.length];
    final u = (b - a) / (b - a).distance;
    final normal = Offset(-u.dy, u.dx);
    double side(FlatFace f) => dot2(
      f.ring.reduce((a, b) => a + b) / f.ring.length.toDouble() - a,
      normal,
    );
    final reference = side(firstFace);
    final sideA = <UnfoldPattern>[], sideB = <UnfoldPattern>[];
    for (final layer in piece.layers) {
      NetHinge? matching;
      for (final hinge in layer.hinges) {
        final face = layer.faces.firstWhere((f) => f.id == hinge.a);
        final x = face.ring[hinge.edgeA],
            y = face.ring[(hinge.edgeA + 1) % face.ring.length];
        if (((x - a).distance < unfoldEpsilon &&
                (y - b).distance < unfoldEpsilon) ||
            ((x - b).distance < unfoldEpsilon &&
                (y - a).distance < unfoldEpsilon)) {
          matching = hinge;
          break;
        }
      }
      if (matching == null) {
        error = 'Unstack to cut this fold.';
        notifyListeners();
        return null;
      }
      final remaining = layer.hinges.where((h) => h != matching).toList();
      final connected = <String>{matching.a};
      final queue = [matching.a];
      for (var i = 0; i < queue.length; i++) {
        for (final hinge in remaining) {
          final next = hinge.a == queue[i]
              ? hinge.b
              : hinge.b == queue[i]
              ? hinge.a
              : null;
          if (next != null && connected.add(next)) queue.add(next);
        }
      }
      if (connected.contains(matching.b)) return null;
      UnfoldPattern subset(bool included) {
        final faces = layer.faces
            .where((f) => connected.contains(f.id) == included)
            .toList();
        final ids = faces.map((f) => f.id).toSet();
        return UnfoldPattern(
          faces,
          remaining
              .where((h) => ids.contains(h.a) && ids.contains(h.b))
              .toList(),
        );
      }

      final sameSide =
          side(layer.faces.firstWhere((f) => f.id == matching!.a)) * reference >
          0;
      sideA.add(subset(sameSide));
      sideB.add(subset(!sameSide));
    }
    for (final group in [sideA, sideB]) {
      if (group.skip(1).any((p) => !sameCuts(p.cuts, group.first.cuts))) {
        error = 'Unstack to cut this fold.';
        notifyListeners();
        return null;
      }
    }
    final moveA =
        sideA.fold<int>(0, (n, p) => n + p.faces.length) <
        sideB.fold<int>(0, (n, p) => n + p.faces.length);
    final sign = (reference >= 0 ? 1.0 : -1.0) * (moveA ? 1 : -1);
    final worldNormal = piece.transform(a + normal * sign) - piece.transform(a);
    final displacement = worldNormal / worldNormal.distance * separation;
    _remember();
    final retained = piece.copyWith(layers: moveA ? sideB : sideA).centered();
    final moved = PaperPiece(
      id: _nextId++,
      layers: moveA ? sideA : sideB,
      position: piece.position + displacement,
      turns: piece.turns,
      mirrored: piece.mirrored,
    ).centered();
    _pieces = [
      for (final p in pieces)
        if (p.id != piece.id) p,
      retained,
      moved,
    ];
    selectedPiece = moved.id;
    _changed();
    return FoldSeparation(moved.id, displacement);
  }

  void mirror() {
    final piece = selection;
    if (piece == null) return;
    beginEdit();
    place(piece.id, mirrored: !piece.mirrored);
    finishEdit();
  }

  /// Removing a layer preserves the other layers' exact placement and identity.
  /// A partial return splits along the surviving hinge graph, never redraws a net.
  void returnFaces(Set<String> ids) {
    if (!unloaded.any(ids.contains)) return;
    _remember();
    final next = <PaperPiece>[];
    final separated = <PaperPiece>[];
    for (final piece in _pieces) {
      final intact = <UnfoldPattern>[];
      for (final layer in piece.layers) {
        if (!layer.faces.any((f) => ids.contains(f.id))) {
          intact.add(layer);
          continue;
        }
        final remaining = layer.faces
            .where((f) => !ids.contains(f.id))
            .toList();
        final hinges = layer.hinges
            .where((h) => !ids.contains(h.a) && !ids.contains(h.b))
            .toList();
        while (remaining.isNotEmpty) {
          final group = [remaining.removeAt(0)];
          for (var i = 0; i < group.length; i++) {
            final neighbors = remaining
                .where(
                  (f) => hinges.any(
                    (h) =>
                        (h.a == f.id && h.b == group[i].id) ||
                        (h.b == f.id && h.a == group[i].id),
                  ),
                )
                .toList();
            group.addAll(neighbors);
            remaining.removeWhere(neighbors.contains);
          }
          final groupIds = group.map((f) => f.id).toSet();
          final pattern = UnfoldPattern(
            group,
            hinges
                .where((h) => groupIds.contains(h.a) && groupIds.contains(h.b))
                .toList(),
          );
          final fragment = PaperPiece(
            id: _nextId++,
            layers: [pattern],
            position: piece.position,
            turns: piece.turns,
            mirrored: piece.mirrored,
          ).centered();
          if (piece.count > 1) {
            separated.add(fragment);
          } else {
            next.add(fragment);
          }
        }
      }
      if (intact.isNotEmpty) next.add(piece.copyWith(layers: intact));
    }
    _pieces = next;
    for (final fragment in separated) {
      final flat = fragment.layers.first.transformed(fragment.transform);
      _pieces.add(
        PaperPiece(
          id: fragment.id,
          layers: [flat],
          position: _freePosition(flat.bounds),
        ).centered(),
      );
    }
    selectedPiece = null;
    _changed();
  }

  void returnSelection({int? layer}) {
    final piece = selection;
    if (piece == null) return;
    final layers = layer == null ? piece.layers : [piece.layers[layer]];
    returnFaces({
      for (final l in layers)
        for (final f in l.faces) f.id,
    });
  }

  void unstack() {
    final piece = selection;
    if (piece == null || piece.count < 2) return;
    _remember();
    _pieces = [
      for (final p in pieces)
        if (p.id == piece.id) p.copyWith(layers: [piece.layers.first]) else p,
    ];
    for (final layer in piece.layers.skip(1)) {
      final flat = layer.transformed(piece.transform);
      _pieces.add(
        PaperPiece(
          id: _nextId++,
          layers: [flat],
          position: _freePosition(flat.bounds),
        ).centered(),
      );
    }
    _changed();
  }

  void split() {
    final piece = selection;
    if (piece == null ||
        piece.count != 1 ||
        piece.layers.first.faces.length < 2) {
      return;
    }
    _remember();
    _pieces = pieces.where((p) => p.id != piece.id).toList();
    for (final face in piece.layers.first.faces) {
      _pieces.add(
        PaperPiece(
          id: _nextId++,
          layers: [
            UnfoldPattern([face], []),
          ],
          position: piece.position,
          turns: piece.turns,
          mirrored: piece.mirrored,
        ).centered(),
      );
    }
    selectedPiece = null;
    _changed();
  }

  void undo() {
    if (editing) cancelEdit();
    if (!canUndo) return;
    _redo.add(List.of(_pieces));
    _pieces = _undo.removeLast();
    _clearSelection();
    _changed();
  }

  void redo() {
    if (editing) cancelEdit();
    if (!canRedo) return;
    _undo.add(List.of(_pieces));
    _pieces = _redo.removeLast();
    _clearSelection();
    _changed();
  }

  void _clearSelection() {
    selectedFaces.clear();
    _currentFace = null;
    _pinnedFace = null;
    selectionParents.clear();
    selectedPiece = null;
  }

  void _remember() {
    if (editing) cancelEdit();
    _undo.add(List.of(_pieces));
    _redo.clear();
  }

  void _changed() {
    error = null;
    completed = false;
    notifyListeners();
  }

  void craft() {
    if (canCraft) {
      completed = true;
      if (bestCost == null || score.cost < bestCost!) bestCost = score.cost;
      notifyListeners();
    }
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'craft': model.craft.name,
    'best': bestCost,
    'snaps': [gridSnap, geometrySnap, stackSnap],
    'pieces': [
      for (final p in pieces)
        {
          'id': p.id,
          'position': [p.position.dx, p.position.dy],
          'turns': p.turns,
          'mirrored': p.mirrored,
          'layers': [
            for (final l in p.layers)
              {
                'faces': [
                  for (final f in l.faces)
                    {
                      'id': f.id,
                      'ring': [
                        for (final v in f.ring) [v.dx, v.dy],
                      ],
                    },
                ],
                'hinges': [
                  for (final h in l.hinges) [h.a, h.b, h.edgeA, h.edgeB],
                ],
              },
          ],
        },
    ],
  };

  void restore(Map<String, dynamic> data) {
    if (data['version'] != 1 || data['craft'] != model.craft.name) {
      throw const FormatException('Unsupported crafting save.');
    }
    Offset point(dynamic p) {
      final x = (p[0] as num).toDouble(), y = (p[1] as num).toDouble();
      if (!x.isFinite || !y.isFinite) {
        throw const FormatException('Invalid paper position.');
      }
      return Offset(x, y);
    }

    final ids = <String>{}, pieceIds = <int>{};
    final restored = <PaperPiece>[];
    for (final raw in data['pieces'] as List) {
      final layers = <UnfoldPattern>[];
      for (final layer in raw['layers'] as List) {
        final faces = <FlatFace>[];
        for (final f in layer['faces'] as List) {
          final id = f['id'] as String, source = model.byId[f['id']];
          final ring = (f['ring'] as List).map(point).toList();
          if (source == null ||
              !ids.add(id) ||
              ring.length != source.vertices.length) {
            throw const FormatException('Invalid saved face.');
          }
          for (var i = 0; i < ring.length; i++) {
            if (((ring[i] - ring[(i + 1) % ring.length]).distance -
                        (source.vertices[i] -
                                source.vertices[(i + 1) % ring.length])
                            .length)
                    .abs() >
                unfoldEpsilon) {
              throw const FormatException('Invalid saved face dimensions.');
            }
          }
          faces.add(FlatFace(id, ring));
        }
        if (faces.isEmpty) throw const FormatException('Empty paper pattern.');
        final hinges = <NetHinge>[];
        for (final h in layer['hinges'] as List) {
          final a = faces.where((f) => f.id == h[0]).firstOrNull,
              b = faces.where((f) => f.id == h[1]).firstOrNull;
          if (a == null ||
              b == null ||
              h[2] is! int ||
              h[3] is! int ||
              h[2] < 0 ||
              h[2] >= a.ring.length ||
              h[3] < 0 ||
              h[3] >= b.ring.length ||
              sharedEdge(model.byId[a.id]!, model.byId[b.id]!) !=
                  (h[2], h[3])) {
            throw const FormatException('Invalid saved fold.');
          }
          hinges.add(NetHinge(h[0], h[1], h[2], h[3]));
        }
        layers.add(UnfoldPattern(faces, hinges));
      }
      final id = raw['id'] as int;
      if (!pieceIds.add(id) ||
          layers.isEmpty ||
          layers.length > 4 ||
          layers.skip(1).any((l) => !sameCuts(layers.first.cuts, l.cuts))) {
        throw const FormatException('Invalid saved stack.');
      }
      restored.add(
        PaperPiece(
          id: id,
          layers: layers,
          position: point(raw['position']),
          turns: raw['turns'] as int,
          mirrored: raw['mirrored'] as bool,
        ),
      );
    }
    _pieces = restored;
    _nextId = pieceIds.fold(0, (a, b) => a > b ? a : b) + 1;
    final best = data['best'];
    bestCost = best is num && best.isFinite && best >= 0
        ? best.toDouble()
        : null;
    final snaps = data['snaps'];
    if (snaps is List && snaps.length == 3 && snaps.every((v) => v is bool)) {
      gridSnap = snaps[0];
      geometrySnap = snaps[1];
      stackSnap = snaps[2];
    }
    _undo.clear();
    _redo.clear();
    _gesture = null;
    _clearSelection();
    _changed();
  }
}
