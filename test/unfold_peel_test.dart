import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/peel.dart';
import 'package:flatmates/unfold_crafting/session.dart';
import 'package:flatmates/unfold_crafting/model_scene.dart';
import 'package:flatmates/unfold_crafting/painter.dart';
import 'package:flatmates/unfold_crafting/breakaway.dart';

void main() {
  void samePoint(Vector3 a, Vector3 b) =>
      expect((a - b).length, lessThan(1e-7));
  void rigid(UnfoldSession s, PeelFrame frame) {
    final vertices = frame.vertices(s.model);
    for (final id in vertices.keys) {
      final original = s.model.byId[id]!.vertices, moved = vertices[id]!;
      for (var a = 0; a < original.length; a++) {
        for (var b = a + 1; b < original.length; b++) {
          expect(
            (moved[a] - moved[b]).length,
            closeTo((original[a] - original[b]).length, 1e-7),
          );
        }
      }
    }
  }

  void joined(UnfoldSession s, PeelFrame frame) {
    for (final entry in s.selectionParents.entries) {
      final edge = s.graph.neighbors[entry.value]![entry.key]!;
      final parent = s.model.byId[entry.value]!;
      for (final i in [edge.$1, (edge.$1 + 1) % parent.vertices.length]) {
        final p = parent.vertices[i];
        samePoint(
          frame.transform(entry.value).apply(p),
          frame.transform(entry.key).apply(p),
        );
      }
    }
  }

  test(
    'unpeeling preserves rigid faces and connected seams throughout each step',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      var before = const PeelFrame();
      for (var step = 0; step < 4; step++) {
        final id = step == 0
            ? s.model.faces.first.id
            : s.unselectedAdjacentFaces.first;
        expect(s.visitFace(id), isTrue);
        final motion = PeelMotion(s, before);
        for (final t in [0.0, .15, .5, .85, 1.0]) {
          final frame = motion.frame(t);
          rigid(s, frame);
          joined(s, frame);
          for (final p in s.model.byId[id]!.vertices) {
            samePoint(frame.transform(id).apply(p), p);
          }
        }
        before = motion.frame(1);
        if (step > 0) {
          final parent = s.selectionParents[id]!;
          final normal = before
              .transform(parent)
              .rotation
              .asRotationMatrix()
              .transformed(s.model.byId[parent]!.normal);
          final dot = normal.dot(s.model.byId[id]!.normal);
          expect(dot, greaterThan(.95));
          expect(
            dot,
            lessThan(.999),
          ); // A little fold remains, rather than a flat net.
        }
      }
      expect(
        s.faceOpacities[s.selectedFaces.first],
        lessThan(s.faceOpacities[s.selectedFaces.elementAt(2)]!),
      );
    },
  );

  test(
    'pin stays attached, revisits preserve the peel, releasing it moves the anchor smoothly',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      final pin = s.model.faces.first.id;
      s.visitFace(pin);
      s.togglePin();
      var before = PeelMotion(s, const PeelFrame()).frame(1);
      for (var step = 0; step < 3; step++) {
        final next = s.unselectedAdjacentFaces.first;
        s.visitFace(next);
        final motion = PeelMotion(s, before);
        final start = motion.frame(0);
        for (final id in s.selectedFaces) {
          for (final p in s.model.byId[id]!.vertices) {
            samePoint(
              start.transform(id).apply(p),
              before.transform(id).apply(p),
            );
          }
        }
        for (final t in [0.0, .5, 1.0]) {
          final frame = motion.frame(t);
          rigid(s, frame);
          for (final p in s.model.byId[pin]!.vertices) {
            samePoint(frame.transform(pin).apply(p), p);
          }
        }
        before = motion.frame(1);
        joined(s, before);
      }
      final current = s.currentFace!;
      s.togglePin();
      expect(s.pinnedFace, isNull);
      expect(s.visitFace(pin), isFalse);
      final release = PeelMotion(s, before);
      for (final t in [0.0, .5, 1.0]) {
        rigid(s, release.frame(t));
        joined(s, release.frame(t));
      }
      for (final p in s.model.byId[current]!.vertices) {
        samePoint(
          release.frame(0).transform(current).apply(p),
          before.transform(current).apply(p),
        );
        samePoint(release.frame(1).transform(current).apply(p), p);
      }
      s.togglePin();
      expect(s.pinnedFace, current);
      s.unload();
      expect(s.pinnedFace, isNull);
      expect(PeelMotion(s, before).frame(1).transforms, isEmpty);
    },
  );

  test(
    'interrupting a peel starts the next transition from the visible pose',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      s.visitFace(s.model.faces.first.id);
      s.visitFace(s.unselectedAdjacentFaces.first);
      final middle = PeelMotion(s, const PeelFrame()).frame(.4);
      s.visitFace(s.unselectedAdjacentFaces.first);
      final next = PeelMotion(s, middle);
      for (final id in middle.transforms.keys) {
        for (final p in s.model.byId[id]!.vertices) {
          samePoint(
            next.frame(0).transform(id).apply(p),
            middle.transform(id).apply(p),
          );
        }
      }
      joined(s, next.frame(1));
    },
  );

  test(
    'GPU transforms match the peel and unload keeps its pose without geometry uploads',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow), camera = ModelCamera();
      final scene = UnfoldModelScene(s.model);
      addTearDown(scene.dispose);
      final original = {
        for (final e in scene.faces.entries) e.key: e.value.geometry,
      };
      s.visitFace(s.model.faces.first.id);
      s.visitFace(s.unselectedAdjacentFaces.first);
      final motion = PeelMotion(s, const PeelFrame());
      for (final t in [.3, 1.0]) {
        final frame = motion.frame(t);
        scene.sync(s, camera, const Size(400, 600), peelFrame: frame);
        for (final id in s.selectedFaces) {
          final mesh = scene.faces[id]!;
          expect(mesh.geometry, same(original[id]));
          for (final p in s.model.byId[id]!.vertices) {
            samePoint(
              mesh.transformMatrix.transformed3(p),
              frame.transform(id).apply(p),
            );
          }
        }
      }
      final frame = motion.frame(.7), opacity = s.faceOpacities;
      final departures = [
        for (final pattern in s.preview())
          BreakawayPiece(
            s.model,
            pattern,
            camera.right,
            camera.up,
            initialPose: frame,
            initialVertices: frame.vertices(s.model),
            initialOpacities: opacity,
          ),
      ];
      s.unload();
      scene.sync(s, camera, const Size(400, 600), breakaways: departures);
      for (final id in frame.transforms.keys) {
        final mesh = scene.faces[id]!;
        expect(mesh.geometry, same(original[id]));
        expect(mesh.material.opacity, opacity[id]);
        for (final p in s.model.byId[id]!.vertices) {
          samePoint(
            mesh.transformMatrix.transformed3(p),
            frame.transform(id).apply(p),
          );
        }
      }
    },
  );
}
