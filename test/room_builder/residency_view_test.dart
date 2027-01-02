import 'editing_helpers.dart' show openFriendResidence;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/alerts_widget.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('residency alerts, cancel, assign and advance at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController();
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
      final friend = w.friends['friend-1']!;
      final schedules = friend.toJson()['schedule'];
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('room-alerts')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('advance-phase')));
      await tester.pumpAndSettle();
      expect(w.phase, DayPhase.morning);
      final alert = find.byKey(const Key('residency-alert-friend-1'));
      expect(alert.hitTestable(), findsOneWidget);
      expect(
        find.text('${friend.displayName} · Residency needed'.toUpperCase()),
        findsOneWidget,
      );
      await screenshot(tester, 'residency-alerts-${size.width.toInt()}');
      final before = w.encode();
      await tester.tap(alert);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picker-status')), findsOneWidget);
      expect(find.byKey(const Key('friend-assignment-map')), findsOneWidget);
      expect(find.byKey(const Key('selection-move')), findsNothing);
      await tester.tap(find.byKey(const Key('picker-cancel')));
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      await openFriendResidence(tester);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      await openFriendResidence(tester);
      await tester.pumpAndSettle();
      await screenshot(tester, 'residency-picking-${size.width.toInt()}');
      await tester.tap(find.byKey(const Key('picker-confirm')));
      await tester.pumpAndSettle();
      expect(w.friends[friend.id]!.residency?.tileId, w.volumes.first.id);
      expect(w.friends[friend.id]!.toJson()['schedule'], schedules);
      expect(find.byKey(const Key('room-alerts')), findsNothing);
      expect(
        (tester.state(find.byType(RoomBuilderView)) as dynamic).residencyPick,
        isNull,
      );
      await tester.tap(find.byKey(const Key('close-friend-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('advance-phase')));
      await tester.pumpAndSettle();
      expect(w.phase, DayPhase.evening);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('multiple urgent alerts scroll and target the selected friend', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
    for (var i = 2; i <= 9; i++) {
      w.friends['friend-$i'] = RoomFriend(
        id: 'friend-$i',
        kind: i % 3,
        level: i,
        discovery: const Offset(.75, .75),
        collected: true,
        homeVolume: w.volumes.first.id,
      );
    }
    await tester.pumpWidget(app(w));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('room-alerts')));
    await tester.pumpAndSettle();
    final last = find.byKey(const Key('residency-alert-friend-9'));
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(
      (tester.state(find.byType(RoomBuilderView)) as dynamic).residencyPick,
      'friend-9',
    );
    expect(w.alerts, hasLength(9));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'only urgent notices blink, with a static reduced-motion fallback',
    (tester) async {
      Widget pulse(RoomAlertSeverity severity, {bool reduced = false}) =>
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: AlertPulse(
                severity: severity,
                child: const Icon(Icons.home),
              ),
            ),
          );
      await tester.pumpWidget(pulse(RoomAlertSeverity.urgent));
      await tester.pump(const Duration(milliseconds: 900));
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        .4,
      );
      await tester.pumpWidget(pulse(RoomAlertSeverity.warning));
      await tester.pump(const Duration(milliseconds: 900));
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1,
      );
      await tester.pumpWidget(pulse(RoomAlertSeverity.urgent, reduced: true));
      await tester.pump(const Duration(milliseconds: 1800));
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
