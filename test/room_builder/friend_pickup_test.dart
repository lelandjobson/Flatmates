import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'move_test.dart' show world;
import 'view_test.dart' show app, screenshot;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'friend pickup lifts from its original position to the $kind and follows the drag',
      (tester) async {
        const size = Size(390, 844);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = world();
        w.moveFriend('friend-1', const Offset(.75, .75));
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final dynamic state = tester.state(find.byType(RoomBuilderView));
        final selection = state.selection as RoomSelection;
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        const friend = (kind: SelectionKind.friend, id: 'friend-1');
        final originalCenter = selection.center(friend, w, scene)!;
        state.navigation.animateLookAt(originalCenter, preserveHeight: true);
        await tester.pumpAndSettle();
        await tester.tapAt(
          tester.getCenter(find.byKey(const Key('room-world'))),
        );
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        final camera = scene.camera!;
        final move = find.byKey(const Key('selection-move'));
        final bounds = projectedBounds(friend, w, scene, camera, size)!;
        expect(tester.getRect(move).bottom, lessThanOrEqualTo(bounds.top));
        expect(find.byKey(const Key('hover-label')), findsNothing);
        expect(find.byKey(const Key('properties-name')), findsOneWidget);
        final before = w.encode();
        final at = tester.getCenter(move);
        final original = camera.projectToScreen(
          selection.center(friend, w, scene)!,
          size,
        )!;
        Offset center(Mesh mesh) {
          final lo = mesh.geometry.vertices.first.clone(), hi = lo.clone();
          for (final v in mesh.geometry.vertices) {
            for (var i = 0; i < 3; i++) {
              if (v[i] < lo[i]) lo[i] = v[i];
              if (v[i] > hi[i]) hi[i] = v[i];
            }
          }
          return camera.projectToScreen(
            mesh.transformMatrix.transformed3((lo + hi) * .5),
            size,
          )!;
        }

        Mesh held() => scene.meshes.singleWhere(
          (m) => m.id == '@move/@friend/friend-1/body',
        );
        final drag = await tester.startGesture(at, kind: kind);
        var finger = at + const Offset(0, -22);
        await drag.moveTo(finger);
        await tester.pump();
        expect((center(held()) - original).distance, lessThan(1));
        await tester.pump(const Duration(milliseconds: 80));
        expect(
          (center(held()) - finger).distance,
          lessThan((original - finger).distance),
        );
        await tester.pump(const Duration(milliseconds: 80));
        expect((center(held()) - finger).distance, lessThan(1));
        expect(w.encode(), before);
        finger += const Offset(20, 35);
        await drag.moveTo(finger);
        await tester.pump();
        expect((center(held()) - finger).distance, lessThan(1));
        await screenshot(tester, 'friend-finger-pickup-${kind.name}');
        final expected = Camera.intersectPlane(
          ray: camera.unprojectRay(finger, size)!,
          point: Vector3(0, originalCenter.y + .16, 0),
          normal: Vector3(0, 1, 0),
        )!;
        await drag.up();
        await tester.pumpAndSettle();
        expect(
          (w.friends['friend-1']!.position - Offset(expected.x, -expected.z))
              .distance,
          lessThan(.01),
        );
        expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
        final placed = w.encode();
        final cancel = await tester.startGesture(
          tester.getCenter(move),
          kind: kind,
        );
        await cancel.moveBy(const Offset(22, 0));
        await tester.pump(const Duration(milliseconds: 80));
        await cancel.cancel();
        await tester.pumpAndSettle();
        expect(w.encode(), placed);
        expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
