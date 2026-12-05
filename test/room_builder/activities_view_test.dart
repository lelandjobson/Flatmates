import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'view_test.dart' show app, screenshot;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('calendar, encouragement and friend status fit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final w = RoomBuilderController();
      addTearDown(w.dispose);
      expect(
        w.place(w.preview(RoomItem.square, const Offset(.75, .75))),
        isNull,
      );
      expect(
        w.place(
          w.preview(
            RoomItem.desk,
            const Offset(.4, .9),
            support: w.surface(w.volumes.single.id, 'floor'),
          ),
        ),
        isNull,
      );
      final desk = w.entities.values.last;
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      expect(find.text('Day 1 · Morning'), findsOneWidget);
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final properties = tester.widget<RoomProperties>(
        find.byType(RoomProperties),
      );
      properties.selection.select((kind: SelectionKind.object, id: desk.id));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('encourage-node')));
      await tester.pumpAndSettle();
      expect(w.encouragedNode, desk.id);
      expect(find.text('Encouraged'), findsOneWidget);
      await screenshot(tester, 'activity-node-${size.width.toInt()}');
      await tester.tap(find.byKey(const Key('advance-phase')));
      await tester.pumpAndSettle();
      expect(find.text('Day 1 · Afternoon'), findsOneWidget);
      expect(w.encouragedNode, isNull);
      properties.selection.select((kind: SelectionKind.friend, id: 'friend-1'));
      await tester.pumpAndSettle();
      final f = w.friends['friend-1']!;
      expect(find.text(w.activityLabel(f)), findsOneWidget);
      expect(find.textContaining('XP'), findsOneWidget);
      expect(
        find.byKey(const Key('assign-friend')).hitTestable(),
        findsOneWidget,
      );
      await screenshot(tester, 'activity-friend-${size.width.toInt()}');
      await tester.tap(find.byKey(const Key('advance-phase')));
      await tester.pumpAndSettle();
      expect(find.text('Day 1 · Evening'), findsOneWidget);
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(find.text('Day 2 · Morning'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('large calendar text wraps without overflowing', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final w = RoomBuilderController()..day = 999;
    addTearDown(w.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Wrap(
              children: [RoomDayControls(world: w, onAdvance: w.advancePhase)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('advance-phase')).hitTestable(),
      findsOneWidget,
    );
  });
}
