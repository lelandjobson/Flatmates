import 'dart:convert';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_fixture.dart';
import 'housing_test.dart' show draw, construct;
import 'package:flatmates/protoplane/models.dart';
import 'surface_view_test.dart' show planView;

void main() {
  for (final tool in <ConstructionTool?>[null, ...ConstructionTool.values]) {
    for (final trackpad in [false, true]) {
      testWidgets(
        'double tap focuses; ${trackpad ? 'trackpad' : 'touch'} exits only beyond entry zoom (tool: $tool)',
        (tester) async {
          final model = surfaceRoomWorld();
          addTearDown(model.dispose);
          final floorId =
              'surface-${model.objects.values.single.id}-floor-in-0';
          draw(
            model,
            floorId,
            rectangle(.5, .5, origin: const Offset(.25, .25)),
          );
          if (tool == ConstructionTool.fold) {
            construct(
              model,
              ConstructionTool.paper,
              floorId,
              const Offset(.5, .5),
              ConstructionPaper.cloth,
            );
          }
          model.leave();
          await tester.pumpWidget(
            MaterialApp(
              home: ProtoplaneConceptView(controller: model, animateFog: false),
            ),
          );
          await tester.pumpAndSettle();
          await planView(tester);
          final camera = tester
              .widget<SceneView>(find.byType(SceneView).first)
              .scene
              .camera!;
          expect(find.byKey(const ValueKey('paper-fog')), findsOneWidget);
          final before = camera.position.clone();
          final beforeTarget = camera.target.clone();
          final floor = model.planes[floorId]!;
          final point = camera.projectToScreen(
            floor.point(floor.region.bounds.center),
            const Size(800, 600),
          )!;
          expect(
            find.byKey(const ValueKey('construction-toolbar')),
            findsNothing,
          );
          model.constructionTool = tool;
          expect(model.constructionTool, tool);
          final saved = jsonEncode(model.toJson());
          await tester.tapAt(point);
          await tester.pump(const Duration(milliseconds: 80));
          expect(jsonEncode(model.toJson()), saved);
          await tester.tapAt(point);
          await tester.pumpAndSettle();
          expect((camera.position - before).length, greaterThan(.01));
          expect(model.constructionTool, tool ?? ConstructionTool.pencil);
          expect(jsonEncode(model.toJson()), saved);
          expect(
            find.byKey(const ValueKey('construction-toolbar')),
            findsOneWidget,
          );
          if (tool == null) {
            final scene = tester
                .widget<SceneView>(find.byType(SceneView).first)
                .scene;
            final floorMeshes = scene.meshes.where(
              (mesh) =>
                  mesh.id.startsWith('${model.objects.values.first.id}-floor-'),
            );
            expect(floorMeshes, isNotEmpty);
            for (final mesh in floorMeshes) {
              expect(mesh.material.opacity, closeTo(.95, .001));
            }
          }
          expect(find.byKey(const ValueKey('paper-fog')), findsNothing);
          final entryDistance = (camera.position - camera.target).length;
          const center = Offset(400, 300);
          if (trackpad) {
            final gesture = await tester.createGesture(
              kind: PointerDeviceKind.trackpad,
            );
            await gesture.panZoomStart(center);
            await gesture.panZoomUpdate(center, scale: 2);
            await tester.pump();
            expect(
              (camera.position - camera.target).length,
              closeTo(entryDistance / 2, .001),
            );
            await gesture.panZoomUpdate(center, scale: 1.2);
            await tester.pumpAndSettle();
            expect(
              (camera.position - camera.target).length,
              closeTo(entryDistance / 1.2, .001),
            );
            await gesture.panZoomUpdate(center, scale: .9);
            await gesture.panZoomEnd();
          } else {
            final a = await tester.startGesture(
              center - const Offset(80, 0),
              pointer: 1,
            );
            final b = await tester.startGesture(
              center + const Offset(80, 0),
              pointer: 2,
            );
            await a.moveTo(center - const Offset(160, 0));
            await b.moveTo(center + const Offset(160, 0));
            await tester.pump();
            expect(
              (camera.position - camera.target).length,
              closeTo(entryDistance / 2, .001),
            );
            await a.moveTo(center - const Offset(96, 0));
            await b.moveTo(center + const Offset(96, 0));
            await tester.pumpAndSettle();
            expect(
              (camera.position - camera.target).length,
              closeTo(entryDistance / 1.2, .001),
            );
            await a.moveTo(center - const Offset(60, 0));
            await b.moveTo(center + const Offset(60, 0));
            await a.up();
            await b.up();
          }
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('construction-toolbar')),
            findsNothing,
          );
          expect(find.byKey(const ValueKey('paper-fog')), findsOneWidget);
          expect((camera.position - before).length, lessThan(.001));
          expect((camera.target - beforeTarget).length, lessThan(.001));
          expect(model.constructionTool, isNull);
          expect(model.activePlaneId, isNull);
          expect(jsonEncode(model.toJson()), saved);
          final panStart = camera.target.clone();
          final pan = await tester.startGesture(const Offset(400, 300));
          await pan.moveBy(const Offset(60, 30));
          await tester.pump();
          await pan.up();
          await tester.pumpAndSettle();
          expect((camera.target - panStart).length, greaterThan(.01));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
