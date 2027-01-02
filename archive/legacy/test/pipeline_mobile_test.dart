import 'dart:io';
import 'dart:ui' as ui;

import 'package:flatmates/pipeline/examples.dart';
import 'package:flatmates/pipeline/connections.dart';
import 'package:flatmates/pipeline/model.dart';
import 'package:flatmates/pipeline/painter.dart';
import 'package:flatmates/pipeline/pipe_view.dart';
import 'package:flatmates/screens/pipeline_crafting_view.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pipeline_widgets_test.dart' show MemoryStore, app, editorMenu;

final surface = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is PipelinePaperPainter,
);
PipelinePaperPainter painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(surface).painter! as PipelinePaperPainter;

void phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> screenshot(WidgetTester tester, String name) async {
  const output = String.fromEnvironment('PIPELINE_SCREENSHOTS');
  if (output.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('screenshot')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(output).create(recursive: true);
    await File('$output/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Widget capture(Widget child) =>
    RepaintBoundary(key: const Key('screenshot'), child: child);

Future<void> loadScreenshotFonts() async {
  // Optional real fonts for developer visual QA, never a dependency of CI.
  const fonts = String.fromEnvironment('PIPELINE_FONT_DIR');
  if (fonts.isNotEmpty) {
    final loader = FontLoader('Roboto')
      ..addFont(
        File(
          '$fonts/Roboto-Regular.ttf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await loader.load();
    final fallback = FontLoader('Ahem')
      ..addFont(
        File(
          '$fonts/Roboto-Regular.ttf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await fallback.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '$fonts/MaterialIcons-Regular.otf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await icons.load();
  }
}

void main() {
  setUpAll(loadScreenshotFonts);

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('matrix fits or scrolls safely at $size', (tester) async {
      phone(tester, size);
      await tester.pumpWidget(
        capture(app(PipelineCraftingView(store: MemoryStore()))),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final gap = find.byKey(const ValueKey('gap-1-2'));
      expect(tester.getSize(gap), const Size(48, 48));
      await screenshot(tester, 'matrix-${size.width.toInt()}');
      await tester.ensureVisible(find.byKey(const Key('pipeline-run')));
      expect(
        tester.getSize(find.byKey(const Key('pipeline-run'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        find.byKey(const Key('pipeline-run')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
    testWidgets('editor touch targets and camera fit at $size', (tester) async {
      phone(tester, size);
      final d = deskExample();
      d.node('paper')!.width = 24;
      d.node('paper')!.height = 24;
      await tester.pumpWidget(
        capture(app(PipelineNodeEditor(definition: d, nodeId: 'paper'))),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.byKey(const ValueKey('pip-e')), findsOneWidget);
      expect(find.byKey(const ValueKey('pip-n')), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('pip-e'))),
        const Size(10, 10),
      );
      final p = painter(tester), viewport = tester.getSize(surface);
      final a = p.project(Offset.zero, viewport),
          b = p.project(const Offset(24, 24), viewport);
      expect(a.dx, greaterThanOrEqualTo(60));
      expect(a.dy, greaterThanOrEqualTo(60));
      expect(b.dx, lessThanOrEqualTo(viewport.width - 60));
      expect(b.dy, lessThanOrEqualTo(viewport.height - 60));
      await screenshot(tester, 'editor-${size.width.toInt()}');
      await editorMenu(tester, 'Zoom in');
      expect(painter(tester).zoom, greaterThan(p.zoom));
      await editorMenu(tester, 'Fit workspace');
      expect(painter(tester).zoom, closeTo(p.zoom, 1e-8));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('matrix centers and refits after window resizing', (
    tester,
  ) async {
    phone(tester, const Size(1400, 1000));
    await tester.pumpWidget(
      capture(app(PipelineCraftingView(store: MemoryStore()))),
    );
    await tester.pumpAndSettle();
    final board = find.byKey(const Key('pipeline-matrix-board'));
    var previousSize = tester.getSize(board).width;
    expect(tester.getCenter(board).dx, closeTo(700, 0.01));
    await screenshot(tester, 'matrix-desktop');
    for (final size in [const Size(900, 700), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.getCenter(board).dx, closeTo(size.width / 2, 0.01));
      final rect = tester.getRect(board);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(size.width));
      expect(rect.width, lessThan(previousSize));
      previousSize = rect.width;
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('tap a side pipe to create, assign, disconnect, and reconnect', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    final store = MemoryStore()
      ..draft = PipelineDefinition(
        nodes: [
          PipelineNode(id: 'paper', cell: (x: 0, y: 1), kind: ModuleKind.paper),
          PipelineNode(id: 'cut', cell: (x: 1, y: 1), kind: ModuleKind.cut),
        ],
      );
    await tester.pumpWidget(app(PipelineCraftingView(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gap-1-2')));
    await tester.pumpAndSettle();
    expect(store.draft!.links.single.to, 'cut');
    expect(store.draft!.node('paper')!.outputs, {'paper:paper': Port.e});
    await tester.tap(find.byKey(const ValueKey('gap-1-2')));
    await tester.pumpAndSettle();
    expect(store.draft!.links, isEmpty);
    expect(store.draft!.node('paper')!.outputs, isEmpty);
    expect(find.byTooltip('Undo'), findsNothing);
    expect(find.byTooltip('Redo'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('gap-1-2')));
    await tester.pumpAndSettle();
    expect(store.draft!.links.single.to, 'cut');
    expect(store.draft!.node('paper')!.outputs.length, 1);
  });

  testWidgets('shared corner cycles A, B, both, none without a dropdown', (
    tester,
  ) async {
    phone(tester, const Size(390, 844));
    final store = MemoryStore()
      ..draft = PipelineDefinition(
        nodes: [
          PipelineNode(id: 'a', cell: (x: 0, y: 0), kind: ModuleKind.paper),
          PipelineNode(id: 'b', cell: (x: 1, y: 1), kind: ModuleKind.cut),
          PipelineNode(id: 'c', cell: (x: 1, y: 0), kind: ModuleKind.paper),
          PipelineNode(id: 'd', cell: (x: 0, y: 1), kind: ModuleKind.fold),
        ],
      );
    await tester.pumpWidget(capture(app(PipelineCraftingView(store: store))));
    await tester.pumpAndSettle();
    final pad = find.byKey(const ValueKey('gap-1-1'));
    expect(tester.getSize(pad), const Size(48, 48));
    expect(find.descendant(of: pad, matching: find.byType(Icon)), findsNothing);
    for (final sources in [
      <String>['a'],
      <String>['c'],
      <String>['a', 'c'],
      <String>[],
    ]) {
      await tester.tap(pad);
      await tester.pumpAndSettle();
      expect(store.draft!.links.map((l) => l.from), unorderedEquals(sources));
      expect(find.byType(PopupMenuItem<ConnectionChoice>), findsNothing);
      for (final id in ['a', 'c']) {
        expect(
          store.draft!.node(id)!.outputs.length,
          sources.contains(id) ? 1 : 0,
        );
      }
      if (sources.length == 2) await screenshot(tester, 'pipes-crossing');
    }
    expect(find.byTooltip('Undo'), findsNothing);
  });

  testWidgets(
    'pipe glow interpolates on enable, disable, and interrupted transitions',
    (tester) async {
      phone(tester, const Size(390, 844));
      final store = MemoryStore()
        ..draft = PipelineDefinition(
          nodes: [
            PipelineNode(
              id: 'paper',
              cell: (x: 0, y: 1),
              kind: ModuleKind.paper,
            ),
            PipelineNode(id: 'cut', cell: (x: 1, y: 1), kind: ModuleKind.cut),
          ],
        );
      await tester.pumpWidget(app(PipelineCraftingView(store: store)));
      await tester.pumpAndSettle();
      double glow() =>
          (tester
                      .widget<CustomPaint>(
                        find.byWidgetPredicate(
                          (w) =>
                              w is CustomPaint &&
                              w.painter is PipelinePipePainter,
                        ),
                      )
                      .painter!
                  as PipelinePipePainter)
              .levels[pipeKey((x: 0, y: 1), (x: 1, y: 1))] ??
          0;
      final pad = find.byKey(const ValueKey('gap-1-2'));
      expect(glow(), 0);
      await tester.tap(pad);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(glow(), closeTo(.5, .05));
      final partial = glow();
      await tester.tap(pad);
      await tester.pump();
      expect(glow(), closeTo(partial, .01));
      await tester.pump(const Duration(milliseconds: 160));
      expect(glow(), lessThan(partial));
      await tester.pumpAndSettle();
      expect(glow(), 0);
      await tester.tap(pad);
      await tester.pumpAndSettle();
      expect(glow(), 1);
    },
  );

  testWidgets(
    'empty neighbor creates a naked pipe and placing a module resolves it',
    (tester) async {
      phone(tester, const Size(390, 844));
      final store = MemoryStore()
        ..draft = PipelineDefinition(
          nodes: [
            PipelineNode(
              id: 'paper',
              cell: (x: 0, y: 1),
              kind: ModuleKind.paper,
            ),
          ],
        );
      await tester.pumpWidget(app(PipelineCraftingView(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('gap-1-2')));
      await tester.pumpAndSettle();
      expect(store.draft!.links.single.pending, isTrue);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('pipeline-run')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('module-1-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cut'));
      await tester.pumpAndSettle();
      expect(store.draft!.links.single.pending, isFalse);
      expect(store.draft!.links.single.to, store.draft!.at((x: 1, y: 1))!.id);
      expect(painter(tester).papers.length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pinch anchors under fingers and never moves or cuts paper', (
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
    await tester.ensureVisible(surface);
    final origin = tester.getTopLeft(surface), size = tester.getSize(surface);
    final at = origin + painter(tester).project(const Offset(3, 2), size);
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    final selected = painter(tester).selected.toSet();
    final original = painter(tester).papers.single.position;
    final center = size.center(Offset.zero) + const Offset(0, 25);
    final first = await tester.startGesture(
      origin + center - const Offset(24, 0),
      pointer: 1,
    );
    final second = await tester.startGesture(
      origin + center + const Offset(24, 0),
      pointer: 2,
    );
    await tester.pump();
    await first.moveBy(const Offset(-32, 0));
    await second.moveBy(const Offset(32, 0));
    await tester.pump();
    final anchor = painter(tester).unproject(center, size),
        zoom = painter(tester).zoom;
    await first.moveBy(const Offset(-16, 0));
    await second.moveBy(const Offset(16, 0));
    await tester.pump();
    expect(painter(tester).zoom, greaterThan(zoom));
    expect(
      (painter(tester).unproject(center, size) - anchor).distance,
      lessThan(0.01),
    );
    await second.up();
    await first.moveBy(const Offset(10, 15));
    await first.up();
    await tester.pumpAndSettle();
    expect(painter(tester).papers.single.position, original);
    expect(painter(tester).selected, selected);
    expect(painter(tester).papers.length, 1);
    final focal = const Offset(130, 160);
    final before = painter(tester).unproject(focal, size);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: origin + focal,
        scrollDelta: const Offset(0, -80),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      (painter(tester).unproject(focal, size) - before).distance,
      lessThan(0.01),
    );
    expect(tester.takeException(), isNull);
  });
}
