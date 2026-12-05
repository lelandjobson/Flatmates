import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';

void main() {
  test('sun rotations are independent and reset without changing shadows', () {
    final renderer = SceneRendererController();
    addTearDown(renderer.dispose);
    final initial = renderer.sunDirection;
    expect(renderer.shadows, isFalse);
    renderer.setShadows(true);
    for (var axis = 0; axis < 3; axis++) {
      renderer.resetSun();
      renderer.setSunAngle(axis, 90);
      expect((renderer.sunDirection - initial).length, greaterThan(.1));
      expect(renderer.sunDirection.length, closeTo(1, 1e-9));
      for (var other = 0; other < 3; other++) {
        expect(renderer.sunAngle(other), other == axis ? 90 : 0);
      }
    }
    renderer.resetSun();
    expect((renderer.sunDirection - initial).length, lessThan(1e-9));
    expect(renderer.shadows, isTrue);
  });
  for (final size in [const Size(320, 440), const Size(420, 240)]) {
    testWidgets('compact lighting controls work at $size', (tester) async {
      final world = RoomBuilderController(),
          renderer = SceneRendererController();
      addTearDown(world.dispose);
      addTearDown(renderer.dispose);
      renderer.report(SceneBackend.gpu);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: RoomBuilderDevTools(
                world: world,
                renderer: renderer,
                onClose: () {},
                onClear: world.clear,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Lighting'));
      await tester.pumpAndSettle();
      expect(renderer.blobShadows.enabled, true);
      for (final id in ['blur', 'direction', 'offset', 'size']) {
        final slider = find.byKey(Key('blob-$id'));
        await tester.scrollUntilVisible(
          slider,
          80,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.drag(slider, const Offset(20, 0));
        await tester.pumpAndSettle();
      }
      expect(renderer.blobShadows.offset, greaterThan(.06));
      await tester.scrollUntilVisible(
        find.byKey(const Key('shadow-resolution')),
        80,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shadow-resolution')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2048').last);
      await tester.pumpAndSettle();
      expect(renderer.shadowResolution, 2048);
      expect(renderer.shadows, isFalse);
      await tester.scrollUntilVisible(
        find.byKey(const Key('room-shadows')),
        -60,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('room-shadows')));
      await tester.pumpAndSettle();
      expect(renderer.shadows, isTrue);
      for (var axis = 0; axis < 3; axis++) {
        final slider = find.byKey(Key('sun-rotation-$axis'));
        await tester.scrollUntilVisible(
          slider,
          60,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.drag(slider, const Offset(25, 0));
        await tester.pumpAndSettle();
        expect(renderer.sunAngle(axis), greaterThan(0));
      }
      await tester.scrollUntilVisible(
        find.byKey(const Key('shadow-resolution')),
        -60,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      renderer.report(SceneBackend.canvas);
      await tester.pumpAndSettle();
      expect(renderer.shadowResolution, 2048);
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('shadow-resolution')))
            .onPressed,
        isNull,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('room-shadows')),
        -60,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(find.byKey(const Key('room-shadows')))
            .onChanged,
        isNull,
      );
      expect(renderer.shadows, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
