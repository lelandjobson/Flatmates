import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app, screenshot;
import 'move_test.dart' show furniture;
import 'editing_helpers.dart' show isolateFriend;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets(
      'isolated friend plans preview, reassign outdoors, and cancel at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = RoomBuilderController(paperGame: true);
        addTearDown(w.dispose);
        w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
        final friend = w.friends['friend-1']!;
        final bed = furniture(w, RoomItem.bed, const Offset(1.1, .7));
        w.setActivityLocation(
          friend.id,
          DayPhase.evening,
          ActivityLocation(bed.id, Offset.zero),
        );
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        await isolateFriend(tester);
        final initialPosition = friend.position;
        Material card(DayPhase phase) => tester.widget<Material>(
          find.byKey(ValueKey('schedule-${phase.name}')),
        );
        expect(card(DayPhase.morning).color!.a, closeTo(.2, .001));
        expect(
          (card(DayPhase.morning).shape as RoundedRectangleBorder).side.color,
          Colors.white,
        );
        expect(
          find.byKey(const Key('exit-isolation')).hitTestable(),
          findsOneWidget,
        );
        await screenshot(tester, 'friend-plans-${size.width.toInt()}');
        await tester.tap(find.text('Evening'));
        await tester.pumpAndSettle();
        expect(w.phase, DayPhase.morning);
        expect(friend.position, initialPosition);
        expect(
          (card(DayPhase.evening).shape as RoundedRectangleBorder).side.color,
          Colors.white,
        );
        expect(
          (card(DayPhase.morning).shape as RoundedRectangleBorder).side.color,
          Colors.transparent,
        );
        final target = w.activityLocationPoint(
          friend.schedule[DayPhase.evening]!.location,
        )!;
        expect((state.camera.target - target).length, lessThan(.001));
        final before = w.encode();
        await tester.tap(find.byKey(const Key('location-evening')));
        await tester.pumpAndSettle();
        expect(state.globalFocus, false);
        expect(find.byTooltip('Close assignments'), findsOneWidget);
        await tester.tap(find.byTooltip('Close assignments'));
        await tester.pumpAndSettle();
        expect(state.globalFocus, false);
        expect(w.encode(), before);
        await isolateFriend(tester);
        await tester.tap(find.text('Evening'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('location-evening')));
        await tester.pumpAndSettle();
        final camera = state.camera;
        camera.setPosition(Vector3(3, 4, -3));
        camera.setTarget(Vector3(3, 0, -3));
        camera.setUp(Vector3(0, 0, -1));
        camera.orthographicScale = 1.0;
        await tester.tapAt(size.center(Offset.zero));
        await tester.pumpAndSettle();
        expect(state.globalFocus, false);
        expect(friend.schedule[DayPhase.evening]!.location!.isGround, true);
        expect(
          (friend.schedule[DayPhase.evening]!.location!.local -
                  const Offset(3, 3))
              .distance,
          lessThan(.001),
        );
        expect(
          friend.schedule[DayPhase.evening]!.activity,
          ScheduledActivity.rest,
        );
        expect(friend.position, initialPosition);
        await tester.tap(find.byKey(const Key('close-assignments')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('schedule-morning')), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
