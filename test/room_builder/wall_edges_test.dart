import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/geometry/geometry.dart' show MaterialModel;
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/mesh_edges.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/render_cache.dart';

List<RoomSurface> walls({double angle = 90, Region? first}) => [
  RoomSurface(
    'room',
    'wall-0',
    CraftPlane(
      id: 'first',
      origin: Vector3.zero(),
      u: Vector3(1, 0, 0),
      v: Vector3(0, 1, 0),
      region: rectangle(2, 2),
      grids: const [],
    ),
    [first ?? rectangle(2, 2)],
  ),
  RoomSurface(
    'room',
    'wall-1',
    CraftPlane(
      id: 'second',
      origin: Vector3(2, 0, 0),
      u: Vector3(
        math.cos(angle * math.pi / 180),
        0,
        math.sin(angle * math.pi / 180),
      ),
      v: Vector3(0, 1, 0),
      region: rectangle(2, 2),
      grids: const [],
    ),
    [rectangle(2, 2)],
  ),
];

bool atCorner(MeshEdge edge, double x) =>
    (edge.a.x - x).abs() < 1e-7 &&
    (edge.b.x - x).abs() < 1e-7 &&
    (edge.a.z - .01).abs() < 1e-7 &&
    (edge.b.z - .01).abs() < 1e-7;

void main() {
  for (final item in [RoomItem.square, RoomItem.triangle]) {
    test(
      '${item.name} room has a stroke at both inside ends of every wall',
      () {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        expect(world.place(world.preview(item, Offset.zero)), isNull);
        final cache = RoomRenderCache();
        cache.wallEdges.update(world.surfaces, cache.surfaceGeometry);
        for (final surface in world.surfaces.where((s) => s.wall)) {
          final g = cache.surfaceGeometry(surface).single;
          final original = meshEdges(g).segments;
          final added = cache.wallEdges.topology[g]!.segments.where(
            (e) =>
                !original.contains(e) &&
                (e.a - surface.frame.origin).dot(surface.frame.normal).abs() <
                    1e-7 &&
                (e.b - surface.frame.origin).dot(surface.frame.normal).abs() <
                    1e-7,
          );
          final insideJoins = added.where(
            (edge) => world.surfaces.any(
              (other) =>
                  other.wall &&
                  !identical(surface, other) &&
                  (edge.a - other.frame.origin).dot(other.frame.normal).abs() <
                      1e-7 &&
                  (edge.b - other.frame.origin).dot(other.frame.normal).abs() <
                      1e-7,
            ),
          );
          expect(insideJoins, hasLength(2), reason: surface.key);
        }
      },
    );
  }
  for (final angle in [60.0, 90.0, 120.0]) {
    test('intersecting slabs have an inside stroke at $angle degrees', () {
      final surfaces = walls(angle: angle), cache = RoomRenderCache();
      final x = 2 - .01 * math.tan(angle * math.pi / 360);
      // The visible join is inside both faces, absent from either mesh boundary.
      for (final surface in surfaces) {
        final g = cache.surfaceGeometry(surface).single;
        expect(meshEdges(g).segments.where((e) => atCorner(e, x)), isEmpty);
      }
      cache.wallEdges.update(surfaces, cache.surfaceGeometry);
      for (final surface in surfaces) {
        final g = cache.surfaceGeometry(surface).single;
        final topology = cache.wallEdges.topology[g]!;
        final join = topology.segments.where((e) => atCorner(e, x)).single;
        expect(join.a.y, closeTo(0, 1e-7));
        expect(join.b.y, closeTo(2, 1e-7));
        expect(topology.byFace[join.faces.single], contains(join));
        cache.wallEdges.update(surfaces, cache.surfaceGeometry);
        expect(cache.wallEdges.topology[g], same(topology));
      }
    });
  }

  test('openings clip the join; removing and restoring walls refreshes it', () {
    final surfaces = walls(
      first: Region(rectangle(2, 2).outer, [
        rectangle(.6, .8, origin: const Offset(1.5, .6)).outer,
      ]),
    );
    final cache = RoomRenderCache();
    cache.wallEdges.update(surfaces, cache.surfaceGeometry);
    final g = cache.surfaceGeometry(surfaces.first).single;
    final joins = cache.wallEdges.topology[g]!.segments
        .where((e) => atCorner(e, 1.99))
        .toList();
    expect(joins, hasLength(2));
    expect(
      joins.any((e) => (e.a.y - 0).abs() < 1e-7 && (e.b.y - .6).abs() < 1e-7),
      true,
    );
    expect(
      joins.any((e) => (e.a.y - 1.4).abs() < 1e-7 && (e.b.y - 2).abs() < 1e-7),
      true,
    );
    cache.wallEdges.update([surfaces.first], cache.surfaceGeometry);
    expect(cache.wallEdges.topology, isEmpty);
    cache.wallEdges.update(surfaces, cache.surfaceGeometry);
    expect(
      cache.wallEdges.topology[g]!.segments.where((e) => atCorner(e, 1.99)),
      hasLength(2),
    );
  });

  test('sloping cuts clip to the polygon rather than its bounds', () {
    final surfaces = walls(
      first: Region([
        Offset.zero,
        const Offset(2, 0),
        const Offset(2, 1),
        const Offset(0, 2),
      ]),
    );
    final cache = RoomRenderCache();
    cache.wallEdges.update(surfaces, cache.surfaceGeometry);
    final g = cache.surfaceGeometry(surfaces.first).single;
    final join = cache.wallEdges.topology[g]!.segments
        .where((e) => atCorner(e, 1.99))
        .single;
    expect(join.b.y, closeTo(1.005, 1e-7));
  });

  testWidgets('inside corner stroke is visible in the rendered 3D view', (
    tester,
  ) async {
    final surfaces = walls(), cache = RoomRenderCache();
    cache.wallEdges.update(surfaces, cache.surfaceGeometry);
    final center = Vector3(1.99, 1, .01);
    final scene = Scene(globalIllumination: 1)
      ..camera = Camera(
        name: 'corner',
        position: center + Vector3(-3, 2, 3),
        target: center,
        projection: ProjectionType.orthographic,
        orthographicScale: .15,
      );
    addTearDown(scene.dispose);
    await tester.runAsync(() async {
      Future<int> centerBrightness(bool intersections) async {
        scene.setMeshes([
          for (final surface in surfaces)
            for (final geometry in cache.surfaceGeometry(surface))
              Mesh(
                id: surface.key,
                name: surface.key,
                geometry: geometry,
                creaseEdges: true,
                edgeTopology: intersections
                    ? cache.wallEdges.topology[geometry]
                    : null,
                material: const MaterialModel(
                  color: Colors.white,
                  doubleSided: true,
                  strokeEdges: false,
                ),
              ),
        ]);
        final recorder = PictureRecorder();
        ScenePainter(
          scene: scene,
          meshEdgeSettings: const MeshEdgeSettings(width: 3),
        ).paint(Canvas(recorder), const Size(256, 256));
        final picture = recorder.endRecording();
        final image = await picture.toImage(256, 256);
        final bytes = (await image.toByteData(
          format: ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        final result = bytes[(128 * 256 + 128) * 4];
        image.dispose();
        picture.dispose();
        return result;
      }

      expect(await centerBrightness(false), greaterThan(180));
      expect(await centerBrightness(true), lessThan(110));
    });
  });
}
