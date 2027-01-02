import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/drawing_visibility.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_construction_test.dart' show loop;

void main() {
  for (final size in [
    const Size(900, 700),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('intermediate zoom is one third toward outer at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = ProtoplaneController();
      addTearDown(model.dispose);
      expect(model.applyVolumeStroke(model.startingTile, loop(0, 0)), isTrue);
      await tester.pumpWidget(
        MaterialApp(
          home: ProtoplaneConceptView(controller: model, animateFog: false),
        ),
      );
      await tester.pumpAndSettle();
      final camera = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene
          .camera!;
      double distance() => (camera.position - camera.target).length;
      final middle = distance(), target = camera.target.clone();
      Future<void> zoom(double scale) async {
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        final at = size.center(Offset.zero);
        await gesture.panZoomStart(at);
        await gesture.panZoomUpdate(at, scale: scale);
        await gesture.panZoomEnd();
        await tester.pumpAndSettle();
      }

      await zoom(.65);
      final intermediate = distance();
      await zoom(.65);
      final outer = distance();
      expect(intermediate, closeTo(middle + (outer - middle) / 3, .001));
      expect(intermediate, greaterThan(middle));
      expect(intermediate, lessThan(outer));
      await zoom(.65);
      expect(distance(), closeTo(outer, .001));
      await zoom(1.5);
      expect(distance(), closeTo(intermediate, .001));
      await zoom(1.5);
      expect(distance(), closeTo(middle, .001));
      expect((camera.target - target).length, lessThan(.001));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('room framing, corner rotation and stepped pinch at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final c = ProtoplaneController();
      addTearDown(c.dispose);
      expect(c.applyVolumeStroke(c.startingTile, loop(0, 0)), isTrue);
      final first = c.objects.values.single;
      expect(c.applyVolumeStroke(c.startingTile, loop(1, 0)), isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: ProtoplaneConceptView(controller: c, animateFog: false),
        ),
      );
      await tester.pumpAndSettle();
      final scene = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene;
      final camera = scene.camera!;
      final initial = camera.position.clone();
      final initialScale = camera.orthographicScale;
      final initialDistance = (camera.position - camera.target).length;
      final floor = c.planes['surface-${first.id}-floor-in-0']!;
      final projected = first.region.outer
          .map(
            (p) => camera.projectToScreen(c.objectPlane(first).point(p), size)!,
          )
          .toList();
      final width =
          projected.map((p) => p.dx).reduce((a, b) => a > b ? a : b) -
          projected.map((p) => p.dx).reduce((a, b) => a < b ? a : b);
      expect(width, closeTo(size.shortestSide * .75, .01));
      for (final p in projected) {
        expect((Offset.zero & size).deflate(12).contains(p), isTrue);
      }
      expect(
        scene.meshes.where(
          (m) => m.id.startsWith('ground-') || m.id.startsWith('terrain-wall-'),
        ),
        isEmpty,
      );
      await tester.dragFrom(size.center(Offset.zero), const Offset(80, 0));
      await tester.pumpAndSettle();
      expect((camera.position - initial).length, greaterThan(.001));
      expect(camera.orthographicScale, closeTo(initialScale, 1e-8));
      expect(
        (camera.position - camera.target).length,
        closeTo(initialDistance, 1e-8),
      );
      final panTarget = camera.target.clone();
      final oldForward = camera.forward;
      Future<void> panZoom(Offset pan, double scale) async {
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        final at = size.center(Offset.zero);
        await gesture.panZoomStart(at);
        await gesture.panZoomUpdate(at, pan: pan, scale: scale);
        await gesture.panZoomEnd();
        await tester.pumpAndSettle();
      }

      final a = await tester.startGesture(
        size.center(Offset.zero) - const Offset(0, 60),
        pointer: 1,
      );
      final b = await tester.startGesture(
        size.center(Offset.zero) + const Offset(0, 60),
        pointer: 2,
      );
      await a.moveBy(const Offset(-120, 0));
      await b.moveBy(const Offset(-120, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect((camera.target - panTarget).length, lessThan(.001));
      final oldHorizontal = oldForward.clone()..y = 0;
      final newHorizontal = camera.forward..y = 0;
      expect(
        oldHorizontal.normalized().dot(newHorizontal.normalized()),
        closeTo(0, .001),
      );
      expect(camera.orthographicScale, closeTo(initialScale, 1e-8));
      await panZoom(const Offset(150, 0), 1);
      expect(camera.forward.dot(oldForward), closeTo(1, .001));
      final medium = (camera.position - camera.target).length;
      final zoomTarget = camera.target.clone();
      await panZoom(Offset.zero, 1.5);
      expect(
        (camera.position - camera.target).length,
        closeTo(medium / 2, .001),
      );
      expect((camera.target - zoomTarget).length, lessThan(.001));
      final blockers = drawingBlockers(scene, camera, size, floor);
      expect(blockers, isNotEmpty);
      for (final mesh in scene.meshes.where((m) => blockers.contains(m.id))) {
        expect(mesh.material.opacity, 0, reason: mesh.id);
      }
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${first.id}-floor-'))
            .first
            .material
            .opacity,
        greaterThan(0),
      );
      await panZoom(Offset.zero, .65);
      expect((camera.position - camera.target).length, closeTo(medium, .001));
      expect((camera.target - zoomTarget).length, lessThan(.001));
      await panZoom(Offset.zero, .65);
      final intermediate = (camera.position - camera.target).length;
      expect(intermediate, greaterThan(medium));
      expect((camera.target - zoomTarget).length, lessThan(.001));
      expect(
        scene.meshes
            .where((m) => m.id.contains('-roof-'))
            .every((m) => m.material.opacity == 0),
        isTrue,
      );
      await panZoom(Offset.zero, .65);
      final outer = (camera.position - camera.target).length;
      expect(outer, greaterThanOrEqualTo(16));
      expect(intermediate, closeTo(medium + (outer - medium) / 3, .001));
      expect((camera.target - zoomTarget).length, lessThan(.001));
      expect(
        scene.meshes
            .where((m) => m.id.contains('-roof-'))
            .every((m) => m.material.opacity > 0),
        isTrue,
      );
      await panZoom(Offset.zero, 1.5);
      expect(
        (camera.position - camera.target).length,
        closeTo(intermediate, .001),
      );
      await panZoom(Offset.zero, 1.5);
      expect((camera.position - camera.target).length, closeTo(medium, .001));
      expect((camera.target - zoomTarget).length, lessThan(.001));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
