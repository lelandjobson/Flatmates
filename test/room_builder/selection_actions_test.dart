import 'package:flatmates/ui/rotation_gizmo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flatmates/room_builder/ui_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/selection_actions.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/ui/game/control_set_switcher.dart';
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;
import 'move_test.dart' show world, furniture;
import 'view_test.dart' show app, screenshot;

void main() {
  setUpAll(loadScreenshotFonts);
  testWidgets(
    'actions keep fixed offsets from each entity as it moves, resizes and changes type',
    (tester) async {
      final positions = [
        const Offset(40, 70),
        const Offset(200, 220),
        const Offset(355, 420),
      ];
      for (final objectCenter in positions) {
        for (final extent in [20.0, 120.0, 300.0]) {
          for (final furniture in [true, false]) {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: SizedBox.expand(
                    child: RoomSelectionActions(
                      center: objectCenter,
                      bounds: Rect.fromCenter(
                        center: objectCenter,
                        width: extent,
                        height: extent,
                      ),
                      availableBounds: const Rect.fromLTWH(0, 0, 400, 500),
                      onMove: () {},
                      onRotate: furniture ? () {} : null,
                      onDelete: furniture ? () {} : null,
                      moveActive: false,
                      style: RoomUiTheme()[RoomPanelKind.actions],
                    ),
                  ),
                ),
              ),
            );
            final offsets = {
              'move': const Offset(0, -RoomSelectionActions.radialDistance),
              if (furniture)
                'rotate': const Offset(RoomSelectionActions.radialDistance, 0),
              if (furniture)
                'delete': const Offset(0, RoomSelectionActions.radialDistance),
            };
            for (final entry in offsets.entries) {
              final button = find.byKey(ValueKey('selection-${entry.key}'));
              expect(tester.getCenter(button), objectCenter + entry.value);
              expect(
                tester.getSize(button),
                const Size.square(RoomSelectionActions.buttonSize),
              );
            }
            expect(tester.takeException(), isNull);
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('selected object actions move, cancel and delete at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = world();
      final desk = furniture(w, RoomItem.desk, const Offset(.7, .9));
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      final selection = state.selection as RoomSelection;
      final target = (kind: SelectionKind.object, id: desk.id);
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      selection.select(target);
      await tester.pumpAndSettle();
      final menu = find.byKey(const Key('selection-actions'));
      final move = find.byKey(const Key('selection-move'));
      final delete = find.byKey(const Key('selection-delete'));
      final rotate = find.byKey(const Key('selection-rotate'));
      final initialRects = {
        for (final finder in [move, rotate, delete])
          finder: tester.getRect(finder),
      };
      Offset entityAnchor() => scene.camera!.projectToScreen(
        selection.center(target, w, scene)!,
        size,
      )!;
      final oldAnchor = entityAnchor();
      expect(
        tester.getCenter(move),
        oldAnchor - const Offset(0, RoomSelectionActions.radialDistance),
      );
      final cameraTarget = scene.camera!.target.clone();
      state.navigation.animateLookAt(
        cameraTarget + Vector3(.04, 0, .03),
        preserveHeight: true,
      );
      await tester.pumpAndSettle();
      final delta = entityAnchor() - oldAnchor;
      expect(delta.distance, greaterThan(.1));
      for (final entry in initialRects.entries) {
        final actual = tester.getRect(entry.key);
        expect(
          (actual.center - entry.value.center - delta).distance,
          lessThan(1e-6),
        );
        expect(
          tester.getSize(entry.key),
          const Size.square(RoomSelectionActions.buttonSize),
        );
      }
      state.navigation.animateLookAt(cameraTarget, preserveHeight: true);
      await tester.pumpAndSettle();
      await screenshot(tester, 'actions-before-${size.width.toInt()}');
      expect(move.hitTestable(), findsOneWidget);
      expect(delete.hitTestable(), findsOneWidget);
      expect(rotate.hitTestable(), findsOneWidget);
      expect(
        tester.getCenter(rotate).dx,
        greaterThan(tester.getCenter(move).dx),
      );
      expect(
        tester.getCenter(rotate).dy,
        greaterThan(tester.getCenter(move).dy),
      );
      expect(
        tester.getCenter(delete).dy,
        greaterThan(tester.getCenter(rotate).dy),
      );
      for (final finder in [move, rotate, delete]) {
        expect(
          tester.widget<IconButton>(finder).style!.shape!.resolve({}),
          isA<CircleBorder>(),
        );
      }
      await tester.tap(rotate);
      await tester.pumpAndSettle();
      expect(w.entities[desk.id]!.quarterTurns, 0);
      expect(find.byType(RotationGizmo), findsOneWidget);
      tester
          .widget<RotationGizmo>(find.byType(RotationGizmo))
          .onRotationChanged(37.5);
      await tester.pump();
      expect(w.entities[desk.id]!.alignment, 0);
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), true);
      tester.widget<RotationGizmo>(find.byType(RotationGizmo)).onDismiss();
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: menu, matching: find.byType(Text)),
        findsNothing,
      );
      expect((Offset.zero & size).contains(tester.getRect(menu).topLeft), true);
      expect(
        (Offset.zero & size).contains(tester.getRect(menu).bottomRight),
        true,
      );
      await screenshot(tester, 'selection-actions-${size.width.toInt()}');
      final before = w.encode();
      final originalPositions = {
        for (final m in scene.meshes.where(
          (m) => m.id.startsWith('${desk.id}/'),
        ))
          m.id: m.position.clone(),
      };
      await tester.tap(move);
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      for (final m in scene.meshes.where(
        (m) => m.id.startsWith('@move/${desk.id}/'),
      )) {
        expect(
          (m.position - originalPositions[m.id.substring(6)]!).length,
          lessThan(1e-8),
        );
      }
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), true);
      expect(
        tester.widget<RoomFocusReticle>(find.byType(RoomFocusReticle)).hidden,
        true,
      );
      final cameraBeforePan = scene.camera!.target.clone();
      final pan = await tester.startGesture(
        size.center(Offset.zero) - const Offset(50, 0),
      );
      await pan.moveBy(const Offset(25, 0));
      await tester.pump();
      await pan.moveBy(const Offset(15, 0));
      await tester.pump();
      await pan.up();
      await tester.pumpAndSettle();
      expect(
        (scene.camera!.target - cameraBeforePan).length,
        greaterThan(.001),
      );
      final held = scene.meshes.firstWhere(
        (m) => m.id.startsWith('@move/${desk.id}/'),
      );
      final displacement =
          held.position - originalPositions[held.id.substring(6)]!;
      expect(displacement.y, closeTo(0, 1e-8));
      expect(displacement.length, greaterThan(.001));
      expect(w.encode(), before);
      final destination =
          desk.object.region.bounds.center +
          Offset(displacement.x, -displacement.z);
      // Confirm away from the reticle: the existing preview is the destination.
      await tester.tapAt(
        const Offset(80, 180),
        kind: size.width > size.height
            ? PointerDeviceKind.mouse
            : PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      expect(
        (w.entities[desk.id]!.object.region.bounds.center - destination)
            .distance,
        lessThan(.08),
      );
      expect(selection.selected, target);
      expect(menu, findsOneWidget);
      expect(
        tester.widget<RoomFocusReticle>(find.byType(RoomFocusReticle)).hidden,
        false,
      );
      final toolbar = tester.widget<ControlSetSwitcher>(
        find.byType(ControlSetSwitcher),
      );
      expect(toolbar.sets[toolbar.selectedIndex!].label, 'Properties');
      final moved = w.encode();
      await tester.tap(move);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('selection-cancel-move')), findsNothing);
      expect(find.byTooltip('Place'), findsNothing);
      expect(move.hitTestable(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(w.encode(), moved);
      expect(selection.selected, target);
      await tester.tap(move);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(selection.selected, target);
      expect(w.encode(), moved);
      // Drag the action itself; the gesture must survive the moving preview.
      // This exercise targets a free floor point; wall projection has its own
      // reticle/carry coverage and can intercept this ray on narrow screens.
      w.wallAlignment.value = false;
      final dragStart = tester.getCenter(move) + const Offset(25, 0);
      final drag = await tester.startGesture(tester.getCenter(move));
      await drag.moveTo(dragStart);
      await tester.pump();
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), true);
      final grab = scene.camera!.intersectGround(dragStart, size)!;
      final initialCenter = w.entities[desk.id]!.frame.point(
        w.entities[desk.id]!.object.region.bounds.center,
      );
      final dragDestination = Vector3(.7, 0, -.9);
      final dragEnd = scene.camera!.projectToScreen(
        grab + dragDestination - initialCenter,
        size,
      )!;
      await drag.moveTo(dragEnd);
      await tester.pump();
      expect(w.encode(), moved);
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        (w.entities[desk.id]!.object.region.bounds.center -
                const Offset(.7, .9))
            .distance,
        lessThan(.08),
      );
      final button = tester.widget<IconButton>(move);
      expect(
        button.style!.backgroundColor!.resolve({}),
        w.uiTheme[RoomPanelKind.actions].color,
      );
      expect(
        button.style!.foregroundColor!.resolve({}),
        w.uiTheme[RoomPanelKind.actions].foreground,
      );
      await screenshot(tester, 'move-actions-${size.width.toInt()}');
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(w.entities.containsKey(desk.id), false);
      expect(selection.selected, isNull);
      expect(menu, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('deletion rejection preserves selection and its actions', (
    tester,
  ) async {
    final w = world();
    final desk = furniture(w, RoomItem.desk, const Offset(.7, .9));
    w.activatePaperEconomy();
    w.paper!.spaces[desk.id]!.paper['white'] = 1;
    await tester.pumpWidget(app(w));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Properties'));
    await tester.pumpAndSettle();
    final selection =
        (tester.state(find.byType(RoomBuilderView)) as dynamic).selection
            as RoomSelection;
    final target = (kind: SelectionKind.object, id: desk.id);
    selection.select(target);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('selection-delete')));
    await tester.pumpAndSettle();
    expect(w.entities.containsKey(desk.id), true);
    expect(selection.selected, target);
    expect(find.text('Empty the work area first'), findsOneWidget);
    expect(find.byKey(const Key('selection-actions')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets(
      'panning carries the friend at the hidden reticle; a $kind tap anywhere confirms that preview',
      (tester) async {
        const size = Size(390, 844);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = world();
        expect(w.moveFriend('friend-1', const Offset(.75, .75)), isNull);
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final selection = state.selection as RoomSelection;
        expect(selection.filters, {
          SelectionKind.object,
          SelectionKind.friend,
          SelectionKind.surface,
        });
        expect(find.byKey(const Key('selection-filter')), findsNothing);
        const target = (kind: SelectionKind.friend, id: 'friend-1');
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        state.navigation.animateLookAt(
          selection.center(target, w, scene)!,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        await screenshot(tester, 'friend-hover-ready');
        expect(selection.hovered, target);
        expect(selection.selected, isNull);
        final move = find.byKey(const Key('selection-move'));
        final thought = find.byKey(const Key('friend-alert-friend-1'));
        expect(move.hitTestable(), findsOneWidget);
        expect(thought, findsOneWidget);
        expect(tester.getRect(move).overlaps(tester.getRect(thought)), false);
        expect(
          tester.getCenter(thought).dx,
          greaterThan(tester.getCenter(move).dx),
        );
        await screenshot(tester, 'friend-combined-controls-${kind.name}');
        final mouse = TestGesture(
          dispatcher: tester.sendEventToBinding,
          kind: PointerDeviceKind.mouse,
          device: 7,
          pointer: 1000,
        );
        await mouse.addPointer(location: const Offset(20, 140));
        await mouse.moveTo(
          scene.camera!.projectToScreen(
            selection.center(target, w, scene)!,
            size,
          )!,
        );
        await tester.pump();
        expect(selection.hovered, target);
        // Crossing from the geometry onto its action must keep the action alive.
        final bounds = projectedBounds(target, w, scene, scene.camera!, size)!;
        final actionCenter = tester.getCenter(move);
        await mouse.moveTo(Offset(bounds.right + 5, actionCenter.dy));
        await tester.pump();
        expect(move.hitTestable(), findsOneWidget);
        await mouse.moveTo(tester.getCenter(move));
        await tester.pump();
        expect(move.hitTestable(), findsOneWidget);
        await mouse.removePointer();
        final before = w.encode();
        await tester.tap(move);
        await tester.pumpAndSettle();
        expect(w.encode(), before);
        expect(
          tester
              .widget<AnimatedScale>(
                find.byKey(const Key('room-reticle-scale')),
              )
              .scale,
          0,
        );
        final cameraBefore = scene.camera!.target.clone();
        final pan = await tester.startGesture(const Offset(80, 240));
        await pan.moveBy(const Offset(-25, 0));
        await tester.pump();
        await pan.moveBy(const Offset(-20, 0));
        await tester.pump();
        await pan.up();
        await tester.pumpAndSettle();
        expect((scene.camera!.target - cameraBefore).length, greaterThan(.01));
        expect(w.encode(), before);
        final held = scene.meshes.singleWhere(
          (m) => m.id == '@move/@friend/friend-1/body',
        );
        final lo = held.geometry.vertices.first.clone(), hi = lo.clone();
        for (final v in held.geometry.vertices) {
          for (var i = 0; i < 3; i++) {
            if (v[i] < lo[i]) lo[i] = v[i];
            if (v[i] > hi[i]) hi[i] = v[i];
          }
        }
        final center = scene.camera!.projectToScreen(
          held.transformMatrix.transformed3((lo + hi) * .5),
          size,
        )!;
        expect((center - size.center(Offset.zero)).distance, lessThan(1));
        await screenshot(tester, 'friend-carried-at-reticle');
        final Vector3 original =
            state.friendSimulation.actors['friend-1'].body.position;
        final destination =
            w.friends['friend-1']!.position +
            Offset(
              held.position.x - original.x,
              -(held.position.z - original.z),
            );
        final confirmation = kind == PointerDeviceKind.mouse
            ? const Offset(80, 180)
            : const Offset(300, 230);
        expect((confirmation - center).distance, greaterThan(100));
        await tester.tapAt(confirmation, kind: kind);
        await tester.pumpAndSettle();
        expect(
          (w.friends['friend-1']!.position - destination).distance,
          lessThan(.01),
        );
        expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
        expect(
          tester
              .widget<AnimatedScale>(
                find.byKey(const Key('room-reticle-scale')),
              )
              .scale,
          1,
        );
        expect(find.byKey(const Key('selection-filter')), findsNothing);
        expect(selection.filters, {
          SelectionKind.object,
          SelectionKind.friend,
          SelectionKind.surface,
        });
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
