import 'package:flatmates/pipeline/connections.dart';
import 'package:flatmates/pipeline/engine.dart';
import 'package:flatmates/pipeline/examples.dart';
import 'package:flatmates/pipeline/model.dart';
import 'package:flatmates/pipeline/routing_view.dart';
import 'package:flatmates/screens/pipeline_crafting_view.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'pipeline_widgets_test.dart' show app, MemoryStore;
import 'pipeline_mobile_test.dart'
    show phone, capture, screenshot, loadScreenshotFonts;
import 'pipeline_gestures_test.dart' show scene, screen, surface;

PipelineRoutingPainter routes(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is PipelineRoutingPainter,
              ),
            )
            .painter!
        as PipelineRoutingPainter;
Offset pip(WidgetTester tester, Port port) =>
    tester.getTopLeft(surface) +
    pipelinePipPosition(port, tester.getSize(surface));
Future<void> routeDrag(WidgetTester tester, Offset start, Offset end) async {
  final gesture = await tester.startGesture(start);
  await gesture.moveTo(end);
  await tester.pump(const Duration(milliseconds: 30));
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'piece routing is selective while matrix connections collect all unassigned pieces',
    () {
      final d = deskExample();
      d.node('cut')!.outputs.clear();
      final pieces = evaluatePipeline(d).nodes['cut']!.pieces;
      final selected = pieces.first.id;
      final next = routePipelinePieces(d, 'cut', {selected}, Port.s);
      expect(next.node('cut')!.outputs, {selected: Port.s});
      expect(d.node('cut')!.outputs, isEmpty);
      final matrix = connectPipeline(
        next,
        const PipelineLink('cut', Port.n, null, pending: true),
      );
      expect(matrix.node('cut')!.outputs[selected], Port.s);
      expect(
        matrix.node('cut')!.outputs.values.where((p) => p == Port.n).length,
        pieces.length - 1,
      );
      expect(
        () => routePipelinePieces(d, 'cut', {selected}, Port.w),
        throwsFormatException,
      );
    },
  );

  for (final size in [const Size(320, 568), const Size(390, 844)]) {
    testWidgets(
      'clear icon removes only its module and preserves incoming open pipes at $size',
      (tester) async {
        phone(tester, size);
        final store = MemoryStore()..draft = deskExample();
        await tester.pumpWidget(
          capture(app(PipelineCraftingView(store: store))),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Undo'), findsNothing);
        expect(find.byTooltip('Redo'), findsNothing);
        await screenshot(tester, 'clear-module-${size.width.toInt()}');
        await tester.tap(find.byKey(const ValueKey('clear-cut')));
        await tester.pumpAndSettle();
        expect(store.draft!.node('cut'), isNull);
        expect(store.draft!.node('paper'), isNotNull);
        expect(store.draft!.node('craft'), isNotNull);
        final incoming = store.draft!.links.singleWhere(
          (l) => l.from == 'paper',
        );
        expect(incoming.pending, isTrue);
        expect(store.draft!.node('paper')!.outputs, {'paper:paper': Port.e});
        expect(evaluatePipeline(store.draft!).valid, isFalse);
        expect(store.account.money, 1000);
        expect(store.account.inventory, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'module center opens the editor without activating clear at $size',
      (tester) async {
        phone(tester, size);
        final store = MemoryStore()..draft = deskExample();
        await tester.pumpWidget(app(PipelineCraftingView(store: store)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('module-1-1')));
        await tester.pumpAndSettle();
        expect(find.byType(PipelineNodeEditor), findsOneWidget);
        expect(store.draft!.node('cut'), isNotNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'piece linking reveals pips, routes by drop, and animates only edited lines',
    (tester) async {
      phone(tester, const Size(390, 844));
      await tester.pumpWidget(
        capture(
          app(PipelineNodeEditor(definition: deskExample(), nodeId: 'cut')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Routing'), findsNothing);
      expect(find.byKey(const ValueKey('pip-w')), findsOneWidget);
      expect(find.byKey(const ValueKey('pip-e')), findsOneWidget);
      expect(find.byKey(const ValueKey('pip-s')), findsNothing);
      await tester.tapAt(screen(tester, const Offset(3, 2)));
      await tester.pumpAndSettle();
      final selected = scene(tester).selected.single;
      final originalPositions = {
        for (final p in scene(tester).papers) p.id: p.position,
      };
      await tester.tap(find.byTooltip('Link pieces'));
      await tester.pump(const Duration(milliseconds: 350));
      for (final port in Port.values) {
        expect(find.byKey(ValueKey('pip-${port.name}')), findsOneWidget);
      }
      // The drop target includes 24px around a 10px visible pip.
      await routeDrag(
        tester,
        screen(tester, const Offset(3, 2)),
        pip(tester, Port.s) + const Offset(15, 0),
      );
      expect(scene(tester).assignments[selected], Port.s);
      expect(
        scene(tester).assignments.values.where((p) => p == Port.e).length,
        3,
      );
      expect({
        for (final p in scene(tester).papers) p.id: p.position,
      }, originalPositions);
      final phase = routes(tester).phase;
      await tester.pump(const Duration(milliseconds: 150));
      expect(routes(tester).phase, isNot(phase));
      expect(routes(tester).active, {selected});
      await screenshot(tester, 'piece-routing-active');
      // Inputs reject output drops without changing the previous assignment.
      await routeDrag(
        tester,
        screen(tester, const Offset(3, 2)),
        pip(tester, Port.w),
      );
      expect(scene(tester).assignments[selected], Port.s);
      // Starting from a pip also works.
      await routeDrag(
        tester,
        pip(tester, Port.e),
        screen(tester, const Offset(3, 2)),
      );
      expect(scene(tester).assignments[selected], Port.e);
      await tester.tap(find.byTooltip('Link pieces'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pip-n')), findsNothing);
      expect(
        find.byKey(const ValueKey('pip-s')),
        findsOneWidget,
      ); // connected open pipe
      expect(routes(tester).active, isEmpty);
      final stopped = routes(tester).phase;
      await tester.pump(const Duration(milliseconds: 250));
      expect(routes(tester).phase, stopped);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await screenshot(tester, 'piece-routing-idle');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelled drop and second finger leave routing unchanged; unlink keeps the pipe',
    (tester) async {
      phone(tester, const Size(390, 844));
      await tester.pumpWidget(
        app(PipelineNodeEditor(definition: deskExample(), nodeId: 'paper')),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(screen(tester, const Offset(3, 2)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Link pieces'));
      await tester.pump(const Duration(milliseconds: 350));
      final original = Map<String, Port>.of(scene(tester).assignments);
      await routeDrag(
        tester,
        screen(tester, const Offset(3, 2)),
        tester.getTopLeft(surface) + const Offset(95, 110),
      );
      expect(scene(tester).assignments, original);
      final first = await tester.startGesture(
        screen(tester, const Offset(3, 2)),
        pointer: 1,
      );
      await first.moveBy(const Offset(20, 0));
      await tester.pump();
      final second = await tester.startGesture(
        tester.getCenter(surface) + const Offset(45, 45),
        pointer: 2,
      );
      await first.moveTo(pip(tester, Port.s));
      await second.up();
      await first.up();
      await tester.pump();
      expect(scene(tester).assignments, original);
      expect(routes(tester).preview, isNull);
      await tester.tap(find.byTooltip('Unlink pieces'));
      await tester.pumpAndSettle();
      expect(scene(tester).assignments, isEmpty);
      expect(find.byKey(const ValueKey('pip-e')), findsOneWidget);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(scene(tester).assignments, original);
      expect(tester.takeException(), isNull);
    },
  );
}
