import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flatmates/protoplane/storage.dart';
import 'surface_fixture.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/dev_settings.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';

Future<void> planView(WidgetTester tester, {bool orthographic = true}) async {
  await tester.tap(find.text('devtools'));
  await tester.pumpAndSettle();
  final panel = tester.widget<ProtoplaneDevToolsPanel>(
    find.byType(ProtoplaneDevToolsPanel),
  );
  panel.settings.viewTilt = 1;
  panel.settings.orthographicView = orthographic;
  panel.changed();
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Close'));
  await tester.pumpAndSettle();
  // These selection fixtures use an axis-aligned plan layout.
  final scene = tester.widget<SceneView>(find.byType(SceneView).first).scene;
  scene.camera!.setUp(Vector3(0, 0, -1));
  scene.markNeedsPaint();
  await tester.pump();
}

class _WorldStorage extends ProtoplaneStorage {
  _WorldStorage([this.world]);
  final Map<String, dynamic>? world;
  @override
  Future<Map<String, dynamic>?> load(WorldValidator validate) async {
    if (world != null) validate(world!);
    return world;
  }

  @override
  Future<void> save(Map<String, dynamic> json) async {}
}

void main() {
  testWidgets('saved room worlds bypass the locked opening', (tester) async {
    final saved = surfaceRoomWorld(), model = ProtoplaneController();
    addTearDown(saved.dispose);
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ProtoplaneConceptView(
          controller: model,
          storage: _WorldStorage(saved.toJson()),
          animateFog: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(model.openingComplete, isTrue);
    expect(model.objects, hasLength(1));
    expect(model.activePlaneId, isNull);
    expect(model.constructionTool, isNull);
    expect(find.byKey(const ValueKey('rotate-clockwise')), findsOneWidget);
    expect(find.byKey(const ValueKey('housing-hud')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [
    const Size(900, 700),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('four pip opening, incomplete stroke and room at $size', (
      tester,
    ) async {
      final c = ProtoplaneController();
      addTearDown(c.dispose);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ProtoplaneConceptView(
            controller: c,
            storage: _WorldStorage(),
            animateFog: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(c.constructionTool, ConstructionTool.volume);
      expect(find.byKey(const ValueKey('construction-toolbar')), findsNothing);
      expect(find.byKey(const ValueKey('rotate-clockwise')), findsNothing);
      expect(find.text('devtools'), findsNothing);
      expect(find.byKey(const ValueKey('housing-hud')), findsNothing);
      final scene = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene;
      final camera = scene.camera!;
      expect(
        (camera.position - camera.target).normalized().y,
        closeTo(1, .00001),
      );
      final lockedPosition = camera.position.clone(),
          lockedTarget = camera.target.clone();
      final pinch = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await pinch.panZoomStart(size.center(Offset.zero));
      await pinch.panZoomUpdate(
        size.center(Offset.zero),
        scale: .1,
        pan: const Offset(100, 100),
      );
      await pinch.panZoomEnd();
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: size.center(Offset.zero),
          scrollDelta: const Offset(0, 1000),
        ),
      );
      final first = await tester.startGesture(
        size.center(Offset.zero) - const Offset(40, 0),
        pointer: 10,
      );
      final second = await tester.startGesture(
        size.center(Offset.zero) + const Offset(40, 0),
        pointer: 11,
      );
      await first.moveBy(const Offset(30, 40));
      await second.moveBy(const Offset(-30, 40));
      await first.up();
      await second.up();
      await tester.tapAt(const Offset(15, 15));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(15, 15));
      await tester.pumpAndSettle();
      expect((camera.position - lockedPosition).length, lessThan(.00001));
      expect((camera.target - lockedTarget).length, lessThan(.00001));
      expect(c.activePlaneId, c.startingTile);
      expect(c.constructionTool, ConstructionTool.volume);
      expect(c.surfaceGrid(c.startingTile).nodes, hasLength(4));
      final surface = c.drawingSurfaceFor(c.startingTile)!;
      Offset at(Offset p) =>
          camera.projectToScreen(surface.frame.point(p, .009), size)!;
      final path = [
        Offset.zero,
        const Offset(1, 0),
        const Offset(1, 1),
        const Offset(0, 1),
        Offset.zero,
      ];
      var drag = await tester.startGesture(at(path.first));
      await drag.moveTo(at(path[1]));
      await drag.up();
      await tester.pumpAndSettle();
      expect(c.objects, isEmpty);
      drag = await tester.startGesture(at(path.first));
      for (final p in path.skip(1)) {
        await drag.moveTo(at(p));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(c.objects, hasLength(1), reason: c.error);
      expect(c.openingComplete, isTrue);
      expect(find.byKey(const ValueKey('housing-hud')), findsOneWidget);
      expect(find.byKey(const ValueKey('construction-toolbar')), findsNothing);
      expect(find.byKey(const ValueKey('rotate-clockwise')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
