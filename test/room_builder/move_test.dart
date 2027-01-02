import 'dart:math' as math;
import 'editing_helpers.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

RoomBuilderController world() {
  final w = RoomBuilderController();
  addTearDown(w.dispose);
  for (final p in [const Offset(.75, .75), const Offset(2.25, .75)]) {
    expect(w.place(w.preview(RoomItem.square, p)), isNull);
  }
  expect(w.moveFriend('friend-1', const Offset(.3, .3)), isNull);
  w.fadeNearbyObjects.value = false;
  w.showGraph.value = false;
  return w;
}

RoomEntity furniture(
  RoomBuilderController w,
  RoomItem item,
  Offset p, {
  RoomSurface? support,
}) {
  expect(
    w.place(
      w.preview(
        item,
        p,
        support: support ?? w.surface(w.volumes.first.id, 'floor'),
        snap: false,
      ),
    ),
    isNull,
  );
  return w.entities.values.last;
}

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'rotation carries supported furniture and preserves undo, stock and saves',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.7, .9));
      final pillow = furniture(
        w,
        RoomItem.pillow,
        const Offset(.7, 1.1),
        support: w.surface(bed.id, 'top'),
      );
      final before = w.encode(), stock = Map.of(w.stock);
      expect(w.rotateFurniture(bed.id), isNull);
      final turned = w.entities[bed.id]!;
      final child = w.entities[pillow.id]!;
      expect(turned.quarterTurns, 1);
      expect(turned.object.region.bounds.width, closeTo(.7, 1e-9));
      expect(
        turned.object.region.bounds.center,
        bed.object.region.bounds.center,
      );
      expect(
        (child.object.region.bounds.center - const Offset(.5, .9)).distance,
        lessThan(1e-8),
      );
      expect(child.quarterTurns, 1);
      expect(child.support, bed.id);
      expect(child.frame.origin.y, pillow.frame.origin.y);
      expect(w.stock, stock);
      final after = w.encode();
      final loaded = RoomBuilderController.fromJson(jsonDecode(after));
      addTearDown(loaded.dispose);
      expect(loaded.encode(), after);
      w.history(false);
      expect(w.encode(), before);
      w.history(true);
      expect(w.encode(), after);
      for (var i = 0; i < 3; i++) {
        expect(w.rotateFurniture(bed.id), isNull);
      }
      expect(w.entities[bed.id]!.quarterTurns, 0);
      expect(
        (w.entities[pillow.id]!.object.region.bounds.center -
                pillow.object.region.bounds.center)
            .distance,
        lessThan(1e-8),
      );
    },
  );

  test(
    'free rotation can relocate a bed with its pillow and survives history',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.22, .9));
      final pillow = furniture(
        w,
        RoomItem.pillow,
        const Offset(.22, 1.1),
        support: w.surface(bed.id, 'top'),
      );
      final before = w.encode(), stock = Map.of(w.stock);
      final invalid = w.previewMove(
        bed.id,
        const Offset(.22, .9),
        support: w.surface(w.volumes.first.id, 'floor'),
        snap: false,
        alignment: math.pi / 2,
      );
      expect(invalid.valid, false);
      expect(w.moveFurniture(bed.id, invalid), isNotNull);
      expect(w.encode(), before);
      const angle = .6544984694978736; // 37.5 degrees.
      final proposal = w.previewMove(
        bed.id,
        const Offset(2.2, .9),
        support: w.surface(w.volumes.last.id, 'floor'),
        snap: false,
        alignment: angle,
      );
      expect(proposal.valid, true, reason: proposal.issue);
      expect(w.encode(), before);
      expect(w.moveFurniture(bed.id, proposal), isNull);
      expect(w.entities[bed.id]!.alignment, angle);
      final child = w.entities[pillow.id]!;
      expect(child.alignment, angle);
      final expected =
          const Offset(2.2, .9) +
          Offset(-.2 * math.sin(angle), .2 * math.cos(angle));
      expect(
        (child.frame.local(
                  child.frame.point(child.object.region.bounds.center),
                ) -
                (expected - const Offset(1.98, 0)))
            .distance,
        lessThan(1e-8),
      );
      final actual = child.frame.point(child.object.region.bounds.center);
      expect((Offset(actual.x, -actual.z) - expected).distance, lessThan(1e-8));
      expect(w.stock, stock);
      final after = w.encode();
      final loaded = RoomBuilderController.fromJson(jsonDecode(after));
      addTearDown(loaded.dispose);
      expect(loaded.encode(), after);
      w.history(false);
      expect(w.encode(), before);
      w.history(true);
      expect(w.encode(), after);
    },
  );

  test(
    'rotation rejects missing support and collisions without a partial edit',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.22, .9));
      final before = w.encode();
      expect(w.rotateFurniture(bed.id), isNotNull);
      expect(w.encode(), before);
      expect(w.rotateFurniture(w.volumes.first.id), isNotNull);
      expect(w.encode(), before);
      final desk = furniture(w, RoomItem.desk, const Offset(2.2, .9));
      furniture(w, RoomItem.chair, const Offset(2.2, 1.2));
      final crowded = w.encode();
      expect(w.rotateFurniture(desk.id), isNotNull);
      expect(w.encode(), crowded);
    },
  );

  test(
    'moving furniture and its pillow preserves identity, stock, history and saves',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.7, .9));
      final pillow = furniture(
        w,
        RoomItem.pillow,
        const Offset(.7, .9),
        support: w.surface(bed.id, 'top'),
      );
      final before = w.encode(),
          stock = Map.of(w.stock),
          serial = w.toJson()['serial'];
      final childBefore = w.objectGraph.nodes[pillow.id]!.position.clone();
      final proposal = w.previewMove(
        bed.id,
        const Offset(2.2, .9),
        support: w.surface(w.volumes.last.id, 'floor'),
        snap: false,
      );
      expect(proposal.valid, true, reason: proposal.issue);
      expect(w.encode(), before);
      expect(w.moveFurniture(bed.id, proposal), isNull);
      expect(
        w.entities[bed.id]!.object.region.bounds.center,
        const Offset(2.2, .9),
      );
      expect(w.entities[pillow.id]!.support, bed.id);
      expect(
        (w.objectGraph.nodes[pillow.id]!.position -
                childBefore -
                Vector3(1.5, 0, 0))
            .length,
        lessThan(1e-6),
      );
      expect(w.stock, stock);
      expect(w.toJson()['serial'], serial);
      final moved = w.encode();
      final loaded = RoomBuilderController.fromJson(jsonDecode(moved));
      addTearDown(loaded.dispose);
      expect(loaded.encode(), moved);
      w.history(false);
      expect(w.encode(), before);
      w.history(true);
      expect(w.encode(), moved);
    },
  );

  test('invalid and stale drops leave furniture and inventory untouched', () {
    final w = world();
    final desk = furniture(w, RoomItem.desk, const Offset(.7, .9));
    final right = w.surface(w.volumes.last.id, 'floor')!;
    final valid = w.previewMove(
      desk.id,
      const Offset(2.25, .9),
      support: right,
    );
    furniture(w, RoomItem.chair, const Offset(2.25, .9), support: right);
    final before = w.encode();
    expect(w.moveFurniture(desk.id, valid), isNotNull);
    expect(w.encode(), before);
    final overFriend = w.previewMove(
      desk.id,
      const Offset(.3, .3),
      support: w.surface(w.volumes.first.id, 'floor'),
    );
    expect(overFriend.valid, false);
    expect(w.moveFurniture(desk.id, overFriend), isNotNull);
    expect(w.encode(), before);
    final outside = w.previewMove(desk.id, const Offset(8, 8));
    expect(outside.valid, false);
    expect(w.moveFurniture(desk.id, outside), isNotNull);
    expect(w.encode(), before);
    w.stock[RoomItem.desk] = 0;
    expect(
      w.previewMove(desk.id, const Offset(2.25, .35), support: right).valid,
      true,
    );
    expect(w.previewMove(w.volumes.first.id, Offset.zero).valid, false);
  });

  test('friend drops rehome, cancel activity and validate floor clearance', () {
    final w = world();
    expect(
      w.place(w.preview(RoomItem.partition, const Offset(1.5, .75))),
      isNull,
    );
    final f = w.friends['friend-1']!;
    final before = w.encode(), xp = f.experience;
    expect(w.moveFriend(f.id, const Offset(2.25, .6)), isNull);
    expect(f.homeVolume, w.volumes.last.id);
    expect(f.position, const Offset(2.25, .6));
    expect(f.activity!.kind, RoomActivity.idle);
    expect(f.experience, xp);
    final after = w.encode();
    expect(w.moveFriend(f.id, const Offset(9, 9)), isNotNull);
    expect(w.moveFriend(f.id, const Offset(.01, .01)), isNotNull);
    expect(w.moveFriend('friend-2', const Offset(.5, .5)), isNotNull);
    expect(w.encode(), after);
    w.history(false);
    expect(w.encode(), before);
    w.history(true);
    expect(w.encode(), after);
  });

  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets('Move places furniture and friends at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final w = world();
      final desk = furniture(w, RoomItem.desk, const Offset(.7, .9));
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      selectRoomEditTool(tester, RoomEditTool.scissors);
      await tester.pumpAndSettle();
      selectRoomEditTool(tester, RoomEditTool.move);
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final camera = scene.camera!;
      // Keep both pickup points above the taller Build catalog in landscape.
      camera.setTarget(Vector3(1.5, 0, -.4));
      camera.setPosition(Vector3(1.5, 5, -.4));
      camera.setUp(Vector3(0, 0, -1));
      camera.orthographicScale = 1.7 * (size.height / size.width).clamp(1, 3);
      w.showRoomColors.value = false;
      await tester.pumpAndSettle();
      final view = find.byKey(const Key('room-world'));
      final origin = tester.getTopLeft(view), viewport = tester.getSize(view);
      Offset screen(Offset p) =>
          origin + camera.projectToScreen(Vector3(p.dx, 0, -p.dy), viewport)!;
      final before = w.encode();
      final drag = await tester.startGesture(screen(const Offset(.7, .9)));
      await tester.pump();
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), true);
      await drag.moveTo(screen(const Offset(2.2, .9)));
      await tester.pump();
      expect(w.encode(), before);
      await screenshot(tester, 'move-held-${size.width.toInt()}');
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        (w.entities[desk.id]!.object.region.bounds.center -
                const Offset(2.1875, .875))
            .distance,
        lessThan(.08),
      );
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
      final friend = w.friends['friend-1']!;
      final pickup = await tester.startGesture(screen(friend.position));
      await tester.pump();
      expect(scene.meshes.any((m) => m.id.startsWith('@move/@friend/')), true);
      await pickup.moveTo(screen(const Offset(1.05, .4)));
      await tester.pump();
      await pickup.up();
      await tester.pumpAndSettle();
      expect(
        (friend.position - const Offset(1.05, .4)).distance,
        lessThan(.02),
      );
      expect(friend.activity!.kind, RoomActivity.idle);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'invalid drop, pointer cancellation and switching tools preserve the world',
    (tester) async {
      final w = world();
      final desk = furniture(w, RoomItem.desk, const Offset(.7, .9));
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      selectRoomEditTool(tester, RoomEditTool.scissors);
      await tester.pumpAndSettle();
      selectRoomEditTool(tester, RoomEditTool.move);
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene,
          view = find.byKey(const Key('room-world'));
      final camera = scene.camera!;
      camera.setTarget(Vector3(1.5, 0, -.75));
      camera.setPosition(Vector3(1.5, 5, -.75));
      camera.setUp(Vector3(0, 0, -1));
      camera.orthographicScale = 2;
      w.showRoomColors.value = false;
      await tester.pumpAndSettle();
      final origin = tester.getTopLeft(view), size = tester.getSize(view);
      final at = origin + camera.projectToScreen(Vector3(.7, 0, -.9), size)!;
      final before = w.encode();
      final drag = await tester.startGesture(at);
      await drag.moveTo(origin + const Offset(5, 5));
      await tester.pump();
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), true);
      await drag.up();
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      final cancel = await tester.startGesture(at);
      await cancel.moveBy(const Offset(25, 0));
      await tester.pump();
      await cancel.cancel();
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
      final escape = await tester.startGesture(at);
      await escape.moveBy(const Offset(25, 0));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
      await escape.up();
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      final first = await tester.startGesture(at, pointer: 1);
      await first.moveBy(const Offset(20, 0));
      await tester.pump();
      final second = await tester.startGesture(
        at + const Offset(50, 0),
        pointer: 2,
      );
      await tester.pump();
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
      await second.up();
      await first.up();
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      expect(find.byKey(const Key('edit-target-filters')), findsNothing);
      final interrupted = await tester.startGesture(at);
      await interrupted.moveBy(const Offset(25, 0));
      await tester.pump();
      selectRoomEditTool(tester, RoomEditTool.scissors);
      await tester.pump();
      expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
      await interrupted.cancel();
      await tester.pumpAndSettle();
      expect(w.entities.containsKey(desk.id), true);
      expect(w.encode(), before);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
