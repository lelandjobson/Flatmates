import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/protoplane/paper_effects.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_fixture.dart';
import 'housing_test.dart' show draw;
import 'surface_view_test.dart' show planView;

void main() {
  for (final size in [
    const Size(1000, 800),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('Paper tool animates indoor cloth at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final c = surfaceRoomWorld();
      addTearDown(c.dispose);
      final room = c.objects.values.single;
      final floorId = 'surface-${room.id}-floor-in-0';
      draw(c, floorId, rectangle(.5, .5, origin: const Offset(.25, .25)));
      c.leave();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: const ValueKey('capture'),
            child: ProtoplaneConceptView(controller: c, animateFog: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await planView(tester);
      expect(find.text('floor paper'), findsOneWidget);
      expect(
        tester.getCenter(find.byKey(const ValueKey('hover-material-name'))).dx,
        closeTo(size.width / 2, 1),
      );
      final scene = tester
              .widget<SceneView>(find.byType(SceneView).first)
              .scene,
          camera = scene.camera!;
      final floor = c.planes['surface-${room.id}-floor-in-0']!;
      Offset screen(Offset p) =>
          camera.projectToScreen(floor.point(p, .009), size)!;
      final center = screen(const Offset(.5, .5));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('construction-paper')));
      await tester.pumpAndSettle();
      expect(
        scene.meshes.any((m) => m.id.startsWith('sticker-preview-')),
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('paper-material-cloth')));
      expect(c.constructionPaper, ConstructionPaper.cloth);
      final effects = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((widget) => widget.painter)
          .whereType<PaperEffectsPainter>()
          .single
          .effects;
      expect(effects.activeCount, 1);
      expect(effects.hiddenIds, {c.objects.values.last.id});
      expect(
        scene.meshes
            .where((m) => m.id == c.objects.values.last.id)
            .single
            .visible,
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(effects.hiddenIds, isEmpty);
      expect(c.objects.values.last.kind, CraftKind.paperSheet, reason: c.error);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
