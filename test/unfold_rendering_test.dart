import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:vector_math/vector_math.dart' as vm;
import 'package:flatmates/rendering/gpu/camera_adapter.dart';
import 'package:flatmates/unfold_crafting/geometry.dart';
import 'package:flatmates/unfold_crafting/marquee.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/model_scene.dart';
import 'package:flatmates/unfold_crafting/painter.dart';
import 'package:flatmates/unfold_crafting/session.dart';
import 'package:flatmates/unfold_crafting/settings.dart';
import 'package:flatmates/unfold_crafting/breakaway.dart';

void main() {
  test(
    'breakaway stays rigid by default, with optional unfolding while fading',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      s.selectFaces(s.model.faces.map((f) => f.id));
      final pattern = s.preview().single;
      final camera = ModelCamera();
      final flight = BreakawayPiece(s.model, pattern, camera.right, camera.up);
      expect(flight.unfold, isFalse);
      expect(flight.direction.length, closeTo(1, 1e-6));
      expect(
        flight.distance(1),
        closeTo((s.model.max - s.model.min).length * .135, 1e-6),
      );
      for (final face in pattern.faces) {
        for (var i = 0; i < face.ring.length; i++) {
          expect(
            (flight.vertices(face, 0)[i] - s.model.byId[face.id]!.vertices[i])
                .length,
            lessThan(1e-6),
          );
        }
      }
      expect(
        flight.distance(.1) - flight.distance(0),
        greaterThan(flight.distance(.9) - flight.distance(.8)),
      );
      expect(flight.opacity(0), 1);
      expect(flight.opacity(.7), inExclusiveRange(0, 1));
      expect(flight.opacity(1), 0);
      final face = pattern.faces.first;
      final translation =
          flight.vertices(face, .1).first -
          s.model.byId[face.id]!.vertices.first;
      expect(translation.dot(flight.direction), greaterThan(0));
      for (final face in pattern.faces) {
        final moved = flight.vertices(face, .7),
            original = s.model.byId[face.id]!.vertices;
        for (var i = 0; i < moved.length; i++) {
          expect(
            (moved[i] - original[i] - flight.direction * flight.distance(.7))
                .length,
            lessThan(1e-6),
          );
        }
      }
      final optional = BreakawayPiece(
        s.model,
        pattern,
        camera.right,
        camera.up,
        unfold: true,
      );
      expect(
        pattern.faces.any(
          (f) =>
              (optional.vertices(f, .7).first - flight.vertices(f, .7).first)
                  .length >
              1e-3,
        ),
        isTrue,
      );
    },
  );
  test(
    'sheet grid remains coarse without changing model or snapping units',
    () {
      for (final scale in [.1, .5, 2.0, 8.0, 35.0]) {
        final step = sheetGridSpacing(scale, .5);
        expect(step * scale, greaterThanOrEqualTo(32));
        expect(step * scale, lessThanOrEqualTo(80));
        expect(step / .5, (step / .5).roundToDouble());
      }
      expect({for (var n = 1; n <= 4; n++) paperStockColor(n)}.length, 4);
    },
  );
  test('picking compares depth at the pointer, not at face centers', () {
    SourceFace panel(String id, double slope, double bias) =>
        SourceFace(id, id, [
          Vector3(-2, -2 * slope + bias, -1),
          Vector3(-2, -2 * slope + bias, 1),
          Vector3(2, 2 * slope + bias, 1),
          Vector3(2, 2 * slope + bias, -1),
        ]);
    final a = panel('a', 1, .2), b = panel('b', -1, 0);
    final model = UnfoldModel(UnfoldCraft.chair, [a, b]);
    final s = UnfoldSession.fromModel(model);
    final camera = ModelCamera()
      ..yaw = 0
      ..elevation = 0;
    const size = Size(400, 400);
    expect(a.center.dot(camera.eye), greaterThan(b.center.dot(camera.eye)));
    expect(
      camera.hit(s, size, camera.project(Vector3(-1, 0, 0), model, size)),
      'b',
    );
    expect(
      camera.hit(s, size, camera.project(Vector3(1, 0, 0), model, size)),
      'a',
    );
  });

  test('back-facing surfaces remain visible and pickable', () {
    final face = SourceFace('panel', 'panel', [
      Vector3(-2, 0, -1),
      Vector3(2, 0, -1),
      Vector3(2, 0, 1),
      Vector3(-2, 0, 1),
    ]);
    final s = UnfoldSession.fromModel(UnfoldModel(UnfoldCraft.chair, [face]));
    final camera = ModelCamera();
    const size = Size(400, 600);
    expect(face.normal.dot(camera.eye), lessThan(0));
    expect(
      camera.hit(s, size, camera.project(face.center, s.model, size)),
      face.id,
    );
    final scene = UnfoldModelScene(s.model);
    addTearDown(scene.dispose);
    scene.sync(s, camera, size);
    expect(scene.faces[face.id]!.material.doubleSided, isTrue);
    s.selectFace(face.id);
    scene.sync(s, camera, size);
    expect(scene.faces[face.id]!.material.doubleSided, isTrue);
    final original = scene.faces[face.id]!.geometry;
    final pattern = s.preview().single;
    s.unload();
    scene.sync(
      s,
      camera,
      size,
      breakaways: [BreakawayPiece(s.model, pattern, camera.right, camera.up)],
      breakawayProgress: .5,
    );
    expect(scene.faces[face.id]!.geometry, same(original));
    expect(scene.faces[face.id]!.position.length, greaterThan(0));
  });
  test(
    'GPU and interaction projections agree through orbit, pan, and zoom',
    () {
      final model = UnfoldModel.furniture(UnfoldCraft.chair);
      final camera = ModelCamera()
        ..pan = const Offset(35, -20)
        ..zoom = 1.3;
      for (final size in [const Size(360, 650), const Size(900, 380)]) {
        for (final yaw in [-2.0, -.65, 0.0, 1.4]) {
          for (final elevation in [-1.0, 0.0, .6, 1.3]) {
            camera
              ..yaw = yaw
              ..elevation = elevation;
            final scene = camera.sceneCamera(model, size);
            final gpu = gpuCamera(scene);
            for (final vertex in model.faces.expand((f) => f.vertices)) {
              final expected = camera.project(vertex, model, size);
              expect(
                (scene.projectToScreen(vertex, size)! - expected).distance,
                lessThan(1e-5),
              );
              expect(
                (gpu.worldToScreen(
                          vm.Vector3(vertex.x, vertex.y, vertex.z),
                          size,
                        )! -
                        expected)
                    .distance,
                lessThan(.001),
              );
            }
          }
        }
      }
    },
  );

  test(
    'orbit keeps lateral and vertical drag attached to the near surface',
    () {
      final model = UnfoldModel.furniture(UnfoldCraft.chair),
          camera = ModelCamera();
      const size = Size(400, 600);
      final point = model.center + camera.eye * 10;
      final before = camera.project(point, model, size);
      camera.yaw += .05;
      expect(camera.project(point, model, size).dx, greaterThan(before.dx));
      camera.yaw -= .05;
      camera.elevation += .05;
      expect(camera.project(point, model, size).dy, greaterThan(before.dy));
    },
  );

  test(
    'GPU source preserves meshes on orbit and removes unloaded surfaces',
    () {
      final session = UnfoldSession(UnfoldCraft.chair), camera = ModelCamera();
      final adapter = UnfoldModelScene(session.model);
      addTearDown(adapter.dispose);
      const size = Size(400, 600);
      adapter.sync(session, camera, size);
      expect(adapter.source.meshes.where((m) => m.visible).length, 36);
      final geometries = [
        for (final mesh in adapter.source.meshes) mesh.geometry,
      ];
      camera.yaw += .8;
      adapter.sync(session, camera, size);
      for (var i = 0; i < geometries.length; i++) {
        expect(adapter.source.meshes[i].geometry, same(geometries[i]));
      }
      final id = session.model.faces.first.id;
      session.selectFace(id);
      adapter.sync(session, camera, size);
      expect(adapter.faces[id]!.material.color, unfoldAccent);
      session.unload();
      adapter.sync(session, camera, size);
      expect(adapter.faces[id]!.visible, isFalse);
      expect(adapter.ghosts.values.where((m) => m.visible).length, 4);
      expect(adapter.ghostEdges.values.where((m) => m.visible).length, 4);
      expect(adapter.source.gpuOverlays.every((m) => !m.gpuGuide), isTrue);
      session.undo();
      adapter.sync(session, camera, size);
      expect(adapter.faces[id]!.visible, isTrue);
      expect(adapter.source.gpuOverlays.where((m) => m.visible), isEmpty);
    },
  );

  test('ghost edges and vertices deduplicate and style independently', () {
    final s = UnfoldSession(UnfoldCraft.pillow);
    s.selectFaces(s.model.faces.map((f) => f.id));
    s.unload();
    final scene = UnfoldModelScene(s.model), camera = ModelCamera();
    addTearDown(scene.dispose);
    const size = Size(400, 600);
    scene.sync(s, camera, size);
    expect(scene.ghostEdges.values.where((m) => m.visible).length, 12);
    expect(scene.ghosts.values.where((m) => m.visible).length, 8);
    final edge = scene.ghostEdges.values.first;
    final solid = edge.geometry;
    s.settings
      ..ghostVertices = false
      ..ghostEdgeStyle = GhostEdgeStyle.dashed
      ..ghostEdgeWidth = 2.4
      ..ghostEdgeOpacity = .6
      ..ghostEdgeTone = GhostTone.blue;
    scene.sync(s, camera, size);
    expect(scene.ghosts.values.where((m) => m.visible), isEmpty);
    expect(scene.ghostEdges.values.every((m) => m.visible), isTrue);
    expect(edge.geometry, isNot(same(solid)));
    expect(edge.geometry.faces.length, greaterThan(1));
    expect(edge.gpuLineWidth, closeTo(2.4 / camera.scale(s.model, size), 1e-6));
    expect(edge.material.opacity, .6);
    expect(edge.material.color, ghostToneColor(GhostTone.blue));
    final dashed = edge.geometry;
    camera.yaw += .4;
    camera.zoom *= 2;
    scene.sync(s, camera, size);
    expect(edge.geometry, same(dashed));
    expect(edge.gpuLineWidth, closeTo(2.4 / camera.scale(s.model, size), 1e-6));
    s.settings
      ..ghostEdges = false
      ..ghostVertices = true
      ..ghostVertexSize = 6
      ..ghostVertexTone = GhostTone.amber
      ..ghostOpacity = .8;
    scene.sync(s, camera, size);
    expect(scene.ghostEdges.values.where((m) => m.visible), isEmpty);
    expect(scene.ghosts.values.every((m) => m.visible), isTrue);
    final vertex = scene.ghosts.values.first;
    expect(vertex.scale.x, closeTo(3 / camera.scale(s.model, size), 1e-6));
    expect(vertex.material.color, unfoldAccent);
    expect(vertex.material.opacity, .8);
    expect(scene.source.gpuOverlays.every((m) => !m.gpuGuide), isTrue);
    scene.sync(s, camera, size, showComplete: true);
    expect(scene.source.gpuOverlays.where((m) => m.visible), isEmpty);
    s.undo();
    scene.sync(s, camera, size);
    expect(scene.source.gpuOverlays.where((m) => m.visible), isEmpty);
  });

  test('window marquee encloses, crossing marquee touches or intersects', () {
    const ring = [Offset(0, 0), Offset(4, 0), Offset(4, 4), Offset(0, 4)];
    expect(
      marqueeMatches(ring, const Rect.fromLTRB(0, 0, 4, 4), crossing: false),
      isTrue,
    );
    for (final box in [
      const Rect.fromLTRB(1, 1, 3, 3),
      const Rect.fromLTRB(3, 1, 5, 3),
      const Rect.fromLTRB(4, 1, 5, 3),
      const Rect.fromLTRB(-1, 1, 5, 2),
    ]) {
      expect(marqueeMatches(ring, box, crossing: false), isFalse);
      expect(marqueeMatches(ring, box, crossing: true), isTrue);
    }
    expect(
      marqueeMatches(ring, const Rect.fromLTRB(5, 5, 6, 6), crossing: true),
      isFalse,
    );
    // A projected face's bounding box is not its actual polygon.
    const diamond = [Offset(2, 0), Offset(4, 2), Offset(2, 4), Offset(0, 2)];
    expect(
      marqueeMatches(
        diamond,
        const Rect.fromLTRB(0, 0, .4, .4),
        crossing: true,
      ),
      isFalse,
    );
    expect(marqueeMatches(diamond, boundsOf(diamond), crossing: false), isTrue);
  });
}
