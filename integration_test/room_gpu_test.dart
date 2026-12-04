import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'room builder runs GPU with paper, ink, focus, and backend switching',
    (tester) async {
      final world = RoomBuilderController();
      for (final p in [
        const Offset(.75, .75),
        const Offset(2.25, .75),
        const Offset(.75, 2.25),
      ]) {
        expect(world.place(world.preview(RoomItem.square, p)), isNull);
        final room = world.rooms.last.id;
        expect(
          world.place(
            world.preview(
              RoomItem.desk,
              p,
              support: world.surface(room, 'floor'),
            ),
          ),
          isNull,
        );
      }
      final room = world.rooms.first.id;
      expect(
        world.draw(room, 'floor', [
          const Offset(.2, .2),
          const Offset(.5, .2),
        ], cut: false),
        isNull,
      );
      final capture = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: capture,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: RoomBuilderView(controller: world),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final control = tester
          .widget<SceneView>(find.byType(SceneView))
          .renderer!;
      for (
        var i = 0;
        i < 50 && control.active != SceneBackend.gpu && control.failure == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }
      expect(control.failure, isNull);
      expect(control.active, SceneBackend.gpu);
      expect(control.stats.value.textureUploads, 1);
      await tester.pumpAndSettle();
      // Pinch must redraw the GPU camera before any rotate/tap can wake it up.
      final sceneForZoom = tester
          .widget<SceneView>(find.byType(SceneView))
          .scene;
      final worldBoundary = find
          .descendant(
            of: find.byKey(const Key('room-world')),
            matching: find.byType(RepaintBoundary),
          )
          .first;
      Future<List<int>> worldPixels() async {
        late List<int> pixels;
        await tester.runAsync(() async {
          final image = await tester
              .renderObject<RenderRepaintBoundary>(worldBoundary)
              .toImage();
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          pixels = data!.buffer.asUint8List().toList();
          image.dispose();
        });
        return pixels;
      }

      for (final shadows in [false, true]) {
        control.setShadows(shadows);
        await tester.pumpAndSettle();
        final beforePixels = await worldPixels();
        final beforeScale = sceneForZoom.camera!.orthographicScale;
        final pinch = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        final center = tester.getCenter(find.byKey(const Key('room-world')));
        await pinch.panZoomStart(center);
        for (final scale in [1.04, 1.15, 1.4]) {
          await pinch.panZoomUpdate(center, scale: scale);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await pinch.panZoomEnd();
        await tester.pumpAndSettle();
        expect(
          sceneForZoom.camera!.orthographicScale,
          lessThan(beforeScale * .8),
        );
        expect(
          await worldPixels(),
          isNot(orderedEquals(beforePixels)),
          reason: 'Pinch must visibly zoom without a camera rotation',
        );
      }
      control.setShadows(false);
      await tester.pumpAndSettle();
      const dir = String.fromEnvironment('GPU_SCREENSHOTS');
      if (dir.isNotEmpty) {
        await tester.runAsync(() async {
          final boundary =
              capture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(dir).create(recursive: true);
          await File(
            '$dir/room-gpu.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      control.setShadows(true);
      control.setSunAngle(1, 35);
      await tester.pumpAndSettle();
      expect(control.failure, isNull);
      expect(control.active, SceneBackend.gpu);
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lighting'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shadow-resolution')));
      await tester.pumpAndSettle();
      final resolutionOption = find.text('2048').last;
      expect(resolutionOption.hitTestable(), findsOneWidget);
      await tester.tap(resolutionOption);
      await tester.pumpAndSettle();
      expect(control.shadowResolution, 2048);
      if (dir.isNotEmpty) {
        await tester.runAsync(() async {
          final boundary =
              capture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$dir/room-shadows-devtools.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.byTooltip('Close devtools'));
      await tester.pumpAndSettle();
      control.setShadows(false);
      control.resetSun();
      await tester.pumpAndSettle();
      final uploads = control.stats.value.geometryUploads;
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      scene.markNeedsPaint();
      await tester.pumpAndSettle();
      expect(control.stats.value.geometryUploads, uploads);
      for (final delta in [-500.0, 500.0]) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(find.byKey(const Key('room-world'))),
            scrollDelta: Offset(0, delta),
          ),
        );
        await tester.pumpAndSettle();
        expect(control.stats.value.geometryUploads, uploads);
      }
      await tester.tap(find.byTooltip('Next controls'));
      await tester.pumpAndSettle();
      final at = tester.getCenter(find.byKey(const Key('room-world')));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(control.active, SceneBackend.gpu);
      expect(
        tester.widget<RoomFocusReticle>(find.byType(RoomFocusReticle)).focused,
        isTrue,
      );
      expect(scene.gpuOverlays, isNotEmpty);
      control.select(SceneBackend.canvas);
      await tester.pumpAndSettle();
      expect(control.active, SceneBackend.canvas);
      control.select(SceneBackend.auto);
      await tester.pumpAndSettle();
      for (var i = 0; i < 30 && control.active != SceneBackend.gpu; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      }
      expect(control.failure, isNull);
      expect(control.active, SceneBackend.gpu);
      expect(world.rooms.length, 3);
      world.clear();
      await tester.pumpAndSettle();
      expect(control.stats.value.textures, 0);
      expect(scene.gpuOverlays, isEmpty);
      await tester.pumpWidget(const SizedBox());
      world.dispose();
      expect(tester.takeException(), isNull);
    },
  );
}
