import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/unfold_crafting/fused_geometry.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/net.dart';
import 'package:flatmates/unfold_crafting/peel.dart';
import 'package:flatmates/unfold_crafting/session.dart';
import 'package:flatmates/unfold_crafting/volumes.dart';

void main() {
  for (final (source, craft, partCount) in [
    (UnfoldCraft.chair, UnfoldCraft.fusedChair, 6),
    (UnfoldCraft.table, UnfoldCraft.fusedTable, 5),
    (UnfoldCraft.bed, UnfoldCraft.fusedBed, 6),
  ]) {
    test(
      '${craft.label} is a watertight outward-facing union of its original parts',
      () {
        final original = UnfoldModel.furniture(source);
        final fused = UnfoldModel.furniture(craft);
        expect(fused.min, original.min);
        expect((fused.max - original.max).length, lessThan(1e-8));
        expect(fused.faces.map((f) => f.part).toSet(), {craft.label});
        final volume = CraftVolume.closed(fused.faces);
        expect(volume, isNotNull);
        final originals = closedVolumes(original.faces);
        expect(originals.length, partCount);
        final graph = FaceGraph(fused.faces);
        expect(
          graph.distances(fused.faces.first.id).length,
          fused.faces.length,
        );
        final boxes = originals.map((v) {
          final min = v.vertices.first.clone(), max = min.clone();
          for (final p in v.vertices) {
            for (var a = 0; a < 3; a++) {
              if (p[a] < min[a]) min[a] = p[a];
              if (p[a] > max[a]) max[a] = p[a];
            }
          }
          return (min: min, max: max);
        }).toList();
        // Independent inclusion-exclusion accounts for the bed headboard
        // intersecting its mattress and rear legs, not just touching them.
        var expectedVolume = 0.0;
        for (var mask = 1; mask < (1 << boxes.length); mask++) {
          final subset = [
            for (var i = 0; i < boxes.length; i++)
              if (mask & (1 << i) != 0) boxes[i],
          ];
          var overlap = 1.0;
          for (var axis = 0; axis < 3; axis++) {
            overlap *= math.max(
              0.0,
              subset.map((b) => b.max[axis]).reduce(math.min) -
                  subset.map((b) => b.min[axis]).reduce(math.max),
            );
          }
          expectedVolume += subset.length.isOdd ? overlap : -overlap;
        }
        expect(volume!.volume, closeTo(expectedVolume, 1e-7));
        bool inside(Vector3 point) => boxes.any(
          (b) => [
            0,
            1,
            2,
          ].every((a) => point[a] > b.min[a] && point[a] < b.max[a]),
        );
        for (final face in fused.faces) {
          expect(face.normal.length, closeTo(1, 1e-9));
          expect(inside(face.center + face.normal * .001), isFalse);
          // All retained surface patches border solid on their inward side.
          // The centroid can fall on a former box contact plane, so sample off-axis.
          final sample = face.center * .731 + face.vertices.first * .269;
          expect(inside(sample - face.normal * .001), isTrue);
          expect(graph.neighbors[face.id]!.length, greaterThanOrEqualTo(3));
        }
        // Each neighboring pair has exactly one explicit hinge segment; no fake
        // repeated cuts caused by redundant subdivisions on a shared boundary.
        for (var i = 0; i < fused.faces.length; i++) {
          for (final b in fused.faces.skip(i + 1)) {
            final a = fused.faces[i];
            var shared = 0;
            for (var e = 0; e < a.vertices.length; e++) {
              for (var f = 0; f < b.vertices.length; f++) {
                if (a.vertices[e] == b.vertices[(f + 1) % b.vertices.length] &&
                    a.vertices[(e + 1) % a.vertices.length] == b.vertices[f]) {
                  shared++;
                }
              }
            }
            expect(shared, lessThanOrEqualTo(1), reason: '${a.id} / ${b.id}');
          }
        }
      },
    );

    test(
      '${craft.label} supports a leg to upper surface walk, peeling, unload, and return',
      () {
        final s = UnfoldSession(craft);
        final leg = s.model.faces.firstWhere(
          (f) => f.vertices.every((v) => v.z == 0),
        );
        final back = s.model.faces.firstWhere(
          (f) => f.center.z > s.model.max.z - .1,
        );
        final parents = <String, String>{}, queue = [leg.id];
        final seen = {leg.id};
        for (var i = 0; i < queue.length && !seen.contains(back.id); i++) {
          for (final next in s.graph.neighbors[queue[i]]!.keys) {
            if (seen.add(next)) {
              parents[next] = queue[i];
              queue.add(next);
            }
          }
        }
        final path = [back.id];
        while (path.last != leg.id) {
          path.add(parents[path.last]!);
        }
        expect(path.length, lessThanOrEqualTo(s.settings.maxFaces));
        var pose = const PeelFrame();
        for (final id in path.reversed) {
          expect(s.visitFace(id), isTrue);
          pose = PeelMotion(s, pose).frame(1);
          for (final p in pose.vertices(s.model).values.expand((v) => v)) {
            expect(p.storage.every((v) => v.isFinite), isTrue);
          }
        }
        final ids = Set.of(s.selectedFaces), pieces = s.unload();
        expect(pieces, isNotEmpty);
        expect(s.unloaded, ids);
        s.returnFaces(ids);
        expect(s.unloaded, isEmpty);
        expect(s.remainingFaces, s.model.faces.length);
      },
    );
  }

  test('box union removes overlapping and touching interior faces', () {
    for (final start in [1.0, 2.0]) {
      final rings = fuseBoxSurfaces([
        (min: Vector3.zero(), max: Vector3(2, 2, 2)),
        (min: Vector3(start, 0, 0), max: Vector3(start + 2, 2, 2)),
      ]);
      expect(rings.length, 6);
      final volume = CraftVolume.closed([
        for (var i = 0; i < rings.length; i++)
          SourceFace('$i', 'fused', rings[i]),
      ]);
      expect(volume, isNotNull);
      expect(volume!.volume, closeTo((start + 2) * 4, 1e-9));
    }
  });
}
