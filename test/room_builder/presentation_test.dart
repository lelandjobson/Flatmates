import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:vector_math/vector_math.dart' as vm;
import 'package:flatmates/rendering/gpu/camera_adapter.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:flatmates/ui/game/control_set_switcher.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/paper_atlas.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/rendering/scene/planar_texture.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/geometry/geometry.dart' show MaterialModel;
import 'package:flatmates/protoplane/meshes.dart';
import 'package:flatmates/gameplay/operation_event.dart';
import 'view_test.dart' show app, screenshot;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  testWidgets(
    'toolsets slide in icon order and rapid taps settle on the latest choice',
    (tester) async {
      int? selected = 0;
      var reduced = false;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: Scaffold(
                  body: ControlSetSwitcher(
                    selectedIndex: selected,
                    sets: [
                      for (var i = 0; i < 3; i++)
                        ControlSet(
                          label: 'Panel $i',
                          icon: Icons.layers,
                          child: Text('Panel $i'),
                        ),
                    ],
                    onChanged: (value) => setState(() => selected = value),
                  ),
                ),
              );
            },
          ),
        ),
      );
      Offset slide(int i) => tester
          .widget<FractionalTranslation>(
            find.byKey(ValueKey('control-set-slide-$i')),
          )
          .translation;
      final icon = find.byKey(const ValueKey('control-set-toggle-2'));
      final iconPosition = tester.getCenter(icon);
      await tester.tap(icon);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(slide(0).dx, lessThan(0));
      expect(slide(2).dx, greaterThan(0));
      expect(tester.getCenter(icon), iconPosition);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('control-set-toggle-0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(slide(2).dx, greaterThan(0));
      expect(slide(0).dx, lessThan(0));
      await tester.tap(find.byKey(const ValueKey('control-set-toggle-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('control-set-slide-1')), findsOneWidget);
      expect(slide(1), Offset.zero);
      expect(find.byKey(const ValueKey('control-set-slide-0')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('control-set-toggle-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(slide(1).dy, greaterThan(0));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('control-set-slide-$i')), findsNothing);
      }
      update(() {
        reduced = true;
        selected = 2;
      });
      await tester.pump();
      expect(slide(2), Offset.zero);
      update(() => selected = 0);
      await tester.pump();
      expect(slide(0), Offset.zero);
      expect(find.byKey(const ValueKey('control-set-slide-2')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'persistent icons switch directly, toggle closed, and preserve panel state',
    (tester) async {
      final changes = <int?>[];
      int? selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ControlSetSwitcher(
                selectedIndex: selected,
                sets: [
                  for (var i = 0; i < 3; i++)
                    ControlSet(
                      label: 'Set $i',
                      icon: Icons.layers,
                      child: TextField(key: ValueKey('field-$i')),
                    ),
                ],
                onChanged: (index) {
                  changes.add(index);
                  setState(() => selected = index);
                },
              ),
            ),
          ),
        ),
      );
      final first = find.byKey(const ValueKey('control-set-toggle-0'));
      final last = find.byKey(const ValueKey('control-set-toggle-2'));
      final firstPosition = tester.getCenter(first);
      final lastPosition = tester.getCenter(last);
      expect((firstPosition.dx + lastPosition.dx) / 2, 400);
      await tester.enterText(find.byKey(const ValueKey('field-0')), 'kept');
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('field-0')), findsNothing);
      expect(find.byKey(const ValueKey('field-2')), findsOneWidget);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(IconButton), findsNWidgets(3));
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('kept'), findsOneWidget);
      expect(changes, [2, null, 0]);
      expect(tester.getCenter(first), firstPosition);
      expect(tester.getCenter(last), lastPosition);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'toolsets preserve catalog selection and keep the world viewport fixed',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('catalog-triangle')));
      await tester.pumpAndSettle();
      final viewport = tester.getRect(find.byKey(const Key('room-world')));
      final selected = tester.getCenter(
        find.byKey(const ValueKey('catalog-triangle')),
      );
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton && widget.tooltip == 'Properties',
              ),
            )
            .isSelected,
        isTrue,
      );
      expect(tester.getRect(find.byKey(const Key('room-world'))), viewport);
      await tester.tap(find.byTooltip('Build controls'));
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.byKey(const ValueKey('catalog-triangle'))),
        selected,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('control-set-toggle-1')),
            )
            .isSelected,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('tabbed devtools owns clear world at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Clear world'), findsNothing);
      final dev = tester.getRect(find.text('devtools')),
          rotation = tester.getRect(find.byTooltip('Rotate left'));
      expect(dev.bottom, lessThanOrEqualTo(rotation.top));
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Inventory'));
      await tester.pumpAndSettle();
      await screenshot(tester, 'devtools-${size.width.toInt()}');
      await tester.ensureVisible(find.text('World'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('World'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('clear-world')));
      await tester.pumpAndSettle();
      expect(world.rooms, isEmpty);
      expect(world.stock, world.preset);
      expect(find.byType(TabBar), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'created volume fades in white then settles to material; roofs stay absent',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      expect(scene.meshes.where((m) => m.id.contains('-roof-')), isEmpty);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      final id = world.rooms.first.id;
      Mesh floor() =>
          scene.meshes.firstWhere((m) => m.id.startsWith('$id/floor/'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(floor().material.color, Colors.white);
      expect(floor().material.opacity, greaterThan(0));
      expect(floor().material.opacity, lessThan(1));
      await tester.pump(const Duration(milliseconds: 190));
      expect(floor().material.color, isNot(Colors.white));
      expect(floor().material.color, isNot(roomFloorColor));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(floor().material.color, roomFloorColor);
      expect(floor().material.opacity, 1);
      expect(
        scene.meshes.where(
          (m) => m.id.contains('/roof/') || m.id.contains('-roof-'),
        ),
        isEmpty,
      );
      final events = <OperationEvent>[];
      final sub = world.operationEvents.listen(events.add);
      addTearDown(sub.cancel);
      world.history(false);
      world.history(true);
      await tester.pumpAndSettle();
      expect(
        events.where((e) => e.opcode == OperationOpcode.entityPlaced),
        isEmpty,
      );
      expect(floor().material.color, roomFloorColor);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('tiny camera pans do not swap overlapping room faces', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
    world.place(world.preview(RoomItem.square, const Offset(1.5, .5)));
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    // Use the actual room/ghost meshes, holding fade and material constant so
    // this detects draw-order changes rather than animation or snapping.
    final source = tester.widget<SceneView>(find.byType(SceneView)).scene;
    final scene = Scene(globalIllumination: source.globalIllumination)
      ..camera = source.camera
      ..setLights(source.lights)
      ..setMeshes(source.meshes);
    addTearDown(scene.dispose);
    final camera = scene.camera!
      ..setPosition(Vector3(0, 1, 1))
      ..setTarget(Vector3(.5, 0, -.5))
      ..orthographicScale = 1.3;
    final eye = camera.position.clone(), target = camera.target.clone();
    await tester.runAsync(() async {
      Future<List<int>> pixels() async {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)
          ..drawColor(Colors.black, ui.BlendMode.src);
        ScenePainter(
          scene: scene,
          debugOptions: const SceneDebugOptions(showWorldXyPlane: false),
        ).paint(canvas, const Size(400, 400));
        final picture = recorder.endRecording();
        final image = picture.toImageSync(400, 400);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final result = data!.buffer.asUint8List().toList();
        image.dispose();
        picture.dispose();
        return result;
      }

      final before = await pixels();
      for (final delta in [-1e-9, 1e-9, -1e-7, 1e-7]) {
        camera.setPosition(eye + Vector3(delta, 0, 0));
        camera.setTarget(target + Vector3(delta, 0, 0));
        final after = await pixels();
        var changed = 0;
        for (var i = 0; i < before.length; i += 4) {
          if ((before[i] - after[i]).abs() > 8 ||
              (before[i + 1] - after[i + 1]).abs() > 8 ||
              (before[i + 2] - after[i + 2]).abs() > 8) {
            changed++;
          }
        }
        expect(
          changed,
          lessThan(20),
          reason: 'Pan $delta changed $changed pixels',
        );
      }
    });
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'closest room zoom keeps walls and furniture inside both camera clipping ranges',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      world.place(
        world.preview(
          RoomItem.bed,
          const Offset(.75, .75),
          support: world.surface(world.volumes.single.id, 'floor'),
        ),
      );
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final navigation = state.navigation as MapLookCameraController;
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final camera = scene.camera!;
      final before = world.encode();
      for (final zoom in [.6, 1.0, 4.8, 30.0]) {
        for (final yaw in [0.0, math.pi / 2, math.pi, -math.pi / 2]) {
          navigation.restorePose(
            lookAt: Vector3(.75, 0, -.75),
            distance: zoom,
            yaw: yaw,
          );
          await tester.pump();
          final gpuView = gpuCamera(camera).getViewMatrix();
          final meshes = scene.meshes.where(
            (m) => world.entities.containsKey(m.id.split('/').first),
          );
          expect(meshes, isNotEmpty);
          for (final mesh in meshes) {
            expect(mesh.visible, true);
            for (final point in mesh.geometry.vertices) {
              final cpu = Vector4(point.x, point.y, point.z, 1);
              camera.viewMatrix.transform(cpu);
              final gpu = vm.Vector3(point.x, point.y, point.z);
              gpuView.transform3(gpu);
              expect(
                -cpu.z,
                inExclusiveRange(camera.near, camera.far),
                reason: '${mesh.id}, zoom $zoom, yaw $yaw',
              );
              expect(gpu.z, inExclusiveRange(camera.near, camera.far));
            }
          }
        }
      }
      expect(world.encode(), before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('near-clipped orthographic walls retain their atlas material', (
    tester,
  ) async {
    final atlas = PlanarTextureAtlas();
    addTearDown(atlas.dispose);
    final swatch = ui.PictureRecorder();
    ui.Canvas(swatch).drawColor(Colors.red, ui.BlendMode.src);
    final swatchPicture = swatch.endRecording();
    atlas.replace(swatchPicture.toImageSync(4, 4));
    swatchPicture.dispose();
    final frame = CraftPlane(
      id: 'wall',
      origin: Vector3(-.5, 0, 0),
      u: Vector3(1, 0, 0),
      v: Vector3(0, 1, 0),
      region: rectangle(1, 3),
      grids: [],
    );
    final scene = Scene(globalIllumination: 1)
      ..camera = Camera(
        name: 'Clipped wall',
        position: Vector3(0, 1, 1),
        target: Vector3.zero(),
        projection: ProjectionType.orthographic,
        orthographicScale: 1.5,
        near: .1,
      );
    addTearDown(scene.dispose);
    scene.setMeshes([
      Mesh(
        id: 'wall',
        name: 'Wall',
        geometry: regionGeometry('wall', frame, frame.region, 0),
        material: MaterialModel(
          color: Colors.white,
          doubleSided: true,
          strokeEdges: false,
        ),
        planarTexture: PlanarTexture(
          origin: frame.origin,
          u: frame.u,
          v: frame.v,
          bounds: frame.region.bounds,
          source: const Rect.fromLTWH(0, 0, 4, 4),
          atlas: atlas,
          onFaces: true,
        ),
      ),
    ]);
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        ..drawColor(Colors.black, ui.BlendMode.src);
      ScenePainter(
        scene: scene,
        debugOptions: const SceneDebugOptions(showWorldXyPlane: false),
      ).paint(canvas, const Size(200, 200));
      final picture = recorder.endRecording();
      final image = picture.toImageSync(200, 200);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      var red = 0, flat = 0;
      for (var i = 0; i < data!.lengthInBytes; i += 4) {
        if (data.getUint8(i) > 100) {
          if (data.getUint8(i + 1) < 100) {
            red++;
          } else {
            flat++;
          }
        }
      }
      image.dispose();
      picture.dispose();
      expect(red, greaterThan(1000));
      expect(flat, 0);
    });
  });
  testWidgets(
    'one atlas is reused after cuts, and face rendering preserves holes and material tint',
    (tester) async {
      final atlas = RoomPaperAtlas();
      addTearDown(atlas.dispose);
      await tester.runAsync(atlas.load);
      await tester.runAsync(atlas.load);
      expect(atlas.bakeCount, 1);
      expect(atlas.atlas.image!.width, 520);
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      final id = world.rooms.first.id,
          original = world.surface(world.rooms.first.id, 'floor')!;
      final image = atlas.forSurface(original)!.atlas.image;
      world.draw(id, 'floor', [
        const Offset(.35, .35),
        const Offset(.65, .35),
        const Offset(.65, .65),
        const Offset(.35, .65),
        const Offset(.35, .35),
      ], cut: true);
      final surface = world.surface(id, 'floor')!;
      expect(atlas.forSurface(surface)!.atlas.image, same(image));
      expect(atlas.bakeCount, 1);
      final scene = Scene(globalIllumination: 1)
        ..camera = Camera(
          name: 'Texture test',
          position: Vector3(.5, 3, -.5),
          target: Vector3(.5, 0, -.5),
          up: Vector3(0, 0, -1),
          projection: ProjectionType.orthographic,
          orthographicScale: .6,
        );
      addTearDown(scene.dispose);
      scene.setMeshes([
        for (final (i, r) in surface.regions.indexed)
          Mesh(
            id: 'panel-$i',
            name: 'Paper',
            geometry: regionGeometry('panel-$i', surface.frame, r, .01),
            planarTexture: atlas.forSurface(surface),
            material: MaterialModel(
              color: const Color(0xffb0d0e0),
              doubleSided: true,
            ),
          ),
      ]);
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final output = ui.Canvas(recorder)
          ..drawColor(Colors.black, ui.BlendMode.src);
        ScenePainter(
          scene: scene,
          debugOptions: const SceneDebugOptions(showWorldXyPlane: false),
        ).paint(output, const Size(200, 200));
        final picture = recorder.endRecording(),
            image = picture.toImageSync(200, 200);
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        List<int> pixel(int x, int y) =>
            List.generate(3, (c) => bytes!.getUint8((y * 200 + x) * 4 + c));
        expect(pixel(100, 100), [0, 0, 0]);
        final paper = pixel(50, 100);
        expect(paper[0], greaterThan(100));
        expect(paper[2], greaterThan(paper[0]));
        image.dispose();
        picture.dispose();
      });
    },
  );
}
