import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_fixture.dart';
import 'surface_view_test.dart' show planView;
import 'housing_test.dart' show draw;

void main() {
  testWidgets(
    'cloth placed on a focused floor stays visible and can be focused',
    (tester) async {
      final model = surfaceRoomWorld();
      addTearDown(model.dispose);
      final room = model.objects.values.single;
      final floorId = 'surface-${room.id}-floor-in-0';
      draw(model, floorId, rectangle(.5, .5, origin: const Offset(.25, .25)));
      model.leave();
      await tester.pumpWidget(
        MaterialApp(
          home: ProtoplaneConceptView(controller: model, animateFog: false),
        ),
      );
      await tester.pumpAndSettle();
      await planView(tester);
      final scene = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene;
      final camera = scene.camera!;
      Offset at(String id) {
        final plane = model.planes[id]!;
        return camera.projectToScreen(
          plane.point(plane.region.bounds.center),
          const Size(800, 600),
        )!;
      }

      Future<void> focus(String id) async {
        final point = at(id);
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(point);
        await tester.pumpAndSettle();
      }

      await focus(floorId);
      await tester.tap(find.byKey(const ValueKey('construction-paper')));
      await tester.pumpAndSettle();
      await tester.tapAt(at(floorId));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final sheet = model.objects.values.last;
      expect(sheet.kind, CraftKind.paperSheet, reason: model.error);
      expect(model.objectPlane(sheet).supportSurfaceId, floorId);
      final meshes = scene.meshes.where(
        (m) => m.id == sheet.id || m.id.startsWith('${sheet.id}-'),
      );
      expect(meshes, isNotEmpty);
      expect(meshes.every((m) => m.visible && m.material.opacity > 0), isTrue);
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${room.id}-wall-'))
            .every((m) => m.material.opacity == 0),
        isTrue,
      );
      final before = camera.position.clone();
      await focus('surface-${sheet.id}');
      expect(
        scene.meshes
            .where((m) => m.id == sheet.id || m.id.startsWith('${sheet.id}-'))
            .every((m) => m.visible && m.material.opacity > 0),
        isTrue,
      );
      expect(
        (camera.position - before).length,
        greaterThan(.01),
        reason: 'The attached paper must be selectable within floor focus',
      );
      expect(
        model.objects,
        hasLength(2),
        reason: 'Focusing must not place another sheet',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
