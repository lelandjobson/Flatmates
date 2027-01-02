import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene_view.dart';
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;
import 'editing_helpers.dart' show openFriendCard, pickFriendSlot;
import 'view_test.dart' show app, screenshot;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
      testWidgets(
        'direct cards append on level-up, preserve Home and copy the last plan at $size with $kind',
        (tester) async {
          tester.view.physicalSize = size;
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
          await openFriendCard(tester);
          final row = find.byKey(const Key('friend-assignment-cards'));
          await tester.ensureVisible(row);
          final residence = find.byKey(const Key('friend-card-residence'));
          final morning = find.byKey(const Key('friend-card-morning'));
          final afternoon = find.byKey(const Key('friend-card-afternoon'));
          final evening = find.byKey(const Key('friend-card-evening'));
          final home = tester.getRect(residence);
          final viewport = tester.getRect(find.byType(SceneView));
          expect(
            home.width,
            closeTo((tester.getSize(row).width - 24) / 4 - 2, .01),
          );
          expect(
            tester.getSize(morning).width,
            closeTo((home.width + 2) * 3 + 16 - 2, .01),
          );
          expect(afternoon, findsNothing);
          expect(evening, findsNothing);
          await screenshot(tester, 'direct-slots-one-${size.width.toInt()}');
          final firstPlan = friend.schedule[DayPhase.morning]!.toJson();
          friend.gainXp(50);
          world.notifyListeners();
          await tester.pump();
          for (final ms in [50, 100, 150]) {
            await tester.pump(Duration(milliseconds: ms));
            expect(tester.getRect(residence), home);
            expect(tester.getRect(find.byType(SceneView)), viewport);
            expect(tester.takeException(), isNull);
          }
          await tester.pumpAndSettle();
          expect(friend.daytimeCount, 2);
          expect(friend.schedule[DayPhase.afternoon]!.toJson(), firstPlan);
          expect(
            tester.getSize(morning).width,
            closeTo(tester.getSize(afternoon).width, .01),
          );
          expect(
            tester.getRect(afternoon).left,
            greaterThan(tester.getRect(morning).right),
          );
          expect(evening, findsNothing);
          await screenshot(tester, 'direct-slots-two-${size.width.toInt()}');
          world.setActivityLocation(
            friend.id,
            DayPhase.afternoon,
            world.locationAtGround(const Offset(1.2, 1.2)),
          );
          final lastPlan = friend.schedule[DayPhase.afternoon]!.toJson();
          friend.gainXp(100);
          world.notifyListeners();
          await tester.pumpAndSettle();
          expect(friend.daytimeCount, 3);
          expect(friend.schedule[DayPhase.morning]!.toJson(), firstPlan);
          expect(friend.schedule[DayPhase.evening]!.toJson(), lastPlan);
          expect(
            identical(
              friend.schedule[DayPhase.afternoon],
              friend.schedule[DayPhase.evening],
            ),
            false,
          );
          for (final slot in [morning, afternoon, evening]) {
            expect(tester.getSize(slot).width, closeTo(home.width, .01));
          }
          expect(
            tester.getRect(evening).left,
            greaterThan(tester.getRect(afternoon).right),
          );
          expect(
            find.byKey(const Key('friend-assignments-panel')),
            findsNothing,
          );
          await screenshot(tester, 'direct-slots-three-${size.width.toInt()}');
          await pickFriendSlot(tester, 'evening', 3);
          expect(find.byKey(const Key('picker-confirm')), findsOneWidget);
          await tester.tap(find.byKey(const Key('picker-cancel')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(evening);
          await tester.tap(evening, kind: kind);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tap(evening, kind: kind);
          await tester.pumpAndSettle();
          expect(friend.schedule[DayPhase.evening]!.location, isNull);
          expect(friend.schedule[DayPhase.afternoon]!.toJson(), lastPlan);
          expect(find.byKey(const Key('picker-confirm')), findsNothing);
          expect(friend.daytimeCount, 3);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
