import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'map_gesture_helpers.dart';
import 'view_test.dart' show app;

void main() {
  for (final direction in [1, -1]) {
    testWidgets('two fingers spin the map once, direction $direction', (
      tester,
    ) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final camera = tester
          .widget<SceneView>(find.byType(SceneView))
          .scene
          .camera!;
      final yaw = state.navigation.yaw as double;
      final zoom = camera.orthographicScale;
      final center = camera.target.clone();
      final rightPoint = center + camera.right * .2;
      final viewport = tester.getSize(find.byKey(const Key('room-world')));
      await twistMap(tester, angle: direction * 1.7);
      expect(
        state.navigation.yaw,
        closeTo(yaw - direction * math.pi / 2, 1e-6),
      );
      expect(camera.orthographicScale, closeTo(zoom, 1e-6));
      expect((camera.target - center).length, lessThan(1e-6));
      final projected = camera.projectToScreen(rightPoint, viewport)!;
      expect((projected.dy - viewport.height / 2) * direction, greaterThan(0));
      expect(find.byTooltip('Rotate left'), findsNothing);
      expect(find.byTooltip('Rotate right'), findsNothing);
      await twistMap(tester, angle: direction * .6);
      expect(state.navigation.yaw, closeTo(yaw - direction * math.pi, 1e-6));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('pinch with small angular drift zooms without turning', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
    final yaw = state.navigation.yaw as double;
    final distance = state.navigation.distance as double;
    final center = tester.getCenter(find.byKey(const Key('room-world')));
    final a = await tester.startGesture(
      center - const Offset(60, 0),
      pointer: 21,
    );
    final b = await tester.startGesture(
      center + const Offset(60, 0),
      pointer: 22,
    );
    for (var i = 1; i <= 10; i++) {
      await a.moveTo(center - Offset(60 + i * 3, i * .4));
      await b.moveTo(center + Offset(60 + i * 3, i * .4));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(state.navigation.yaw, closeTo(yaw, 1e-6));
    expect(state.navigation.distance, lessThan(distance * .8));
    expect(world.rooms, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('trackpad rotation uses the same quarter-turn gesture', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
    final yaw = state.navigation.yaw as double;
    final at = tester.getCenter(find.byKey(const Key('room-world')));
    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await gesture.panZoomStart(at);
    await gesture.panZoomUpdate(at, rotation: .5);
    await gesture.panZoomEnd();
    await tester.pumpAndSettle();
    expect(state.navigation.yaw, closeTo(yaw - math.pi / 2, 1e-6));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a short twist cannot become a build tap', (tester) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
    final yaw = state.navigation.yaw as double;
    final center = tester.getCenter(find.byKey(const Key('room-world')));
    final a = await tester.startGesture(
      center - const Offset(25, 0),
      pointer: 21,
    );
    final b = await tester.startGesture(
      center + const Offset(25, 0),
      pointer: 22,
    );
    final arm = Offset(math.cos(.4), math.sin(.4)) * 25;
    await a.moveTo(center - arm);
    await b.moveTo(center + arm);
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(state.navigation.yaw, closeTo(yaw - math.pi / 2, 1e-6));
    expect(world.rooms, isEmpty);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(world.rooms, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'lifting one finger does not turn the remaining drag into a pan',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final camera = tester
          .widget<SceneView>(find.byType(SceneView))
          .scene
          .camera!;
      final target = camera.target.clone();
      final center = tester.getCenter(find.byKey(const Key('room-world')));
      final a = await tester.startGesture(
        center - const Offset(70, 0),
        pointer: 21,
      );
      final b = await tester.startGesture(
        center + const Offset(70, 0),
        pointer: 22,
      );
      final arm = Offset(math.cos(.6), math.sin(.6)) * 70;
      await a.moveTo(center - arm);
      await b.moveTo(center + arm);
      await tester.pump(const Duration(milliseconds: 50));
      await a.up();
      await b.moveTo(center + arm + const Offset(0, 70));
      await tester.pump(const Duration(milliseconds: 50));
      await b.up();
      await tester.pumpAndSettle();
      expect((camera.target - target).length, lessThan(1e-6));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('third finger suppresses turns until all fingers are released', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
    final yaw = state.navigation.yaw as double;
    final center = tester.getCenter(find.byKey(const Key('room-world')));
    final a = await tester.startGesture(
      center - const Offset(70, 0),
      pointer: 21,
    );
    final b = await tester.startGesture(
      center + const Offset(70, 0),
      pointer: 22,
    );
    final c = await tester.startGesture(
      center + const Offset(0, 70),
      pointer: 23,
    );
    await c.up();
    final arm = Offset(math.cos(.6), math.sin(.6)) * 70;
    await a.moveTo(center - arm);
    await b.moveTo(center + arm);
    await a.cancel();
    await b.cancel();
    await tester.pumpAndSettle();
    expect(state.navigation.yaw, closeTo(yaw, 1e-6));
    await twistMap(tester);
    expect(state.navigation.yaw, closeTo(yaw - math.pi / 2, 1e-6));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final radialFirst in [true, false]) {
    testWidgets(
      'finger/thumb twist batches both events, radial first=$radialFirst',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final yaw = state.navigation.yaw as double;
        final zoom = state.navigation.distance as double;
        final center = tester.getCenter(find.byKey(const Key('room-world')));
        final a = await tester.startGesture(
          center - const Offset(60, 0),
          pointer: 21,
        );
        final b = await tester.startGesture(
          center + const Offset(60, 0),
          pointer: 22,
        );
        // One contact travels up; the other travels right. In isolation the
        // rightward event looks like a pinch, so the pair must be evaluated together.
        if (radialFirst) {
          await b.moveTo(center + const Offset(130, 0));
          await a.moveTo(center - const Offset(60, 40));
        } else {
          await a.moveTo(center - const Offset(60, 40));
          await b.moveTo(center + const Offset(130, 0));
        }
        await tester.pumpAndSettle();
        await a.up();
        await b.up();
        await tester.pumpAndSettle();
        expect(state.navigation.yaw, closeTo(yaw - math.pi / 2, 1e-6));
        expect(state.navigation.distance, closeTo(zoom, 1e-6));
        expect(world.rooms, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final anchorFirst in [true, false]) {
    testWidgets(
      'stationary contact supports a short thumb swipe, first=$anchorFirst',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final yaw = state.navigation.yaw as double;
        final zoom = state.navigation.distance as double;
        final center = tester.getCenter(find.byKey(const Key('room-world')));
        final a = await tester.startGesture(
          center - const Offset(60, 0),
          pointer: 21,
        );
        final b = await tester.startGesture(
          center + const Offset(60, 0),
          pointer: 22,
        );
        // 20 px at 120 px spacing turns the finger line just over 9 degrees.
        if (anchorFirst) {
          await b.moveTo(center + const Offset(60, 20));
        } else {
          await a.moveTo(center - const Offset(60, 20));
        }
        // Release without a frame to exercise the final queued movement as well.
        await a.up();
        await b.up();
        await tester.pumpAndSettle();
        expect(state.navigation.yaw, closeTo(yaw - math.pi / 2, 1e-6));
        expect(state.navigation.distance, closeTo(zoom, 1e-6));
        expect(world.rooms, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
