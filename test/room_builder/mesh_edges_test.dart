import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';

void main() {
  for (final size in [const Size(320, 440), const Size(420, 240)]) {
    testWidgets('Renderer edge controls fit and update at $size', (
      tester,
    ) async {
      final world = RoomBuilderController();
      final renderer = SceneRendererController(backend: SceneBackend.canvas);
      addTearDown(world.dispose);
      addTearDown(renderer.dispose);
      final saved = world.encode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: RoomBuilderDevTools(
                  world: world,
                  renderer: renderer,
                  onClose: () {},
                  onClear: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Renderer'));
      await tester.pumpAndSettle();
      expect(renderer.meshEdges.enabled, true);
      expect(renderer.meshEdges.color, const Color(0xff444444));
      final slider = find.byKey(const Key('mesh-edges-width'));
      await tester.scrollUntilVisible(
        slider,
        70,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(slider));
      await tester.pumpAndSettle();
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.walls).width,
        greaterThan(1),
      );
      final color = find.byKey(const Key('mesh-edges-color'));
      await tester.scrollUntilVisible(
        color,
        70,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(color);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '226688');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.walls).color,
        const Color(0xff226688),
      );
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      final category = find.byKey(const Key('mesh-edges-category'));
      await tester.scrollUntilVisible(
        category,
        -80,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Floor seams').last);
      await tester.pumpAndSettle();
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.floorSeams).pattern,
        LinePattern.dotted,
      );
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.floorSeams).color,
        const Color(0xff444444),
      );
      final pattern = find.byKey(const Key('mesh-edges-pattern-floorSeams'));
      await tester.scrollUntilVisible(
        pattern,
        70,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(pattern);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dash-dot').last);
      await tester.pumpAndSettle();
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.floorSeams).pattern,
        LinePattern.dashDot,
      );
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.walls).pattern,
        LinePattern.solid,
      );
      final categoryToggle = find.byKey(
        const Key('mesh-edges-category-enabled'),
      );
      await tester.scrollUntilVisible(
        categoryToggle,
        -80,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(categoryToggle);
      await tester.pumpAndSettle();
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.floorSeams).enabled,
        false,
      );
      expect(
        renderer.meshEdges.category(MeshEdgeCategory.friends).enabled,
        true,
      );
      final toggle = find.byKey(const Key('mesh-edges-enabled'));
      await tester.scrollUntilVisible(
        toggle,
        -80,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(renderer.meshEdges.enabled, false);
      expect(world.encode(), saved);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
