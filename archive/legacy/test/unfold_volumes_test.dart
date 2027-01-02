import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/session.dart';
import 'package:flatmates/unfold_crafting/volumes.dart';
import 'package:flatmates/unfold_crafting/geometry.dart' show sameCuts;
import 'package:flatmates/unfold_crafting/net.dart' show sharedEdge;

List<SourceFace> box(
  String part,
  Vector3 size, {
  Vector3? offset,
  Matrix3? rotation,
}) {
  final vertices = [
    for (final z in [0.0, size.z])
      for (final y in [0.0, size.y])
        for (final x in [0.0, size.x])
          (rotation?.transformed(Vector3(x, y, z)) ?? Vector3(x, y, z)) +
              (offset ?? Vector3.zero()),
  ];
  const rings = [
    [0, 1, 3, 2],
    [4, 6, 7, 5],
    [0, 4, 5, 1],
    [2, 3, 7, 6],
    [0, 2, 6, 4],
    [1, 5, 7, 3],
  ];
  return [
    for (var i = 0; i < rings.length; i++)
      SourceFace('$part/$i', part, rings[i].map((v) => vertices[v]).toList()),
  ];
}

void main() {
  test(
    'combo layout preserves player cuts, hinges and fragments for rotated reversed faces',
    () {
      final source = box('a', Vector3(2, 3, 4));
      final target =
          box(
                'b',
                Vector3(2, 3, 4),
                offset: Vector3(20, 10, 5),
                rotation: Matrix3.rotationX(.6) * Matrix3.rotationZ(.4),
              ).reversed
              .map(
                (f) => SourceFace(f.id, f.part, f.vertices.reversed.toList()),
              )
              .toList();
      final s = UnfoldSession.fromModel(
        UnfoldModel(UnfoldCraft.chair, [...source, ...target]),
      )..settings.volumetricCombos = true;
      for (final face in ['a/0', 'a/2', 'a/4', 'a/1', 'a/3', 'a/5']) {
        expect(s.visitFace(face), isTrue);
      }
      final layout = s.preview(),
          match = s.volumeMatches(s.selectedFaces).single;
      expect(layout.expand((p) => p.hinges), isNotEmpty);
      for (final template in [
        layout,
        [
          for (final p in layout)
            for (final f in p.faces) UnfoldPattern([f], []),
        ],
      ]) {
        final copy = match.copyLayout(template);
        expect(copy.length, template.length);
        expect(
          copy.expand((p) => p.faces).map((f) => f.id).toSet(),
          match.targetIds,
        );
        for (var i = 0; i < template.length; i++) {
          expect(copy[i].bounds, template[i].bounds);
          expect(sameCuts(copy[i].cuts, template[i].cuts), isTrue);
          expect(copy[i].hinges.length, template[i].hinges.length);
          for (final f in copy[i].faces) {
            final original = s.model.byId[f.id]!;
            for (var j = 0; j < f.ring.length; j++) {
              final next = (j + 1) % f.ring.length;
              expect(
                (f.ring[j] - f.ring[next]).distance,
                closeTo(
                  (original.vertices[j] - original.vertices[next]).length,
                  1e-7,
                ),
              );
            }
          }
          for (final h in copy[i].hinges) {
            expect(sharedEdge(s.model.byId[h.a]!, s.model.byId[h.b]!), (
              h.edgeA,
              h.edgeB,
            ));
            final a = copy[i].faces.firstWhere((f) => f.id == h.a).ring;
            final b = copy[i].faces.firstWhere((f) => f.id == h.b).ring;
            final ends = [b[h.edgeB], b[(h.edgeB + 1) % b.length]];
            expect(ends.any((p) => (p - a[h.edgeA]).distance < 1e-7), isTrue);
            expect(
              ends.any(
                (p) => (p - a[(h.edgeA + 1) % a.length]).distance < 1e-7,
              ),
              isTrue,
            );
          }
        }
      }
      final sourcePieces = s.unload();
      final copies = s.unloadFaces(
        match.targetIds,
        layout: match.copyLayout(layout),
      );
      expect(copies.length, sourcePieces.length);
      for (var i = 0; i < copies.length; i++) {
        final moved = copies[i].copyWith(position: sourcePieces[i].position);
        expect(s.stackCandidate(moved, .01)?.target, sourcePieces[i].id);
      }
    },
  );

  test(
    'closed shells reject open, duplicated, flat and disconnected geometry',
    () {
      final faces = box('a', Vector3(2, 3, 4));
      expect(CraftVolume.closed(faces)!.volume, closeTo(24, 1e-8));
      expect(CraftVolume.closed(faces.take(5).toList()), isNull);
      expect(CraftVolume.closed([...faces, faces.first]), isNull);
      expect(CraftVolume.closed(box('flat', Vector3(2, 3, 0))), isNull);
      final two = [
        ...faces,
        ...box('b', Vector3(2, 3, 4), offset: Vector3(10, 0, 0)),
      ];
      expect(CraftVolume.closed(two), isNull);
      expect(closedVolumes(two).length, 2);
    },
  );

  test(
    'matches require congruent surfaces, independent of position, rotation and winding',
    () {
      final a = CraftVolume.closed(box('a', Vector3(2, 3, 4)))!;
      final transformed = box(
        'b',
        Vector3(2, 3, 4),
        offset: Vector3(1e7, -30, 20),
        rotation: Matrix3.rotationZ(.7) * Matrix3.rotationX(math.pi / 3),
      );
      final b = CraftVolume.closed(
        transformed.reversed
            .map((f) => SourceFace(f.id, f.part, f.vertices.reversed.toList()))
            .toList(),
      )!;
      expect(a.matches(b), isTrue);
      expect(b.matches(a), isTrue);
      // Same volume, face count and vertex count, but different shape.
      final different = CraftVolume.closed(box('c', Vector3(1, 6, 4)))!;
      expect(different.volume, a.volume);
      expect(a.matches(different), isFalse);
    },
  );

  test(
    'a complete table leg finds the other three, but open or removed volumes do not',
    () {
      final s = UnfoldSession(UnfoldCraft.table);
      final leg = s.model.faces
          .where((f) => f.part.startsWith('leg'))
          .first
          .part;
      final ids = s.model.faces
          .where((f) => f.part == leg)
          .map((f) => f.id)
          .toSet();
      expect(s.settings.volumetricCombos, isFalse);
      expect(s.matchingVolumes(ids), isEmpty);
      s.settings.volumetricCombos = true;
      final matches = s.matchingVolumes(ids);
      expect(matches.length, 3);
      expect(
        matches.every((g) => g.length == 6 && !g.any(ids.contains)),
        isTrue,
      );
      expect(s.matchingVolumes(ids.take(5)), isEmpty);
      s.unloadFaces({matches.first.first});
      expect(s.matchingVolumes(ids).length, 2);
      s.settings.volumetricCombos = false;
      expect(s.matchingVolumes(ids), isEmpty);
    },
  );

  test(
    'automatic unload bypasses face selection and its cap, with normal undo and points',
    () {
      final s = UnfoldSession(UnfoldCraft.table)..settings.maxFaces = 1;
      final volume = s.volumes.first;
      final other = s.model.faces.firstWhere((f) => !volume.ids.contains(f.id));
      s.visitFace(other.id);
      final before = Set.of(s.selectedFaces), cursor = s.currentFace;
      final pieces = s.unloadFaces(volume.ids);
      expect(pieces, isNotEmpty);
      expect(s.unloaded, volume.ids);
      expect(s.selectedFaces, before);
      expect(s.currentFace, cursor);
      expect(s.joinPoints, greaterThan(0));
      expect(s.unloadFaces(volume.ids), isEmpty);
      s.undo();
      expect(s.unloaded, isEmpty);
      expect(s.joinPoints, 0);
    },
  );
}
