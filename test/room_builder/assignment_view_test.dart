import 'dart:math' as math;
import 'package:flutter/material.dart';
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
import 'package:flatmates/room_builder/statistics_widgets.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'move_test.dart' show furniture;
import 'assignment_map_test.dart' show assignmentRouteWorld;
import 'view_test.dart' show app, screenshot;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('unified reticle assignment, shared colors and close at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final friend = world.friends['friend-1']!;
      final desk = furniture(world, RoomItem.desk, const Offset(.4, .9));
      world.assignResidency(
        friend.id,
        world.volumes.first.id,
        const Offset(.75, .75),
      );
      world.moveFriend(friend.id, const Offset(1.1, .3));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      // The summary is available on reticle hover, before pinning a selection.
      state.navigation.configureView(orthographic: true, pitch: math.pi / 2);
      state.navigation.restorePose(
        lookAt: state.selection.center(
          (kind: SelectionKind.friend, id: friend.id),
          world,
          state.scene,
        ),
        distance: 3.0,
        yaw: 0.0,
      );
      await tester.pumpAndSettle();
      expect(state.selection.selected, isNull);
      final before = world.encode();
      final sceneView = find.byType(SceneView);
      final rect = tester.getRect(sceneView);
      final colors = {
        for (final mesh in state.scene.meshes) mesh.id: mesh.material.color,
      };
      final filters = {
        for (final mesh in state.scene.meshes) mesh.id: mesh.appearanceFilter,
      };
      expect(
        find.byKey(const Key('friend-schedule-summary')).hitTestable(),
        findsOneWidget,
      );
      await screenshot(tester, 'assignments-summary-${size.width.toInt()}');
      await tester.tap(find.byKey(const Key('friend-schedule-summary')));
      await tester.pumpAndSettle();
      FriendAssignmentTools tools() =>
          tester.widget(find.byType(FriendAssignmentTools));
      FriendAssignmentPainter painter() =>
          tester
                  .widget<CustomPaint>(
                    find.byKey(const Key('friend-assignment-map')),
                  )
                  .painter!
              as FriendAssignmentPainter;
      IconButton button(String key) => tester.widget(find.byKey(ValueKey(key)));
      double alpha(String key) =>
          button(key).style!.backgroundColor!.resolve({})!.a;
      expect(tools().selected, AssignmentSlot.morning);
      expect(alpha('assignment-morning-1'), 0);
      expect(
        button('assignment-morning-1').style!.foregroundColor!.resolve({})!.a,
        .5,
      );
      expect(
        button('assignment-residency-0').style!.foregroundColor!.resolve({})!.a,
        1,
      );
      expect(find.byKey(const Key('assignment-status')), findsNothing);
      final buttonRect = tester.getRect(
        find.byKey(const Key('assignment-morning-1')),
      );
      final toolsRect = tester.getRect(find.byType(FriendAssignmentTools));
      expect(world.encode(), before);
      expect(tester.getRect(sceneView), rect);
      expect(
        tester
            .widget<ColorFiltered>(
              find.byKey(const Key('room-statistics-tone')),
            )
            .colorFilter,
        ColorFilter.matrix(statisticsTint(0)),
      );
      final walls = state.scene.meshes
          .where(
            (m) =>
                m.id.startsWith('${world.volumes.first.id}/') &&
                !m.id.contains('/floor/'),
          )
          .toList();
      expect(walls, isNotEmpty);
      for (final wall in walls) {
        expect(wall.material.opacity, FriendAssignmentTheme.wallOpacity);
      }
      await tester.tap(find.byKey(const Key('assignment-residency-4')));
      await tester.pumpAndSettle();
      expect(button('assignment-residency-0').isSelected, true);
      expect(button('assignment-residency-4').isSelected, true);
      expect(
        tester.getRect(find.byKey(const Key('assignment-morning-1'))),
        buttonRect,
      );
      expect(tester.getRect(find.byType(FriendAssignmentTools)), toolsRect);
      expect(world.encode(), before);
      await screenshot(tester, 'assignments-unset-${size.width.toInt()}');

      // Point the reticle at bare floor. Confirm away from the reticle.
      state.navigation.configureView(orthographic: true, pitch: math.pi / 2);
      state.navigation.restorePose(
        lookAt: Vector3(1.1, 0, -.3),
        distance: 3.0,
        yaw: 0.0,
      );
      await tester.pumpAndSettle();
      for (final phase in DayPhase.values) {
        final previousTarget = state.camera.target.clone();
        await tester.tap(
          find.byKey(ValueKey('assignment-${phase.name}-${phase.index + 1}')),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.byKey(const Key('assignment-morning-1'))),
          buttonRect,
        );
        expect(tester.getRect(find.byType(FriendAssignmentTools)), toolsRect);
        expect(state.camera.target, previousTarget);
        expect(painter().candidate!.key, world.volumes.first.id);
        await tester.tapAt(
          size.center(Offset.zero) + Offset(size.width * .22, 0),
        );
        await tester.pumpAndSettle();
        final point = world.activityLocationPoint(
          friend.schedule[phase]!.location,
        )!;
        expect(
          (Offset(point.x, -point.z) - const Offset(1.1, .3)).distance,
          lessThan(.001),
        );
        expect(find.byType(FriendAssignmentTools), findsOneWidget);
      }
      expect(painter().patches.single.slots, AssignmentSlot.values);
      expect(alpha('assignment-morning-1'), alpha('assignment-residency-0'));
      // Show the four-way split from a normal oblique camera.
      state.navigation.configureView(orthographic: true, pitch: math.pi / 4);
      state.navigation.restorePose(
        lookAt: Vector3(.75, 0, -.75),
        distance: 3.0,
        yaw: math.pi / 4,
      );
      await tester.pumpAndSettle();
      await screenshot(tester, 'assignments-shared-${size.width.toInt()}');

      // Furniture is selected through half-opacity architecture, using the reticle.
      await tester.tap(find.byKey(const Key('assignment-afternoon-2')));
      await tester.pumpAndSettle();
      state.navigation.configureView(orthographic: true, pitch: math.pi / 2);
      state.navigation.restorePose(
        lookAt: Vector3(.4, 0, -.9),
        distance: 3.0,
        yaw: 0.0,
      );
      await tester.pumpAndSettle();
      expect(painter().candidate!.key, desk.id);
      await tester.tapAt(
        size.center(Offset.zero) + Offset(size.width * .22, 0),
      );
      await tester.pumpAndSettle();
      expect(friend.schedule[DayPhase.afternoon]!.location!.entityId, desk.id);
      expect(painter().patches, hasLength(1));
      expect(painter().patches.single.slots, AssignmentSlot.values);
      final previousActivity = friend.schedule[DayPhase.afternoon]!.activity;
      await tester.tap(find.byKey(const Key('assignment-activity-afternoon')));
      await tester.pumpAndSettle();
      expect(
        friend.schedule[DayPhase.afternoon]!.activity,
        isNot(previousActivity),
      );
      expect(friend.schedule[DayPhase.afternoon]!.location!.entityId, desk.id);
      // Panning updates the candidate but does not assign until a tap.
      final assigned = world.encode();
      await tester.dragFrom(size.center(Offset.zero), const Offset(45, 0));
      await tester.pumpAndSettle();
      expect(world.encode(), assigned);
      expect(
        (state.camera.target - Vector3(.4, 0, -.9)).length,
        greaterThan(.01),
      );

      // Assigned buttons revisit their location, including the selected slot
      // and both Residence endpoints, without changing the plan or zoom.
      for (final index in [2, 1, 3, 0, 4]) {
        final slot = FriendAssignmentTheme.sequence[index];
        state.navigation.restorePose(
          lookAt: Vector3(3, 0, -3),
          distance: 3.0,
          yaw: 0.0,
        );
        await tester.pumpAndSettle();
        final zoom = state.navigation.distance;
        final target = world.activityLocationPoint(
          explicitAssignment(world, friend, slot),
        )!;
        await tester.tap(
          find.byKey(ValueKey('assignment-${slot.name}-$index')),
        );
        await tester.pumpAndSettle();
        expect((state.camera.target - target).length, lessThan(.001));
        expect(state.navigation.distance, zoom);
        expect(world.encode(), assigned);
      }

      await tester.tap(find.byKey(const Key('assignment-residency-0')));
      await tester.pumpAndSettle();
      state.navigation.restorePose(
        lookAt: Vector3(3, 0, -3),
        distance: 3.0,
        yaw: 0.0,
      );
      await tester.pumpAndSettle();
      expect(painter().valid, false);
      await tester.tapAt(size.center(Offset.zero));
      await tester.pumpAndSettle();
      expect(world.encode(), assigned);
      expect(find.text('Choose an intact floor tile'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(FriendAssignmentTools), findsNothing);
      expect(find.byKey(const Key('friend-assignment-map')), findsNothing);
      expect(state.selection.selected?.id, friend.id);
      expect(
        tester
            .widget<ColorFiltered>(
              find.byKey(const Key('room-statistics-tone')),
            )
            .colorFilter,
        ColorFilter.matrix(statisticsTint(0)),
      );
      for (final mesh in state.scene.meshes) {
        if (colors.containsKey(mesh.id)) {
          expect(mesh.material.color, colors[mesh.id]);
          expect(mesh.appearanceFilter, filters[mesh.id]);
        }
      }
      expect(tester.getRect(sceneView), rect);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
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
      await tester.tap(find.byKey(const Key('friend-residency')));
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
    'assignment colors fade on toolbar and room contents with double-tap removal',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = assignmentRouteWorld();
      final friend = world.friends['friend-1']!;
      for (final phase in DayPhase.values) {
        world.setActivityLocation(friend.id, phase, null);
      }
      world.clearResidency(friend.id);
      final desk = furniture(world, RoomItem.desk, const Offset(.4, .6));
      expect(
        world.place(world.preview(RoomItem.partition, const Offset(2.25, 1.5))),
        isNull,
      );
      final partition = world.entities.values.last.id;
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      state.selection.select((kind: SelectionKind.friend, id: friend.id));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('friend-residency')));
      await tester.pumpAndSettle();
      state.navigation.configureView(orthographic: true, pitch: math.pi / 2);
      state.navigation.restorePose(
        lookAt: Vector3(.75, 0, -.75),
        distance: 4.5,
        yaw: 0.0,
      );
      await tester.pumpAndSettle();
      Mesh mesh(String owner) => (state.scene.meshes as List<Mesh>).firstWhere(
        (m) => m.id.startsWith('$owner/'),
      );
      double alpha() => tester
          .widget<IconButton>(find.byKey(const Key('assignment-residency-0')))
          .style!
          .backgroundColor!
          .resolve({})!
          .a;
      final pink = friendAssignmentTheme.color(AssignmentSlot.residency);
      expect(alpha(), 0);
      expect(mesh(desk.id).selectionColor, statisticsBackground);
      await tester.tapAt(const Offset(195, 422));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(alpha(), greaterThan(0));
      expect(alpha(), lessThan(.85));
      expect(mesh(desk.id).selectionColor, isNot(statisticsBackground));
      expect(mesh(desk.id).selectionColor, isNot(pink));
      await tester.pumpAndSettle();
      expect(mesh(desk.id).selectionColor, pink);
      expect(mesh(partition).selectionColor, pink);
      expect(mesh(partition).material.opacity, 1);
      expect(mesh(desk.id).material.opacity, 1);
      final floors = (state.scene.meshes as List<Mesh>)
          .where((m) => m.id.contains('/floor/'))
          .toList();
      expect(floors.where((m) => m.selectionColor == pink), hasLength(2));
      await screenshot(tester, 'assignment-colored-contents');
      final residence = find.byKey(const Key('assignment-residency-0'));
      await tester.tap(residence);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(residence);
      await tester.pump();
      expect(friend.residency, isNull);
      expect(alpha(), greaterThan(0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(alpha(), greaterThan(0));
      expect(alpha(), lessThan(.85));
      expect(mesh(desk.id).selectionColor, isNot(pink));
      await tester.pumpAndSettle();
      expect(alpha(), 0);
      expect(mesh(desk.id).selectionColor, statisticsBackground);
      expect(mesh(partition).material.opacity, .5);
      expect(world.needsResidency(friend), true);
      world.history(false);
      await tester.pumpAndSettle();
      expect(world.friends[friend.id]!.residency, isNotNull);
      expect(alpha(), closeTo(.85, .001));
      await tester.tap(find.byKey(const Key('assignment-afternoon-2')));
      await tester.pumpAndSettle();
      state.navigation.restorePose(
        lookAt: Vector3(1.1, 0, -.3),
        distance: 4.5,
        yaw: 0.0,
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(195, 422));
      await tester.pumpAndSettle();
      expect(
        world.friends[friend.id]!.schedule[DayPhase.afternoon]!.location,
        isNotNull,
      );
      await tester.tapAt(const Offset(195, 422));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(const Offset(195, 422));
      await tester.pumpAndSettle();
      expect(
        world.friends[friend.id]!.schedule[DayPhase.afternoon]!.location,
        isNull,
      );
      expect(world.friends[friend.id]!.residency, isNotNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'outdoor assignments color only their tile and supported furniture',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      for (final (item, at) in [
        (RoomItem.square, const Offset(.75, .75)),
        (RoomItem.square, const Offset(2.25, .75)),
        (RoomItem.floor, const Offset(3.75, .75)),
        (RoomItem.floor, const Offset(5.25, .75)),
      ]) {
        expect(world.place(world.preview(item, at)), isNull);
        expect(world.entities.values.last.object.region.bounds.center, at);
      }
      final tiles = world.volumes.toList();
      expect(
        world.roomGraph.roomOfVolume[tiles[2].id],
        world.roomGraph.roomOfVolume[tiles[3].id],
      );
      final deskA = furniture(
        world,
        RoomItem.desk,
        const Offset(3.75, .75),
        support: world.surface(tiles[2].id, 'floor'),
      );
      final deskB = furniture(
        world,
        RoomItem.desk,
        const Offset(5.25, .75),
        support: world.surface(tiles[3].id, 'floor'),
      );
      final pillow = furniture(
        world,
        RoomItem.pillow,
        const Offset(3.75, .75),
        support: world.surface(deskA.id, 'top'),
      );
      final friend = world.friends['friend-1']!;
      final outsideA = world.locationAtGround(const Offset(3.75, .75));
      final outsideB = world.locationAtGround(const Offset(5.25, .75));
      world.setActivityLocation(friend.id, DayPhase.morning, outsideA);
      final appearance = AssignmentAppearance(tester, () {});
      addTearDown(appearance.dispose);
      void update() => appearance.update(
        world,
        world.friends[friend.id]!,
        AssignmentSlot.morning,
        reducedMotion: true,
      );
      update();
      final yellow = friendAssignmentTheme.color(AssignmentSlot.morning);
      expect(appearance.patches.single.key, tiles[2].id);
      expect(appearance.color(tiles[2].id), yellow);
      expect(appearance.color(deskA.id), yellow);
      expect(appearance.color(pillow.id), yellow);
      expect(appearance.color(tiles[3].id)?.a ?? 0, 0);
      expect(appearance.color(deskB.id)?.a ?? 0, 0);
      expect(
        assignmentAreaKey(world, outsideA),
        isNot(assignmentAreaKey(world, outsideB)),
      );
      world.setActivityLocation(
        friend.id,
        DayPhase.afternoon,
        ActivityLocation(deskB.id, Offset.zero),
      );
      update();
      expect(appearance.patches.map((p) => p.key), [tiles[2].id, tiles[3].id]);
      expect(appearance.color(deskA.id), yellow);
      expect(
        appearance.color(deskB.id),
        friendAssignmentTheme.color(AssignmentSlot.afternoon),
      );
      // Reassigning to an indoor tile still colors the entire enclosed room.
      final indoors = world.locationAtGround(const Offset(.75, .75));
      world.setActivityLocation(friend.id, DayPhase.morning, indoors);
      update();
      expect(appearance.color(tiles[0].id), yellow);
      expect(appearance.color(tiles[1].id), yellow);
      expect(appearance.color(tiles[2].id)?.a ?? 0, 0);
      expect(appearance.color(deskA.id)?.a ?? 0, 0);
      expect(
        assignmentAreaKey(world, indoors),
        assignmentAreaKey(
          world,
          world.locationAtGround(const Offset(2.25, .75)),
        ),
      );
      expect(
        assignmentAreaKey(
          world,
          const ActivityLocation.ground(Offset(9.1, 9.1)),
        ),
        assignmentAreaKey(
          world,
          const ActivityLocation.ground(Offset(9.4, 9.4)),
        ),
      );
      expect(
        assignmentAreaKey(
          world,
          const ActivityLocation.ground(Offset(9.1, 9.1)),
        ),
        isNot(
          assignmentAreaKey(
            world,
            const ActivityLocation.ground(Offset(9.6, 9.1)),
          ),
        ),
      );
    },
  );
}
