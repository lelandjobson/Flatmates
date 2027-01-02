import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flatmates/ui/rotation_gizmo.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3, Matrix3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'move_test.dart' show world, furniture;
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  testWidgets(
    'resting orientation survives furniture rotation previews and cancellation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.75, .75));
      final f = w.friends['friend-1']!;
      w.moveFriendToSupport(f.id, w.placementOnFurniture(bed.id, f.id)!);
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final dynamic state = tester.state(find.byType(RoomBuilderView));
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final selection = state.selection as RoomSelection;
      final target = (kind: SelectionKind.object, id: bed.id);
      state.navigation.animateLookAt(
        selection.center(target, w, scene)!,
        preserveHeight: true,
      );
      await tester.pumpAndSettle();
      selection.select(target);
      await tester.pumpAndSettle();
      await screenshot(tester, 'resting-friend-aligned');
      final original = w.encode();
      await tester.tap(find.byKey(const Key('selection-rotate')));
      await tester.pumpAndSettle();
      final gizmo = tester.widget<RotationGizmo>(
        find.byKey(const Key('room-rotation-gizmo')),
      );
      gizmo.onRotationChanged(37.5);
      await tester.pumpAndSettle();
      final body = scene.meshes.singleWhere(
        (m) => m.id == '@move/@friend/${f.id}/body',
      );
      final transform = body.transformMatrix;
      final origin = transform.transformed3(Vector3.zero());
      final face = (transform.transformed3(Vector3(0, 0, 1)) - origin)
          .normalized();
      final head = (transform.transformed3(Vector3(0, 1, 0)) - origin)
          .normalized();
      final surface = w.occupancy.surfaces[f.supportLocation!.key]!;
      final expectedHead =
          Matrix3.rotationY(37.5 * math.pi / 180) * -surface.frame.v;
      expect(face.y, closeTo(1, 1e-7));
      expect((head - expectedHead).length, lessThan(1e-7));
      expect(w.encode(), original);
      await screenshot(tester, 'resting-friend-rotation-preview');
      gizmo.onDismiss();
      await tester.pumpAndSettle();
      expect(w.encode(), original);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final pointer in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'Move snaps a friend onto a seat at the reticle with $pointer',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = world();
        final chair = furniture(w, RoomItem.chair, const Offset(.85, .85));
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final dynamic state = tester.state(find.byType(RoomBuilderView));
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final selection = state.selection as RoomSelection;
        const friend = (kind: SelectionKind.friend, id: 'friend-1');
        state.navigation.animateLookAt(
          selection.center(friend, w, scene)!,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        selection.select(friend);
        await tester.pumpAndSettle();
        final before = w.encode();
        await tester.tap(find.byKey(const Key('selection-move')));
        await tester.pumpAndSettle();
        final target = w.placementOnFurniture(chair.id, friend.id)!;
        state.navigation.animateLookAt(
          w.occupancy.point(target)! + Vector3(0, .015, 0),
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        expect(w.encode(), before);
        final drop = await tester.startGesture(
          const Offset(60, 180),
          kind: pointer,
        );
        await drop.up();
        await tester.pumpAndSettle();
        expect(w.friends[friend.id]!.supportLocation, target);
        final actor = state.friendSimulation.actors[friend.id];
        expect(actor.body.position.y, lessThan(.4));
        await screenshot(tester, 'seated-friend-${pointer.name}');
        w.showTraversal.value = true;
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('occupancy-debug')), findsOneWidget);
        await screenshot(tester, 'seat-traversal-${pointer.name}');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
