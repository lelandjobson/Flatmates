import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import 'package:flatmates/paper_crafting/preview.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('inset room overlay, GPU previews, punch, fold and saved icon', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    final s = world.paper!.personal, g = PaperCraftEngine(world.paper!, s);
    g.addSheet('white', const Offset(20, 20));
    g.addPattern('smallPanel', const Offset(30, 30));
    final pattern = s.nodes.last.id;
    g.addAssembly('chair', const Offset(150, 20));
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('capture'),
        child: MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: RoomBuilderView(controller: world, animateFriends: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Crafting'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('room-crafting-overlay')), findsOneWidget);
    final roomCamera = tester
        .widget<SceneView>(find.byType(SceneView).first)
        .scene
        .camera!;
    final roomTarget = roomCamera.target.clone();
    final renderers = tester
        .widgetList<SceneView>(find.byType(SceneView))
        .map((v) => v.renderer!)
        .toList();
    for (
      var i = 0;
      i < 60 && renderers.any((r) => r.active != SceneBackend.gpu);
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }
    for (final r in renderers) {
      expect(r.failure, isNull);
      expect(r.active, SceneBackend.gpu);
    }
    expect(find.byType(CraftPreview), findsOneWidget);
    await capture(tester, 'paper-native-before');
    final node = find.byKey(ValueKey('craft-node-$pattern'));
    await tester.tap(node);
    await tester.pump();
    await tester.tap(find.byTooltip('Punch'));
    await tester.pumpAndSettle();
    expect(world.paper!.personal.node(pattern)!.type, CraftNodeKind.cutout);
    await tester.tap(find.byTooltip('Fold'));
    await tester.pump();
    for (
      var i = 0;
      i < 60 &&
          tester
              .widgetList<SceneView>(find.byType(SceneView))
              .any((v) => v.renderer!.active != SceneBackend.gpu);
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byType(PatternFoldPreview), findsOneWidget);
    await capture(tester, 'paper-native-fold');
    await tester.pumpAndSettle();
    expect(world.paper!.personal.node(pattern)!.type, CraftNodeKind.item);
    await capture(tester, 'paper-native-after');
    final restored = RoomBuilderController.fromJson(world.toJson());
    expect(restored.paper!.personal.node(pattern)!.type, CraftNodeKind.item);
    restored.dispose();
    await tester.tap(find.byTooltip('Close crafting'));
    await tester.pumpAndSettle();
    expect(find.byType(PaperCraftWorkspace), findsNothing);
    expect((roomCamera.target - roomTarget).length, lessThan(1e-6));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    world.dispose();
  });
}

Future<void> capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('capture')),
  );
  final image = await boundary.toImage(pixelRatio: 1);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('/tmp/$name.png').writeAsBytes(png!.buffer.asUint8List());
  image.dispose();
}
