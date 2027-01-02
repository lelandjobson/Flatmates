import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/protoplane/drawing_visibility.dart';
import 'package:flatmates/protoplane/dev_settings.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/protoplane/stroke_preview.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_construction_test.dart' show loop;

void main() {
  test(
    'grid stick preview stays on permitted edges and preserves the path',
    () {
      final grid = CraftGrid(
        id: 'grid',
        name: 'grid',
        recipes: [],
        nodes: [
          Offset.zero,
          const Offset(1, 0),
          const Offset(2, 0),
          const Offset(1, 1),
        ],
        edges: [const GridEdge(0, 1), const GridEdge(1, 2)],
      );
      final path = [0];
      final preview = gridStickPreview(
        grid: grid,
        path: path,
        pointer: const Offset(1.8, .7),
        project: (p) => p,
      );
      expect(preview, [Offset.zero, const Offset(1, 0)]);
      expect(path, [0]);
      expect(
        gridStickPreview(
          grid: grid,
          path: [0, 1],
          pointer: const Offset(.4, .1),
          project: (p) => p,
          allowBacktracking: true,
        ).last,
        const Offset(.4, 0),
      );
      expect(ProtoplaneSettings().drawingMode, DrawingMode.gridStick);
      final settings = ProtoplaneSettings()
        ..drawingMode = DrawingMode.stickyPolyline;
      expect(
        (ProtoplaneSettings()..load(settings.toJson())).drawingMode,
        DrawingMode.stickyPolyline,
      );
      expect(
        (ProtoplaneSettings()..load(settings.toJson()..remove('drawingMode')))
            .drawingMode,
        DrawingMode.gridStick,
      );
    },
  );

  testWidgets('drawing fades covers completely and restores them on release', (
    tester,
  ) async {
    final c = ProtoplaneController();
    addTearDown(c.dispose);
    expect(c.applyVolumeStroke(c.startingTile, loop(0, 0)), isTrue);
    final room = c.objects.values.single;
    await tester.pumpWidget(
      MaterialApp(
        home: ProtoplaneConceptView(controller: c, animateFog: false),
      ),
    );
    await tester.pumpAndSettle();
    final floor = c.planes['surface-${room.id}-floor-in-0']!;
    c.constructionTool = ConstructionTool.pencil;
    c.enter(floor.id);
    await tester.pumpAndSettle();
    final scene = tester.widget<SceneView>(find.byType(SceneView).first).scene;
    final camera = scene.camera!;
    const size = Size(800, 600);
    final covers = drawingBlockers(scene, camera, size, floor);
    final visibleCovers = scene.meshes
        .where((m) => covers.contains(m.id) && m.material.opacity > 0)
        .map((m) => m.id)
        .toSet();
    expect(visibleCovers, isNotEmpty);
    final gesture = await tester.startGesture(
      camera.projectToScreen(floor.point(const Offset(.5, .5), .009), size)!,
    );
    await tester.pumpAndSettle();
    for (final mesh in scene.meshes.where(
      (m) => visibleCovers.contains(m.id),
    )) {
      expect(mesh.material.opacity, 0, reason: mesh.id);
    }
    expect(
      scene.meshes
          .where((m) => m.id.startsWith('${room.id}-floor-'))
          .first
          .material
          .opacity,
      greaterThan(0),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      scene.meshes
          .where((m) => visibleCovers.contains(m.id))
          .every((m) => m.material.opacity > 0),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final mode in DrawingMode.values) {
    testWidgets('${mode.label} handles skipped and adjacent pencil points', (
      tester,
    ) async {
      final c = ProtoplaneController();
      addTearDown(c.dispose);
      expect(c.applyVolumeStroke(c.startingTile, loop(0, 0)), isTrue);
      await tester.pumpWidget(
        MaterialApp(
          home: ProtoplaneConceptView(controller: c, animateFog: false),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      final panel = tester.widget<ProtoplaneDevToolsPanel>(
        find.byType(ProtoplaneDevToolsPanel),
      );
      panel.settings.viewTilt = 1;
      panel.changed();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      if (c.constructionTool != ConstructionTool.pencil) {
        await tester.tap(find.byKey(const ValueKey('construction-pencil')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('drawing-mode')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(mode.label).last);
      await tester.pumpAndSettle();
      final camera = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene
          .camera!;
      final surface = c.drawingSurface!;
      final grid = c.focusDrawingGrid!;
      final nodes = grid.nodes.where((p) => (p.dy - .5).abs() < 1e-6).toList()
        ..sort((a, b) => a.dx.compareTo(b.dx));
      expect(nodes.length, greaterThanOrEqualTo(3));
      Offset screen(Offset point) => camera.projectToScreen(
        surface.frame.point(point, .009),
        const Size(800, 600),
      )!;
      final drag = await tester.startGesture(screen(nodes[0]));
      await drag.moveTo(screen(nodes[2]));
      await tester.pump(const Duration(milliseconds: 200));
      await drag.up();
      await tester.pumpAndSettle();
      expect(c.drawingGraphs.isNotEmpty, mode == DrawingMode.stickyPolyline);
      if (mode == DrawingMode.gridStick) {
        final adjacent = await tester.startGesture(screen(nodes[0]));
        await adjacent.moveTo(screen(nodes[1]));
        await adjacent.moveTo(screen(nodes[2]));
        await adjacent.up();
        await tester.pumpAndSettle();
        expect(c.drawingGraphs.isNotEmpty, isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
