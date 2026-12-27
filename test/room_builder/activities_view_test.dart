import 'residency_helpers.dart';
import 'editing_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/friend_pipeline_view.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'view_test.dart' show app, screenshot;
import 'move_test.dart' show furniture;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('schedule cards, map location, and friend pipeline fit $size', (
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
      final desk = furniture(w, RoomItem.desk, const Offset(.4, .9));
      assignFixtureResidencies(w);
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final properties = tester.widget<RoomProperties>(
        find.byType(RoomProperties),
      );
      properties.selection.select((kind: SelectionKind.friend, id: 'friend-1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('activity-morning')), findsNothing);
      expect(find.byKey(const Key('friend-stats')), findsOneWidget);
      await isolateFriend(tester);
      await tester.ensureVisible(find.byKey(const Key('activity-morning')));
      for (final phase in DayPhase.values) {
        expect(
          find.byKey(ValueKey('activity-${phase.name}')).hitTestable(),
          findsOneWidget,
        );
      }
      final cardY = [
        for (final phase in DayPhase.values)
          tester.getTopLeft(find.byKey(ValueKey('schedule-${phase.name}'))).dy,
      ];
      expect(cardY.toSet().length, 1);
      await tester.tap(find.byKey(const Key('activity-morning')));
      await tester.pumpAndSettle();
      expect(
        w.friends['friend-1']!.schedule[DayPhase.morning]!.activity,
        ScheduledActivity.work,
      );
      await screenshot(tester, 'friend-schedule-${size.width.toInt()}');
      await tester.ensureVisible(find.byKey(const Key('location-morning')));
      await tester.tap(find.byKey(const Key('location-morning')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close assignments'), findsOneWidget);
      final view = find.byType(SceneView);
      final camera = tester.widget<SceneView>(view).scene.camera!;
      camera.setPosition(Vector3(.4, 8, -.9));
      camera.setTarget(Vector3(.4, 0, -.9));
      camera.setUp(Vector3(0, 0, -1));
      camera.orthographicScale = 1;
      final at = camera.projectToScreen(
        Vector3(.4, .35, -.9),
        tester.getSize(view),
      )!;
      await tester.tapAt(tester.getTopLeft(view) + at);
      await tester.pumpAndSettle();
      expect(
        w.friends['friend-1']!.schedule[DayPhase.morning]!.location!.entityId,
        desk.id,
      );
      await tester.tap(find.byKey(const Key('close-assignments')));
      await tester.pumpAndSettle();
      await isolateFriend(tester);
      await tester.ensureVisible(find.byKey(const Key('pipeline-morning')));
      await tester.tap(find.byKey(const Key('pipeline-morning')));
      await tester.pumpAndSettle();
      expect(find.byType(FriendPipelineView), findsOneWidget);
      expect(find.text('0/9 actions'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('friend-module-0-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Paper'));
      await tester.pumpAndSettle();
      expect(find.byType(PipelineNodeEditor), findsOneWidget);
      expect(find.text('1/9 actions'), findsOneWidget);
      expect(find.byTooltip('Scissors'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await screenshot(tester, 'friend-pipeline-${size.width.toInt()}');
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(w.friends['friend-1']!.pipeline.nodes, isEmpty);
      await tester.tap(find.byTooltip('Redo'));
      await tester.pumpAndSettle();
      expect(w.friends['friend-1']!.pipeline.nodes.length, 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('advance-phase')));
      await tester.pumpAndSettle();
      expect(w.phase, DayPhase.afternoon);
      expect(w.crafting.records.single.issue, isNotNull);
      await tester.ensureVisible(
        find.byKey(const ValueKey('craft-area-tab-personal')),
      );
      await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-crafting-overlay')), findsOneWidget);
      await screenshot(tester, 'daily-crafting-${size.width.toInt()}');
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
    for (final icon in [
      Icons.wb_twilight,
      Icons.light_mode_outlined,
      Icons.dark_mode_outlined,
    ]) {
      expect(find.byIcon(icon), findsOneWidget);
      expect(find.text(w.phase.label), findsNothing);
      await tester.tap(find.byKey(const Key('advance-phase')));
      await tester.pumpAndSettle();
    }
    expect(find.text('Day 1000'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const Key('advance-phase')).hitTestable(),
      findsOneWidget,
    );
  });
}
