import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/wall_visibility.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/gpu_ink.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app;

void main() {
  for (final supported in [false, true]) {
    testWidgets(
      'Properties and Move keep ${supported ? 'supported pillows' : 'beds'} opaque and pickable at close zoom',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        world.place(
          world.preview(
            RoomItem.bed,
            const Offset(.75, .75),
            support: world.surface(world.volumes.single.id, 'floor'),
          ),
        );
        final bed = world.entities.values.last;
        if (supported) {
          expect(
            world.place(
              world.preview(
                RoomItem.pillow,
                const Offset(.75, .75),
                support: world.surface(bed.id, 'top'),
              ),
            ),
            isNull,
          );
        }
        final target = world.entities.values.last;
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Edit controls'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('trash'));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final navigation = state.navigation as MapLookCameraController;
        navigation.configureView(orthographic: true, pitch: math.pi / 2);
        navigation.animateDistance(1);
        navigation.animateLookAt(
          world.objectGraph.nodes[target.id]!.position,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final originalMeshes = scene.meshes
            .where((m) => m.id.startsWith('${target.id}/'))
            .toList();
        expect(originalMeshes, isNotEmpty);
        final fadedOpacity = originalMeshes.first.material.opacity;
        expect(fadedOpacity, lessThan(1));
        final wallOpacities = {
          for (final m in scene.meshes)
            if (m.id.startsWith('${world.volumes.single.id}/wall-'))
              m.id: m.material.opacity,
        };
        expect(wallOpacities.values.any((opacity) => opacity < 1), true);
        final before = world.encode();

        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final selection = state.selection as RoomSelection;
        selection.setFilter(SelectionKind.object);
        await tester.pumpAndSettle();
        expect(selection.hovered?.id, target.id);
        for (final original in originalMeshes) {
          final mesh = scene.meshes.singleWhere((m) => m.id == original.id);
          expect(mesh.material.opacity, 1);
          expect(mesh.visible, true);
          expect(identical(mesh.geometry, original.geometry), true);
        }
        for (final entry in wallOpacities.entries) {
          expect(
            scene.meshes.singleWhere((m) => m.id == entry.key).material.opacity,
            entry.value,
          );
        }
        await tester.tap(find.byTooltip('Edit controls'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('trash'));
        await tester.pumpAndSettle();
        expect(
          scene.meshes
              .firstWhere((m) => m.id == originalMeshes.first.id)
              .material
              .opacity,
          closeTo(fadedOpacity, 1e-9),
        );

        await tester.tap(find.byTooltip('move'));
        await tester.pumpAndSettle();
        for (final original in originalMeshes) {
          final mesh = scene.meshes.singleWhere((m) => m.id == original.id);
          expect(mesh.material.opacity, 1);
          expect(mesh.visible, true);
          expect(identical(mesh.geometry, original.geometry), true);
        }
        for (final entry in wallOpacities.entries) {
          expect(
            scene.meshes.singleWhere((m) => m.id == entry.key).material.opacity,
            entry.value,
          );
        }
        final view = find.byKey(const Key('room-world'));
        final pickup = await tester.startGesture(tester.getCenter(view));
        await tester.pump();
        expect(
          scene.meshes.any((m) => m.id.startsWith('@move/${target.id}/')),
          true,
        );
        expect(world.encode(), before);
        await pickup.cancel();
        await tester.pumpAndSettle();
        for (final tool in ['scissors', 'pencil']) {
          await tester.tap(find.byTooltip(tool));
          await tester.pumpAndSettle();
          expect(
            scene.meshes
                .firstWhere((m) => m.id == originalMeshes.first.id)
                .material
                .opacity,
            1,
          );
        }
        expect(world.fadeNearbyObjects.value, true);
        expect(world.encode(), before);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  test(
    'nearby fading maps distance across 1.5 volume widths and preserves floors',
    () {
      expect(RoomProximityFade.atDistance(0, 1.5), .05);
      expect(RoomProximityFade.atDistance(1.125, 1.5), closeTo(.525, 1e-9));
      expect(RoomProximityFade.atDistance(2.25, 1.5), 1);
      expect(RoomProximityFade.atDistance(3, 1.5), 1);
      expect(RoomProximityFade.atDistance(1.5, 1), 1);
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final wall = world.surface(world.volumes.single.id, 'wall-0-0')!;
      final fade = RoomProximityFade();
      void update(Vector3 eye, {bool enabled = true}) => fade.update(
        enabled: enabled,
        eye: eye,
        volumeWidth: world.roomSide,
        surfaces: world.surfaces,
        objects: world.objectGraph.nodes.values,
      );
      final center = wall.frame.point(const Offset(.75, .5));
      update(center);
      expect(fade.surfaceOpacity(wall, world.entities), .05);
      expect(
        fade.surfaceOpacity(
          world.surface(wall.owner, 'floor')!,
          world.entities,
        ),
        1,
      );
      update(center - wall.frame.normal * 1.125);
      expect(fade.surfaceOpacity(wall, world.entities), closeTo(.525, 1e-9));
      update(center, enabled: false);
      expect(fade.surfaceOpacity(wall, world.entities), 1);
      world.place(
        world.preview(
          RoomItem.chair,
          const Offset(.75, .75),
          support: world.surface(wall.owner, 'floor'),
        ),
      );
      final chair = world.entities.values.last;
      update(world.objectGraph.nodes[chair.id]!.position);
      expect(fade.entityOpacity(chair, world.entities), .05);
    },
  );

  testWidgets(
    'Devtools nearby fade defaults on and changes without save writes',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      final before = world.encode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RoomBuilderDevTools(
              world: world,
              onClose: () {},
              onClear: () {},
            ),
          ),
        ),
      );
      final toggle = find.byKey(const Key('fade-nearby-objects'));
      expect(tester.widget<SwitchListTile>(toggle).value, true);
      await tester.tap(toggle);
      await tester.pump();
      expect(world.fadeNearbyObjects.value, false);
      expect(world.encode(), before);
      expect(world.canUndo, false);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Properties selects furniture regardless of fade settings and edit focus keeps its face opaque with dark dots',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      world.place(
        world.preview(
          RoomItem.bed,
          const Offset(.75, .75),
          support: world.surface(world.volumes.single.id, 'floor'),
        ),
      );
      final bed = world.entities.values.last;
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final navigation = state.navigation as MapLookCameraController;
      navigation.configureView(orthographic: true, pitch: math.pi / 2);
      navigation.animateDistance(1);
      navigation.animateLookAt(
        world.objectGraph.nodes[bed.id]!.position,
        preserveHeight: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final selection = state.selection as RoomSelection;
      selection.setFilter(SelectionKind.object);
      await tester.pumpAndSettle();
      expect(selection.hovered?.id, bed.id);
      world.fadeNearbyObjects.value = false;
      await tester.pumpAndSettle();
      expect(selection.hovered?.id, bed.id);
      world.fadeNearbyObjects.value = true;
      await tester.pumpAndSettle();
      expect(selection.hovered?.id, bed.id);
      await tester.tap(find.byTooltip('Edit controls'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('trash'));
      await tester.pumpAndSettle();
      final view = find.byKey(const Key('room-world'));
      final at = tester.getCenter(view);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      final focus = state.focus as RoomSurface;
      expect(focus.owner, bed.id);
      expect(focus.key, startsWith('@mesh/'));
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${bed.id}/'))
            .every((m) => m.material.opacity == 1),
        true,
      );
      final grid = RoomGpuInk()
          .build(world, scene.camera!, tester.getSize(view), {}, focus: focus)
          .singleWhere((m) => m.id.startsWith('@grid/'));
      expect(grid.geometry.vertices, isNotEmpty);
      expect(grid.material.color, roomDotColor);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'focus pins the reticle wall and double-tapping a faded wall changes key and centers it',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      for (final x in [.75, 2.25]) {
        world.place(world.preview(RoomItem.square, Offset(x, .75)));
      }
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit controls'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('trash'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final navigation = state.navigation as MapLookCameraController;
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final camera = scene.camera!;
      final walls = [
        for (final room in world.volumes)
          world.surfaces.firstWhere(
            (s) =>
                s.owner == room.id &&
                s.wall &&
                s.regions.isNotEmpty &&
                s.frame.point(s.frame.region.bounds.center).z.abs() < .03,
          ),
      ];
      final a = walls.first, b = walls.last;
      final center = a.frame.point(a.frame.region.bounds.center);
      navigation.restorePose(lookAt: center, distance: 1.5, yaw: -math.pi / 2);
      navigation.animateLookAt(center, preserveHeight: true);
      await tester.pumpAndSettle();
      final view = find.byKey(const Key('room-world'));
      Offset at(RoomSurface wall) =>
          tester.getTopLeft(view) +
          camera.projectToScreen(
            wall.frame.point(wall.frame.region.bounds.center),
            tester.getSize(view),
          )!;
      double opacity(RoomSurface wall) => scene.meshes
          .firstWhere((m) => m.id.startsWith('${wall.owner}/${wall.key}/'))
          .material
          .opacity;
      RoomSurface? key() => state.focus as RoomSurface?;
      Future<void> doubleTap(Offset point) async {
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(point);
        await tester.pumpAndSettle();
      }

      expect(opacity(a), lessThan(1));
      expect(opacity(b), lessThan(1));
      expect(
        (state.visible as Set<String>).contains('${a.owner}/${a.key}'),
        false,
      );
      // Focus entry chooses the reticle, not the place where we double-tapped.
      await doubleTap(tester.getTopLeft(view) + const Offset(15, 15));
      expect(key()?.owner, a.owner);
      expect(key()?.key, a.key);
      expect(opacity(a), 1);
      expect(opacity(b), lessThan(1));
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(location: at(b));
      await pointer.moveTo(at(b) + const Offset(5, 0));
      await tester.pump();
      expect(key()?.owner, a.owner);
      final ink = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<FaceInkPainter>()
          .single;
      expect(ink.focus?.owner, a.owner);
      final zoom = navigation.distance, yaw = navigation.yaw;
      final before = world.encode();
      await doubleTap(at(b));
      expect(state.globalFocus, true);
      expect(key()?.owner, b.owner);
      expect(opacity(b), 1);
      expect(opacity(a), lessThan(1));
      expect(
        (camera.target - b.frame.point(b.frame.region.bounds.center)).length,
        lessThan(1e-6),
      );
      expect(navigation.distance, zoom);
      expect(navigation.yaw, yaw);
      expect(world.encode(), before);
      world.fadeNearbyObjects.value = false;
      await tester.pumpAndSettle();
      expect(opacity(a), 1);
      expect(key()?.owner, b.owner);
      await pointer.removePointer();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
