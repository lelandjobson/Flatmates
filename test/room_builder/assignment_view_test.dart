import 'package:flatmates/room_builder/assignment_outline.dart';
import 'editing_helpers.dart'
    show openFriendAssignments, openFriendResidence, pickFriendSlot;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/assignment_appearance.dart';
import 'package:flatmates/room_builder/assignment_map.dart';
import 'package:flatmates/room_builder/assignment_widgets.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'move_test.dart' show furniture;
import 'assignment_map_test.dart' show assignmentRouteWorld;
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets(
      'Picker previews, confirms, cancels and returns to its panel at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        final friend = world.friends['friend-1']!;
        friend.progressionLevel = 3;
        friend.daytimeDivisions = 3;
        final desk = furniture(world, RoomItem.desk, const Offset(.4, .9));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final pitch = state.navigation.pitch, yaw = state.navigation.yaw;
        final projection = state.camera.projection;
        await pickFriendSlot(tester, 'morning', 1);
        expect(state.navigation.pitch, pitch);
        expect(state.navigation.yaw, yaw);
        expect(state.camera.projection, projection);
        expect(pitch, lessThan(math.pi / 2));
        final sceneView = find.byType(SceneView);
        expect(tester.getSize(sceneView), size);
        expect(find.byKey(const Key('friend-assignment-tools')), findsNothing);
        expect(find.byKey(const Key('room-menu-panel')), findsNothing);
        expect(find.byKey(const Key('friend-card')), findsNothing);
        expect(find.byKey(const Key('picker-status')), findsOneWidget);
        final before = world.encode();
        await tester.drag(sceneView, const Offset(30, 15));
        await tester.pumpAndSettle();
        expect(world.encode(), before);
        state.navigation.restorePose(
          lookAt: Vector3(.4, 0, -.9),
          distance: 3.0,
          yaw: yaw,
        );
        state.navigation.animateLookAt(
          Vector3(.4, .35, -.9),
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        expect(state.navigation.pitch, pitch);
        await screenshot(tester, 'world-picker-${size.width.toInt()}');
        await tester.tap(find.byKey(const Key('picker-confirm')));
        await tester.pumpAndSettle();
        expect(friend.schedule[DayPhase.morning]!.location!.entityId, desk.id);
        expect(find.byKey(const Key('picker-confirm')), findsNothing);
        expect(find.byKey(const Key('friend-card')), findsOneWidget);
        expect(tester.getSize(sceneView).height, lessThan(size.height));
        expect(state.navigation.pitch, pitch);
        expect(state.navigation.yaw, yaw);
        await pickFriendSlot(tester, 'evening', 3);
        final saved = world.encode();
        state.navigation.restorePose(
          lookAt: Vector3(3, 0, -3),
          distance: 3.0,
          yaw: yaw,
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(world.encode(), saved);
        expect(state.navigation.pitch, pitch);
        expect(state.navigation.yaw, yaw);
        expect(find.byKey(const Key('friend-card')), findsOneWidget);
        await pickFriendSlot(tester, 'residency', 0);
        state.navigation.restorePose(
          lookAt: Vector3(3, 0, -3),
          distance: 3.0,
          yaw: yaw,
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('picker-confirm')))
              .onPressed,
          isNull,
        );
        expect(world.encode(), saved);
        expect(state.navigation.pitch, pitch);
        expect(state.navigation.yaw, yaw);
        state.navigation.restorePose(
          lookAt: Vector3(.75, 0, -.75),
          distance: 3.0,
          yaw: yaw,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('picker-confirm')));
        await tester.pumpAndSettle();
        expect(friend.residency?.tileId, world.volumes.first.id);
        expect(find.byKey(const Key('friend-card')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'Picker double-tap saves the reticle, X rolls back, and invalid residence stays open with $kind',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        final friend = world.friends['friend-1']!;
        world.setActivityLocation(
          friend.id,
          DayPhase.morning,
          world.locationAtGround(const Offset(.3, .3)),
        );
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        Future<void> aim(Offset point) async {
          state.navigation.restorePose(
            lookAt: Vector3(point.dx, 0, -point.dy),
            distance: 3.0,
            yaw: state.navigation.yaw,
          );
          await tester.pumpAndSettle();
        }

        Future<void> doubleTapWorld() async {
          // Deliberately far from the reticle: confirmation must not pan here.
          await tester.tapAt(const Offset(65, 240), kind: kind);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tapAt(const Offset(65, 240), kind: kind);
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
        }

        await pickFriendSlot(tester, 'morning', 1);
        await aim(const Offset(1.1, 1.1));
        final expected = world.locationAtGround(const Offset(1.1, 1.1));
        await doubleTapWorld();
        expect(
          friend.schedule[DayPhase.morning]!.location!.entityId,
          expected.entityId,
        );
        expect(
          (friend.schedule[DayPhase.morning]!.location!.local - expected.local)
              .distance,
          lessThan(.001),
        );
        expect(find.byKey(const Key('picker-confirm')), findsNothing);
        expect(find.byKey(const Key('friend-card')), findsOneWidget);
        final saved = world.encode();
        await pickFriendSlot(tester, 'morning', 1);
        await aim(const Offset(3, 3));
        await tester.tap(find.byKey(const Key('picker-cancel')), kind: kind);
        await tester.pumpAndSettle();
        expect(world.encode(), saved);
        expect(find.byKey(const Key('friend-card')), findsOneWidget);
        await pickFriendSlot(tester, 'residency', 0);
        await aim(const Offset(3, 3));
        await doubleTapWorld();
        expect(find.byKey(const Key('picker-confirm')), findsOneWidget);
        expect(world.encode(), saved);
        await aim(const Offset(.75, .75));
        await doubleTapWorld();
        expect(friend.residency?.tileId, world.volumes.first.id);
        expect(find.byKey(const Key('friend-card')), findsOneWidget);
        final residence = world.encode();
        await pickFriendSlot(tester, 'residency', 0);
        await aim(const Offset(.25, .25));
        await tester.tap(find.byKey(const Key('picker-cancel')), kind: kind);
        await tester.pumpAndSettle();
        expect(world.encode(), residence);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'Picker taps highlight drafts, accept retains tapped target, and cancel discards edits with $kind',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        final friend = world.friends['friend-1']!;
        world.setActivityLocation(
          friend.id,
          DayPhase.morning,
          world.locationAtGround(const Offset(.3, .3)),
        );
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        Future<void> aim(Offset point) async {
          state.navigation.restorePose(
            lookAt: Vector3(point.dx, 0, -point.dy),
            distance: 3.0,
            yaw: state.navigation.yaw,
          );
          await tester.pumpAndSettle();
        }

        Future<void> select() async {
          final target = state.camera.target.clone();
          await tester.tapAt(const Offset(65, 240), kind: kind);
          await tester.pump();
          expect(
            (tester
                        .widget<CustomPaint>(
                          find.byKey(const Key('friend-assignment-map')),
                        )
                        .painter!
                    as FriendAssignmentPainter)
                .transition,
            0,
          );
          expect(
            (tester
                        .widget<CustomPaint>(
                          find.byKey(const Key('friend-assignment-map')),
                        )
                        .painter!
                    as FriendAssignmentPainter)
                .patches,
            isNotEmpty,
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            (tester
                        .widget<CustomPaint>(
                          find.byKey(const Key('friend-assignment-map')),
                        )
                        .painter!
                    as FriendAssignmentPainter)
                .transition,
            greaterThan(0),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            (tester
                        .widget<CustomPaint>(
                          find.byKey(const Key('friend-assignment-map')),
                        )
                        .painter!
                    as FriendAssignmentPainter)
                .transition,
            1,
          );
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pumpAndSettle();
          expect((state.camera.target - target).length, lessThan(.001));
          expect(find.byKey(const Key('picker-confirm')), findsOneWidget);
        }

        FriendAssignmentPainter painter() =>
            tester
                    .widget<CustomPaint>(
                      find.byKey(const Key('friend-assignment-map')),
                    )
                    .painter!
                as FriendAssignmentPainter;
        final before = world.encode();
        await pickFriendSlot(tester, 'morning', 1);
        await aim(const Offset(3, 3));
        await select();
        expect(world.encode(), before);
        expect(
          painter().patches.any((p) => p.key.startsWith('@assignment/')),
          true,
        );
        expect(painter().map.markers.single.key, startsWith('@assignment/'));
        await aim(const Offset(1.1, 1.1));
        await select();
        expect(world.encode(), before);
        expect(painter().patches.every((p) => p.zoneCenter != null), true);
        expect(
          painter().map.markers.single.key,
          occupationZoneKey(world.locationAtGround(const Offset(1.1, 1.1))),
        );
        await aim(const Offset(3, 3));
        // Double tap accepts the last tap selection, not the new reticle position.
        await tester.tapAt(const Offset(65, 240), kind: kind);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(const Offset(65, 240), kind: kind);
        await tester.pumpAndSettle();
        final expected = world.locationAtGround(const Offset(1.1, 1.1));
        expect(
          friend.schedule[DayPhase.morning]!.location!.entityId,
          expected.entityId,
        );
        expect(
          (friend.schedule[DayPhase.morning]!.location!.local - expected.local)
              .distance,
          lessThan(.001),
        );
        expect(find.byKey(const Key('friend-card')), findsOneWidget);
        final accepted = world.encode();
        await pickFriendSlot(tester, 'morning', 1);
        await aim(const Offset(3, 3));
        await select();
        await tester.tap(find.byKey(const Key('picker-cancel')), kind: kind);
        await tester.pumpAndSettle();
        expect(world.encode(), accepted);
        await pickFriendSlot(tester, 'residency', 0);
        await aim(const Offset(.75, .75));
        await select();
        expect(friend.residency, isNull);
        expect(
          painter().map.markers.expand((m) => m.slots),
          contains(AssignmentSlot.residency),
        );
        expect(
          painter().patches
              .where((p) => p.slots.contains(AssignmentSlot.residency))
              .single
              .zoneCenter,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('picker-cancel')), kind: kind);
        await tester.pumpAndSettle();
        expect(world.encode(), accepted);
        await pickFriendSlot(tester, 'residency', 0);
        await aim(const Offset(.75, .75));
        await select();
        await aim(const Offset(3, 3));
        expect(
          tester
              .widget<IconButton>(find.byKey(const Key('picker-confirm')))
              .onPressed,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('picker-confirm')), kind: kind);
        await tester.pumpAndSettle();
        expect(friend.residency?.tileId, world.volumes.first.id);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'assignment routes remain anchored while orbiting and refresh with walls',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = assignmentRouteWorld();
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      state.selection.select((kind: SelectionKind.friend, id: 'friend-1'));
      await tester.pumpAndSettle();
      await openFriendResidence(tester);
      await tester.pumpAndSettle();
      FriendAssignmentPainter painter() =>
          tester
                  .widget<CustomPaint>(
                    find.byKey(const Key('friend-assignment-map')),
                  )
                  .painter!
              as FriendAssignmentPainter;
      final initial = painter().map;
      expect(initial.routes, hasLength(4));
      expect(initial.markers, hasLength(3));
      for (final pitch in [math.pi / 4, math.pi / 2]) {
        state.navigation.configureView(orthographic: true, pitch: pitch);
        state.navigation.restorePose(
          lookAt: Vector3(1.5, 0, -1.5),
          distance: 6.0,
          yaw: math.pi / 4,
        );
        await tester.pumpAndSettle();
        expect(identical(painter().map, initial), true);
        await screenshot(
          tester,
          pitch == math.pi / 4
              ? 'assignment-routes-3d'
              : 'assignment-routes-plan',
        );
      }
      expect(
        world.place(world.preview(RoomItem.partition, const Offset(2.25, 1.5))),
        isNull,
      );
      await tester.pumpAndSettle();
      expect(identical(painter().map, initial), false);
      expect(painter().map.routes, isEmpty);
      final wall = world.entities.values.last;
      final ring = rectangle(.4, .7, origin: const Offset(.35, 0)).outer;
      expect(
        world.draw(wall.id, 'wall-0', [...ring, ring.first], cut: true),
        isNull,
      );
      await tester.pumpAndSettle();
      expect(painter().map.routes, hasLength(4));
      state.navigation.configureView(orthographic: true, pitch: math.pi / 4);
      await tester.pumpAndSettle();
      await screenshot(tester, 'assignment-routes-door');
      world.history(false);
      await tester.pumpAndSettle();
      expect(painter().map.routes, isEmpty);
      world.history(true);
      await tester.pumpAndSettle();
      expect(painter().map.routes, hasLength(4));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'assignment colors fade in the panel and world on double-tap removal',
    (tester) async {
      final world = assignmentRouteWorld();
      final friend = world.friends['friend-1']!;
      for (final phase in DayPhase.values) {
        world.setActivityLocation(friend.id, phase, null);
      }
      world.clearResidency(friend.id);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await openFriendAssignments(tester);
      double alpha() {
        final decoration =
            tester
                    .widget<DecoratedBox>(
                      find
                          .ancestor(
                            of: find.byKey(const Key('friend-card-residence')),
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        return decoration.color!.a;
      }

      expect(alpha(), 0);
      world.assignResidency(
        friend.id,
        world.volumes.first.id,
        const Offset(.75, .75),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(alpha(), inExclusiveRange(0, .16));
      await tester.pumpAndSettle();
      expect(alpha(), closeTo(.16, .001));
      final button = find.byKey(const Key('friend-card-residence'));
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(button);
      await tester.pump();
      expect(friend.residency, isNull);
      await tester.pump(const Duration(milliseconds: 100));
      expect(alpha(), inExclusiveRange(0, .16));
      await tester.pumpAndSettle();
      expect(alpha(), 0);
      expect(find.byKey(const Key('picker-confirm')), findsNothing);
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const Key('friend-selection-map')),
                  )
                  .painter!
              as FriendAssignmentPainter;
      expect(painter.patches, isEmpty);
      world.history(false);
      await tester.pumpAndSettle();
      expect(alpha(), closeTo(.16, .001));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'assigned furniture has thick object outlines in both selection and Picker',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final desk = furniture(world, RoomItem.desk, const Offset(.4, .9));
      final friend = world.friends['friend-1']!;
      friend.progressionLevel = 2;
      friend.daytimeDivisions = 2;
      world.assignResidency(
        friend.id,
        world.volumes.first.id,
        const Offset(1.1, .3),
        floorOnly: true,
      );
      world.setActivityLocation(
        friend.id,
        DayPhase.morning,
        ActivityLocation(desk.id, Offset.zero),
      );
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await openFriendAssignments(tester);
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      state.navigation.animateDistance(3.0);
      await tester.pumpAndSettle();
      AssignmentOutlinePainter outline() =>
          tester
                  .widget<CustomPaint>(
                    find.byKey(const Key('assignment-object-outlines')),
                  )
                  .painter!
              as AssignmentOutlinePainter;
      expect(outline().appearance.objects.keys, [desk.id]);
      expect(AssignmentOutlinePainter.width, greaterThanOrEqualTo(5));
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${desk.id}/'))
            .every((m) => m.selectionGlow >= .59),
        true,
      );
      expect(
        scene.meshes
            .where((m) => m.id.contains('/floor'))
            .every((m) => m.selectionGlow == 0),
        true,
      );
      await screenshot(tester, 'occupation-friend-selection');
      await pickFriendSlot(tester, 'afternoon', 2);
      state.navigation.restorePose(
        lookAt: Vector3(.4, .35, -.9),
        distance: 3.0,
        yaw: state.navigation.yaw,
      );
      await tester.pumpAndSettle();
      state.navigation.animateLookAt(
        Vector3(.4, .35, -.9),
        preserveHeight: true,
      );
      await tester.pumpAndSettle();
      final before = world.encode();
      await tester.tapAt(const Offset(65, 240));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(outline().appearance.objects[desk.id], hasLength(2));
      expect(world.encode(), before);
      await screenshot(tester, 'occupation-picker-shared-desk');
      await tester.tap(find.byKey(const Key('picker-cancel')));
      await tester.pumpAndSettle();
      expect(outline().appearance.objects[desk.id], hasLength(1));
      expect(world.encode(), before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('occupation zones stay local and only assigned objects glow', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    final floor = world.volumes.first.id;
    final desk = furniture(world, RoomItem.desk, const Offset(.4, .9));
    final chair = furniture(world, RoomItem.chair, const Offset(1.1, .9));
    final friend = world.friends['friend-1']!;
    friend.progressionLevel = 3;
    friend.daytimeDivisions = 3;
    final location = world.locationAtGround(const Offset(.4, .3));
    world.setActivityLocation(friend.id, DayPhase.morning, location);
    final appearance = AssignmentAppearance(tester, () {});
    addTearDown(appearance.dispose);
    void update() => appearance.update(
      world,
      friend,
      AssignmentSlot.morning,
      reducedMotion: true,
    );
    update();
    expect(appearance.patches.single.zoneCenter, location.local);
    expect(appearance.patches.single.bounds.width, closeTo(.6, .001));
    expect(appearance.color(floor), isNull);
    expect(appearance.color(desk.id), isNull);
    world.setActivityLocation(
      friend.id,
      DayPhase.afternoon,
      ActivityLocation(desk.id, Offset.zero),
    );
    world.setActivityLocation(
      friend.id,
      DayPhase.evening,
      ActivityLocation(desk.id, Offset.zero),
    );
    update();
    expect(appearance.objects.keys, [desk.id]);
    expect(appearance.objects[desk.id], hasLength(2));
    expect(appearance.color(chair.id), isNull);
    expect(appearance.color(floor), isNull);
    final other = world.locationAtGround(const Offset(1.1, .3));
    expect(occupationZoneKey(location), isNot(occupationZoneKey(other)));
    world.setActivityLocation(friend.id, DayPhase.evening, other);
    update();
    expect(appearance.patches.where((p) => p.zoneCenter != null), hasLength(2));
    final saved = world.encode();
    final loaded = RoomBuilderController.fromJson(world.toJson());
    addTearDown(loaded.dispose);
    expect(loaded.encode(), saved);
    world.delete(desk.id);
    update();
    expect(appearance.objects, isEmpty);
  });
}
