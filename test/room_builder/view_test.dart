import 'editing_helpers.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/room_builder/catalog.dart';
import 'package:flatmates/pipeline/painter.dart';
import 'package:flatmates/pipeline/geometry.dart';
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;

Future<void> screenshot(WidgetTester tester, String name) async {
  const output = String.fromEnvironment('ROOM_SCREENSHOTS');
  if (output.isEmpty) return;
  // Asset decoding runs outside the widget test clock. Wait for the real atlas
  // when producing visual artifacts, then paint the completed material.
  for (var attempt = 0; attempt < 20; attempt++) {
    final views = tester.widgetList<SceneView>(find.byType(SceneView));
    if (views.any(
      (v) => v.scene.meshes.any((m) => m.planarTexture?.atlas.image != null),
    )) {
      break;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(output).create(recursive: true);
    await File('$output/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Widget app(RoomBuilderController world) => RepaintBoundary(
  key: const Key('capture'),
  child: MaterialApp(
    theme: ThemeData.dark(useMaterial3: true),
    home: RoomBuilderView(controller: world, animateFriends: false),
  ),
);
void main() {
  setUpAll(loadScreenshotFonts);
  testWidgets(
    'architecture partition previews, builds, and opens its blueprint',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      for (final at in [const Offset(.75, .75), const Offset(2.25, .75)]) {
        expect(world.place(world.preview(RoomItem.square, at)), isNull);
      }
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      tester
          .widget<RoomCatalog>(find.byType(RoomCatalog))
          .onSelected(RoomItem.partition);
      await tester.pumpAndSettle();
      var scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      expect(scene.camera!.near, .0001);
      expect(scene.meshes.any((m) => m.name == 'Partition wall'), true);
      await tester.tap(find.byKey(const Key('room-world')));
      await tester.pumpAndSettle();
      final partition = world.entities.values.singleWhere(
        (e) => e.item == RoomItem.partition,
      );
      scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      expect(
        scene.meshes.any((m) => m.id.startsWith('${partition.id}/wall-0/')),
        true,
      );
      await screenshot(tester, 'partition-wall');
      tester
          .widget<RoomCatalog>(find.byType(RoomCatalog))
          .onBlueprint(RoomItem.partition);
      await tester.pumpAndSettle();
      expect(find.byType(PipelineNodeEditor), findsOneWidget);
      await tester.tap(find.byTooltip('Close blueprint'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('devtools leaves the visible world available for trackpad zoom', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final camera = tester
        .widget<SceneView>(find.byType(SceneView))
        .scene
        .camera!;
    await tester.tap(find.text('devtools'));
    await tester.pumpAndSettle();
    final before = camera.orthographicScale;
    final area = tester.getRect(find.byKey(const Key('room-world')));
    final at = Offset(area.right - 60, area.center.dy);
    final pinch = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await pinch.panZoomStart(at);
    for (final scale in [1.04, 1.15, 1.4]) {
      await pinch.panZoomUpdate(at, scale: scale);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await pinch.panZoomEnd();
    await tester.pumpAndSettle();
    expect(camera.orthographicScale, lessThan(before * .8));
    expect(find.byTooltip('Close devtools'), findsOneWidget);
    expect(world.rooms, isEmpty);
    await tester.tap(find.byTooltip('Close devtools'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close devtools'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
    const Size(1024, 768),
  ]) {
    testWidgets('catalog and world fit $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(const Key('room-catalog'))).height,
        closeTo(84, .01),
      );
      final item = find.byKey(const ValueKey('catalog-square'));
      expect(tester.getSize(item).width, greaterThanOrEqualTo(44));
      await tester.tap(find.byKey(const Key('room-world')));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(world.rooms.length, 1);
      await screenshot(tester, 'world-${size.width.toInt()}');
      await selectCutTool(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await screenshot(tester, 'edit-${size.width.toInt()}');
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'tap selects; long press haptics and opens blurred editable blueprint',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final triangle = find.byKey(const ValueKey('catalog-triangle'));
      await tester.tap(triangle);
      await tester.pumpAndSettle();
      expect(find.byType(PipelineNodeEditor), findsNothing);
      final before = world.encode();
      final g = await tester.startGesture(tester.getCenter(triangle));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 150));
      await g.up();
      await tester.pumpAndSettle();
      expect(find.byType(PipelineNodeEditor), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(
        calls.where((c) => c.method == 'HapticFeedback.vibrate').length,
        1,
      );
      expect(find.byTooltip('Link pieces'), findsNothing);
      expect(find.byTooltip('Blueprint'), findsNothing);
      await screenshot(tester, 'blueprint-overlay');
      await tester.tap(find.byTooltip('Close blueprint'));
      await tester.pumpAndSettle();
      expect(find.byType(PipelineNodeEditor), findsNothing);
      expect(world.encode(), before);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'build taps commit on pointer-up without waiting for a double tap',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      // Discovery has its own camera handoff; isolate rapid build taps here.
      for (final friend in world.friends.values) {
        friend.collected = true;
      }
      world.roomSnapTolerance.value = 1; // Keep both rapid taps in range.
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final view = find.byKey(const Key('room-world'));
      final touch = await tester.startGesture(tester.getCenter(view));
      expect(world.rooms, isEmpty);
      await touch.up();
      expect(world.rooms.length, 1); // No pump or double-tap timeout.
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(view);
      expect(world.rooms.length, 2);
      await tester.pumpAndSettle();
      expect(
        tester.widget<RoomFocusReticle>(find.byType(RoomFocusReticle)).focused,
        isFalse,
      );
      final before = world.encode();
      await tester.drag(view, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(world.encode(), before);
      final at = tester.getCenter(view);
      final a = await tester.startGesture(at - const Offset(40, 0), pointer: 1);
      final b = await tester.startGesture(at + const Offset(40, 0), pointer: 2);
      await a.moveBy(const Offset(-20, 0));
      await b.moveBy(const Offset(20, 0));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(world.encode(), before);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('closed toolsets allow camera navigation without world edits', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final view = find.byKey(const Key('room-world'));
    final camera = tester
        .widget<SceneView>(find.byType(SceneView))
        .scene
        .camera!;
    final openHeight = tester.getSize(view).height;
    final iconPosition = tester.getCenter(find.byTooltip('Build controls'));
    final before = world.encode();
    await tester.tap(find.byTooltip('Build controls'));
    await tester.pumpAndSettle();
    expect(find.byType(RoomCatalog), findsNothing);
    expect(find.byType(RoomFocusReticle), findsNothing);
    expect(tester.getSize(view).height, openHeight);
    expect(tester.getCenter(find.byTooltip('Build controls')), iconPosition);
    await tester.tap(view);
    await tester.pumpAndSettle();
    final target = camera.target.clone();
    await tester.drag(view, const Offset(60, 0));
    await tester.pumpAndSettle();
    expect((camera.target - target).length, greaterThan(.01));
    final position = camera.position.clone();
    await tester.tap(find.byTooltip('Rotate right'));
    await tester.pumpAndSettle();
    expect((camera.position - position).length, greaterThan(.01));
    final scale = camera.orthographicScale;
    final zoom = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    final at = tester.getCenter(view);
    await zoom.panZoomStart(at);
    await zoom.panZoomUpdate(at, scale: 1.5);
    await zoom.panZoomEnd();
    await tester.pumpAndSettle();
    expect(camera.orthographicScale, lessThan(scale));
    expect(world.encode(), before);
    await screenshot(tester, 'toolsets-closed');
    await tester.tap(find.byTooltip('Build controls'));
    await tester.pumpAndSettle();
    expect(find.byType(RoomCatalog), findsOneWidget);
    expect(tester.getSize(view).height, openHeight);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('camera stays still before first room; pan unlocks afterwards', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final camera = tester
        .widget<SceneView>(find.byType(SceneView))
        .scene
        .camera!;
    final initial = camera.target.clone();
    await tester.drag(find.byKey(const Key('room-world')), const Offset(50, 0));
    await tester.pumpAndSettle();
    expect((camera.target - initial).length, lessThan(1e-8));
    await tester.tap(find.byKey(const Key('room-world')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const Key('room-world')), const Offset(50, 0));
    await tester.pumpAndSettle();
    expect((camera.target - initial).length, greaterThan(.01));
    expect(world.rooms.length, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'double tap enters global focus without reframing or placing a room',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await selectCutTool(tester);
      await tester.pumpAndSettle();
      final view = find.byKey(const Key('room-world'));
      final camera = tester
          .widget<SceneView>(find.byType(SceneView))
          .scene
          .camera!;
      final floor = world.surface(world.rooms.first.id, 'floor')!;
      final local = camera.projectToScreen(
        floor.frame.point(const Offset(.5, .5)),
        tester.getSize(view),
      )!;
      final at = tester.getTopLeft(view) + local;
      final eye = camera.position.clone(), target = camera.target.clone();
      final scale = camera.orthographicScale;
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.rotate_left),
            )
            .onPressed,
        isNull,
      );
      expect(world.rooms.length, 1);
      expect(camera.position, eye);
      expect(camera.target, target);
      expect(camera.orthographicScale, scale);
      await screenshot(tester, 'global-focus');
      await tester.tap(find.byTooltip('Build controls'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.rotate_left),
            )
            .onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('focused cutting keeps camera locked and supports undo', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await selectCutTool(tester);
    await tester.pumpAndSettle();
    final view = find.byKey(const Key('room-world'));
    final camera = tester
        .widget<SceneView>(find.byType(SceneView))
        .scene
        .camera!;
    final s = world.surface(world.rooms.first.id, 'floor')!;
    final origin = tester.getTopLeft(view), size = tester.getSize(view);
    final at =
        origin +
        camera.projectToScreen(s.frame.point(const Offset(.5, .5)), size)!;
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    final painter =
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter is FaceInkPainter,
                  ),
                )
                .painter!
            as FaceInkPainter;
    final face = painter.focus!;
    final target = camera.target.clone(), position = camera.position.clone();
    Future<void> draw(List<Offset> points) async {
      Offset screen(Offset p) =>
          origin + camera.projectToScreen(face.frame.point(p), size)!;
      final g = await tester.startGesture(screen(points.first));
      for (final p in points.skip(1)) {
        await g.moveTo(screen(p));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await g.up();
      await tester.pumpAndSettle();
    }

    await draw([
      Offset.zero,
      const Offset(.5, 0),
      const Offset(.5, .5),
      const Offset(0, .5),
      Offset.zero,
    ]);
    expect(world.marks.length, 1);
    world.history(false);
    await tester.pumpAndSettle();
    expect((camera.position - position).length, lessThan(1e-6));
    expect((camera.target - target).length, lessThan(1e-6));
    await selectCutTool(tester);
    await tester.pumpAndSettle();
    await draw([
      Offset.zero,
      const Offset(.5, 0),
      const Offset(.5, .5),
      const Offset(0, .5),
      Offset.zero,
    ]);
    expect(world.marks.where((m) => m.cut).length, 1);
    expect((camera.position - position).length, lessThan(1e-6));
    await screenshot(tester, 'cut-face');
    world.history(false);
    await tester.pumpAndSettle();
    expect(world.marks.where((m) => m.cut), isEmpty);
    world.history(true);
    await tester.pumpAndSettle();
    expect(world.marks.where((m) => m.cut).length, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('blueprint piece edits persist independently from world stock', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    final stock = Map.of(world.stock);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('catalog-square')));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    final paint = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PipelinePaperPainter,
    );
    final painter =
        tester.widget<CustomPaint>(paint).painter! as PipelinePaperPainter;
    final paper = paperRegions(painter.papers.first).first.ring;
    final center = paper.reduce((a, b) => a + b) / paper.length.toDouble();
    final point =
        tester.getTopLeft(paint) +
        painter.project(center, tester.getSize(paint));
    await tester.dragFrom(point, const Offset(-45, 30));
    await tester.pumpAndSettle();
    expect(world.drafts['square'], isNotNull);
    expect(world.stock, stock);
    final saved = world.drafts['square']!.revision;
    await tester.tap(find.byTooltip('Close blueprint'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('catalog-square')));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PipelineNodeEditor>(find.byType(PipelineNodeEditor))
          .definition
          .revision,
      saved,
    );
    await tester.tap(find.byTooltip('Close blueprint'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'one catalog row ignores vertical swipes and horizontal scrolling cancels long press',
    (tester) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byKey(const Key('room-catalog')),
        const Offset(0, 64),
        600,
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<RoomCatalog>(find.byType(RoomCatalog)).selected,
        RoomItem.square,
      );
      expect(find.byKey(const Key('catalog-category-title')), findsNothing);
      final width = tester
          .getSize(find.byKey(const ValueKey('catalog-square')))
          .width;
      await tester.drag(
        find.byKey(const Key('catalog-rows')),
        Offset(-2 * width, 0),
      );
      await tester.pumpAndSettle();
      final desk = find.byKey(const ValueKey('catalog-desk'));
      expect(desk.hitTestable(), findsOneWidget);
      await tester.tap(desk);
      await tester.pumpAndSettle();
      expect(
        tester.widget<RoomCatalog>(find.byType(RoomCatalog)).selected,
        RoomItem.desk,
      );
      final gesture = await tester.startGesture(tester.getCenter(desk));
      await tester.pump(const Duration(milliseconds: 150));
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(PipelineNodeEditor), findsNothing);
      expect(world.entities, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('panning far from rooms hides the ghost and prevents placement', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final view = find.byKey(const Key('room-world'));
    await tester.drag(view, const Offset(-2000, 0));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RoomFocusReticle>(find.byType(RoomFocusReticle)).selectable,
      isFalse,
    );
    final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
    expect(
      scene.meshes.every(
        (mesh) =>
            mesh.blobShadow != null ||
            mesh.id.startsWith('@friend/') ||
            world.entities.containsKey(mesh.id.split('/').first),
      ),
      isTrue,
    );
    final before = world.encode();
    await tester.tap(view);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(world.encode(), before);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('unavailable volume hides its ghost and shows the X cursor', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    while (world.stock[RoomItem.square]! > 0) {
      expect(
        world.place(
          world.preview(RoomItem.square, Offset(world.rooms.length + .5, .5)),
        ),
        isNull,
      );
    }
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
    expect(
      tester.widget<RoomFocusReticle>(find.byType(RoomFocusReticle)).selectable,
      isFalse,
    );
    expect(
      scene.meshes.every(
        (mesh) =>
            mesh.blobShadow != null ||
            mesh.id.startsWith('@friend/') ||
            world.entities.containsKey(mesh.id.split('/').first),
      ),
      isTrue,
    );
    final before = world.encode();
    await tester.tap(find.byKey(const Key('room-world')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(world.encode(), before);
    await tester.pumpWidget(const SizedBox());
  });
  for (final item in [RoomItem.window]) {
    testWidgets(
      '${item.name} keeps its supporting exterior wall visible on an older room',
      (tester) async {
        final world = RoomBuilderController(roomSide: 1);
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
        final first = world.rooms.first;
        world.place(world.preview(RoomItem.square, const Offset(1.5, .5)));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final view = find.byKey(const Key('room-world'));
        final camera = tester
            .widget<SceneView>(find.byType(SceneView))
            .scene
            .camera!;
        final zoom = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        final at = tester.getCenter(view);
        await zoom.panZoomStart(at);
        await zoom.panZoomUpdate(at, scale: 2.2);
        await zoom.panZoomEnd();
        await tester.pumpAndSettle();
        final wall = world.surface(first.id, 'wall-0-3')!;
        // Aim the centered reticle at an exterior wall; retain the actual zoom.
        final target = wall.frame.point(const Offset(.5, .4));
        final eye =
            target - camera.forward * (camera.position - camera.target).length;
        camera.setPosition(eye);
        camera.setTarget(target);
        // Windows remain loadable legacy geometry, but are no longer in Build.
        expect(find.byKey(const ValueKey('catalog-window')), findsNothing);
        expect(
          world.place(world.preview(item, const Offset(.5, .4), support: wall)),
          isNull,
        );
        await tester.pumpAndSettle();
        final placed = world.entities.values.last;
        expect(placed.item, item);
        expect(placed.support, first.id);
        expect(placed.face, wall.key);
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        expect(
          scene.meshes
              .where((m) => m.id.startsWith('${first.id}/${wall.key}/'))
              .every((m) => m.material.opacity == 1),
          isTrue,
        );
        final floor = scene.meshes.firstWhere(
          (mesh) => mesh.id.startsWith('${first.id}/floor/'),
        );
        final solidWall = scene.meshes.firstWhere(
          (mesh) => mesh.id.startsWith('${first.id}/wall-'),
        );
        expect(floor.material.color, roomFloorColor);
        expect(solidWall.material.color, roomWallColor);
        await screenshot(tester, 'exterior-${item.name}');
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
