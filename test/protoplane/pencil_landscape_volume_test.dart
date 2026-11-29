import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';

void main() {
  for (final affordable in [true, false]) {
    testWidgets(
      'landscape pencil closes a volume with material validation ($affordable)',
      (tester) async {
        final model = ProtoplaneController()..openingComplete = true;
        addTearDown(model.dispose);
        if (!affordable) model.balances[PaperMaterial.paperWhite] = 0;
        final balance = model.balances[PaperMaterial.paperWhite]!;
        await tester.pumpWidget(
          MaterialApp(
            home: ProtoplaneConceptView(controller: model, animateFog: false),
          ),
        );
        await tester.pumpAndSettle();
        final camera = tester
            .widget<SceneView>(find.byType(SceneView).first)
            .scene
            .camera!;
        final plane = model.planes[model.startingTile]!;
        Offset screen(Offset p) =>
            camera.projectToScreen(plane.point(p, .009), const Size(800, 600))!;
        final center = screen(const Offset(.5, .5));
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(model.constructionTool, ConstructionTool.pencil);
        Future<int> inkAtLineMidpoint() async {
          final painter = tester
              .widget<CustomPaint>(
                find.byKey(const ValueKey('drawing-graph-overlay')),
              )
              .painter!;
          final midpoint = camera.projectToScreen(
            plane.point(const Offset(.5, 0)),
            const Size(800, 600),
          )!;
          return (await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            painter.paint(Canvas(recorder), const Size(800, 600));
            final picture = recorder.endRecording();
            final image = await picture.toImage(800, 600);
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            var alpha = 0;
            for (var dy = -4; dy <= 4; dy++) {
              for (var dx = -4; dx <= 4; dx++) {
                final x = midpoint.dx.round() + dx,
                    y = midpoint.dy.round() + dy;
                if (x >= 0 && x < 800 && y >= 0 && y < 600) {
                  alpha += bytes.getUint8((y * 800 + x) * 4 + 3);
                }
              }
            }
            image.dispose();
            picture.dispose();
            return alpha;
          }))!;
        }

        expect(
          tester
              .widget<SceneView>(find.byType(SceneView).first)
              .scene
              .meshes
              .where((m) => m.id.startsWith('ground-')),
          isEmpty,
        );
        Future<void> stroke(List<Offset> points) async {
          final gesture = await tester.startGesture(screen(points.first));
          for (final point in points.skip(1)) {
            await gesture.moveTo(screen(point));
            await tester.pump();
            if (points.first == Offset.zero && point == const Offset(1, 0)) {
              expect(
                await inkAtLineMidpoint(),
                greaterThan(0),
                reason:
                    'Live landscape pencil ink must be visible between pips',
              );
            }
          }
          await gesture.up();
          await tester.pumpAndSettle();
        }

        await stroke([Offset.zero, const Offset(1, 0), const Offset(1, 1)]);
        expect(model.objects, isEmpty);
        expect(
          await inkAtLineMidpoint(),
          greaterThan(0),
          reason: 'Released open landscape strokes must remain visible',
        );
        expect(model.balances[PaperMaterial.paperWhite], balance);
        await stroke([const Offset(1, 1), const Offset(0, 1), Offset.zero]);
        expect(
          find.byKey(const ValueKey('closed-loop-paper-choice')),
          findsNothing,
        );
        if (affordable) {
          expect(model.objects.values.single.kind, CraftKind.room);
          expect(model.objects.values.single.region.area, closeTo(1, .00001));
          expect(model.balances[PaperMaterial.paperWhite], balance - 16);
          expect(
            find.byKey(const ValueKey('rotate-clockwise')),
            findsOneWidget,
          );
        } else {
          expect(model.objects, isEmpty);
          expect(model.error, 'Buy more building paper');
          expect(model.balances[PaperMaterial.paperWhite], 0);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
