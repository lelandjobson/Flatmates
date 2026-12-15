import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_scene/scene.dart' as fs;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/catalog.dart';
import 'package:flatmates/room_builder/placement_overlay.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'touch pinch redraws without rebuilding room graphs or geometry',
    (tester) async {
      final world = RoomBuilderController();
      expect(
        world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
        isNull,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: RoomBuilderView(controller: world, animateFriends: false),
        ),
      );
      await tester.pumpAndSettle();
      final view = tester.widget<SceneView>(find.byType(SceneView));
      final control = view.renderer!;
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
      final camera = view.scene.camera!;
      final scale = camera.orthographicScale;
      final topology = world.volumeGraph;
      final rooms = world.roomGraph;
      final objects = world.objectGraph;
      final uploads = control.stats.value.geometryUploads;
      final center = tester.getCenter(find.byKey(const Key('room-world')));
      final left = await tester.startGesture(
        center - const Offset(30, 0),
        pointer: 101,
      );
      final right = await tester.startGesture(
        center + const Offset(30, 0),
        pointer: 102,
      );
      for (final distance in [32.0, 40.0, 50.0, 60.0]) {
        await left.moveTo(center - Offset(distance, 0));
        await right.moveTo(center + Offset(distance, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await left.up();
      await right.up();
      await tester.pumpAndSettle();
      expect(camera.orthographicScale, lessThan(scale * .8));
      expect(control.stats.value.geometryUploads, uploads);
      expect(world.volumeGraph, same(topology));
      expect(world.roomGraph, same(rooms));
      expect(world.objectGraph, same(objects));
      expect(
        world.entities.length,
        1,
        reason: 'A pinch must not place a volume',
      );
      await tester.tap(find.byTooltip('Edit controls'));
      await tester.pumpAndSettle();
      final inkUploads = control.stats.value.geometryUploads;
      final surfaces = world.surfaces;
      expect(
        world.draw(world.rooms.single.id, 'floor', [
          const Offset(.2, .2),
          const Offset(.5, .2),
        ], cut: false),
        isNull,
      );
      await tester.pumpAndSettle();
      expect(world.surfaces, same(surfaces));
      expect(world.objectGraph, same(objects));
      expect(
        control.stats.value.geometryUploads,
        inkUploads + 1,
        reason: 'Only the new ink needs a GPU upload after a pencil stroke',
      );
      await tester.pumpWidget(const SizedBox());
      world.dispose();
      expect(tester.takeException(), isNull);
    },
  );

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
      Future<void> captureImage(String name) async {
        const dir = String.fromEnvironment('GPU_SCREENSHOTS');
        if (dir.isEmpty) return;
        // Desktop capture must flush the scene even if the OS focused another
        // window while this test continued delivering synthetic input.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final boundary =
              capture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(dir).create(recursive: true);
          await File('$dir/$name.png').writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.pumpWidget(
        RepaintBoundary(
          key: capture,
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: RoomBuilderView(controller: world, animateFriends: false),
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
      expect(world.showGraph.value, true);
      expect(world.showRoomColors.value, true);
      expect(find.byKey(const Key('room-graph-overlay')), findsOneWidget);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final beforePlacement = world.entities.length;
      final bedStock = world.stock[RoomItem.bed]!;
      world.stock[RoomItem.bed] = 0;
      tester
          .widget<RoomCatalog>(find.byType(RoomCatalog))
          .onSelected(RoomItem.bed);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SceneView>(find.byType(SceneView))
            .scene
            .meshes
            .any((m) => m.id == '@placement-footprint'),
        true,
      );
      expect(
        tester
            .widget<RoomPlacementOverlay>(find.byType(RoomPlacementOverlay))
            .placement
            .valid,
        false,
      );
      await tester.tap(find.byKey(const ValueKey('placement-rotate')));
      await tester.pumpAndSettle();
      expect(world.entities.length, beforePlacement);
      expect(
        tester
            .widget<RoomPlacementOverlay>(find.byType(RoomPlacementOverlay))
            .placement
            .entity!
            .quarterTurns,
        1,
      );
      await captureImage('placement-invalid-gpu');
      world.stock[RoomItem.bed] = bedStock;
      expect(
        world.place(
          world.preview(
            RoomItem.bed,
            const Offset(1.5, .75),
            support: world.surface(world.rooms.first.id, 'floor'),
            quarterTurns: 1,
          ),
        ),
        isNull,
      );
      final spanningBed = world.entities.values.last;
      expect(world.supportingRooms(spanningBed).length, 2);
      await tester.pumpAndSettle();
      await captureImage('joined-floor-bed-gpu');
      expect(world.delete(spanningBed.id), isNull);
      tester
          .widget<RoomCatalog>(find.byType(RoomCatalog))
          .onSelected(RoomItem.square);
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

      final volumeTopology = world.volumeGraph, roomTopology = world.roomGraph;
      final objectRelations = world.objectGraph;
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
      expect(world.volumeGraph, same(volumeTopology));
      expect(world.roomGraph, same(roomTopology));
      expect(world.objectGraph, same(objectRelations));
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
      final beforeRetroUploads = control.stats.value.geometryUploads;
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retro'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('retro-preset')));
      await tester.pumpAndSettle();
      expect(control.retro.pixelation, true);
      expect(control.active, SceneBackend.gpu);
      expect(control.failure, isNull);
      expect(control.stats.value.geometryUploads, beforeRetroUploads);
      await captureImage('room-retro-devtools');
      await tester.tap(find.byTooltip('Close devtools'));
      await tester.pumpAndSettle();
      await captureImage('room-retro');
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
      // Native desktop test windows may lose OS focus while synthetic gestures
      // continue. Resume the renderer explicitly for this presentation check.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.tap(find.byTooltip('Edit controls'));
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
      expect(scene.gpuOverlays.any((m) => m.gpuGuide), isTrue);
      final focusedSurface =
          (tester.state(find.byType(RoomBuilderView)) as dynamic).focus
              as RoomSurface;
      expect(scene.meshes.where((m) => m.visible), isNotEmpty);
      expect(
        scene.meshes
            .where((m) => m.visible)
            .every(
              (m) =>
                  m.id.startsWith(
                    '${focusedSurface.owner}/${focusedSurface.key}/',
                  )
                  ? m.material.opacity == 1
                  : m.material.opacity <= .15 && !m.castsShadow,
            ),
        true,
      );
      expect(
        scene.meshes.where((m) => !m.visible).every((m) => !m.castsShadow),
        true,
      );
      // First guide use loads native materials asynchronously; settling Flutter
      // animation frames alone does not wait for those resource futures.
      for (
        var i = 0;
        i < 50 && find.byType(fs.SceneView).evaluate().length != 2;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      }
      expect(find.byType(fs.SceneView), findsNWidgets(2));
      await captureImage('room-retro-guides');
      final savedWorld = world.encode();
      world.focusBackgroundOpacity.value = 1;
      await tester.pumpAndSettle();
      final coloredFocusPixels = await worldPixels();
      final focusUploads = control.stats.value.geometryUploads;
      world.focusBackgroundSaturation.value = 0;
      await tester.pumpAndSettle();
      expect(await worldPixels(), isNot(orderedEquals(coloredFocusPixels)));
      expect(control.stats.value.geometryUploads, focusUploads);
      expect(world.encode(), savedWorld);
      await captureImage('focus-background-grayscale-gpu');
      world.focusBackgroundOpacity.value = .15;
      await tester.pumpAndSettle();
      await captureImage('focus-background-faded-gpu');
      control.select(SceneBackend.canvas);
      await tester.pumpAndSettle();
      expect(control.active, SceneBackend.canvas);
      await captureImage('focus-background-faded-canvas');
      world.focusBackgroundSaturation.value = 1;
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
      expect(
        world.place(world.preview(RoomItem.partition, const Offset(1.5, .75))),
        isNull,
      );
      final partition = world.entities.values.last;
      expect(world.roomGraph.rooms.length, 2);
      expect(
        world.place(
          world.preview(
            RoomItem.chair,
            const Offset(.75, 1.125),
            support: world.surface(world.rooms.first.id, 'floor'),
          ),
        ),
        isNull,
      );
      expect(world.objectGraph.proximity, isNotEmpty);
      await tester.pumpAndSettle();
      expect(
        scene.meshes.any((m) => m.id.startsWith('${partition.id}/wall-0/')),
        true,
      );
      expect(control.failure, isNull);
      await captureImage('room-partition-gpu');
      await tester.tap(find.byTooltip('Build controls'));
      await tester.pumpAndSettle();
      control.resetRetro();
      scene.camera!.setUp(Vector3(0, 1, 0));
      scene.camera!.setPosition(Vector3(.75, 1.5, 2));
      scene.camera!.setTarget(Vector3(.75, .5, 0));
      tester
          .widget<RoomCatalog>(find.byType(RoomCatalog))
          .onSelected(RoomItem.desk);
      await tester.pumpAndSettle();
      var snapped = tester
          .widget<RoomPlacementOverlay>(find.byType(RoomPlacementOverlay))
          .placement;
      expect(snapped.valid, true);
      expect(snapped.entity!.object.region.bounds.top, closeTo(.01, 1e-8));
      await tester.tap(find.byKey(const ValueKey('placement-rotate')));
      await tester.pumpAndSettle();
      snapped = tester
          .widget<RoomPlacementOverlay>(find.byType(RoomPlacementOverlay))
          .placement;
      expect(snapped.valid, true);
      expect(snapped.entity!.object.region.bounds.top, closeTo(.01, 1e-8));
      final footprint = scene.meshes.singleWhere(
        (m) => m.id == '@placement-footprint',
      );
      expect(footprint.geometry.faces.length, 4);
      expect(footprint.gpuUnlit, true);
      await captureImage('wall-snap-footprint-gpu');
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wall-fade-distance')), findsNothing);
      final graphToggle = find.byKey(const Key('room-graph-display'));
      await tester.scrollUntilVisible(
        graphToggle,
        120,
        scrollable: find
            .descendant(
              of: find
                  .descendant(
                    of: find.byType(RoomBuilderDevTools),
                    matching: find.byType(ListView),
                  )
                  .first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      final relations = world.objectGraph;
      tester.widget<SwitchListTile>(graphToggle).onChanged!(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-graph-overlay')), findsNothing);
      tester.widget<SwitchListTile>(graphToggle).onChanged!(true);
      await tester.pumpAndSettle();
      expect(world.objectGraph, same(relations));
      final colorToggle = find.byKey(const Key('room-colors'));
      await tester.ensureVisible(colorToggle);
      await tester.pumpAndSettle();
      tester.widget<SwitchListTile>(colorToggle).onChanged!(false);
      await tester.pumpAndSettle();
      expect(
        scene.meshes
            .where((m) => m.blobShadow == null && m.id.contains('/floor/'))
            .map((m) => m.material.color)
            .toSet()
            .length,
        1,
      );
      tester.widget<SwitchListTile>(colorToggle).onChanged!(true);
      await tester.pumpAndSettle();
      expect(
        scene.meshes
            .where((m) => m.blobShadow == null && m.id.contains('/floor/'))
            .map((m) => m.material.color)
            .toSet()
            .length,
        2,
      );
      await captureImage('room-graph-devtools');

      await tester.tap(find.byTooltip('Close devtools'));
      await tester.pumpAndSettle();

      scene.camera!.setPosition(Vector3(4, 5, 3));
      scene.camera!.setTarget(Vector3(2.5, 0, -1.2));
      tester
          .widget<RoomCatalog>(find.byType(RoomCatalog))
          .onSelected(RoomItem.desk);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<RoomPlacementOverlay>(find.byType(RoomPlacementOverlay))
            .placement
            .valid,
        true,
      );
      await captureImage('green-footprint-under-hologram');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      world.clear();
      await tester.pumpAndSettle();
      for (var i = 0; i < 30 && control.stats.value.textures != 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      }
      expect(control.stats.value.textures, 0);
      expect(scene.gpuOverlays, isEmpty);
      await tester.pumpWidget(const SizedBox());
      world.dispose();
      expect(tester.takeException(), isNull);
    },
  );
}
