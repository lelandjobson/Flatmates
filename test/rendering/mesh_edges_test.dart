import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart' show Colors;
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:flatmates/geometry/geometry.dart';
import 'package:flatmates/rendering/mesh_edges.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/protoplane/meshes.dart';

Geometry geometry(List<List<Vector3>> faces) {
  final vertices = <Vector3>[];
  final indices = <List<int>>[];
  for (final face in faces) {
    final start = vertices.length;
    vertices.addAll(face);
    indices.add(List.generate(face.length, (i) => start + i));
  }
  return Geometry(id: 'test', name: 'test', vertices: vertices, faces: indices);
}

void main() {
  testWidgets('Canvas fallback draws dark boundaries without a diagonal', (
    tester,
  ) async {
    final scene = Scene(globalIllumination: 1)
      ..camera = Camera(
        name: 'test',
        position: Vector3(0, 0, 5),
        target: Vector3.zero(),
        projection: ProjectionType.orthographic,
        orthographicScale: 1.5,
      );
    addTearDown(scene.dispose);
    scene.setMeshes([
      Mesh(
        id: 'flat',
        name: 'flat',
        creaseEdges: true,
        geometry: geometry([
          [Vector3(-.75, -.75, 0), Vector3(.75, -.75, 0), Vector3(.75, .75, 0)],
          [Vector3(-.75, -.75, 0), Vector3(.75, .75, 0), Vector3(-.75, .75, 0)],
        ]),
        material: const MaterialModel(
          color: Colors.white,
          doubleSided: true,
          strokeEdges: false,
        ),
      ),
    ]);
    await tester.runAsync(() async {
      final recorder = PictureRecorder();
      final painter = ScenePainter(
        scene: scene,
        meshEdgeSettings: const MeshEdgeSettings(width: 3),
      );
      painter.paint(Canvas(recorder), const Size(192, 192));
      final picture = recorder.endRecording();
      final image = await picture.toImage(192, 192);
      final bytes = (await image.toByteData(
        format: ImageByteFormat.rawRgba,
      ))!.buffer.asUint8List();
      expect(bytes[(96 * 192 + 48) * 4], inInclusiveRange(45, 95));
      expect(bytes[(96 * 192 + 96) * 4], greaterThan(240));
      expect(
        ScenePainter(
          scene: scene,
          meshEdgeSettings: const MeshEdgeSettings(enabled: false),
        ).shouldRepaint(painter),
        true,
      );
      image.dispose();
      picture.dispose();
    });
  });
  test('welded positions remove a diagonal and partial coplanar T joins', () {
    Vector3 p(double x, double y) => Vector3(x, y, 0);
    final flat = geometry([
      [p(0, 0), p(1, 0), p(1, 2), p(0, 2)],
      [p(1, 0), p(2, 0), p(2, 1)],
      [p(1, 0), p(2, 1), p(1, 1)],
      [p(1, 1), p(2, 1), p(2, 2), p(1, 2)],
    ]);
    final edges = meshEdges(flat);
    expect(edges.segments, isNotEmpty);
    for (final edge in edges.segments) {
      final midpoint = (edge.a + edge.b) / 2;
      expect(
        midpoint.x == 0 ||
            midpoint.x == 2 ||
            midpoint.y == 0 ||
            midpoint.y == 2,
        true,
      );
    }
    expect(meshEdges(flat), same(edges));
  });

  test('30 degree threshold preserves sharp folds and drops gentle folds', () {
    for (final angle in [20.0, 45.0, 90.0]) {
      final r = angle * math.pi / 180;
      final g = geometry([
        [
          Vector3(0, 0, 0),
          Vector3(1, 0, 0),
          Vector3(1, 1, 0),
          Vector3(0, 1, 0),
        ],
        [
          Vector3(0, 0, 0),
          Vector3(0, -math.cos(r), math.sin(r)),
          Vector3(1, -math.cos(r), math.sin(r)),
          Vector3(1, 0, 0),
        ],
      ]);
      expect(meshEdges(g).segments.length, angle < 30 ? 6 : 7);
    }
  });

  test('cut wall has real opening edges but no slab subdivision edges', () {
    final region = Region(rectangle(2, 2).outer, [
      rectangle(.5, .75, origin: const Offset(.5, .5)).outer,
    ]);
    final frame = CraftPlane(
      id: 'wall',
      origin: Vector3.zero(),
      u: Vector3(1, 0, 0),
      v: Vector3(0, 1, 0),
      region: region,
      grids: [],
    );
    final g = regionGeometry('cut', frame, region, .01);
    final edges = meshEdges(g).segments;
    expect(edges, isNotEmpty);
    var opening = 0;
    for (final edge in edges) {
      final middle = (edge.a + edge.b) / 2;
      final onOuter =
          middle.x.abs() < 1e-6 ||
          (middle.x - 2).abs() < 1e-6 ||
          middle.y.abs() < 1e-6 ||
          (middle.y - 2).abs() < 1e-6;
      final onHole =
          ((middle.x - .5).abs() < 1e-6 || (middle.x - 1).abs() < 1e-6) &&
              middle.y >= .5 - 1e-6 &&
              middle.y <= 1.25 + 1e-6 ||
          ((middle.y - .5).abs() < 1e-6 || (middle.y - 1.25).abs() < 1e-6) &&
              middle.x >= .5 - 1e-6 &&
              middle.x <= 1 + 1e-6;
      expect(onOuter || onHole, true, reason: '$middle');
      if (onHole) opening++;
    }
    expect(opening, greaterThanOrEqualTo(12));
  });

  test('box has twelve key edges despite disconnected face vertices', () {
    final frame = CraftPlane(
      id: 'box',
      origin: Vector3.zero(),
      u: Vector3(1, 0, 0),
      v: Vector3(0, 1, 0),
      region: rectangle(1, 1),
      grids: [],
    );
    expect(
      meshEdges(regionGeometry('box', frame, frame.region, 1)).segments,
      hasLength(12),
    );
  });
}
