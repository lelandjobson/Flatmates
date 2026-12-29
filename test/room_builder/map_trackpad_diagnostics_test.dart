import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app;

// These tests characterize the current input path without changing gesture
// thresholds. PanZoom events are OS summaries, not raw trackpad contacts.
void main() {
  for (final anchorOnLeft in [true, false]) {
    testWidgets(
      'touch pivot survives a 1.5 second head start, left=$anchorOnLeft',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final center = tester.getCenter(find.byKey(const Key('room-world')));
        final side = anchorOnLeft ? -1.0 : 1.0;
        final anchor = await tester.startGesture(
          center + Offset(side * 60, 0),
          pointer: 21,
        );
        await tester.pump(const Duration(milliseconds: 1500));
        final movingStart = center - Offset(side * 60, 0);
        final moving = await tester.startGesture(movingStart, pointer: 22);
        final yaw = state.navigation.yaw as double;
        final zoom = state.navigation.distance as double;
        for (var step = 1; step <= 10; step++) {
          await moving.moveTo(movingStart + Offset(0, -side * step * 2));
          await tester.pump(const Duration(milliseconds: 16));
        }
        // Assert before releasing: both contacts must still be down at detection.
        await tester.pump(const Duration(milliseconds: 400));
        expect(state.navigation.yaw, closeTo(yaw - math.pi / 2, 1e-6));
        expect(state.navigation.distance, closeTo(zoom, 1e-6));
        expect((state.pointers as Set).length, 2);
        await moving.up();
        await anchor.up();
        await tester.pumpAndSettle();
        expect(world.rooms, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final preludeScale in [1.0, 1.05, 1.09]) {
    testWidgets(
      'trackpad rotation after idle and initial scale $preludeScale',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final yaw = state.navigation.yaw as double;
        final zoom = state.navigation.distance as double;
        final center = tester.getCenter(find.byKey(const Key('room-world')));
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        await gesture.panZoomStart(center);
        await tester.pump(const Duration(milliseconds: 1500));
        await gesture.panZoomUpdate(
          center,
          scale: preludeScale,
          pan: const Offset(0, 2),
        );
        await tester.pump(const Duration(milliseconds: 16));
        for (var step = 1; step <= 10; step++) {
          await gesture.panZoomUpdate(
            center,
            scale: preludeScale,
            rotation: .03 * step,
            pan: Offset(0, 2.0 + step),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pump(const Duration(milliseconds: 400));
        // Characterization of the reported failure: an early 9% magnification
        // currently latches pinch, even when a clear 17-degree twist follows.
        final pinchLatched = preludeScale == 1.09;
        expect(
          state.navigation.yaw,
          closeTo(yaw - (pinchLatched ? 0 : math.pi / 2), 1e-6),
        );
        if (pinchLatched) {
          expect(state.navigation.distance, lessThan(zoom));
        } else {
          expect(state.navigation.distance, closeTo(zoom, 1e-6));
        }
        await gesture.panZoomEnd();
        await tester.pumpAndSettle();
        expect(world.rooms, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'trackpad pan without OS rotation cannot identify a stationary pivot',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final yaw = state.navigation.yaw as double;
      final center = tester.getCenter(find.byKey(const Key('room-world')));
      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await gesture.panZoomStart(center);
      await tester.pump(const Duration(milliseconds: 1500));
      for (var step = 1; step <= 10; step++) {
        await gesture.panZoomUpdate(center, pan: Offset(0, step * 3.0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      expect(state.navigation.yaw, closeTo(yaw, 1e-6));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
