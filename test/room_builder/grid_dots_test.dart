import 'dart:ui';
import 'dart:ui' as ui;
import 'package:flutter/material.dart' show Colors;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/grid_dots.dart';
import 'package:flatmates/room_builder/gpu_ink.dart';
import 'package:flatmates/room_builder/mesh_edits.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
  late RoomBuilderController world;
  late RoomSurface floor;
  late RoomGridDots dots;
  setUp(() {
    world = RoomBuilderController(roomSide: 1);
    world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
    floor = world.surface(world.volumes.single.id, 'floor')!;
    dots = RoomGridDots();
  });
  tearDown(() {
    dots.dispose();
    world.dispose();
  });
  double opacity(Offset at) =>
      dots.layers
          .where((l) => l.points.contains(at))
          .map((l) => l.opacity)
          .firstOrNull ??
      0;

  test(
    'refinement fades only added dots, and coarsening fades them out in 200ms',
    () {
      const coarse = Offset(.5, .5), fine = Offset(.25, .25);
      dots.update(floor, .5, reducedMotion: true);
      expect(opacity(coarse), 1);
      dots.update(floor, .25);
      expect(opacity(coarse), 1);
      expect(opacity(fine), 0);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), .5);
      expect(opacity(coarse), 1);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), 1);
      expect(dots.animating, false);
      dots.update(floor, .5);
      expect(opacity(fine), 1);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), .5);
      expect(opacity(coarse), 1);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), 0);
      expect(dots.layers.expand((l) => l.points), isNot(contains(fine)));
    },
  );

  test(
    'rapid threshold reversals start from current opacity without blinking',
    () {
      const fine = Offset(.25, .25);
      dots.update(floor, .5, reducedMotion: true);
      dots.update(floor, .25);
      dots.advance(const Duration(milliseconds: 80));
      expect(opacity(fine), closeTo(.4, 1e-9));
      dots.update(floor, .5);
      expect(opacity(fine), closeTo(.4, 1e-9));
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), closeTo(.2, 1e-9));
      dots.update(floor, .25);
      expect(opacity(fine), closeTo(.2, 1e-9));
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), closeTo(.6, 1e-9));
      // Rebuilding for a camera pan must not restart the transition.
      dots.update(floor, .25);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(fine), 1);
    },
  );

  test(
    'focus changes, removed material and reduced motion leave no stale dots',
    () {
      dots.update(floor, .5, reducedMotion: true);
      dots.update(floor, .25);
      dots.update(floor, .25, reducedMotion: true);
      expect(dots.animating, false);
      expect(dots.layers.every((l) => l.opacity == 1), true);
      dots.update(floor, .125);
      final changed = RoomSurface(floor.owner, floor.key, floor.frame, [
        rectangle(.5, 1),
      ]);
      dots.update(changed, .125);
      expect(
        dots.layers.expand((l) => l.points).every((p) => p.dx <= .5),
        true,
      );
      dots.update(null, .125, reducedMotion: true);
      expect(dots.layers, isEmpty);
      expect(dots.animating, false);
      dots.update(floor, .125, reducedMotion: true);
      expect(dots.layers.every((l) => l.opacity == 1), true);
    },
  );

  test(
    'whole grids fade in and out, reverse smoothly, and retain each face',
    () {
      const point = Offset(.5, .5);
      dots.update(floor, .5);
      expect(opacity(point), 0);
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(point), .5);
      dots.update(null, .5);
      expect(opacity(point), .5);
      expect(dots.layers.single.surface, same(floor));
      dots.advance(const Duration(milliseconds: 100));
      expect(opacity(point), .25);
      dots.update(floor, .5);
      expect(opacity(point), .25);
      dots.advance(RoomGridDots.duration);
      expect(opacity(point), 1);
      final wall = world.surface(floor.owner, 'wall-0-0')!;
      dots.update(wall, .25);
      expect(
        gridDotFaces(dots.layers).map((f) => f.surface.key),
        containsAll(['floor', 'wall-0-0']),
      );
      dots.advance(const Duration(milliseconds: 100));
      expect(gridDotFaces(dots.layers).every((f) => f.opacity == .5), true);
      dots.update(wall, .25); // A camera refresh cannot restart either fade.
      dots.advance(const Duration(milliseconds: 100));
      expect(
        dots.layers.every((l) => l.surface.key == wall.key && l.opacity == 1),
        true,
      );
      dots.update(null, .25);
      dots.advance(RoomGridDots.duration);
      expect(dots.layers, isEmpty);
    },
  );

  testWidgets(
    'Canvas and GPU keep departing dots and vertices until their fade completes',
    (tester) async {
      final center = floor.frame.point(const Offset(.5, .5));
      final camera = Camera(
        name: 'departing grid',
        position: center + Vector3(0, 2, 0),
        target: center,
        up: Vector3(0, 0, -1),
        projection: ProjectionType.orthographic,
        orthographicScale: 1,
      );
      const viewport = Size(200, 200);
      dots.update(floor, .5, reducedMotion: true);
      dots.update(null, .5);
      final ink = RoomGpuInk();
      final meshes = ink.build(world, camera, viewport, {}, gridDots: dots);
      expect(
        meshes.map((m) => m.id.split('/').first),
        containsAll(['@grid', '@vertices']),
      );
      final geometries = [for (final mesh in meshes) mesh.geometry];
      Future<int> alpha() async {
        final recorder = ui.PictureRecorder();
        FaceInkPainter(
          world,
          camera,
          {},
          gridDots: dots,
        ).paint(Canvas(recorder), viewport);
        final picture = recorder.endRecording();
        final value = await tester.runAsync(() async {
          final image = await picture.toImage(200, 200);
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final value = data.getUint8((100 * 200 + 100) * 4 + 3);
          image.dispose();
          return value;
        });
        picture.dispose();
        return value!;
      }

      expect(await alpha(), 255);
      dots.advance(const Duration(milliseconds: 100));
      expect(ink.updateGridOpacity(dots), containsAll(meshes));
      expect(meshes.every((m) => m.material.opacity == .5), true);
      expect([for (final mesh in meshes) mesh.geometry], geometries);
      expect(await alpha(), inInclusiveRange(127, 128));
      dots.advance(const Duration(milliseconds: 100));
      ink.updateGridOpacity(dots);
      expect(meshes.every((m) => m.material.opacity == 0), true);
      expect(await alpha(), 0);
    },
  );

  test(
    'furniture has interior grid targets that refine on zoom and sit above its face',
    () {
      world.place(
        world.preview(RoomItem.desk, const Offset(.5, .5), support: floor),
      );
      final desk = world.entities.values.singleWhere(
        (e) => e.item == RoomItem.desk,
      );
      final top = itemMeshes(desk).singleWhere((m) => m.id.endsWith('/top'));
      final edits = RoomMeshEdits();
      final faces = [
        for (var i = 0; i < top.geometry.faces.length; i++)
          edits.surface(top, i)!,
      ]..sort((a, b) => b.frame.origin.y.compareTo(a.frame.origin.y));
      final surface = faces.firstWhere((s) => s.frame.normal.y.abs() > .99);
      final center = surface.frame.point(surface.frame.region.bounds.center);
      final camera = Camera(
        name: 'furniture dots',
        position: center + Vector3(0, 2, 0),
        target: center,
        up: Vector3(0, 0, -1),
        projection: ProjectionType.orthographic,
        orthographicScale: 1.2,
      );
      const viewport = Size(800, 600);
      final coarse = faceSpacing(camera, viewport, surface.frame);
      dots.update(surface, coarse, reducedMotion: true);
      final interior = surface.frame.region.bounds.deflate(.001);
      expect(
        dots.layers.expand((l) => l.points).where(interior.contains).length,
        greaterThanOrEqualTo(6),
      );
      camera.orthographicScale = .2;
      final fine = faceSpacing(camera, viewport, surface.frame);
      expect(fine, lessThan(coarse));
      dots.update(surface, fine);
      expect(dots.animating, true);
      expect(dots.layers.any((l) => l.target == 1 && l.opacity == 0), true);
      dots.advance(RoomGridDots.duration);
      final meshes = RoomGpuInk()
          .build(world, camera, viewport, {}, focus: surface, gridDots: dots)
          .where((m) => m.id.startsWith('@grid/'))
          .toList();
      expect(meshes, isNotEmpty);
      expect(
        meshes
            .expand((m) => m.geometry.vertices)
            .every((p) => p.y > center.y && p.y < center.y + .005),
        true,
      );
      expect(
        meshes.fold<int>(0, (n, m) => n + m.geometry.faces.length),
        dots.layers.expand((l) => l.points).length,
      );
      camera.orthographicScale = 1.2;
      dots.update(surface, faceSpacing(camera, viewport, surface.frame));
      expect(dots.layers.any((l) => l.target == 0 && l.opacity == 1), true);
      dots.advance(RoomGridDots.duration);
      expect(
        dots.layers.expand((l) => l.points).where(interior.contains).length,
        greaterThanOrEqualTo(6),
      );
    },
  );

  test(
    'GPU fades shared dot layers using opacity without replacing geometry',
    () {
      final camera = Camera(
        name: 'dots',
        position: Vector3(.5, 2, -.5),
        target: Vector3(.5, 0, -.5),
        up: Vector3(0, 0, -1),
        projection: ProjectionType.orthographic,
        orthographicScale: 1,
      );
      final ink = RoomGpuInk();
      dots.update(floor, .5, reducedMotion: true);
      dots.update(floor, .25);
      final meshes = ink
          .build(
            world,
            camera,
            const Size(600, 600),
            {},
            focus: floor,
            gridDots: dots,
          )
          .where((m) => m.id.startsWith('@grid/'))
          .toList();
      final base = meshes.singleWhere((m) => m.material.opacity == 1);
      final fine = meshes.singleWhere((m) => m.material.opacity == 0);
      final geometry = fine.geometry;
      dots.advance(const Duration(milliseconds: 100));
      expect(ink.updateGridOpacity(dots), contains(fine));
      expect(base.material.opacity, 1);
      expect(fine.material.opacity, .5);
      expect(fine.geometry, same(geometry));
      expect(fine.material.color, isNot(Colors.transparent));
      dots.advance(const Duration(milliseconds: 100));
      ink.updateGridOpacity(dots);
      expect(fine.material.opacity, 1);
      expect(fine.geometry, same(geometry));
    },
  );
}
