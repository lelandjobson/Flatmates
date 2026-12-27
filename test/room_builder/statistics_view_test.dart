import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/statistics.dart';
import 'package:flatmates/room_builder/statistics_widgets.dart';
import 'package:flatmates/paper_crafting/economy_widgets.dart';
import 'package:flatmates/rendering/scene_view.dart';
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
    testWidgets(
      'statistics overlays preserve world, camera and viewport at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = RoomBuilderController();
        addTearDown(w.dispose);
        w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
        furniture(w, RoomItem.desk, const Offset(.95, .9));
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        final view = find.byType(SceneView), rect = tester.getRect(view);
        final scene = tester.widget<SceneView>(view).scene;
        final target = scene.camera!.target.clone();
        final before = w.encode();
        final colors = {for (final m in scene.meshes) m.id: m.material.color};
        expect(find.byTooltip('Finances'), findsNothing);
        await tester.ensureVisible(find.byTooltip('Statistics'));
        await tester.tap(find.byTooltip('Statistics'));
        await tester.pumpAndSettle();
        expect(find.byType(FinanceTools), findsNothing);
        RoomHeatmapPainter painter() =>
            tester
                    .widget<CustomPaint>(find.byKey(const Key('room-heatmap')))
                    .painter!
                as RoomHeatmapPainter;
        expect(painter().metric, RoomStatistic.comfort);
        final values = painter().values;
        for (final metric in RoomStatistic.values) {
          await tester.tap(find.byKey(ValueKey('statistics-${metric.name}')));
          await tester.pumpAndSettle();
          expect(painter().metric, metric);
          expect(identical(painter().values, values), true);
          expect(tester.getRect(view), rect);
          expect(scene.camera!.target, target);
          expect(w.encode(), before);
          await screenshot(
            tester,
            'statistics-${metric.name}-${size.width.toInt()}',
          );
        }
        await tester.tapAt(size.center(Offset.zero));
        await tester.pumpAndSettle();
        expect(w.encode(), before);
        w.setFriendActivity(
          'friend-1',
          DayPhase.morning,
          ScheduledActivity.rest,
        );
        await tester.pumpAndSettle();
        expect(identical(painter().values, values), false);
        await tester.tap(find.byTooltip('Statistics'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('room-heatmap')), findsNothing);
        expect(
          tester
              .widget<ColorFiltered>(
                find.byKey(const Key('room-statistics-tone')),
              )
              .colorFilter,
          ColorFilter.matrix(statisticsTint(0)),
        );
        for (final mesh in scene.meshes) {
          if (colors.containsKey(mesh.id)) {
            expect(mesh.material.color, colors[mesh.id]);
          }
        }
        expect(tester.getRect(view), rect);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
