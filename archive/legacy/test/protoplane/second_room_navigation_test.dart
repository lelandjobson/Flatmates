import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/stroke_preview.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_construction_test.dart' show loop;
import 'package:flatmates/ui/game/view_crosshair.dart';

void main() {
  for (final mode in DrawingMode.values) {
    testWidgets(
      'creating an adjacent room restores navigation with ${mode.label}',
      (tester) async {
        const size = Size(900, 700);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final c = ProtoplaneController();
        addTearDown(c.dispose);
        expect(c.applyVolumeStroke(c.startingTile, loop(0, 0)), isTrue);
        final first = c.objects.values.single;
        await tester.pumpWidget(
          MaterialApp(
            home: ProtoplaneConceptView(controller: c, animateFog: false),
          ),
        );
        await tester.pumpAndSettle();
        final camera = tester
            .widget<SceneView>(find.byType(SceneView).first)
            .scene
            .camera!;
        Future<void> swipe(Offset pan, {double scale = 1}) async {
          final g = await tester.createGesture(
            kind: PointerDeviceKind.trackpad,
          );
          await g.panZoomStart(size.center(Offset.zero));
          await g.panZoomUpdate(
            size.center(Offset.zero),
            pan: pan,
            scale: scale,
          );
          await g.panZoomEnd();
          await tester.pumpAndSettle();
        }

        await swipe(Offset.zero, scale: .65);
        await swipe(Offset.zero, scale: .65);
        final plane = c.drawingSurfaceFor(c.startingTile)!.frame;
        Offset screen(Offset p) =>
            camera.projectToScreen(plane.point(p, .009), size)!;
        await tester.dragFrom(
          size.center(Offset.zero),
          size.center(Offset.zero) - screen(const Offset(1.5, .5)),
        );
        await tester.pumpAndSettle();
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: screen(const Offset(1.5, .5)));
        await mouse.moveTo(screen(const Offset(1.5, .5)));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('construction-volume')),
          findsOneWidget,
        );
        await mouse.down(
          tester.getCenter(find.byKey(const ValueKey('construction-volume'))),
        );
        await mouse.up();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('drawing-mode')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(mode.label).last);
        await tester.pumpAndSettle();
        final points = [
          const Offset(2, 0),
          const Offset(2, 1),
          const Offset(1, 1),
          const Offset(1, 0),
          const Offset(2, 0),
        ].map(screen).toList();
        await mouse.down(points.first);
        for (final p in points.skip(1)) {
          await mouse.moveTo(p);
          await tester.pump();
        }
        await mouse.up();
        await tester.pumpAndSettle();
        expect(c.objects.length, 2, reason: c.error);
        expect(c.constructionTool, isNull);
        expect(find.byType(ViewCrosshair), findsOneWidget);
        final beforePan = camera.target.clone();
        await tester.dragFrom(size.center(Offset.zero), const Offset(40, 30));
        await tester.pumpAndSettle();
        expect((camera.target - beforePan).length, greaterThan(.01));
        final center = c.objectPlane(first).point(first.region.bounds.center);
        await tester.dragFrom(
          size.center(Offset.zero),
          size.center(Offset.zero) - camera.projectToScreen(center, size)!,
        );
        await tester.pumpAndSettle();
        expect((camera.target - center).length, lessThan(.001));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
