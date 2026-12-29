import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/geometry/geometry.dart' show MaterialModel;
import 'package:flatmates/protoplane/meshes.dart' show regionGeometry;
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/room_builder/assignment_links.dart';
import 'package:flatmates/room_builder/assignment_links_overlay.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/assignment_visibility.dart';
import 'package:flatmates/room_builder/model.dart';
import 'assignment_links_test.dart' show fixture;

void main() {
  for (final projection in ProjectionType.values) {
    test(
      'occupancy masks respect foreground walls, openings and cutaways ($projection)',
      () {
        final scene = Scene();
        addTearDown(scene.dispose);
        final camera = Camera(
          name: 'test',
          position: Vector3(0, 1, 4),
          target: Vector3.zero(),
          projection: projection,
          orthographicScale: 2,
        );
        const size = Size(400, 400);
        final point = Vector3(0, .2, 0);
        final screen = camera.projectToScreen(point, size)!;
        CraftPlane wallPlane(double z) => CraftPlane(
          id: 'wall',
          origin: Vector3(-1, 0, z),
          u: Vector3(1, 0, 0),
          v: Vector3(0, 1, 0),
          region: rectangle(2, 2),
          grids: const [],
        );
        final wall = Mesh(
          id: 'room/wall-0/0',
          name: 'Wall',
          geometry: regionGeometry('wall', wallPlane(1), rectangle(2, 2), .01),
          material: const MaterialModel(color: Colors.white, doubleSided: true),
        );
        scene.addMesh(wall);
        Path visible() =>
            AssignmentMarkerVisibility(scene, camera, size).atPoint(point);
        expect(visible().contains(screen), false);
        final floor = CraftPlane(
          id: 'floor',
          origin: Vector3(0, .013, 0),
          u: Vector3(1, 0, 0),
          v: Vector3(0, 0, -1),
          region: rectangle(2, 2),
          grids: const [],
        );
        final floorScreen = camera.projectToScreen(floor.origin, size)!;
        expect(
          AssignmentMarkerVisibility(
            scene,
            camera,
            size,
          ).onPlane(floor).contains(floorScreen),
          false,
        );
        final opening = Region(rectangle(2, 2).outer, [
          rectangle(.5, 1, origin: const Offset(.75, .05)).outer,
        ]);
        wall.geometry = regionGeometry('wall-cut', wallPlane(1), opening, .01);
        expect(visible().contains(screen), true);
        final visibility = AssignmentMarkerVisibility(scene, camera, size);
        final bounds = Rect.fromCenter(center: screen, width: 50, height: 30);
        final full = visibility.atPoint(point);
        final bounded = visibility.atPoint(point, bounds: bounds);
        for (var x = bounds.left + 1; x < bounds.right; x += 3) {
          for (var y = bounds.top + 1; y < bounds.bottom; y += 3) {
            expect(bounded.contains(Offset(x, y)), full.contains(Offset(x, y)));
          }
        }
        final left = Vector3(-.7, .2, 0);
        expect(
          AssignmentMarkerVisibility(
            scene,
            camera,
            size,
          ).atPoint(left).contains(camera.projectToScreen(left, size)!),
          false,
        );
        wall.geometry = regionGeometry(
          'wall-behind',
          wallPlane(-1),
          rectangle(2, 2),
          .01,
        );
        expect(visible().contains(screen), true);
        wall.geometry = regionGeometry(
          'wall',
          wallPlane(1),
          rectangle(2, 2),
          .01,
        );
        wall.visible = false;
        expect(visible().contains(screen), true);
        wall.visible = true;
        wall.material = const MaterialModel(
          color: Colors.white,
          opacity: 0,
          doubleSided: true,
        );
        expect(visible().contains(screen), true);
      },
    );
  }

  test(
    'visibility cache survives actor updates and refreshes only for view or wall changes',
    () {
      final scene = Scene();
      addTearDown(scene.dispose);
      final camera = Camera(
        name: 'cache',
        position: Vector3(0, 1, 4),
        target: Vector3.zero(),
      );
      const size = Size(400, 400);
      final frame = CraftPlane(
        id: 'wall',
        origin: Vector3(-1, 0, 1),
        u: Vector3(1, 0, 0),
        v: Vector3(0, 1, 0),
        region: rectangle(2, 2),
        grids: const [],
      );
      final source = regionGeometry('wall', frame, frame.region, .01);
      Mesh wall() => Mesh(
        id: 'room/wall-0/0',
        name: 'Wall',
        geometry: source,
        material: const MaterialModel(color: Colors.white, doubleSided: true),
      );
      var cover = wall();
      scene.addMesh(cover);
      final cache = AssignmentVisibilityCache();
      var current = cache.update(scene, camera, size);
      final point = Vector3(0, .2, 0);
      final mask = current.atPoint(point);
      expect(cache.update(scene, camera, size), same(current));
      expect(cache.value!.atPoint(point), same(mask));
      // Recreated render wrappers with identical geometry do not discard masks.
      cover = wall();
      scene.setMeshes([cover]);
      expect(cache.update(scene, camera, size), same(current));
      final actor = Mesh(
        id: '@friend/test/body',
        name: 'Friend',
        geometry: source,
        material: const MaterialModel(color: Colors.blue),
      );
      scene.addMesh(actor);
      expect(cache.update(scene, camera, size), same(current));
      scene.addListener(() => cache.update(scene, camera, size));
      actor.position.x = .2;
      scene.markMeshesChanged({actor});
      expect(cache.value, same(current));
      // Material color/opacity changes above the occlusion cutoff preserve masks.
      cover.material = const MaterialModel(
        color: Colors.red,
        opacity: .5,
        doubleSided: true,
      );
      scene.markMeshesChanged({cover});
      expect(cache.value, same(current));
      cover.visible = false;
      scene.markMeshesChanged({cover});
      expect(cache.value, isNot(same(current)));
      current = cache.value!;
      expect(
        current.atPoint(point).contains(camera.projectToScreen(point, size)!),
        true,
      );
      cover.visible = true;
      scene.markMeshesChanged({cover});
      expect(cache.value, isNot(same(current)));
      current = cache.value!;
      cover.geometry = regionGeometry(
        'cut',
        frame,
        Region(frame.region.outer, [
          rectangle(.5, 1, origin: const Offset(.75, .05)).outer,
        ]),
        .01,
      );
      scene.markMeshesChanged({cover});
      expect(cache.value, isNot(same(current)));
      expect(
        cache.value!
            .atPoint(point)
            .contains(camera.projectToScreen(point, size)!),
        true,
      );
      current = cache.value!;
      cover.position.x = .1;
      scene.markMeshesChanged({cover});
      expect(cache.value, isNot(same(current)));
      current = cache.value!;
      camera.setPosition(camera.position + Vector3(.1, 0, 0));
      scene.notifyListeners();
      expect(cache.value, isNot(same(current)));
      current = cache.value!;
      expect(
        cache.update(scene, camera, const Size(800, 600)),
        isNot(same(current)),
      );
    },
  );

  testWidgets(
    'floor occupancy fills at 25 percent without a stroke and clips missing floor',
    (tester) async {
      final f = fixture();
      final friend = f.world.friends['friend-1']!;
      final scene = Scene();
      addTearDown(scene.dispose);
      final camera = Camera(
        name: 'floor',
        position: Vector3(0, 4, 0),
        target: Vector3.zero(),
        up: Vector3(0, 0, -1),
        projection: ProjectionType.orthographic,
        orthographicScale: 1,
      );
      const size = Size(400, 400);
      final frame = groundFrame('floor');
      await tester.runAsync(() async {
        for (final cut in [false, true]) {
          final region = Region(
            rectangle(2, 2, origin: const Offset(-1, -1)).outer,
            cut ? [rectangle(.2, .2, origin: const Offset(.2, -.1)).outer] : [],
          );
          final destination = AssignmentDestination('floor', Vector3.zero(), [
            AssignmentOccupant(friend, [AssignmentSlot.residency]),
          ], floor: RoomSurface('room', 'floor', frame, [region]));
          final recorder = ui.PictureRecorder();
          OccupancyAreaPainter(
            destination: destination,
            visibility: AssignmentMarkerVisibility(scene, camera, size),
          ).paint(Canvas(recorder), size);
          final picture = recorder.endRecording();
          final image = await picture.toImage(400, 400);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int alpha(int x, int y) => bytes.getUint8((y * 400 + x) * 4 + 3);
          expect(alpha(200, 200), inInclusiveRange(63, 64));
          expect(
            alpha(140, 200),
            greaterThan(0),
          ); // .3 world units at this zoom.
          expect(alpha(260, 200), 0);
          expect(alpha(220, 200), inInclusiveRange(63, 64));
          expect(alpha(259, 200), cut ? 0 : inInclusiveRange(1, 64));
          expect(alpha(262, 200), 0); // No stroke outside the radius.
          image.dispose();
          picture.dispose();
        }
      });
    },
  );
}
