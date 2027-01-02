import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_fixture.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('corner buttons rotate in both directions at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = surfaceRoomWorld();
      addTearDown(model.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ProtoplaneConceptView(controller: model, animateFog: false),
        ),
      );
      await tester.pumpAndSettle();
      final left = find.byKey(const ValueKey('rotate-counterclockwise'));
      final right = find.byKey(const ValueKey('rotate-clockwise'));
      expect(tester.getRect(left).left, 12);
      expect(tester.getRect(right).right, size.width - 12);
      expect(tester.getRect(left).bottom, size.height - 12);
      expect(tester.getRect(right).bottom, size.height - 12);
      final camera = tester
          .widget<SceneView>(find.byType(SceneView).first)
          .scene
          .camera!;
      final target = camera.target.clone(), before = camera.position.clone();
      final forward = camera.forward..y = 0;
      await tester.tap(right);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 175));
      expect((camera.position - before).length, greaterThan(.01));
      await tester.pump(const Duration(milliseconds: 175));
      final after = camera.forward..y = 0;
      expect(forward.normalized().dot(after.normalized()), closeTo(0, .0001));
      expect((camera.target - target).length, lessThan(.0001));
      await tester.tap(left);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect((camera.position - before).length, lessThan(.0001));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
