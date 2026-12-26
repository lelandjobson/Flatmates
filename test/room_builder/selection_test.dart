import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;
import 'view_test.dart' show screenshot;

void main() {
  setUpAll(loadScreenshotFonts);
  test('hover does not select or replace a pinned selection', () {
    final selection = RoomSelection();
    addTearDown(selection.dispose);
    const friend = (kind: SelectionKind.friend, id: 'friend-1');
    const object = (kind: SelectionKind.object, id: 'desk');
    const room = (kind: SelectionKind.room, id: 'room');
    selection.hover(friend);
    expect(selection.selected, isNull);
    selection.select(friend);
    selection.hover(object);
    expect(selection.selected, friend);
    selection.hover(null);
    expect(selection.selected, friend);
    selection.assign();
    selection.hover(room);
    expect(selection.selected, friend);
    expect(selection.hovered, room);
    selection.cancel();
    expect(selection.selected, friend);
    selection.select(null);
    expect(selection.selected, isNull);
  });

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'reticle targets, pointer input pans, and explicit following pauses for assignment at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        for (final p in [const Offset(.75, .75), const Offset(2.25, .75)]) {
          expect(world.place(world.preview(RoomItem.square, p)), isNull);
        }
        Widget app(bool animate) => RepaintBoundary(
          key: const Key('capture'),
          child: MaterialApp(
            home: RoomBuilderView(controller: world, animateFriends: animate),
          ),
        );
        await tester.pumpWidget(app(false));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        await tester.pumpAndSettle();
        final overlay = tester.widget<RoomFriendOverlay>(
          find.byType(RoomFriendOverlay),
        );
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final navigation =
            (tester.state(find.byType(RoomBuilderView)) as dynamic).navigation
                as MapLookCameraController;
        const friend = (kind: SelectionKind.friend, id: 'friend-1');
        final body = overlay.simulation.actors['friend-1']!.body;
        navigation.animateLookAt(
          overlay.selection.center(friend, world, scene)!,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        expect(overlay.selection.hovered, friend);
        expect(overlay.selection.selected, isNull);
        expect(body.selectionGlow, 0);
        expect(find.byKey(const Key('selection-label')), findsNothing);
        expect(find.byKey(const Key('hover-label')), findsNothing);
        final name = find.byKey(const Key('properties-name'));
        expect(name, findsOneWidget);
        expect(
          tester.widget<Text>(name).data,
          contains(world.friends[friend.id]!.displayName),
        );
        expect(
          find.ancestor(of: name, matching: find.byType(RoomProperties)),
          findsOneWidget,
        );
        await screenshot(tester, 'hover-label-${size.width.toInt()}');
        expect(find.byKey(const Key('friend-stats')), findsOneWidget);
        expect(find.byKey(const Key('schedule-morning')), findsNothing);
        final aimedCamera = scene.camera!.target.clone();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(20, 140));
        await mouse.moveTo(const Offset(250, 150));
        await tester.pump();
        expect(overlay.selection.hovered, friend);
        expect(body.selectionGlow, 0);
        expect(scene.camera!.target, aimedCamera);
        final worldView = find.byKey(const Key('room-world'));
        navigation.pan(const Offset(65, 0));
        await tester.pumpAndSettle();
        // A stationary desktop pointer must not pin the old hover target.
        expect(overlay.selection.hovered, isNot(friend));
        await mouse.removePointer();
        final friendPoint = scene.camera!.projectToScreen(
          overlay.selection.center(friend, world, scene)!,
          size,
        )!;
        expect(
          (friendPoint - size.center(Offset.zero)).distance,
          greaterThan(40),
        );
        final reticleTarget = overlay.selection.hovered;
        await tester.tapAt(friendPoint);
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, reticleTarget);
        expect(overlay.selection.selected, isNot(friend));
        // Friend selection keeps the material unchanged, including repeated taps.
        overlay.selection.select(friend);
        await tester.pumpAndSettle();
        final material = body.material;
        expect(body.selectionGlow, 0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(body.selectionGlow, 0);
        expect(find.byKey(const Key('selection-label')), findsNothing);
        expect(find.byKey(const Key('hover-label')), findsNothing);
        expect(
          tester.widget<Text>(find.byKey(const Key('properties-name'))).data,
          contains(world.friends[friend.id]!.displayName),
        );
        // Selection notifications must not introduce a white tint.
        overlay.selection.reconcile(world);
        await tester.pump(const Duration(milliseconds: 50));
        expect(body.selectionGlow, 0);
        await tester.pump(const Duration(milliseconds: 50));
        expect(body.selectionGlow, 0);
        expect(body.material, same(material));
        await tester.pumpAndSettle();
        await screenshot(tester, 'selection-label-${size.width.toInt()}');
        // Explicitly selecting the same friend must not flash its material.
        overlay.selection.select(friend);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(body.selectionGlow, 0);
        await tester.pump(const Duration(milliseconds: 100));
        expect(body.selectionGlow, 0);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, friend);
        expect(body.selectionGlow, 0);
        expect(find.byKey(const Key('friend-stats')), findsOneWidget);
        final geometry = body.geometry, before = body.position.clone();
        final distance = navigation.distance, yaw = navigation.yaw;
        await tester.pumpWidget(app(true));
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(body.position, isNot(before));
        expect(
          (scene.camera!.target -
                  overlay.selection.center(friend, world, scene)!)
              .length,
          lessThan(1e-6),
        );
        expect(body.geometry, same(geometry));
        expect(navigation.distance, distance);
        expect(navigation.yaw, yaw);
        expect(overlay.selection.selected, friend);
        await tester.pumpWidget(app(false));
        await tester.pumpAndSettle();
        navigation.rotateClockwise();
        navigation.animateDistance(distance * .8);
        await tester.pumpAndSettle();
        expect(
          (scene.camera!.target -
                  overlay.selection.center(friend, world, scene)!)
              .length,
          lessThan(1e-6),
        );
        overlay.selection.assign();
        await tester.pumpAndSettle();
        navigation.pan(const Offset(50, 0));
        await tester.pumpAndSettle();
        final assignmentTarget = scene.camera!.target;
        await tester.pumpWidget(app(true));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(scene.camera!.target, assignmentTarget);
        expect(overlay.selection.selected, friend);
        await tester.pumpWidget(app(false));
        await tester.tap(find.byKey(const Key('cancel-assignment')));
        await tester.pumpAndSettle();
        expect(
          (scene.camera!.target -
                  overlay.selection.center(friend, world, scene)!)
              .length,
          lessThan(1e-6),
        );
        await tester.drag(
          worldView,
          const Offset(130, 0),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, isNull);
        expect(find.byKey(const Key('selection-label')), findsNothing);
        expect(find.byKey(const Key('assign-friend')), findsNothing);
        expect(
          world.place(
            world.preview(
              RoomItem.desk,
              const Offset(2.5, 1.2),
              support: world.surface(world.volumes.last.id, 'floor'),
            ),
          ),
          isNull,
        );
        await tester.pumpAndSettle();
        final desk = world.entities.values.firstWhere(
          (e) => e.item == RoomItem.desk,
        );
        final object = (kind: SelectionKind.object, id: desk.id);
        overlay.selection.select(friend);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, friend);
        if (size.height < 500) {
          // Keep the distant craft below the floating top HUD in landscape.
          navigation.animateDistance(navigation.distance * 1.6);
          await tester.pumpAndSettle();
        }
        final objectPoint = scene.camera!.projectToScreen(
          overlay.selection.center(object, world, scene)!,
          size,
        )!;
        expect(
          (objectPoint - size.center(Offset.zero)).distance,
          greaterThan(10),
        );
        overlay.selection.setFilter(SelectionKind.object);
        await tester.pumpAndSettle();
        expect(
          overlay.selection.pick(
            objectPoint,
            world,
            scene,
            scene.camera!,
            size,
            overlay.simulation,
          ),
          object,
        );
        await screenshot(tester, 'craft-before-select-${size.width.toInt()}');
        await tester.tapAt(objectPoint);
        await tester.pump(kDoubleTapTimeout);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, isNull);
        overlay.selection.select(object);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, object);
        expect(
          (scene.camera!.target -
                  overlay.selection.center(object, world, scene)!)
              .length,
          lessThan(1e-6),
        );
        // Selection stays under the reticle; dragging releases it to pan.
        // Stay clear of the object action menu and the right-side work tabs.
        final emptyPoint = size.width < 500
            ? Offset(24, size.height / 2)
            : size.center(Offset.zero) - const Offset(95, 0);
        expect(
          overlay.selection.pick(
            emptyPoint,
            world,
            scene,
            scene.camera!,
            size,
            overlay.simulation,
          ),
          isNull,
        );
        final oldTarget = scene.camera!.target.clone();
        final oldDistance = navigation.distance, oldYaw = navigation.yaw;
        await tester.tapAt(emptyPoint);
        await tester.pumpAndSettle();
        // Click location does not replace the target under the reticle.
        expect(overlay.selection.selected, object);
        expect((scene.camera!.target - oldTarget).length, lessThan(1e-6));
        await tester.dragFrom(emptyPoint, const Offset(30, 0));
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, isNull);
        expect((scene.camera!.target - oldTarget).length, greaterThan(.001));
        expect(navigation.distance, oldDistance);
        expect(navigation.yaw, oldYaw);
        overlay.selection.select(object);
        await tester.pumpAndSettle();
        expect(world.delete(desk.id), isNull);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, isNull);
        expect(find.byKey(const Key('selection-label')), findsNothing);
        expect(find.byKey(const Key('selection-filter')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
