import 'dart:ui';
import 'package:flatmates/pipeline/engine.dart';
import 'package:flatmates/pipeline/examples.dart';
import 'package:flatmates/pipeline/grid.dart';
import 'package:flatmates/pipeline/model.dart';
import 'package:flatmates/pipeline/painter.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'package:flatmates/screens/pipeline_crafting_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'pipeline_widgets_test.dart' show app, editorMenu, MemoryStore;
import 'pipeline_mobile_test.dart'
    show phone, screenshot, capture, loadScreenshotFonts;

final surface = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is PipelinePaperPainter,
);
PipelinePaperPainter scene(WidgetTester tester) =>
    tester.widget<CustomPaint>(surface).painter! as PipelinePaperPainter;
Offset screen(WidgetTester tester, Offset world) =>
    tester.getTopLeft(surface) +
    scene(tester).project(world, tester.getSize(surface));
Future<void> draw(
  WidgetTester tester,
  Offset a,
  Offset b, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(screen(tester, a), kind: kind);
  await gesture.moveTo(screen(tester, b));
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadScreenshotFonts);
  test('contextual grid subdivides and coarsens in powers of two', () {
    expect(pipelineGridSpacing(32), 1);
    expect(pipelineGridSpacing(64), .5);
    expect(pipelineGridSpacing(128), .25);
    expect(pipelineGridSpacing(16), 2);
    expect(pipelineGridSpacing(8), 4);
    expect(pipelineGridLabel(.0625), '0.0625');
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'drag moves unselected paper and selection reveals rotation: $kind',
      (tester) async {
        phone(tester, const Size(390, 844));
        await tester.pumpWidget(
          capture(
            app(PipelineNodeEditor(definition: deskExample(), nodeId: 'paper')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('piece-actions')), findsNothing);
        expect(find.byType(Slider), findsNothing);
        final before = scene(tester).papers.single.position;
        final camera = scene(tester).pan, zoom = scene(tester).zoom;
        await draw(tester, const Offset(3, 2), const Offset(4, 3), kind: kind);
        expect(
          scene(tester).papers.single.position - before,
          const Offset(1, 1),
        );
        expect(scene(tester).pan, camera);
        expect(scene(tester).zoom, zoom);
        expect(find.byKey(const Key('piece-actions')), findsOneWidget);
        await tester.tap(find.byTooltip('Rotate'));
        await tester.pumpAndSettle();
        final slider = find.byKey(const Key('piece-rotation'));
        await tester.drag(slider, const Offset(60, 0));
        await tester.pumpAndSettle();
        expect(scene(tester).papers.single.rotation.abs(), greaterThan(0));
        await screenshot(tester, 'paper-selected-${kind.name}');
        await tester.tap(find.byTooltip('Undo'));
        await tester.pumpAndSettle();
        expect(scene(tester).papers.single.rotation, 0);
        expect(find.byKey(const Key('piece-actions')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a dragged cut needs no selection and leaves missed pieces alone',
    (tester) async {
      phone(tester, const Size(390, 844));
      final d = deskExample();
      d.node('cut')!.commands.clear();
      d.node('cut')!.outputs.clear();
      await tester.pumpWidget(
        app(PipelineNodeEditor(definition: d, nodeId: 'cut')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Scissors'));
      await tester.pumpAndSettle();
      expect(scene(tester).selected, isEmpty);
      await draw(tester, const Offset(0, 1), const Offset(6, 1));
      expect(scene(tester).papers.length, 2);
      expect(
        scene(tester).papers.fold<double>(0, (n, p) => n + p.area),
        closeTo(24, 1e-7),
      );
      // The next line only crosses the lower piece.
      await draw(tester, const Offset(1, 1), const Offset(1, 4));
      expect(scene(tester).papers.length, 3);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(scene(tester).papers.length, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pinch during a cut cancels the stroke and never commits it', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    final d = deskExample();
    d.node('cut')!.commands.clear();
    d.node('cut')!.outputs.clear();
    await tester.pumpWidget(
      app(PipelineNodeEditor(definition: d, nodeId: 'cut')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Scissors'));
    await tester.pumpAndSettle();
    final first = await tester.startGesture(
      screen(tester, const Offset(0, 1)),
      pointer: 1,
    );
    await first.moveTo(screen(tester, const Offset(3, 1)));
    await tester.pump();
    final second = await tester.startGesture(
      screen(tester, const Offset(4, 3)),
      pointer: 2,
    );
    await first.moveBy(const Offset(-30, 0));
    await second.moveBy(const Offset(30, 0));
    await tester.pump();
    await second.up();
    await first.moveBy(const Offset(30, 10));
    await first.up();
    await tester.pumpAndSettle();
    expect(scene(tester).papers.length, 1);
    expect(scene(tester).toolPoints, isEmpty);
    await editorMenu(tester, 'Recorded operations');
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'craft measurements snap to blueprint vertices and grid without modifying paper',
    (tester) async {
      phone(tester, const Size(390, 844));
      final d = deskExample();
      await tester.pumpWidget(
        capture(app(PipelineNodeEditor(definition: d, nodeId: 'craft'))),
      );
      await tester.pumpAndSettle();
      final before = scene(tester).papers.map((p) => p.position).toList();
      // Empty space just outside the two top blueprint corners.
      await draw(tester, const Offset(-.15, -.15), const Offset(6.15, -.15));
      expect(scene(tester).measurement, [Offset.zero, const Offset(6, 0)]);
      expect(scene(tester).papers.map((p) => p.position), before);
      await screenshot(tester, 'blueprint-measurement');
      // Empty interior away from vertices snaps to the visible grid.
      final spacing = pipelineGridSpacing(
        scene(tester).scale(tester.getSize(surface)),
      );
      await draw(tester, const Offset(2.23, 2.21), const Offset(3.73, 3.19));
      expect(scene(tester).measurement, [
        Offset(
          (2.23 / spacing).round() * spacing,
          (2.21 / spacing).round() * spacing,
        ),
        Offset(
          (3.73 / spacing).round() * spacing,
          (3.19 / spacing).round() * spacing,
        ),
      ]);
      final zoom = scene(tester).zoom;
      await editorMenu(tester, 'Zoom in');
      expect(scene(tester).zoom, greaterThan(zoom));
      await editorMenu(tester, 'Recorded operations');
      // Desk's existing assembly has no manipulation operations; measuring adds none.
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'measurement snaps to moved off-grid paper vertices before grid',
    (tester) async {
      phone(tester, const Size(390, 844));
      final d = deskExample();
      final id = evaluatePipeline(d).nodes['craft']!.pieces.first.id;
      d
          .node('craft')!
          .commands
          .add(
            PipelineCommand(
              id: 'offset',
              kind: CommandKind.move,
              targets: [id],
              points: [const Offset(.3, .3)],
            ),
          );
      await tester.pumpWidget(
        app(PipelineNodeEditor(definition: d, nodeId: 'craft')),
      );
      await tester.pumpAndSettle();
      final p = scene(tester).papers.first;
      final vertices = p.sheet.pieces.first.vertices
          .map((v) => p.world(v))
          .toList();
      await tester.tap(find.byTooltip('Measure'));
      await tester.pumpAndSettle();
      await draw(
        tester,
        vertices[0] + const Offset(.03, .03),
        vertices[1] + const Offset(.03, .03),
      );
      expect(scene(tester).measurement, [vertices[0], vertices[1]]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('drag a crease then choose a flap and unfold contextually', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    final d = PipelineDefinition(
      nodes: [
        PipelineNode(
          id: 'paper',
          cell: (x: 0, y: 0),
          kind: ModuleKind.paper,
          width: 6,
          height: 4,
        ),
        PipelineNode(id: 'fold', cell: (x: 1, y: 0), kind: ModuleKind.fold),
      ],
      links: [const PipelineLink('paper', Port.e, 'fold')],
    );
    d.node('paper')!.outputs['paper:paper'] = Port.e;
    await tester.pumpWidget(
      app(PipelineNodeEditor(definition: d, nodeId: 'fold')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithIcon(IconButton, Icons.flip));
    await tester.pumpAndSettle();
    await draw(tester, const Offset(3, 0), const Offset(3, 4));
    expect(scene(tester).papers.single.sheet.folds, isEmpty);
    expect(scene(tester).toolPoints, [const Offset(3, 0), const Offset(3, 4)]);
    await tester.tapAt(screen(tester, const Offset(5, 2)));
    await tester.pumpAndSettle();
    expect(scene(tester).papers.single.sheet.folds.length, 1);
    await tester.tapAt(screen(tester, const Offset(2, 2)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Unfold'));
    await tester.pumpAndSettle();
    expect(
      scene(tester).papers.single.sheet.folds.single.facing.name,
      'unfolded',
    );
    expect(scene(tester).papers.single.area, closeTo(24, 1e-7));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scale indicator uses the exact grid spacing after wheel zoom', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    await tester.pumpWidget(
      app(PipelineNodeEditor(definition: deskExample(), nodeId: 'paper')),
    );
    await tester.pumpAndSettle();
    final pixelsBefore = scene(tester).scale(tester.getSize(surface));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(surface),
        scrollDelta: const Offset(0, -400),
      ),
    );
    await tester.pumpAndSettle();
    final pixels = scene(tester).scale(tester.getSize(surface));
    final indicator = tester.widget<PipelineScaleIndicator>(
      find.byType(PipelineScaleIndicator),
    );
    expect(indicator.pixelsPerUnit, closeTo(pixels, 1e-7));
    expect(
      pipelineGridSpacing(pixels),
      lessThan(pipelineGridSpacing(pixelsBefore)),
    );
    expect(
      find.text('${pipelineGridLabel(pipelineGridSpacing(pixels))}u'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('matrix has no camera interaction', (tester) async {
    phone(tester, const Size(390, 844));
    await tester.pumpWidget(app(PipelineCraftingView(store: MemoryStore())));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });
}
