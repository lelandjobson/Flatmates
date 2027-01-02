import 'editing_helpers.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/wall_visibility.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

Future<void> shakeCamera(WidgetTester tester) async {
  final view = find.byKey(const Key('room-world'));
  final gesture = await tester.startGesture(tester.getCenter(view));
  var ms = 0;
  final width = tester.getSize(view).width;
  for (final fraction in [.025, -.05, .05, -.05, .05, -.05]) {
    final dx = fraction * width;
    ms += 100;
    await gesture.moveBy(Offset(dx, 0), timeStamp: Duration(milliseconds: ms));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await gesture.up();
}

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'shake needs sustained, prominent oscillation and viewport-relative travel',
    () {
      final shake = PanShakeDetector();
      bool feed(
        List<Offset> deltas, {
        int stepMs = 100,
        double width = 800,
        double fraction = .2,
        int duration = 500,
      }) {
        shake.reset(
          time: Duration.zero,
          viewportWidth: width,
          travelFraction: fraction,
          minimumDuration: Duration(milliseconds: duration),
        );
        var fired = false;
        for (var i = 0; i < deltas.length; i++) {
          fired |= shake.add(
            deltas[i],
            Duration(milliseconds: stepMs * (i + 1)),
          );
        }
        return fired;
      }

      final oscillation = [
        for (final dx in [20.0, -40.0, 40.0, -40.0, 40.0]) Offset(dx, 0),
      ];
      expect(feed(oscillation), true); // 180 px in 500 ms; threshold is 160 px.
      expect(
        shake.add(const Offset(-40, 0), const Duration(milliseconds: 600)),
        false,
      );
      expect(
        feed(oscillation, stepMs: 50),
        false,
      ); // Too short, even with enough travel.
      expect(feed(oscillation, width: 1600), false);
      expect(feed(oscillation, fraction: .3), false);
      expect(feed(oscillation, duration: 750), false);
      expect(feed(oscillation, stepMs: 250), false); // Pauses break continuity.
      expect(feed(List.filled(8, const Offset(40, 0))), false);
      expect(
        feed([
          for (var i = 0; i < 100; i++) Offset(i.isEven ? 2 : -2, 0),
        ], stepMs: 10),
        false,
      );
      expect(
        feed([
          for (var i = 0; i < 8; i++)
            i < 4 ? const Offset(40, 0) : const Offset(0, 40),
        ]),
        false,
      );
      expect(feed([for (final d in oscillation) Offset(d.dx, d.dx)]), true);
      expect(feed([for (final d in oscillation) Offset(0, d.dx)]), true);
      expect(
        feed([for (final d in oscillation) d * (390 / 800)], width: 390),
        true,
      );
    },
  );

  testWidgets(
    'Devtools tunes shake travel and duration without changing world history',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      final before = world.encode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RoomBuilderDevTools(
              world: world,
              onClose: () {},
              onClear: () {},
            ),
          ),
        ),
      );
      expect(find.text('20% width'), findsOneWidget);
      expect(find.text('500 ms'), findsOneWidget);
      tester.widget<Slider>(find.byKey(const Key('shake-travel'))).onChanged!(
        .1,
      );
      tester.widget<Slider>(find.byKey(const Key('shake-duration'))).onChanged!(
        750,
      );
      await tester.pump();
      expect(find.text('10% width'), findsOneWidget);
      expect(find.text('750 ms'), findsOneWidget);
      expect(world.shakeTravelFraction.value, .1);
      expect(world.shakeDurationMs.value, 750);
      expect(world.encode(), before);
      expect(world.canUndo, false);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'hidden objects fade and restore after a modest zoom out, not a pan',
    () {
      final v = RoomVisibility();
      const wall = (owner: 'room', face: 'wall-0-0');
      const desk = (owner: 'desk', face: null);
      v.hide(wall, 4);
      expect(v.opacity(wall), 1);
      v.advance(.1);
      expect(v.opacity(wall), closeTo(.5, 1e-8));
      v.advance(.1);
      expect(v.opacity(wall), 0);
      v.zoom(4);
      expect(v.animating, false);
      v.zoom(2); // A later zoom-in updates the restoration reference.
      v.hide(desk, 2, reducedMotion: true);
      v.zoom(2.2);
      expect(v.opacity(wall), 0);
      expect(v.opacity(desk), 0);
      v.zoom(2.31);
      expect(v.animating, true);
      v.advance(.2);
      expect(v.hasHidden, false);
      expect(v.opacity(wall), 1);
      expect(v.opacity(desk), 1);
      v.hide(wall, 30, reducedMotion: true);
      v.zoom(30, reducedMotion: true, forceRestore: true);
      expect(v.hasHidden, false);
    },
  );

  for (final furniture in [false, true]) {
    testWidgets(
      'shake hides ${furniture ? 'furniture and shadows' : 'one wall'} until zoom out',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        final room = world.volumes.single;
        if (furniture) {
          expect(
            world.place(
              world.preview(
                RoomItem.bed,
                const Offset(.75, .75),
                support: world.surface(room.id, 'floor'),
              ),
            ),
            isNull,
          );
        }
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        selectRoomEditTool(tester, RoomEditTool.scissors);
        await tester.pumpAndSettle();
        selectRoomEditTool(tester, RoomEditTool.trash);
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final navigation = state.navigation as MapLookCameraController;
        final visibility = state.visibility as RoomVisibility;
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final wall = world.surface(room.id, 'wall-0-0')!;
        final entity = furniture ? world.entities.values.last : room;
        navigation.animateLookAt(
          furniture
              ? entity.frame.point(entity.object.region.bounds.center, .15)
              : wall.frame.point(const Offset(.75, .5)),
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        final before = world.encode();
        final prefix = furniture ? '${entity.id}/' : '${room.id}/${wall.key}/';
        final original = scene.meshes.firstWhere(
          (m) => m.id.startsWith(prefix),
        );
        final geometry = original.geometry;
        // Zooming in does not hide anything.
        navigation.animateDistance(navigation.distance * .8);
        await tester.pumpAndSettle();
        expect(
          scene.meshes.firstWhere((m) => m.id == original.id).material.opacity,
          1,
        );
        await shakeCamera(tester);
        await tester.pumpAndSettle();
        expect(visibility.hasHidden, true);
        final hidden = scene.meshes.firstWhere((m) => m.id == original.id);
        expect(hidden.material.opacity, 0);
        expect(hidden.visible, false);
        expect(hidden.geometry, same(geometry));
        if (furniture) {
          expect(
            scene.meshes
                .where((m) => m.id.startsWith('@blob/${entity.id}/'))
                .every((m) => !m.visible),
            true,
          );
        } else {
          expect(
            scene.meshes
                .where(
                  (m) =>
                      m.id.startsWith('${room.id}/wall-') &&
                      !m.id.startsWith(prefix),
                )
                .every((m) => m.material.opacity == 1),
            true,
          );
        }
        expect(world.encode(), before);
        await screenshot(tester, furniture ? 'shake-furniture' : 'shake-wall');
        final zoom = await tester.createGesture(
          kind: PointerDeviceKind.trackpad,
        );
        final at = tester.getCenter(find.byKey(const Key('room-world')));
        await zoom.panZoomStart(at);
        await zoom.panZoomUpdate(at, scale: .8);
        await zoom.panZoomEnd();
        await tester.pumpAndSettle();
        expect(visibility.hasHidden, false);
        expect(
          scene.meshes.firstWhere((m) => m.id == original.id).material.opacity,
          1,
        );
        expect(
          scene.meshes.firstWhere((m) => m.id == original.id).visible,
          true,
        );
        expect(world.encode(), before);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Build and Select fade walls with zoom; Trash accepts edit shakes',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final nav = state.navigation as MapLookCameraController;
      final hidden = state.visibility as RoomVisibility;
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final wall = world.surface(world.volumes.single.id, 'wall-0-0')!;
      final center = wall.frame.point(const Offset(.75, .5));
      nav.animateLookAt(center, preserveHeight: true);
      nav.animateDistance(.6);
      await tester.pumpAndSettle();
      double opacity() => scene.meshes
          .firstWhere((m) => m.id.startsWith('${wall.owner}/${wall.key}/'))
          .material
          .opacity;
      expect(opacity(), inInclusiveRange(.05, .99));
      nav.animateDistance(4.8);
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      nav.animateLookAt(center, preserveHeight: true);
      nav.animateDistance(.6);
      await tester.pumpAndSettle();
      expect(opacity(), inInclusiveRange(.05, .99));
      final selection = state.selection as RoomSelection;
      expect(
        selection.hovered,
        isNot((kind: SelectionKind.surface, id: '${wall.owner}/${wall.key}')),
      );
      nav.animateDistance(4.8);
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      for (final toggle in [null, 'Build controls', 'Properties']) {
        if (toggle != null) await tester.tap(find.byTooltip(toggle));
        nav.animateLookAt(center, preserveHeight: true);
        await tester.pumpAndSettle();
        await shakeCamera(tester);
        await tester.pumpAndSettle();
        expect(hidden.hasHidden, false);
      }
      selectRoomEditTool(tester, RoomEditTool.scissors);
      await tester.pumpAndSettle();
      selectRoomEditTool(tester, RoomEditTool.trash);
      nav.animateLookAt(center, preserveHeight: true);
      await tester.pumpAndSettle();
      await shakeCamera(tester);
      await tester.pumpAndSettle();
      expect(hidden.hasHidden, true);
      await tester.tap(find.byTooltip('Build controls'));
      await tester.pumpAndSettle();
      expect(hidden.hasHidden, false);
      expect(opacity(), 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('zoom switches the reticle from the wall to a friend inside', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Properties'));
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
    final nav = state.navigation as MapLookCameraController;
    final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
    final selection = state.selection as RoomSelection;
    const friend = (kind: SelectionKind.friend, id: 'friend-1');
    nav.restorePose(
      lookAt: selection.center(friend, world, scene)!,
      distance: 4.8,
      yaw: -math.pi / 2,
    );
    nav.configureView(orthographic: true, pitch: .1);
    nav.animateLookAt(
      selection.center(friend, world, scene)!,
      preserveHeight: true,
    );
    await tester.pumpAndSettle();
    final wall = selection.hovered;
    expect(wall?.kind, SelectionKind.surface);
    expect(wall!.id, contains('/wall-'));
    nav.animateDistance(.6);
    await tester.pumpAndSettle();
    expect(selection.hovered, friend);
    final body = scene.meshById('@friend/friend-1/body')!;
    expect(body.visible, true);
    expect(body.material.opacity, 1);
    expect(body.selectionGlow, 0);
    nav.animateDistance(4.8);
    await tester.pumpAndSettle();
    expect(selection.hovered, wall);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ordinary pan and focused drawing do not hide walls', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    final visibility =
        (tester.state(find.byType(RoomBuilderView)) as dynamic).visibility
            as RoomVisibility;
    final view = find.byKey(const Key('room-world'));
    await tester.drag(view, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(visibility.hasHidden, false);
    selectRoomEditTool(tester, RoomEditTool.scissors);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(view));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(tester.getCenter(view));
    await tester.pumpAndSettle();
    await shakeCamera(tester);
    await tester.pumpAndSettle();
    expect(visibility.hasHidden, false);
    await tester.pumpWidget(const SizedBox());
  });
}
