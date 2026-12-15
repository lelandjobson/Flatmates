import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app;
import 'wall_visibility_test.dart' show shakeCamera;
import 'package:flatmates/room_builder/wall_visibility.dart';

void main() {
  for (final tool in ['scissors']) {
    testWidgets(
      '$tool previews hovered architecture, isolates it and restores the scene',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        for (final x in [.75, 2.25]) {
          world.place(world.preview(RoomItem.square, Offset(x, .75)));
        }
        world.place(
          world.preview(
            RoomItem.bed,
            const Offset(.75, .75),
            support: world.surface(world.volumes.first.id, 'floor'),
          ),
        );
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Edit controls'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(tool));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final navigation = state.navigation as MapLookCameraController;
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final camera = scene.camera!;
        final wall = world.surfaces.firstWhere(
          (s) =>
              s.owner == world.volumes.last.id &&
              s.wall &&
              s.regions.isNotEmpty &&
              s.frame.point(s.frame.region.bounds.center).z.abs() < .03,
        );
        // Hover preview must work past the old distance < 3 gate.
        navigation.restorePose(
          lookAt: Vector3(1.5, .5, 0),
          distance: 4,
          yaw: -math.pi / 2,
        );
        navigation.animateLookAt(Vector3(1.5, .5, 0), preserveHeight: true);
        await tester.pumpAndSettle();
        final view = find.byKey(const Key('room-world'));
        Offset at(RoomSurface s) =>
            tester.getTopLeft(view) +
            camera.projectToScreen(
              s.frame.point(s.frame.region.bounds.center),
              tester.getSize(view),
            )!;
        final pointer = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await pointer.addPointer(location: at(wall));
        await pointer.moveTo(at(wall) + const Offset(1, 0));
        await tester.pumpAndSettle();
        FaceInkPainter ink() => tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<FaceInkPainter>()
            .single;
        expect(ink().focus?.owner, wall.owner);
        expect(ink().focus?.key, wall.key);
        expect(state.globalFocus, false);
        expect(
          scene.meshes
              .where((m) => world.entities.containsKey(m.id.split('/').first))
              .every((m) => m.material.opacity == 1),
          true,
        );
        final before = world.encode();
        final meshIds = scene.meshes.map((m) => m.id).toSet();
        final visibility = {for (final m in scene.meshes) m.id: m.visible};
        final opacities = {
          for (final m in scene.meshes) m.id: m.material.opacity,
        };
        await tester.tapAt(at(wall));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at(wall));
        await tester.pumpAndSettle();
        expect(state.globalFocus, true);
        expect((state.focus as RoomSurface).key, wall.key);
        expect((state.focus as RoomSurface).owner, wall.owner);
        expect(scene.meshes.where((m) => m.visible), isNotEmpty);
        void checkBackground(double opacity, double saturation) {
          for (final mesh in scene.meshes) {
            final key = mesh.id.startsWith('${wall.owner}/${wall.key}/');
            expect(
              mesh.material.opacity,
              closeTo(key ? 1 : opacities[mesh.id]! * opacity, 1e-9),
            );
            expect(mesh.colorSaturation, key ? 1 : saturation);
            if (!key) expect(mesh.castsShadow, false);
          }
          // Click-through is independent of the visual opacity, even at 100%.
          expect(state.visible, {'${wall.owner}/${wall.key}'});
        }

        expect(world.focusBackgroundOpacity.value, .15);
        expect(world.focusBackgroundSaturation.value, 1);
        checkBackground(.15, 1);
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        final opacitySlider = find.byKey(const Key('focus-background-opacity'));
        final saturationSlider = find.byKey(
          const Key('focus-background-saturation'),
        );
        final scrollable = find
            .descendant(
              of: find
                  .descendant(
                    of: find.byType(RoomBuilderDevTools),
                    matching: find.byType(ListView),
                  )
                  .first,
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          opacitySlider,
          120,
          scrollable: find
              .descendant(
                of: find
                    .descendant(
                      of: find.byType(RoomBuilderDevTools),
                      matching: find.byType(ListView),
                    )
                    .first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        for (final value in [0.0, .35, 1.0, .15]) {
          await tester.scrollUntilVisible(
            opacitySlider,
            -80,
            scrollable: scrollable,
          );
          await tester.pumpAndSettle();
          tester.widget<Slider>(opacitySlider).onChanged!(value);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            saturationSlider,
            80,
            scrollable: scrollable,
          );
          await tester.pumpAndSettle();
          tester.widget<Slider>(saturationSlider).onChanged!(value);
          await tester.pumpAndSettle();
          checkBackground(value, value);
        }
        await tester.tap(find.byTooltip('Close devtools'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('room-graph-overlay')), findsNothing);
        expect(ink().focus?.key, wall.key);
        // Hovering other geometry cannot move the pinned dots.
        await pointer.moveTo(tester.getCenter(view));
        await tester.pump();
        expect(ink().focus?.owner, wall.owner);
        await tester.tapAt(at(wall));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at(wall));
        await tester.pumpAndSettle();
        expect(state.globalFocus, false);
        expect(scene.meshes.map((m) => m.id).toSet(), meshIds);
        expect({for (final m in scene.meshes) m.id: m.visible}, visibility);
        expect(world.encode(), before);
        expect({
          for (final m in scene.meshes) m.id: m.material.opacity,
        }, opacities);
        expect(
          scene.meshes.every(
            (m) => m.colorSaturation == 1 && m.appearanceFilter == null,
          ),
          true,
        );
        // Near-camera fade is bypassed only for these tools, not disabled in settings.
        navigation.restorePose(
          lookAt: wall.frame.point(wall.frame.region.bounds.center),
          distance: 1,
          yaw: -math.pi / 2,
        );
        await tester.pumpAndSettle();
        expect(world.fadeNearbyObjects.value, true);
        expect(
          scene.meshes
              .where((m) => world.entities.containsKey(m.id.split('/').first))
              .every((m) => m.material.opacity == 1),
          true,
        );
        await shakeCamera(tester);
        await tester.pumpAndSettle();
        expect((state.visibility as RoomVisibility).hasHidden, false);
        await tester.tap(find.byTooltip('trash'));
        await tester.pumpAndSettle();
        expect(
          scene.meshes.any(
            (m) =>
                world.entities.containsKey(m.id.split('/').first) &&
                m.material.opacity < 1,
          ),
          true,
        );
        await pointer.removePointer();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
