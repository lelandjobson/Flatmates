import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/tool_filters.dart';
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
      'tap selects, outlines and follows; assignment pauses at $size',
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
        expect(find.byKey(const Key('selection-outline')), findsNothing);
        final hoverBox = find.byKey(const Key('hover-outline'));
        final hoverName = find.byKey(const Key('hover-outline-name'));
        expect(hoverBox, findsOneWidget);
        expect(
          tester.widget<Text>(hoverName).data,
          overlay.selection.title(world, friend).toUpperCase(),
        );
        final boxRect = tester.getRect(hoverBox);
        final nameRect = tester.getRect(hoverName);
        expect(nameRect.left, closeTo(boxRect.left + 6, .01));
        expect(nameRect.top, closeTo(boxRect.top + 6, .01));
        expect(nameRect.right, lessThanOrEqualTo(boxRect.right));
        await screenshot(tester, 'hover-label-${size.width.toInt()}');
        expect(find.byKey(const Key('assign-friend')), findsNothing);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(20, 140));
        await mouse.moveTo(const Offset(250, 150));
        await tester.pump();
        expect(overlay.selection.hovered, friend);
        await mouse.removePointer();
        final worldView = find.byKey(const Key('room-world'));
        await tester.tapAt(tester.getCenter(worldView));
        final material = body.material;
        expect(body.selectionGlow, 0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(body.selectionGlow, closeTo(1, .01));
        expect(find.byKey(const Key('selection-outline')), findsOneWidget);
        expect(find.byKey(const Key('hover-outline')), findsNothing);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('selection-outline-name')))
              .data,
          overlay.selection.title(world, friend).toUpperCase(),
        );
        // Unrelated selection notifications must not restart the pulse.
        overlay.selection.reconcile(world);
        await tester.pump(const Duration(milliseconds: 50));
        expect(body.selectionGlow, closeTo(.5, .01));
        await tester.pump(const Duration(milliseconds: 50));
        expect(body.selectionGlow, 0);
        expect(body.material, same(material));
        await tester.pumpAndSettle();
        await screenshot(tester, 'selection-label-${size.width.toInt()}');
        // Explicitly selecting the same entity produces a fresh flash.
        await tester.tapAt(tester.getCenter(worldView));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(body.selectionGlow, closeTo(1, .01));
        await tester.pump(const Duration(milliseconds: 100));
        expect(body.selectionGlow, 0);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, friend);
        expect(body.selectionGlow, 0);
        final outline = tester.widget<DecoratedBox>(
          find.byKey(const Key('selection-outline')),
        );
        expect(
          (outline.decoration as BoxDecoration).border!.top.color,
          Colors.white,
        );
        expect(
          find.byKey(const Key('assign-friend')).hitTestable(),
          findsOneWidget,
        );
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
        await tester.tap(find.byKey(const Key('assign-friend')));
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
        await tester.drag(worldView, const Offset(130, 0));
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, isNull);
        expect(find.byKey(const Key('selection-outline')), findsNothing);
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
        navigation.animateLookAt(
          overlay.selection.center(object, world, scene)!,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        expect(overlay.selection.hovered, object);
        expect(overlay.selection.selected, isNull);
        await tester.tapAt(tester.getCenter(worldView));
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, object);
        expect(
          (scene.camera!.target -
                  overlay.selection.center(object, world, scene)!)
              .length,
          lessThan(1e-6),
        );
        expect(world.delete(desk.id), isNull);
        await tester.pumpAndSettle();
        expect(overlay.selection.selected, isNull);
        expect(find.byKey(const Key('selection-outline')), findsNothing);
        final filter = tester.widget<RoomToolFilters>(
          find.byKey(const Key('selection-filter')),
        );
        expect(filter.available, [
          SelectionKind.friend,
          SelectionKind.object,
          SelectionKind.room,
        ]);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
