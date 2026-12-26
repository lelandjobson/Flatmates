import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app;

void main() {
  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets(
      'Select tap starts panning before double-tap timeout with $kind',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final dynamic state = tester.state(find.byType(RoomBuilderView));
        final before = state.camera.target.clone();
        final view = find.byKey(const Key('room-world'));
        await tester.tapAt(
          tester.getCenter(view) + const Offset(110, 0),
          kind: kind,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect((state.camera.target - before).length, greaterThan(.00001));
        expect(state.globalFocus, false);
        await tester.pumpAndSettle();
        final settled = state.camera.target.clone();
        await tester.pump(kDoubleTapTimeout);
        expect((state.camera.target - settled).length, lessThan(.00001));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
