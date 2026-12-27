import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/blueprint_catalog.dart';
import '../room_builder/view_test.dart' show screenshot;
import 'visual_test_helpers.dart';

void main() {
  setUpAll(loadCraftScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('paper workspace and room controls fit at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = RoomBuilderController(paperGame: true);
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.floor, Offset.zero));
      final e = w.paper!, s = e.personal, g = PaperCraftEngine(e, s);
      g.addSheet('white', const Offset(20, 20));
      g.addPattern('smallPanel', const Offset(30, 30));
      g.addAssembly('chair', const Offset(150, 20));
      for (final color in paperColors.keys) {
        s.paper[color] = 10;
      }
      final room = w.roomGraph.rooms.keys.single;
      e.rents[room] = 1;
      e.revenue['1/$room'] = 5;
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('capture'),
          child: MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: RoomBuilderView(controller: w, animateFriends: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('Inventory'));
      await tester.tap(find.byTooltip('Inventory'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('Statistics'));
      await tester.tap(find.byTooltip('Statistics'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await screenshot(tester, 'paper-statistics-${size.width.toInt()}');
      await tester.tap(find.byKey(const Key('room-side-tab-store')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-category-blueprints')));
      await tester.pumpAndSettle();
      expect(find.text('Twin bed'), findsOneWidget);
      await screenshot(tester, 'paper-shop-${size.width.toInt()}');
      await tester.tap(find.byKey(const Key('shop-close')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('craft-area-tab-personal')),
      );
      await tester.tap(find.byKey(const ValueKey('craft-area-tab-personal')));
      await tester.pumpAndSettle();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.byType(PaperCraftWorkspace), findsOneWidget);
      expect(tester.takeException(), isNull);
      final workspace = find.byType(PaperCraftWorkspace);
      for (final label in [
        'Select',
        'Blueprints',
        'Inventory',
        'Canvas tools',
      ]) {
        expect(
          find
              .descendant(of: workspace, matching: find.byTooltip(label))
              .hitTestable(),
          findsOneWidget,
        );
      }
      await screenshot(tester, 'paper-workspace-${size.width.toInt()}');
      await tester.ensureVisible(find.byTooltip('Blueprints'));
      await tester.tap(find.byTooltip('Blueprints'));
      await tester.pumpAndSettle();
      expect(find.byType(BlueprintCatalog), findsOneWidget);
      await tester.enterText(find.byKey(const Key('blueprint-search')), 'leg');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('blueprint-leg')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('part-name-@preview')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('part-name-@preview'))).data,
        'LEG',
      );
      expect(
        w.paper!.personal.nodes.where((n) => n.definition == 'leg'),
        isEmpty,
      );
      final state = tester.state(find.byType(PaperCraftWorkspace)) as dynamic;
      final canvas = find.byKey(state.canvasKey as GlobalKey);
      // Place on the canvas, clear of the aligned left-side workspace tabs.
      await tester.tapAt(tester.getTopLeft(canvas) + const Offset(74, 165));
      await tester.pumpAndSettle();
      expect(
        w.paper!.personal.nodes.where((n) => n.definition == 'leg'),
        isNotEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
