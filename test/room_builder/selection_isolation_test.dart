import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/mesh_edits.dart';
import 'package:flatmates/room_builder/grid_dots.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/presentation.dart'
    show faceSpacing, faceInkOffset;
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app, screenshot;
import 'global_focus_test.dart' show painter;
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flatmates/ui/game/view_crosshair.dart';
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final furniture in [false, true]) {
    testWidgets(
      'Select previews and retains a zoomable grid for ${furniture ? 'furniture' : 'walls'}',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.friends.clear();
        world.fadeNearbyObjects.value = false;
        world.place(
          world.preview(
            furniture ? RoomItem.floor : RoomItem.square,
            const Offset(.75, .75),
          ),
        );
        final floor = world.surface(world.volumes.single.id, 'floor')!;
        if (furniture) {
          expect(
            world.place(
              world.preview(
                RoomItem.desk,
                const Offset(.75, .75),
                support: floor,
              ),
            ),
            isNull,
          );
        }
        final wall = furniture ? null : world.surface(floor.owner, 'wall-0-0')!;
        final owner = furniture
            ? world.entities.values
                  .singleWhere((e) => e.item == RoomItem.desk)
                  .id
            : floor.owner;
        final target = furniture
            ? Vector3(.75, RoomItem.desk.height + .015, -.75)
            : wall!.frame.point(const Offset(.75, .5));
        world.friends.clear();
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        void zoom(double distance) {
          state.navigation.restorePose(
            lookAt: target,
            distance: distance,
            yaw: -math.pi / 2,
          );
          state.navigation.followLookAt(target);
        }

        zoom(2.8);
        await tester.pumpAndSettle();
        final dots = state.gridDots as RoomGridDots;
        expect(state.globalFocus, false);
        expect(
          dots.layers.expand((l) => l.points),
          isNotEmpty,
          reason: 'Current Select mode must preview the tool grid',
        );
        await screenshot(
          tester,
          'context-grid-${furniture ? 'furniture' : 'wall'}',
        );
        final view = find.byKey(const Key('room-world'));
        final tap = tester.getCenter(view) + const Offset(90, -70);
        await tester.tapAt(tap);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(tap);
        await tester.pumpAndSettle();
        expect(state.globalFocus, true);
        final surface = state.focus as RoomSurface;
        expect(surface.owner, owner);
        expect(surface.key, furniture ? startsWith('@mesh/') : 'wall-0-0');
        final initialCount = dots.layers.expand((l) => l.points).length;
        zoom(.6);
        await tester.pumpAndSettle();
        expect(
          dots.layers.expand((l) => l.points).length,
          greaterThan(initialCount),
        );
        expect((state.focus as RoomSurface).key, surface.key);
        zoom(7);
        await tester.pumpAndSettle();
        expect(
          dots.layers.expand((l) => l.points),
          isNotEmpty,
          reason: 'Isolated surfaces retain their grid even at wider zoom',
        );
        await tester.tap(find.byKey(const Key('exit-isolation')));
        await tester.pumpAndSettle();
        expect(dots.layers, isEmpty);
        zoom(5);
        await tester.pumpAndSettle();
        expect(
          dots.layers.expand((l) => l.points),
          isNotEmpty,
          reason:
              'Preview grids remain visible beyond the previous 3-unit range',
        );
        zoom(7);
        await tester.pump();
        expect(dots.layers, isNotEmpty);
        expect(dots.animating, true);
        await tester.pump(const Duration(milliseconds: 100));
        expect(dots.layers.every((l) => l.opacity > 0 && l.opacity < 1), true);
        await tester.pumpAndSettle();
        expect(dots.layers, isEmpty);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'selection isolates a wall, cuts it, pans empty space and pinches without exiting at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = RoomBuilderController();
        addTearDown(w.dispose);
        w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
        w.friends.clear();
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('catalog-scissors')), findsNothing);
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('selection-filter')), findsNothing);
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final wall = w.surface(w.volumes.single.id, 'wall-0-0')!;
        state.navigation.restorePose(
          lookAt: wall.frame.point(const Offset(.75, .5)),
          distance: 2.8,
          yaw: -math.pi / 2,
        );
        await tester.pumpAndSettle();
        final camera = tester
            .widget<SceneView>(find.byType(SceneView))
            .scene
            .camera!;
        final view = find.byKey(const Key('room-world'));
        Offset at(Offset p) => camera.projectToScreen(
          wall.frame.point(p, faceInkOffset(camera, wall.frame)),
          size,
        )!;
        final pointer = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await pointer.addPointer(location: at(const Offset(.7, .5)));
        await pointer.moveTo(at(const Offset(.75, .5)));
        await tester.pumpAndSettle();
        expect((state.selection as RoomSelection).hovered, (
          kind: SelectionKind.surface,
          id: '${wall.owner}/${wall.key}',
        ));
        expect(
          tester
              .widget<SceneView>(find.byType(SceneView))
              .scene
              .meshes
              .where((m) => m.id.startsWith('${wall.owner}/${wall.key}/'))
              .every((m) => m.selectionGlow > 0),
          true,
        );
        expect(find.byKey(const Key('hover-outline')), findsNothing);
        await pointer.removePointer();
        await tester.tapAt(at(const Offset(.75, .5)));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at(const Offset(.75, .5)));
        await tester.pumpAndSettle();
        expect(state.globalFocus, true);
        expect(
          find.byKey(const Key('isolation-cut')).hitTestable(),
          findsOneWidget,
        );
        final step = faceSpacing(camera, size, wall.frame);
        final contour = [
          Offset(step, step),
          Offset(step * 2, step),
          Offset(step * 2, step * 2),
          Offset(step, step * 2),
          Offset(step, step),
        ];
        final cutting = await tester.startGesture(at(contour.first));
        for (final point in contour.skip(1)) {
          await cutting.moveTo(at(point));
          await tester.pump(const Duration(milliseconds: 40));
        }
        await cutting.up();
        await tester.pumpAndSettle();
        expect(w.marks, hasLength(1));
        expect(w.marks.single.face, wall.key);
        expect(w.marks.single.cut, true);
        final before = camera.target.clone();
        final blank = const Offset(80, 170);
        final drag = await tester.startGesture(blank);
        await drag.moveBy(const Offset(30, 0));
        await tester.pump();
        await drag.moveBy(const Offset(30, 0));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect((camera.target - before).length, greaterThan(.01));
        expect(w.marks, hasLength(1));
        final distance = state.navigation.distance as double;
        final center = tester.getCenter(view);
        final a = await tester.startGesture(
          center - const Offset(50, 0),
          pointer: 3,
        );
        final b = await tester.startGesture(
          center + const Offset(50, 0),
          pointer: 4,
        );
        await tester.pump();
        await a.moveTo(center - const Offset(75, 0));
        await b.moveTo(center + const Offset(75, 0));
        await tester.pump();
        await a.up();
        await b.up();
        await tester.pumpAndSettle();
        expect(state.globalFocus, true);
        expect(state.navigation.distance, isNot(closeTo(distance, .001)));
        expect(w.marks, hasLength(1));
        await screenshot(tester, 'selection-isolation-${size.width.toInt()}');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(state.globalFocus, false);
        expect(find.byKey(const Key('isolation-cut')), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  for (final subject in ['desk', 'floor', 'partition']) {
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      testWidgets(
        'reticle isolates $subject and grows consistently with $kind',
        (tester) async {
          final w = RoomBuilderController();
          addTearDown(w.dispose);
          w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
          final floor = w.surface(w.volumes.single.id, 'floor')!;
          if (subject != 'friend') w.friends.clear();
          if (subject == 'desk') {
            expect(
              w.place(
                w.preview(
                  RoomItem.desk,
                  const Offset(.75, .75),
                  support: floor,
                ),
              ),
              isNull,
            );
          } else if (subject == 'partition') {
            w.place(w.preview(RoomItem.square, const Offset(2.25, .75)));
            final first = w.volumes.first;
            final seam = w.baseSurface(first.id, w.sharedWalls(first).single)!;
            final point = seam.frame.point(
              Offset(seam.frame.region.bounds.width / 2, 0),
            );
            expect(
              w.place(w.preview(RoomItem.partition, Offset(point.x, -point.z))),
              isNull,
            );
          }
          await tester.pumpWidget(app(w));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Properties'));
          await tester.pumpAndSettle();
          final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
          final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
          final owner = subject == 'friend'
              ? '@friend/${w.friends.keys.first}'
              : subject == 'floor'
              ? floor.owner
              : w.entities.values.last.id;
          final mesh = scene.meshes.firstWhere(
            (m) =>
                m.id.startsWith('$owner/') &&
                (subject != 'floor' || m.id.startsWith('$owner/floor/')),
          );
          final center =
              mesh.geometry.vertices.reduce((a, b) => a + b) /
              mesh.geometry.vertices.length.toDouble();
          final target = mesh.transformMatrix.transformed3(center);
          final camera = scene.camera!;
          camera.setPosition(target + Vector3(0, 2, 0));
          camera.setTarget(target);
          camera.setUp(Vector3(0, 0, -1));
          camera.orthographicScale = 1.2;
          final view = find.byKey(const Key('room-world'));
          final at = tester.getCenter(view);
          final away = at + const Offset(130, -85);
          expect(painter(tester).progress, 0);
          await tester.tapAt(away, kind: kind);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tapAt(away, kind: kind);
          await tester.pump();
          expect(
            tester
                .widget<RoomFocusReticle>(find.byType(RoomFocusReticle))
                .hidden,
            false,
          );
          expect(painter(tester).progress, 0);
          await tester.pump(const Duration(milliseconds: 75));
          expect(
            painter(tester).progress,
            closeTo(Curves.easeInOutCubic.transform(.25), .001),
          );
          await tester.pump(const Duration(milliseconds: 225));
          expect(painter(tester).progress, 1);
          expect(
            painter(tester).rectFor(tester.getSize(view)),
            (Offset.zero & tester.getSize(view)).deflate(6),
          );
          await tester.pumpAndSettle();
          expect(state.globalFocus, true);
          expect((state.focus as RoomSurface).owner, owner);
          expect(find.byKey(const Key('isolation-cut')), findsOneWidget);
          expect(find.byKey(const Key('selection-move')), findsNothing);
          final own = scene.meshes.where((m) => meshOwner(m) == owner);
          expect(own.any((m) => m.material.opacity == 1), true);
          if (subject == 'desk' || subject == 'friend') {
            expect((state.focus as RoomSurface).key, startsWith('@mesh/'));
          } else if (subject == 'floor') {
            expect((state.focus as RoomSurface).key, 'floor');
          }
          if (subject == 'desk') {
            final bounds = (state.focus as RoomSurface).frame.region.bounds
                .deflate(.001);
            final dots = state.gridDots as RoomGridDots;
            expect(
              dots.layers.expand((l) => l.points).where(bounds.contains).length,
              greaterThanOrEqualTo(6),
              reason: 'Furniture must have usable interior snap dots',
            );
          }
          final exit = find.byKey(const Key('exit-isolation'));
          expect(exit, findsOneWidget);
          expect(tester.getTopLeft(exit), const Offset(8, 8));
          expect(
            find.descendant(
              of: find.byKey(const Key('room-menu-panel')),
              matching: exit,
            ),
            findsNothing,
          );
          expect(
            tester
                .getRect(exit)
                .overlaps(tester.getRect(find.text('devtools'))),
            false,
          );
          Future<void> doubleTap(Offset point) async {
            await tester.tapAt(point, kind: kind);
            await tester.pump(const Duration(milliseconds: 60));
            await tester.tapAt(point, kind: kind);
            await tester.pumpAndSettle();
          }

          await doubleTap(at);
          expect(
            state.globalFocus,
            true,
            reason: 'Double tapping the focused object keeps focus',
          );
          if (subject != 'friend') {
            final cursor = find.byKey(const Key('focus-operation-cursor'));
            final pos = at + const Offset(24, 12);
            if (kind == PointerDeviceKind.mouse) {
              final pointer = TestGesture(
                dispatcher: tester.sendEventToBinding,
                kind: kind,
                device: 7,
                pointer: 1000,
              );
              await pointer.addPointer(location: pos);
              await pointer.moveTo(pos + const Offset(1, 0));
              await tester.pump();
              expect(
                tester.widget<ViewCrosshair>(cursor).position,
                pos + const Offset(1, 0),
              );
              final region = find
                  .ancestor(of: view, matching: find.byType(MouseRegion))
                  .first;
              expect(
                tester.widget<MouseRegion>(region).cursor,
                SystemMouseCursors.none,
              );
              await screenshot(tester, 'focus-circular-cursor-$subject');
              await pointer.moveTo(const Offset(790, 590));
              await pointer.removePointer();
              await tester.pump();
              expect(cursor, findsNothing);
            } else {
              final pointer = await tester.startGesture(pos, kind: kind);
              await tester.pump();
              expect(tester.widget<ViewCrosshair>(cursor).position, pos);
              await pointer.cancel();
              await tester.pumpAndSettle();
              expect(cursor, findsNothing);
            }
            expect(painter(tester).progress, 1);
            expect(
              painter(tester).rectFor(tester.getSize(view)),
              (Offset.zero & tester.getSize(view)).deflate(6),
            );
          }
          await screenshot(tester, 'isolated-$subject-${kind.name}');
          await tester.tap(exit);
          await tester.pumpAndSettle();
          expect(state.globalFocus, false);
          expect(exit, findsNothing);
          expect(find.byTooltip('Friends'), findsNothing);
          await doubleTap(away);
          expect(state.globalFocus, true, reason: 'Reenter after the X');
          await doubleTap(const Offset(80, 150));
          expect(
            state.globalFocus,
            false,
            reason: 'Background double tap exits after using the X',
          );
          await doubleTap(away);
          expect(state.globalFocus, true);
          await doubleTap(const Offset(80, 150));
          expect(
            state.globalFocus,
            false,
            reason: 'Repeated background dismissal still works',
          );
          expect(w.marks, isEmpty);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
