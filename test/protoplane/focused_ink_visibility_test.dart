import 'dart:ui' as ui;
import 'package:flatmates/protoplane/controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/protoplane/drawing_graph.dart';
import 'package:flatmates/protoplane/pencil.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_fixture.dart';
import 'surface_view_test.dart' show planView;
import 'housing_test.dart' show draw;

void main() {
  testWidgets('focused ink is clipped to visible supporting paper', (
    tester,
  ) async {
    final model = surfaceRoomWorld();
    addTearDown(model.dispose);
    final room = model.objects.values.single;
    final floorId = 'surface-${room.id}-floor-in-0';
    final wallId = 'surface-${room.id}-wall-0-0-in-0';
    draw(model, floorId, rectangle(.5, .5, origin: const Offset(.25, .25)));
    final wall = model.drawingSurfaceFor(wallId)!;
    final wallCenter = wall.frame.region.bounds.center;
    final wallGraph = DrawingGraph(
      wall.id,
      DrawingImplement.pencil,
      wall.frame,
      [
        PencilSegment(
          wallCenter - const Offset(.1, 0),
          wallCenter + const Offset(.1, 0),
        ),
      ],
    );
    model.drawingGraphs[wallGraph.key] = wallGraph;
    model.leave();
    await tester.pumpWidget(
      MaterialApp(
        home: ProtoplaneConceptView(controller: model, animateFog: false),
      ),
    );
    await tester.pumpAndSettle();
    await planView(tester);
    final scene = tester.widget<SceneView>(find.byType(SceneView).first).scene;
    final floor = model.planes[floorId]!;
    final point = scene.camera!.projectToScreen(
      floor.point(floor.region.bounds.center),
      const Size(800, 600),
    )!;
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(point);
    await tester.pumpAndSettle();
    final painter = tester
        .widget<CustomPaint>(
          find.byKey(const ValueKey('drawing-graph-overlay')),
        )
        .painter!;
    Future<int> inkPixels() async {
      final result = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        painter.paint(Canvas(recorder), const Size(800, 600));
        final picture = recorder.endRecording();
        final image = await picture.toImage(800, 600);
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var count = 0;
        for (var i = 3; i < data.lengthInBytes; i += 4) {
          if (data.getUint8(i) != 0) count++;
        }
        image.dispose();
        picture.dispose();
        return count;
      });
      return result!;
    }

    expect(await inkPixels(), greaterThan(0));
    final floorGraph = model.drawingGraphs.values.firstWhere(
      (g) => g.surfaceId == floorId,
    );
    model.drawingGraphs.remove(floorGraph.key);
    expect(
      model.drawingGraphs.values.any(
        (g) => g.surfaceId == wallId && g.edges.isNotEmpty,
      ),
      isTrue,
    );
    expect(
      await inkPixels(),
      0,
      reason: 'The hidden wall must not leave floating ink',
    );
    model.drawingGraphs[floorGraph.key] = floorGraph;
    for (final mesh in scene.meshes) {
      if (mesh.id == floorId || mesh.id.startsWith('${room.id}-floor-')) {
        mesh.visible = false;
      }
    }
    expect(
      await inkPixels(),
      0,
      reason: 'Ink disappears with its supporting mesh',
    );
    await tester.pumpWidget(const SizedBox());
  });
}
