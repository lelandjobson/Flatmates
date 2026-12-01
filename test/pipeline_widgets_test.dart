import 'dart:io';

import 'package:flatmates/pipeline/engine.dart';
import 'package:flatmates/pipeline/examples.dart';
import 'package:flatmates/pipeline/model.dart';
import 'package:flatmates/pipeline/painter.dart';
import 'package:flatmates/pipeline/routing_view.dart';
import 'package:flatmates/pipeline/store.dart';
import 'package:flatmates/screens/pipeline_crafting_view.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryStore extends PipelineStore {
  MemoryStore() : super(Directory.systemTemp);
  PipelineAccount account = PipelineAccount();
  PipelineDefinition? draft;
  final Map<String, PipelineDefinition> setups = {};
  bool failAccountSave = false;
  @override
  Future<PipelineAccount> loadAccount() async => account.clone();
  @override
  Future<void> saveAccount(PipelineAccount value) async {
    if (failAccountSave) {
      throw const FileSystemException('Simulated write failure');
    }
    account = value.clone();
  }

  @override
  Future<PipelineDefinition?> loadDraft() async => draft?.clone();
  @override
  Future<void> saveDraft(PipelineDefinition value) async {
    draft = value.clone();
  }

  @override
  Future<void> save(PipelineDefinition value) async {
    setups[value.name] = value.clone();
  }

  @override
  Future<List<({String name, String path})>> list() async => [
    for (final name in setups.keys) (name: name, path: name),
  ];
  @override
  Future<PipelineDefinition> load(String path) async => setups[path]!.clone();
}

Widget app(Widget child) => MaterialApp(theme: ThemeData.dark(), home: child);

Future<void> editorMenu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('More tools'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(item).last);
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('cutting and port assignment work through the workspace', (
    tester,
  ) async {
    final d = deskExample();
    d.node('cut')!.commands.clear();
    d.node('cut')!.outputs.clear();
    d.node('craft')!.assembly.clear();
    await tester.pumpWidget(
      app(PipelineNodeEditor(definition: d, nodeId: 'cut')),
    );
    await tester.pumpAndSettle();
    final surface = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PipelinePaperPainter,
    );
    PipelinePaperPainter painter() =>
        tester.widget<CustomPaint>(surface).painter! as PipelinePaperPainter;
    Future<void> tapWorld(Offset point) async {
      await tester.ensureVisible(surface);
      await tester.tapAt(
        tester.getTopLeft(surface) +
            painter().project(point, tester.getSize(surface)),
      );
      await tester.pumpAndSettle();
    }

    await tapWorld(const Offset(3, 2));
    expect(painter().selected.length, 1);
    await tester.ensureVisible(find.byTooltip('Scissors'));
    await tester.tap(find.byTooltip('Scissors'));
    await tester.pumpAndSettle();
    final origin = tester.getTopLeft(surface), size = tester.getSize(surface);
    final cut = await tester.startGesture(
      origin + painter().project(const Offset(0, 1), size),
    );
    await cut.moveTo(origin + painter().project(const Offset(6, 1), size));
    await cut.up();
    await tester.pumpAndSettle();
    expect(painter().papers.length, 2);
    await tapWorld(const Offset(3, 0.5));
    await tester.tap(find.byTooltip('Link pieces'));
    await tester.pump(const Duration(milliseconds: 350));
    final route = await tester.startGesture(
      origin + painter().project(const Offset(3, .5), size),
    );
    await route.moveTo(origin + pipelinePipPosition(Port.e, size));
    await route.up();
    await tester.pump(const Duration(milliseconds: 350));
    expect(painter().assignments.length, 1);
    expect(painter().assignments.values.single, Port.e);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(painter().assignments, isEmpty);
    await editorMenu(tester, 'Redo');
    expect(painter().assignments.length, 1);
  });
  testWidgets('phone matrix runs exactly one batch and persists rewards', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = MemoryStore();
    await tester.pumpWidget(app(PipelineCraftingView(store: store)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('pipeline-run')));
    await tester.tap(find.byKey(const Key('pipeline-run')));
    await tester.pumpAndSettle();
    expect(store.account.money, 982);
    expect(store.account.inventory.values.single.quantity, 1);
    expect(find.text('982'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'canceling a moving batch changes neither balance nor inventory',
    (tester) async {
      final store = MemoryStore();
      await tester.pumpWidget(app(PipelineCraftingView(store: store)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('pipeline-run')));
      await tester.tap(find.byKey(const Key('pipeline-run')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Cancel batch'));
      await tester.pumpAndSettle();
      expect(store.account.money, 1000);
      expect(store.account.inventory, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'failed durable settlement leaves the visible account unchanged',
    (tester) async {
      final store = MemoryStore()..failAccountSave = true;
      await tester.pumpWidget(app(PipelineCraftingView(store: store)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('pipeline-run')));
      await tester.tap(find.byKey(const Key('pipeline-run')));
      await tester.pumpAndSettle();
      expect(store.account.money, 1000);
      expect(store.account.inventory, isEmpty);
      expect(find.text('1000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('source editor dimensions, restricted tools and undo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      app(PipelineNodeEditor(definition: deskExample(), nodeId: 'paper')),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Scissors'), findsNothing);
    expect(find.byTooltip('Fold'), findsNothing);
    await tester.tap(find.byTooltip('Paper settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<int>).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('7').last);
    await tester.tap(find.text('7').last);
    await tester.pumpAndSettle();
    expect(find.text('28'), findsOneWidget);
    await tester.tap(find.byTooltip('Close settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Paper settings'));
    await tester.pumpAndSettle();
    expect(find.text('24'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('craft port selection and assembly toggle use actual pieces', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(PipelineNodeEditor(definition: deskExample(), nodeId: 'craft')),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Blueprint'), findsOneWidget);
    expect(find.byTooltip('Scissors'), findsNothing);
    await tester.tap(find.byTooltip('Assemble'));
    await tester.pumpAndSettle();
    await editorMenu(tester, 'Paper pieces');
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('Recycling'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
