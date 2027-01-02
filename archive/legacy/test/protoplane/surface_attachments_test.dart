import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/protoplane/surface_attachments.dart';
import 'surface_fixture.dart';
import 'housing_test.dart' show draw, construct;

void main() {
  test(
    'placement ancestry includes nested paper, persists, and reads older saves',
    () {
      final model = surfaceRoomWorld();
      addTearDown(model.dispose);
      final room = model.objects.values.single;
      final floor = 'surface-${room.id}-floor-in-0';
      final wall = 'surface-${room.id}-wall-0-0-in-0';
      draw(model, floor, rectangle(.5, .5, origin: const Offset(.25, .25)));
      final sheet = construct(
        model,
        ConstructionTool.paper,
        floor,
        const Offset(.5, .5),
        ConstructionPaper.cloth,
      );
      final top = 'surface-${sheet.id}';
      final nested = construct(
        model,
        ConstructionTool.paper,
        top,
        const Offset(.5, .5),
        ConstructionPaper.cloth,
      );
      expect(model.objectPlane(sheet).supportSurfaceId, floor);
      expect(model.objectPlane(nested).supportSurfaceId, top);
      void verify(ProtoplaneController current) {
        final attached = surfaceAttachments(current, [floor]);
        expect(attached.objects, {sheet.id, nested.id});
        expect(attached.surfaces, containsAll([top, 'surface-${nested.id}']));
        expect(attached.surfaces, isNot(contains(wall)));
        expect(surfaceAttachments(current, [wall]).objects, isEmpty);
        expect(surfaceAttachments(current, [top]).objects, {nested.id});
      }

      verify(model);
      final restored = ProtoplaneController()..load(model.toJson());
      addTearDown(restored.dispose);
      verify(restored);
      final legacy = model.toJson();
      for (final plane in legacy['planes'] as List) {
        (plane as Map).remove('supportSurfaceId');
      }
      restored.load(legacy);
      verify(restored);
    },
  );
}
