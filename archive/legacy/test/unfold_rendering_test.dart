import 'dart:math' as math;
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
    'reticle targets adjacent faces while normals mode ignores reticle position',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow), c = ModelCamera();
      const size = Size(400, 600);
      final first = s.model.faces.first;
      s.visitFace(first.id);
      s.togglePin();
      final neighbor = s.navigationFaces.firstWhere((f) => f.id != first.id);
      void aim(SourceFace face) {
        c
          ..yaw = math.atan2(face.normal.x, face.normal.y)
          ..elevation = math.asin(face.normal.z)
          ..focus = s.navigationTarget
          ..pan = Offset.zero;
      }

      aim(neighbor);
      expect(s.settings.faceTargeting, FaceTargeting.reticle);
      expect(c.targetNeighbor(s, size), neighbor.id);
      c.pan = const Offset(10000, 10000);
      expect(c.targetNeighbor(s, size), isNull);
      s.settings.faceTargeting = FaceTargeting.normals;
      expect(c.targetNeighbor(s, size), neighbor.id);
      s.settings.faceTargeting = FaceTargeting.reticle;
      final opposite = s.model.faces.firstWhere(
        (f) =>
            f.id != first.id && !s.graph.neighbors[first.id]!.containsKey(f.id),
      );
      aim(opposite);
      expect(c.hit(s, size, size.center(Offset.zero)), opposite.id);
      expect(c.targetNeighbor(s, size), isNull);
      s.visitFace(neighbor.id);
      s.visitFace(opposite.id);
      expect(s.candidateFaces, contains(first.id));
      aim(first);
      expect(c.targetNeighbor(s, size), first.id);
      expect(s.visitFace(first.id), isTrue);
      expect(s.candidateFaces, isNot(contains(neighbor.id)));
      expect(s.unselectedAdjacentFaces, isNot(contains(neighbor.id)));
      expect(s.visitFace(neighbor.id), isFalse);
      s.unload();
      expect(c.targetNeighbor(s, size), isNull);
    },
  );

  test(
    'reticle rays pass through non-candidates and pick the nearest loaded neighbor',
    () {
      final current = SourceFace('current', 'shell', [
        Vector3(-1, 0, -1),
        Vector3(1, 0, -1),
        Vector3(1, 0, 1),
        Vector3(-1, 0, 1),
      ]);
      final near = SourceFace('near', 'shell', [
        Vector3(-1, 0, -1),
        Vector3(1, 0, -1),
        Vector3(1, 1, 1),
        Vector3(-1, 1, 1),
      ]);
      final far = SourceFace('far', 'shell', [
        Vector3(-1, 0, 1),
        Vector3(1, 0, 1),
        Vector3(1, -1, -1),
        Vector3(-1, -1, -1),
      ]);
      final blocker = SourceFace('blocker', 'other-shell', [
        Vector3(-1, 2, -1),
        Vector3(1, 2, -1),
        Vector3(1, 2, 1),
        Vector3(-1, 2, 1),
      ]);
      for (final lens in [50.0, 1000.0]) {
        final s = UnfoldSession.fromModel(
          UnfoldModel(UnfoldCraft.chair, [current, far, near, blocker]),
        )..visitFace(current.id);
        final c = ModelCamera()
          ..yaw = 0
          ..elevation = 0
          ..focus = Vector3.zero()
          ..lens = lens;
        const size = Size(400, 600);
        expect(
          s.graph.neighbors[current.id]!.keys,
          unorderedEquals(['near', 'far']),
        );
        expect(c.hit(s, size, size.center(Offset.zero)), blocker.id);
        expect(c.targetNeighbor(s, size), near.id);

        // Unload just the nearer candidate, then resume at the original face.
        s.selectedFaces.clear();
        s.visitFace(near.id);
        s.unload();
        s.visitFace(current.id);
        expect(c.targetNeighbor(s, size), far.id);
        c.pan = const Offset(10000, 10000);
        expect(c.targetNeighbor(s, size), isNull);
      }
    },
  );

  test(
    'face fit fills the viewport at 1x and leaves room at 0.8x for both lenses',
    () {
      for (final craft in UnfoldCraft.values) {
        final s = UnfoldSession(craft);
        final face = s.model.faces.first;
        s.visitFace(face.id);
        final target = s.navigationTarget;
        for (final lens in [50.0, 1000.0]) {
          for (final size in [const Size(360, 650), const Size(900, 320)]) {
            final c = ModelCamera()
              ..lens = lens
              ..focus = target;
            c.zoom = c.faceFitZoom(s.model, size, face, target);
            final points = [
              for (final p in face.vertices) c.project(p, s.model, size),
            ];
            final bounds = boundsOf(points);
            expect(bounds.left, greaterThanOrEqualTo(-.001));
            expect(bounds.top, greaterThanOrEqualTo(-.001));
            expect(bounds.right, lessThanOrEqualTo(size.width + .001));
            expect(bounds.bottom, lessThanOrEqualTo(size.height + .001));
            expect(
              [
                bounds.left.abs(),
                bounds.top.abs(),
                (size.width - bounds.right).abs(),
                (size.height - bounds.bottom).abs(),
              ].reduce((a, b) => a < b ? a : b),
              lessThan(.001),
            );
            c.zoom *= .8;
            final padded = boundsOf([
              for (final p in face.vertices) c.project(p, s.model, size),
            ]);
            expect(padded.left, greaterThan(0));
            expect(padded.top, greaterThan(0));
            expect(padded.right, lessThan(size.width));
            expect(padded.bottom, lessThan(size.height));
          }
        }
      }
    },
  );

  test(
    'hover fills the candidate orange without moving the confirmed cursor',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow), c = ModelCamera();
      final first = s.model.faces.first.id;
      s.visitFace(first);
      final second = s.graph.neighbors[first]!.keys.first;
      final scene = UnfoldModelScene(s.model);
      addTearDown(scene.dispose);
      scene.sync(
        s,
        c,
        const Size(400, 400),
        hoveredFace: second,
        hoverAmount: .5,
      );
      expect(
        scene.faces[second]!.material.color,
        Color.lerp(UnfoldModelScene.baseMaterial.color, unfoldHover, .5),
      );
      scene.sync(s, c, const Size(400, 400), hoveredFace: second);
      expect(scene.faces[second]!.material.color, unfoldHover);
      expect(scene.faces[first]!.material.color, Colors.white);
      expect(s.cursorFace, first);
      expect(s.selectedFaces, {first});
      scene.sync(s, c, const Size(400, 400));
      expect(
        scene.faces[second]!.material.color,
        UnfoldModelScene.baseMaterial.color,
      );
    },
  );

  test(
    'unload fades in place by default and its optional motions are independent',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow), c = ModelCamera();
      s.selectFaces(s.model.faces.map((f) => f.id));
      final pattern = s.preview().single;
      final fade = BreakawayPiece(s.model, pattern, c.right, c.up);
      final push = BreakawayPiece(
        s.model,
        pattern,
        c.right,
        c.up,
        pushAway: true,
      );
      final unfold = BreakawayPiece(
        s.model,
        pattern,
        c.right,
        c.up,
        unfold: true,
      );
      expect(fade.pushAway, isFalse);
      expect(fade.unfold, isFalse);
      for (final t in [0.0, .1, .5, 1.0]) {
        expect(fade.distance(t), 0);
        expect(unfold.distance(t), 0);
        expect(push.opacity(t), fade.opacity(t));
        expect(unfold.opacity(t), fade.opacity(t));
        for (final face in pattern.faces) {
          final points = fade.vertices(face, t);
          for (var i = 0; i < points.length; i++) {
            expect(
              (points[i] - s.model.byId[face.id]!.vertices[i]).length,
              lessThan(1e-8),
            );
          }
        }
      }
      expect(fade.opacity(.1), lessThan(1));
      expect(fade.opacity(.5), closeTo(.5, .01));
      expect(fade.opacity(1), 0);
    },
  );

  test(
    'the white preview outline follows the pinned return without adding a face',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow), c = ModelCamera();
      final first = s.model.faces.first.id;
      s.visitFace(first);
      s.togglePin();
      final second = s.graph.neighbors[first]!.keys.first;
      s.visitFace(second);
      final pieces = s.previewPlacement(s.preview());
      final sheet = SheetCamera()..fit(pieces, const Size(400, 400));
      final scene = UnfoldModelScene(s.model);
      addTearDown(scene.dispose);
      Offset center(String id) {
        final piece = pieces.firstWhere(
          (p) => p.layers.first.faces.any((f) => f.id == id),
        );
        final ring = piece.layers.first.faces
            .firstWhere((f) => f.id == id)
            .ring;
        return sheet.screen(
          piece.transform(
            ring.reduce((a, b) => a + b) / ring.length.toDouble(),
          ),
          const Size(400, 400),
        );
      }

      for (final active in [second, first]) {
        expect(s.visitFace(active), isTrue);
        final other = active == first ? second : first;
        scene.sync(s, c, const Size(400, 400));
        expect(scene.faces[active]!.material.color, Colors.white);
        expect(scene.faces[other]!.material.color, unfoldSelected);
        final painter = SheetPainter(s, sheet, previews: pieces);
        expect(
          (Canvas canvas) => painter.paint(canvas, const Size(400, 400)),
          paints
            ..path()
            ..path()
            ..path(
              color: Colors.white,
              strokeWidth: 8,
              style: PaintingStyle.stroke,
              includes: [center(active)],
              excludes: [center(other)],
            ),
        );
        expect(s.selectedFaces.length, 2);
      }
    },
  );

  test(
    'local orbit targets face centers and chooses neighbors by signed normals',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow), c = ModelCamera();
      final root = s.model.faces.first;
      s.visitFace(root.id);
      final faces = s.navigationFaces;
      expect(faces.length, 5);
      final expected =
          faces.map((f) => f.center).reduce((a, b) => a + b) /
          faces.length.toDouble();
      expect((s.navigationTarget - expected).length, lessThan(1e-8));
      for (final face in faces) {
        expect(
          (face.center - face.vertices.first).dot(face.normal).abs(),
          lessThan(1e-8),
        );
        c
          ..yaw = math.atan2(face.normal.x, face.normal.y)
          ..elevation = math.asin(face.normal.z);
        expect(c.facingNeighbor(s), face.id == root.id ? isNull : face.id);
      }
      final next = faces.firstWhere((f) => f.id != root.id);
      c
        ..yaw = math.atan2(next.normal.x, next.normal.y)
        ..elevation = math.asin(next.normal.z);
      s.visitFace(next.id);
      expect(c.facingNeighbor(s), isNull);
      expect(s.navigationFaces.any((f) => f.id == root.id), isFalse);
      s.unload();
      expect(c.facingNeighbor(s), isNull);
    },
  );

  test(
    'panning follows the grab in pixels and moves the camera opposite the drag',
    () {
      final s = UnfoldSession(UnfoldCraft.chair);
      for (final lens in [50.0, 250.0, 1000.0]) {
        for (final zoom in [1.0, 3.0]) {
          for (final size in [const Size(360, 650), const Size(900, 400)]) {
            final c = ModelCamera()
              ..lens = lens
              ..zoom = zoom
              ..pan = const Offset(17, -23);
            final from = size.center(Offset.zero) + const Offset(20, -15);
            final anchor = c.panAnchor(s, size, from)!;
            final touched = s.model.byId[c.hit(s, size, from)];
            if (touched != null) {
              expect(
                (anchor - touched.vertices.first).dot(touched.normal).abs(),
                lessThan(1e-6),
              );
            }
            final before = c.sceneCamera(s.model, size).position;
            final to = from + const Offset(45, 27);
            c.panTo(s.model, size, anchor, to, zoom);
            expect(
              (c.project(anchor, s.model, size) - to).distance,
              lessThan(1e-6),
            );
            final movement = c.sceneCamera(s.model, size).position - before;
            expect(movement.dot(c.right), lessThan(0));
            expect(movement.dot(c.up), greaterThan(0));
            // Off-center pinch and a changing lens must keep the same grab.
            c.lens = 500;
            c.panTo(
              s.model,
              size,
              anchor,
              to + const Offset(-12, 9),
              zoom * 1.3,
            );
            expect(
              (c.project(anchor, s.model, size) - to - const Offset(-12, 9))
                  .distance,
              lessThan(1e-6),
            );
          }
        }
      }
    },
  );

  test(
    'close-up rays select forward surfaces and ignore faces behind the eye',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow), c = ModelCamera();
      const size = Size(500, 320);
      c
        ..yaw = 0
        ..elevation = 0
        ..zoom = 8;
      // Put the eye inside the closed shell; the center ray must hit the
      // far interior wall, not the wall behind the eye.
      c.focus =
          s.model.center -
          c.eye *
              (c.sceneCamera(s.model, size).position -
                      c.sceneCamera(s.model, size).target)
                  .length;
      final camera = c.sceneCamera(s.model, size);
      expect((camera.position - s.model.center).length, lessThan(1e-6));
      final id = c.hit(s, size, size.center(Offset.zero));
      expect(id, isNotNull);
      expect(
        (s.model.byId[id]!.center - camera.position).dot(camera.forward),
        greaterThan(0),
      );
    },
  );

  test('near-parallel lens preserves framing while reducing perspective', () {
    final s = UnfoldSession(UnfoldCraft.chair), c = ModelCamera();
    const size = Size(400, 600);
    final plane = s.model.center + c.right * 10;
    final near = plane + c.eye * 20, far = plane - c.eye * 20;
    final framing = c.project(plane, s.model, size);
    final perspective =
        (c.project(near, s.model, size) - c.project(far, s.model, size))
            .distance;
    c.lens = 1000;
    expect(
      (c.project(plane, s.model, size) - framing).distance,
      lessThan(1e-6),
    );
    expect(
      (c.project(near, s.model, size) - c.project(far, s.model, size)).distance,
      lessThan(perspective / 15),
    );
  });

  test(
    'focus keeps neighborhood and nearby context while selected faces are white',
    () {
      final s = UnfoldSession(UnfoldCraft.chair),
          scene = UnfoldModelScene(UnfoldModel.furniture(UnfoldCraft.chair));
      addTearDown(scene.dispose);
      final first = s.model.faces.first;
      s.visitFace(first.id);
      scene.sync(s, ModelCamera(), const Size(400, 600));
      for (final face in s.model.faces) {
        final mesh = scene.faces[face.id]!;
        expect(mesh.material.doubleSided, isTrue);
        expect(mesh.visible, s.faceOpacities[face.id]! > 0);
        if (face.id == first.id) expect(mesh.material.color, Colors.white);
        expect(mesh.material.opacity, s.faceOpacities[face.id]);
      }
      s.selectFace(null);
      scene.sync(s, ModelCamera(), const Size(400, 600));
      expect(
        scene.faces.values.every((m) => m.visible && m.material.opacity == 1),
        isTrue,
      );
    },
  );

  test(
    'optional push-away stays rigid and can overlap unfolding and fading',
    () {
      final s = UnfoldSession(UnfoldCraft.pillow);
      s.selectFaces(s.model.faces.map((f) => f.id));
      final pattern = s.preview().single;
      final camera = ModelCamera();
      final flight = BreakawayPiece(
        s.model,
        pattern,
        camera.right,
        camera.up,
        pushAway: true,
      );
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
        pushAway: true,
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
    expect(scene.faces[face.id]!.position.length, 0);
    expect(scene.faces[face.id]!.material.opacity, closeTo(.5, .01));
  });
  test(
    'GPU and interaction projections agree through orbit, pan, and zoom',
    () {
      final model = UnfoldModel.furniture(UnfoldCraft.chair);
      final camera = ModelCamera()
        ..pan = const Offset(35, -20)
        ..zoom = 1.3;
      for (final lens in [50.0, 150.0, 500.0, 1000.0]) {
        camera.lens = lens;
        camera.focus = model.center + Vector3(3, 2, 1);
        for (final size in [const Size(360, 650), const Size(900, 380)]) {
          for (final yaw in [-2.0, -.65, 0.0, 1.4]) {
            for (final elevation in [-2.4, -1.0, 0.0, .6, 1.3, 2.4]) {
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
      }
    },
  );

  test('positive orbit angles project the near surface right and down', () {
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
  });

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
      expect(adapter.faces[id]!.material.color, Colors.white);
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
