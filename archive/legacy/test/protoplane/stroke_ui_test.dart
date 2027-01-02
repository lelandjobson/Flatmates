import 'dart:ui' as ui;
import 'package:flatmates/protoplane/stroke_ui_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/protoplane/construction_toolbar.dart';
import 'package:flatmates/protoplane/dev_settings.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'package:flatmates/ui/game/view_crosshair.dart';

void main() {
  testWidgets('pencil color, thickness and glow change rendered ink', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final style = StrokeUiStyle()
        ..pencilColor = Colors.red
        ..pencilThickness = 4
        ..pencilGlow = 0;
      Future<List<int>> pixel(int y) async {
        final recorder = ui.PictureRecorder();
        style.paintPencilLine(
          Canvas(recorder),
          const Offset(12, 32),
          const Offset(52, 32),
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(64, 64);
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final offset = (y * 64 + 32) * 4;
        final rgba = List.generate(4, (i) => data.getUint8(offset + i));
        image.dispose();
        picture.dispose();
        return rgba;
      }

      expect(await pixel(32), [244, 67, 54, 255]);
      expect((await pixel(38)).last, 0);
      style.pencilThickness = 16;
      expect((await pixel(38)).last, 255);
      expect((await pixel(46)).last, 0);
      style.pencilGlow = .8;
      expect((await pixel(46)).last, greaterThan(0));
      style.pencilGlowRadius = 0;
      expect((await pixel(46)).last, 0);
    });
  });

  test('stroke UI styles persist and old settings retain visible defaults', () {
    final settings = ProtoplaneSettings();
    settings.strokeUi.pencilColor = Colors.cyan;
    settings.strokeUi.pencilThickness = 12;
    settings.strokeUi.pencilGlow = .8;
    settings.strokeUi.pencilGlowRadius = 10;
    settings.strokeUi.reticleSize = 30;
    settings.strokeUi.shadowBlur = 6;
    settings.strokeUi.pipRadius = 8;
    settings.strokeUi.pipColor = Colors.blue;
    final restored = ProtoplaneSettings()..load(settings.toJson());
    expect(restored.strokeUi.toJson(), settings.strokeUi.toJson());
    restored.load(settings.toJson()..remove('strokeUi'));
    expect(restored.strokeUi.pencilColor, const Color(0xffff9b32));
    expect(restored.strokeUi.pencilThickness, 6);
    expect(restored.strokeUi.pencilGlow, .5);
    expect(restored.strokeUi.pencilGlowRadius, 4);
    expect(restored.strokeUi.reticleOpacity, 1);
    expect(restored.strokeUi.shadowOpacity, greaterThan(0));
  });

  testWidgets('tool buttons stay fixed across all tool selections', (
    tester,
  ) async {
    Map<ConstructionTool, Rect>? positions;
    for (final selected in [null, ...ConstructionTool.values]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: 320,
                child: ConstructionToolbar(
                  selected: selected,
                  onSelect: (_) {},
                  paper: ConstructionPaper.cloth,
                  onPaper: (_) {},
                  onDrawingMode: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final current = {
        for (final tool in ConstructionTool.values)
          tool: tester.getRect(
            find.byKey(ValueKey('construction-${tool.name}')),
          ),
      };
      if (positions != null) expect(current, positions);
      positions = current;
      expect(find.byKey(const ValueKey('drawing-mode')), findsOneWidget);
      expect(find.byKey(const ValueKey('surface-select')), findsNothing);
      expect(find.byKey(const ValueKey('surface-focus')), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'reticle stays visible during drawing and responds to style controls',
    (tester) async {
      final c = ProtoplaneController();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ProtoplaneConceptView(controller: c, animateFog: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hover-material-name')), findsNothing);
      expect(find.byType(ViewCrosshair), findsOneWidget);
      final camera = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene
          .camera!;
      final surface = c.drawingSurfaceFor(c.startingTile)!;
      final point = c.surfaceGrid(c.startingTile).nodes.first;
      final drag = await tester.startGesture(
        camera.projectToScreen(
          surface.frame.point(point, .009),
          const Size(800, 600),
        )!,
      );
      await drag.moveBy(const Offset(20, 10));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(ViewCrosshair), findsOneWidget);
      expect(
        tester.widget<ViewCrosshair>(find.byType(ViewCrosshair)).shadowOpacity,
        greaterThan(0),
      );
      await drag.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('UI'));
      await tester.tap(find.text('UI'));
      await tester.pumpAndSettle();
      expect(find.text('Stroke'), findsOneWidget);
      final panel = tester.widget<ProtoplaneDevToolsPanel>(
        find.byType(ProtoplaneDevToolsPanel),
      );
      panel.settings.strokeUi.reticleSize = 28;
      panel.settings.strokeUi.pipRadius = 7;
      panel.changed();
      await tester.pumpAndSettle();
      expect(
        tester.widget<ViewCrosshair>(find.byType(ViewCrosshair)).diameter,
        28,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
