import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/ui/rotation_gizmo.dart';
import 'move_test.dart' show world, furniture;
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  testWidgets(
    'rotation handle holds furniture through invalid placement and camera panning',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.22, .9));
      final pillow = furniture(
        w,
        RoomItem.pillow,
        const Offset(.22, 1.1),
        support: w.surface(bed.id, 'top'),
      );
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final selection = state.selection as RoomSelection;
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final camera = scene.camera!;
      state.navigation.restorePose(
        lookAt: Vector3(.22, 0, -.9),
        distance: 2.2,
        yaw: -math.pi / 2,
      );
      w.showRoomColors.value = false;
      selection.select((kind: SelectionKind.object, id: bed.id));
      await tester.pumpAndSettle();
      final before = w.encode();
      await tester.tap(find.byKey(const Key('selection-rotate')));
      await tester.pumpAndSettle();
      final gizmoFinder = find.byType(RotationGizmo);
      RotationGizmo gizmo() => tester.widget<RotationGizmo>(gizmoFinder);
      final center = gizmo().center;
      final radius = gizmo().ringRadius;
      final cameraBefore = camera.target.clone();
      final handleDrag = await tester.startGesture(center + Offset(radius, 0));
      await handleDrag.moveTo(center + Offset(radius * .7, radius * .7));
      await tester.pump();
      await handleDrag.moveTo(center + Offset(0, radius));
      await tester.pump();
      await handleDrag.up();
      await tester.pumpAndSettle();
      expect(gizmo().rotationDeg, closeTo(90, 1e-6));
      expect((camera.target - cameraBefore).length, lessThan(1e-8));
      expect(w.encode(), before);
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(gizmoFinder, findsOneWidget); // Invalid placement remains held.
      expect(w.encode(), before);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const Key('room-action-alert')), findsOneWidget);
      await screenshot(tester, 'rotation-placement-alert');
      // Start away from the handle, so the normal camera gesture pans the held craft.
      final pan = await tester.startGesture(center + const Offset(140, -10));
      await pan.moveBy(const Offset(-30, 0));
      await tester.pump();
      await pan.moveBy(const Offset(-170, 0));
      await tester.pump();
      await pan.up();
      await tester.pumpAndSettle();
      expect((camera.target - cameraBefore).length, greaterThan(.2));
      expect(w.encode(), before);
      // Finish at a non-cardinal, non-five-degree angle via the rotation handle.
      final fine = await tester.startGesture(center + Offset(0, radius));
      await fine.moveTo(center + Offset(radius * .7, radius * .7));
      await tester.pump();
      const angle = 37.5 * math.pi / 180;
      await fine.moveTo(
        center + Offset(math.cos(angle), math.sin(angle)) * radius,
      );
      await tester.pump();
      await fine.up();
      await tester.pumpAndSettle();
      expect(gizmo().rotationDeg, closeTo(37.5, 1e-6));
      final expectedVertices = {
        for (final mesh in scene.meshes.where(
          (m) =>
              m.id.startsWith('@move/${bed.id}/') ||
              m.id.startsWith('@move/${pillow.id}/'),
        ))
          mesh.id.substring(6): [
            for (final v in mesh.geometry.vertices)
              mesh.transformMatrix.transformed3(v),
          ],
      };
      expect(expectedVertices.length, 2);
      await screenshot(tester, 'free-rotation-held');
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(
        gizmoFinder,
        findsNothing,
        reason:
            'Target: ${camera.target}; alert: ${tester.widgetList<Text>(find.byKey(const Key('room-action-alert'))).map((t) => t.data)}',
      );
      expect(w.entities[bed.id]!.alignment, closeTo(angle, 1e-8));
      expect(w.entities[pillow.id]!.alignment, closeTo(angle, 1e-8));
      expect(
        w.entities[bed.id]!.object.region.bounds.center.dx,
        greaterThan(.5),
      );
      for (final entry in expectedVertices.entries) {
        final mesh = scene.meshes.singleWhere((m) => m.id == entry.key);
        final actual = [
          for (final v in mesh.geometry.vertices)
            mesh.transformMatrix.transformed3(v),
        ];
        for (var axis = 0; axis < 3; axis++) {
          expect(
            actual.map((v) => v[axis]).reduce(math.min),
            closeTo(entry.value.map((v) => v[axis]).reduce(math.min), 1e-7),
          );
          expect(
            actual.map((v) => v[axis]).reduce(math.max),
            closeTo(entry.value.map((v) => v[axis]).reduce(math.max), 1e-7),
          );
        }
      }
      w.history(false);
      expect(w.encode(), before);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
