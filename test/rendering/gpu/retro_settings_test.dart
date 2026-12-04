import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';

void main() {
  test(
    'retro settings preserve independent layers and stable pixel blocks',
    () {
      const normal = RetroRenderSettings();
      expect(normal.materialEffects, false);
      expect(normal.smoothing, true);
      for (final dpr in [1.0, 1.5, 2.0, 3.0]) {
        final retro = normal.copyWith(pixelation: true);
        expect(retro.renderScale(dpr), 1 / (3 * dpr).round());
        expect(
          retro.renderSize(const Size(390, 600), dpr).width,
          (390 * dpr / (3 * dpr).round()).ceil(),
        );
        expect(retro.materialEffects, false);
      }
      final selected = RetroRenderSettings.preset.copyWith(
        pixelation: false,
        textureWobble: false,
      );
      expect(selected.reducedColors, true);
      expect(selected.vertexSnapping, true);
      expect(selected.renderScale(3), 1);
      expect(selected.copyWith(wobbleStrength: double.nan).wobbleStrength, .5);
      expect(selected.copyWith(pixelSize: -1).pixelSize, 3);
      expect(selected.copyWith(snapStrength: 10).snapStrength, 1);
      final controller = SceneRendererController()
        ..setShadows(true)
        ..updateRetro(selected);
      controller.resetRetro();
      expect(controller.shadows, true);
      expect(controller.retro.materialEffects, false);
      controller.dispose();
    },
  );

  for (final size in [const Size(320, 440), const Size(420, 240)]) {
    testWidgets('retro controls fit and remain independent at $size', (
      tester,
    ) async {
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
      await tester.tap(find.text('Retro'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('retro-preset')));
      await tester.pumpAndSettle();
      expect(renderer.retro, same(RetroRenderSettings.preset));
      await tester.tap(find.byKey(const Key('retro-pixelation')));
      await tester.pumpAndSettle();
      expect(renderer.retro.pixelation, false);
      expect(renderer.retro.textureWobble, true);
      final scroll = find
          .descendant(
            of: find.byType(TabBarView),
            matching: find.byType(Scrollable),
          )
          .last;
      await tester.scrollUntilVisible(
        find.byKey(const Key('retro-wobble')),
        180,
        scrollable: scroll,
      );
      await tester.tap(find.byKey(const Key('retro-wobble')));
      await tester.pumpAndSettle();
      expect(renderer.retro.textureWobble, false);
      expect(renderer.retro.vertexSnapping, true);
      await tester.scrollUntilVisible(
        find.byKey(const Key('retro-reset')),
        -180,
        scrollable: scroll,
      );
      await tester.tap(find.byKey(const Key('retro-reset')));
      await tester.pumpAndSettle();
      expect(renderer.retro.materialEffects, false);
      renderer.report(SceneBackend.canvas);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('retro-preset')))
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
