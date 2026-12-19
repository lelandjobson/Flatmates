import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/unfold_crafting/settings.dart';
import 'package:flatmates/unfold_crafting/geometry.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/net.dart';
import 'package:flatmates/unfold_crafting/session.dart';
import 'package:flatmates/unfold_crafting/store.dart';

void main() {
  test(
    'one pin allows revisiting while peeled faces cannot be selected again',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      final first = s.model.faces.first.id;
      s.visitFace(first);
      s.togglePin();
      final second = s.graph.neighbors[first]!.keys.first;
      s.visitFace(second);
      final third = s.graph.neighbors[second]!.keys.firstWhere(
        (id) => id != first && !s.graph.neighbors[first]!.containsKey(id),
      );
      s.visitFace(third);
      final parents = Map.of(s.selectionParents),
          selected = Set.of(s.selectedFaces);
      final preview = s.preview();
      expect(s.visitFace(second), isFalse);
      expect(s.visitFace(first), isTrue);
      expect(s.cursorFace, first);
      expect(s.lastAddedFace, third);
      expect(s.selectionParents, parents);
      expect(s.selectedFaces, selected);
      expect(
        s.preview().map((p) => p.hinges.length),
        preview.map((p) => p.hinges.length),
      );
      s.unload();
      expect(s.visitFace(first), isFalse);
      expect(s.cursorFace, isNull);
      expect(s.pinnedFace, isNull);
    },
  );

  test(
    'joined-pattern points reward groups and track split, return and undo',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      s.visitFace(s.model.faces.first.id);
      s.visitFace(s.unselectedAdjacentFaces.first);
      s.visitFace(s.unselectedAdjacentFaces.first);
      final patterns = s.preview();
      expect(patterns.length, 1);
      expect(s.pendingPoints, 90);
      s.unload();
      expect(s.joinPoints, 90);
      s.split();
      expect(s.joinPoints, 30);
      s.undo();
      expect(s.joinPoints, 90);
      s.returnFaces(s.unloaded);
      expect(s.joinPoints, 0);
      s.undo();
      expect(s.joinPoints, 90);
    },
  );

  test(
    'isolated facets exclude selected faces and track removed neighbors',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      final remaining = s.model.faces.first.id;
      s.selectFaces(
        s.model.faces.map((f) => f.id).where((id) => id != remaining),
      );
      s.unload();
      expect(s.remainingFaces, 1);
      expect(s.isolatedFaces, [remaining]);
      s.visitFace(remaining);
      expect(s.candidateFaces, isEmpty);
      expect(s.isolatedFaces, isEmpty);
      s.unload();
      expect(s.remainingFaces, 0);
    },
  );

  test(
    'face walks preserve chosen seams, revisit branches, enforce cap and restore visibility',
    () {
      final s = UnfoldSession(UnfoldCraft.chair);
      final first = s.model.faces.first.id;
      expect(s.visitFace(first), isTrue);
      s.togglePin();
      final next = s.graph.neighbors[first]!.keys.first;
      expect(s.visitFace(next), isTrue);
      expect(s.selectionParents[next], first);
      expect(s.visitFace(first), isTrue);
      final branch = s.unselectedAdjacentFaces.first;
      expect(s.visitFace(branch), isTrue);
      expect(s.selectedFaces.length, 3);
      expect(s.lastAddedFace, branch);
      expect(
        s.preview().expand((p) => p.hinges).map((h) => (h.a, h.b)).toSet(),
        {(first, next), (first, branch)},
      );
      final island = s.model.faces
          .firstWhere((f) => f.part != s.model.byId[first]!.part)
          .id;
      expect(s.visitFace(island), isFalse);
      expect(
        s.faceOpacities[island],
        lessThanOrEqualTo(s.settings.contextOpacity),
      );
      expect(s.faceOpacities[branch], 1);
      expect(s.faceOpacities[first], 1);
      s.settings.maxFaces = 2;
      s.applySelectionLimit();
      expect(s.currentFace, next);
      final third = s.graph.neighbors[next]!.keys.firstWhere(
        (id) => !s.selectedFaces.contains(id),
      );
      expect(s.visitFace(third), isFalse);
      expect(s.error, contains('2'));
      final ids = Set.of(s.selectedFaces);
      s.unload();
      expect(s.unloaded, ids);
      expect(s.faceOpacities, isEmpty);
      s.returnFaces(ids);
      expect(s.unloaded, isEmpty);
    },
  );

  test(
    'graph fade retains the starting region and nearby islands are context only',
    () {
      SourceFace square(int i, String part) => SourceFace('$part/$i', part, [
        Vector3(i.toDouble(), 0, 0),
        Vector3(i + 1.0, 0, 0),
        Vector3(i + 1.0, 1, 0),
        Vector3(i.toDouble(), 1, 0),
      ]);
      final s = UnfoldSession.fromModel(
        UnfoldModel(UnfoldCraft.pillow, [
          for (var i = 0; i < 7; i++) square(i, 'strip'),
          square(0, 'island'),
        ]),
      );
      s.visitFace('strip/0');
      expect(s.graph.distances('strip/0')['strip/6'], 6);
      expect(s.faceOpacities['strip/4'], closeTo(.2, 1e-8));
      expect(s.faceOpacities['strip/5'], 0);
      expect(s.faceOpacities['strip/6'], 0);
      s.settings.focusRange = 12;
      expect(s.faceOpacities['island/0'], .35);
      expect(s.visitFace('island/0'), isFalse);
      for (var i = 1; i < 7; i++) {
        s.visitFace('strip/$i');
      }
      expect(s.faceOpacities['strip/0'], lessThan(.1));
      expect(s.faceOpacities['island/0'], .35);
      s.settings.contextOpacity = 0;
      expect(s.faceOpacities['island/0'], 0);
    },
  );

  test('walks cut an overlapping prescribed hinge without losing faces', () {
    // Three coincident panels sharing an edge: unfolding the third back across
    // that same edge would overlap the first panel.
    final points = [
      Vector3(0, 0, 0),
      Vector3(1, 0, 0),
      Vector3(1, 1, 0),
      Vector3(0, 1, 0),
    ];
    final faces = [
      for (var i = 0; i < 3; i++) SourceFace('$i', 'shell', points),
    ];
    final nets = unfoldWalk(faces, {'1': '0', '2': '1'});
    expect(nets.length, 2);
    expect(nets.expand((n) => n.faces).map((f) => f.id).toSet(), {
      '0',
      '1',
      '2',
    });
    expect(nets.first.hinges.single.a, '0');
    for (final net in nets) {
      for (var i = 0; i < net.faces.length; i++) {
        for (final other in net.faces.skip(i + 1)) {
          expect(ringsOverlap(net.faces[i].ring, other.ring), isFalse);
        }
      }
    }
  });

  test('selection is capped at 16 by default and can be changed safely', () {
    final s = UnfoldSession(UnfoldCraft.chair);
    final ids = s.model.faces.map((f) => f.id).toList();
    s.selectFaces(ids);
    expect(s.selectedFaces.length, 16);
    expect(s.error, contains('16'));
    s.selectFace(ids.last);
    expect(s.selectedFaces.length, 16);
    s.selectFace(ids.first);
    expect(s.selectedFaces.length, 15);
    s.selectFace(ids.last);
    expect(s.selectedFaces.length, 16);
    s.settings.maxFaces = 4;
    s.applySelectionLimit();
    expect(s.selectedFaces.length, 4);
    s.settings.maxFaces = 32;
    s.selectFaces(ids);
    expect(s.selectedFaces.length, 32);
    final selected = Set.of(s.selectedFaces);
    s.unload();
    expect(s.unloaded, selected);
  });

  test(
    'a connected selection without a valid full net splits without losing faces',
    () {
      final vertices = [
        Vector3(0, 0, 0),
        Vector3(1, 0, 0),
        Vector3(1, 1, 0),
        Vector3(0, 1, 0),
      ];
      // Three coincident panels sharing an edge cannot all retain that hinge
      // without planar overlap. Exercise the fallback, not just cuboid nets.
      final faces = [
        for (var i = 0; i < 3; i++) SourceFace('panel-$i', 'part', vertices),
      ];
      expect(faceComponents(faces).length, 1);
      expect(unfoldFaces(faces), isNull);
      final patterns = unfoldSelection(faces);
      expect(patterns.length, 2);
      expect(
        patterns.expand((p) => p.faces).map((f) => f.id).toSet(),
        faces.map((f) => f.id).toSet(),
      );
      for (final pattern in patterns) {
        for (var i = 0; i < pattern.faces.length; i++) {
          for (var j = i + 1; j < pattern.faces.length; j++) {
            expect(
              ringsOverlap(pattern.faces[i].ring, pattern.faces[j].ring),
              isFalse,
            );
          }
        }
      }
    },
  );

  test('interaction settings persist independently of craft saves', () async {
    final dir = await Directory.systemTemp.createTemp('unfold-settings-');
    addTearDown(() => dir.delete(recursive: true));
    final settings = UnfoldSettings()
      ..maxFaces = 24
      ..isolatedPauseMs = 1200
      ..isolatedDelayMs = 300
      ..currentOnlyPreview = false
      ..volumetricCombos = true
      ..firstFaceZoom = 1.25
      ..invertOrbit = false
      ..invertPan = false
      ..faceTargeting = FaceTargeting.normals
      ..rotationStep = 30
      ..gridSpacing = 1
      ..ghostVertices = false
      ..ghostVertexSize = 6
      ..ghostVertexTone = GhostTone.blue
      ..ghostEdges = false
      ..ghostEdgeWidth = 2
      ..ghostEdgeOpacity = .5
      ..ghostEdgeTone = GhostTone.amber
      ..ghostEdgeStyle = GhostEdgeStyle.dashed
      ..animationMs = 0;
    settings.breakawayUnfold = true;
    settings.breakawayPush = true;
    final store = UnfoldStore(dir);
    await store.saveSettings(settings.toJson());
    final loaded = UnfoldSettings()..restore((await store.loadSettings())!);
    expect(loaded.toJson(), settings.toJson());
    loaded.restore({'maxFaces': -20, 'rotationStep': 7, 'blur': double.nan});
    expect(loaded.maxFaces, 1);
    expect(loaded.rotationStep, 15);
    expect(loaded.blur, 4);
    expect(loaded.ghostEdges, isTrue);
    expect(loaded.ghostVertices, isTrue);
    expect(loaded.ghostEdgeStyle, GhostEdgeStyle.solid);
    expect(loaded.breakawayUnfold, isFalse);
    expect(loaded.breakawayPush, isFalse);
    expect(loaded.volumetricCombos, isFalse);
    expect(loaded.invertOrbit, isTrue);
    expect(loaded.invertPan, isTrue);
    expect(loaded.firstFaceZoom, .8);
    expect(loaded.faceTargeting, FaceTargeting.reticle);
    loaded.restore({'firstFaceZoom': double.nan});
    expect(loaded.firstFaceZoom, .8);
    loaded.restore({'firstFaceZoom': 10});
    expect(loaded.firstFaceZoom, 1.5);
  });

  List<PaperPiece> unloadAll(UnfoldSession s) {
    s.settings.maxFaces = 64;
    s.selectFaces(s.model.faces.map((f) => f.id));
    return s.unload();
  }

  void stackOnto(UnfoldSession s, PaperPiece source, PaperPiece target) {
    s.selectPiece(source.id);
    s.beginEdit();
    s.place(
      source.id,
      position: source.position + target.bounds.center - source.bounds.center,
    );
    final candidate = s.stackCandidate(s.selection!, 1);
    expect(candidate, isNotNull);
    expect(s.finishEdit(stack: candidate), isTrue);
  }

  void separateStocks(UnfoldSession session) {
    var left = 0.0;
    session.beginEdit();
    for (final stock in paperStocks(session.pieces)) {
      final shift = Offset(left - stock.bounds.left, -stock.bounds.top);
      for (final p in stock.pieces) {
        session.place(p.id, position: p.position + shift);
      }
      left += stock.bounds.width + 8;
    }
    session.finishEdit();
  }

  test('preview placement is pure and exactly matches unload', () {
    final s = UnfoldSession(UnfoldCraft.chair);
    s.selectFaces(
      s.model.faces.where((f) => f.part == 'seat').map((f) => f.id),
    );
    s.unload();
    s.selectFaces(
      s.model.faces.where((f) => f.part == 'back').map((f) => f.id),
    );
    final before = jsonEncode(s.toJson());
    final preview = s.previewPlacement(s.preview());
    expect(preview, isNotEmpty);
    expect(jsonEncode(s.toJson()), before);
    for (final p in preview) {
      expect(
        s.pieces.any((existing) => existing.bounds.overlaps(p.bounds)),
        isFalse,
      );
    }
    final actual = s.unload();
    expect(actual.map((p) => p.position), preview.map((p) => p.position));
    expect(actual.map((p) => p.id), preview.map((p) => p.id));
  });

  test(
    'scissors move only the smaller side, preserve vertices, and undo atomically',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      unloadAll(s);
      s.rotate(2);
      s.mirror();
      final piece = s.pieces.single, pattern = s.pieces.single.layers.first;
      final leaf = pattern.faces.firstWhere(
        (f) =>
            pattern.hinges.where((h) => h.a == f.id || h.b == f.id).length == 1,
      );
      final hinge = pattern.hinges.firstWhere(
        (h) => h.a == leaf.id || h.b == leaf.id,
      );
      final face = pattern.faces.firstWhere((f) => f.id == hinge.a);
      final midpoint =
          (piece.transform(face.ring[hinge.edgeA]) +
              piece.transform(
                face.ring[(hinge.edgeA + 1) % face.ring.length],
              )) /
          2;
      final hit = s.hitFold(midpoint, .01)!;
      final before = jsonEncode(s.toJson());
      final cut = s.cutFold(hit, separation: 1.5)!;
      final retained = s.pieces.firstWhere((p) => p.id == piece.id);
      final moved = s.pieces.firstWhere((p) => p.id == cut.movedId);
      expect(retained.layers.single.faces.length, 5);
      expect(moved.layers.single.faces.single.id, leaf.id);
      expect(cut.displacement.distance, closeTo(1.5, 1e-6));
      for (final fragment in s.pieces) {
        for (final f in fragment.layers.single.faces) {
          final old = pattern.faces.firstWhere(
            (original) => original.id == f.id,
          );
          for (var i = 0; i < f.ring.length; i++) {
            final delta =
                fragment.transform(f.ring[i]) - piece.transform(old.ring[i]);
            expect(
              (delta -
                      (fragment.id == cut.movedId
                          ? cut.displacement
                          : Offset.zero))
                  .distance,
              lessThan(1e-6),
            );
          }
        }
      }
      final leafCenter =
          leaf.ring.reduce((a, b) => a + b) / leaf.ring.length.toDouble();
      expect(
        dot2(cut.displacement, piece.transform(leafCenter) - midpoint),
        greaterThan(0),
      );
      final after = jsonEncode(s.toJson());
      s.undo();
      expect(jsonEncode(s.toJson()), before);
      s.redo();
      expect(jsonEncode(s.toJson()), after);
    },
  );

  test('scissors cut matching folds through a stack without losing layers', () {
    final s = UnfoldSession(UnfoldCraft.table);
    for (final part in ['leg-0-0', 'leg-0-1']) {
      s.selectFaces(
        s.model.faces.where((f) => f.part == part).map((f) => f.id),
      );
      s.unload();
    }
    stackOnto(s, s.pieces.last, s.pieces.first);
    final p = s.pieces.single, h = s.pieces.single.layers.first.hinges.first;
    final f = p.layers.first.faces.firstWhere((f) => f.id == h.a);
    final a = p.transform(f.ring[h.edgeA]),
        b = p.transform(f.ring[(h.edgeA + 1) % f.ring.length]);
    final cut = s.cutFold(FoldHit(p.id, h, CutSegment(a, b)), separation: 1)!;
    expect(s.pieces.length, 2);
    expect(s.pieces.every((p) => p.count == 2), isTrue);
    expect(s.unloaded.length, 12);
    expect(s.pieces.any((p) => p.id == cut.movedId), isTrue);
  });

  test('a fifth matching layer cannot join a four-layer stack', () {
    final s = UnfoldSession(UnfoldCraft.table);
    final faces = s.model.faces
        .where(
          (f) =>
              f.id.startsWith('leg') &&
              (f.id.endsWith('/top') || f.id.endsWith('/bottom')),
        )
        .take(5)
        .toList();
    for (final face in faces) {
      s.selectFace(face.id);
      s.unload();
    }
    final pieces = s.pieces;
    for (final piece in pieces.skip(1).take(3)) {
      stackOnto(s, piece, s.pieces.first);
    }
    final target = s.pieces.first, fifth = s.pieces.last;
    expect(target.count, 4);
    final before = jsonEncode(s.toJson());
    s.selectPiece(fifth.id);
    s.beginEdit();
    s.place(
      fifth.id,
      position: fifth.position + target.bounds.center - fifth.bounds.center,
    );
    expect(s.stackCandidate(s.selection!, 1), isNull);
    expect(s.finishEdit(), isTrue);
    expect(s.pieces.map((p) => p.count), [4, 1]);
    expect(s.invalidPieceIds, containsAll([target.id, fifth.id]));
    s.undo();
    expect(jsonEncode(s.toJson()), before);
  });

  UnfoldPattern rectangle(String id, double w, double h) => UnfoldPattern([
    FlatFace(id, [Offset.zero, Offset(w, 0), Offset(w, h), Offset(0, h)]),
  ], []);

  for (final craft in UnfoldCraft.values) {
    test(
      '${craft.label}: complete nets preserve lengths, ownership, and returns',
      () {
        final s = UnfoldSession(craft);
        final added = unloadAll(s);
        expect(added, isNotEmpty);
        expect(s.error, isNull);
        expect(s.canCraft, isTrue);
        expect(s.unloaded.length, s.model.faces.length);
        final ids = [
          for (final p in added)
            for (final l in p.layers)
              for (final f in l.faces) f.id,
        ];
        expect(ids.toSet().length, ids.length);
        for (final p in added) {
          final pattern = p.layers.single;
          expect(pattern.hinges.length, pattern.faces.length - 1);
          for (final face in pattern.faces) {
            final source = s.model.byId[face.id]!;
            for (var i = 0; i < face.ring.length; i++) {
              final j = (i + 1) % face.ring.length;
              expect(
                (face.ring[i] - face.ring[j]).distance,
                closeTo((source.vertices[i] - source.vertices[j]).length, 1e-7),
              );
            }
          }
          for (var i = 0; i < pattern.faces.length; i++) {
            for (var j = i + 1; j < pattern.faces.length; j++) {
              expect(
                ringsOverlap(pattern.faces[i].ring, pattern.faces[j].ring),
                isFalse,
              );
            }
          }
        }
        final before = jsonEncode(s.toJson());
        s.selectPiece(added.first.id);
        s.returnSelection();
        expect(s.unloaded.length, lessThan(s.model.faces.length));
        expect(s.canCraft, isFalse);
        s.undo();
        expect(jsonEncode(s.toJson()), before);
        s.redo();
        expect(s.canCraft, isFalse);
      },
    );
  }

  test(
    'every nonempty pillow face selection produces valid component nets',
    () {
      final model = UnfoldModel.furniture(UnfoldCraft.pillow);
      for (var mask = 1; mask < (1 << model.faces.length); mask++) {
        final faces = [
          for (var i = 0; i < model.faces.length; i++)
            if (mask & (1 << i) != 0) model.faces[i],
        ];
        for (final group in faceComponents(faces)) {
          final net = unfoldFaces(group);
          expect(net, isNotNull, reason: 'mask $mask');
          expect(net!.faces.length, group.length);
        }
      }
    },
  );

  test(
    'shared full and partial edges count once, including inner separators',
    () {
      final a = PaperPiece(id: 1, layers: [rectangle('a', 2, 2)]);
      final b = PaperPiece(
        id: 2,
        layers: [rectangle('b', 2, 2)],
        position: const Offset(2, 0),
      );
      final adjacent = CraftScore.measure([a, b]);
      expect(adjacent.paper, 8);
      expect(adjacent.cutLength, 14); // Outer perimeter 12 + separator 2.
      expect(adjacent.straightCuts, 5);
      final partial = CraftScore.measure([
        a,
        b.copyWith(position: const Offset(2, 1)),
      ]);
      expect(partial.cutLength, 15);
      expect(partial.paper, 12);
      expect(partial.pieces, 2);
    },
  );

  test(
    'paper stocks group by layer count and reject intersecting stock rectangles',
    () {
      PaperPiece square(int id, int count, Offset position) => PaperPiece(
        id: id,
        position: position,
        layers: List.generate(count, (i) => rectangle('$id/$i', 2, 2)),
      );
      final a = square(1, 2, Offset.zero), b = square(2, 2, const Offset(4, 0));
      final c = square(3, 3, const Offset(2, 0));
      expect(paperStocks([a, b, c]).map((s) => s.count), [2, 3]);
      expect(paperStocks([a, b, c]).first.pieces.length, 2);
      // No polygons overlap, but the triple stack is inside the double stock's gap.
      expect(ringsOverlap(a.rings.first, c.rings.first), isFalse);
      expect(ringsOverlap(b.rings.first, c.rings.first), isFalse);
      expect(overlappingStockIds([a, b, c]), {1, 2, 3});
      final separate = c.copyWith(position: const Offset(6, 0));
      expect(overlappingStockIds([a, b, separate]), isEmpty);
      final score = CraftScore.measure([a, b, separate]);
      expect(score.paper, 36);
      expect(score.pieces, 7);
      final adjacent = CraftScore.measure([
        a,
        b.copyWith(position: const Offset(2, 0)),
      ]);
      expect(adjacent.paper, 16);
      expect(adjacent.cutLength, 14);
    },
  );

  test(
    'collinear union handles reversed, rotated, overlapping and gapped cuts',
    () {
      Offset rotate(Offset p) => Offset(
        p.dx * math.cos(math.pi / 12) - p.dy * math.sin(math.pi / 12),
        p.dx * math.sin(math.pi / 12) + p.dy * math.cos(math.pi / 12),
      );
      final cuts = mergeCuts([
        CutSegment(rotate(Offset.zero), rotate(const Offset(3, 0))),
        CutSegment(rotate(const Offset(5, 0)), rotate(const Offset(2, 0))),
        CutSegment(rotate(const Offset(6, 0)), rotate(const Offset(7, 0))),
        const CutSegment(Offset.zero, Offset.zero),
      ]);
      expect(cuts.length, 2);
      expect(cuts.fold(0.0, (n, s) => n + s.length), closeTo(6, 1e-7));
    },
  );

  test(
    'four matching legs stack, charge four layers, and preserve physical pieces',
    () {
      final s = UnfoldSession(UnfoldCraft.table);
      unloadAll(s);
      final legs = s.pieces
          .where((p) => p.layers.first.faces.first.id.startsWith('leg'))
          .toList();
      expect(legs.length, 4);
      final targetId = legs.first.id;
      for (final leg in legs.skip(1)) {
        stackOnto(s, leg, s.pieces.firstWhere((p) => p.id == targetId));
      }
      final stack = s.pieces.firstWhere((p) => p.id == targetId);
      expect(stack.count, 4);
      expect(s.score.pieces, 5);
      final score = CraftScore.measure([stack]);
      expect(
        score.paper,
        closeTo(stack.bounds.width * stack.bounds.height * 4, 1e-6),
      );
      expect(
        score.cutLength,
        closeTo(
          CraftScore.measure([
            stack.copyWith(layers: [stack.layers.first]),
          ]).cutLength,
          1e-6,
        ),
      );
      expect(s.canCraft, isTrue);
      final before = jsonEncode(s.toJson());
      s.unstack();
      expect(s.pieces.length, 5);
      s.undo();
      expect(jsonEncode(s.toJson()), before);
      s.returnSelection(); // Undo clears selection; no accidental return.
      expect(s.canCraft, isTrue);
      s.selectPiece(targetId);
      s.returnSelection(layer: 2);
      expect(s.pieces.firstWhere((p) => p.id == targetId).count, 3);
      expect(s.unloaded.length, s.model.faces.length - 6);
    },
  );

  test(
    'partial return from a stacked pattern separates remaining fragments',
    () {
      final s = UnfoldSession(UnfoldCraft.table);
      unloadAll(s);
      final legs = s.pieces
          .where((p) => p.layers.first.faces.first.id.startsWith('leg'))
          .toList();
      stackOnto(s, legs[1], legs[0]);
      separateStocks(s);
      final target = s.selection!;
      final returned = target.layers[1].faces.first.id;
      s.returnFaces({returned});
      expect(s.unloaded.contains(returned), isFalse);
      expect(s.unloaded.length, s.model.faces.length - 1);
      expect(s.pieces.every((p) => p.count == 1), isTrue);
      final all = [
        for (final p in s.pieces)
          for (final l in p.layers)
            for (final f in l.faces) f.id,
      ];
      expect(all.toSet().length, all.length);
      s.undo();
      expect(s.canCraft, isTrue);
    },
  );

  test(
    'overlaps persist, save, and undo while cancelled edits restore layout',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      unloadAll(s);
      s.split();
      final before = jsonEncode(s.toJson());
      final a = s.pieces.first, b = s.pieces[1];
      s.selectPiece(a.id);
      s.beginEdit();
      s.place(a.id, position: a.position + b.bounds.center - a.bounds.center);
      expect(s.finishEdit(), isTrue);
      expect(s.error, isNull);
      expect(s.invalidPieceIds, containsAll([a.id, b.id]));
      expect(s.canCraft, isFalse);
      final overlapping = jsonEncode(s.toJson());
      final restored = UnfoldSession(UnfoldCraft.pillow)..restore(s.toJson());
      expect(restored.invalidPieceIds, s.invalidPieceIds);
      expect(jsonEncode(restored.toJson()), overlapping);
      s.beginEdit();
      s.place(a.id, position: const Offset(100, 100));
      s.cancelEdit();
      expect(jsonEncode(s.toJson()), overlapping);
      s.undo();
      expect(jsonEncode(s.toJson()), before);
      expect(s.invalidPieceIds, isEmpty);
      expect(s.canCraft, isTrue);
      s.redo();
      expect(jsonEncode(s.toJson()), overlapping);
      expect(s.canCraft, isFalse);
    },
  );

  test('rotation, reflection, and partial return retain correspondence', () {
    final s = UnfoldSession(UnfoldCraft.pillow);
    final p = unloadAll(s).single;
    s.selectPiece(p.id);
    s.rotate(1);
    s.mirror();
    final transformed = s.selection!;
    for (final point in transformed.layers.first.faces.expand((f) => f.ring)) {
      expect(
        (transformed.inverse(transformed.transform(point)) - point).distance,
        lessThan(1e-7),
      );
    }
    final face = transformed.layers.first.faces.first.id;
    s.returnFaces({face});
    expect(s.unloaded.length, 5);
    s.selectFaces([face]);
    s.unload();
    expect(s.canCraft, isTrue);
  });

  test(
    'saves round-trip stacks and best scores; queued writes are atomic',
    () async {
      final dir = await Directory.systemTemp.createTemp('unfold-test-');
      addTearDown(() => dir.delete(recursive: true));
      final s = UnfoldSession(UnfoldCraft.table);
      unloadAll(s);
      final legs = s.pieces
          .where((p) => p.layers.first.faces.first.id.startsWith('leg'))
          .toList();
      stackOnto(s, legs[1], legs[0]);
      separateStocks(s);
      s.craft();
      final store = UnfoldStore(dir), snapshot = s.toJson();
      await Future.wait([
        store.save(UnfoldCraft.table, snapshot),
        store.save(UnfoldCraft.table, snapshot),
      ]);
      final restored = UnfoldSession(UnfoldCraft.table)
        ..restore((await store.load(UnfoldCraft.table))!);
      expect(jsonEncode(restored.toJson()), jsonEncode(snapshot));
      expect(restored.canCraft, isTrue);
      expect(restored.bestCost, s.score.cost);
      expect(await File('${dir.path}/table.json.pending').exists(), isFalse);
    },
  );
}
