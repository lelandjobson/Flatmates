import 'editing_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app;

void main() {
  for (final friend in [false, true]) {
    testWidgets(
      'moving ${friend ? 'a friend' : 'furniture'} keeps its shadow on the destination floor',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        for (final x in [.75, 2.25]) {
          expect(
            world.place(world.preview(RoomItem.square, Offset(x, .75))),
            isNull,
          );
        }
        expect(world.moveFriend('friend-1', const Offset(.3, .3)), isNull);
        expect(
          world.place(
            world.preview(
              RoomItem.desk,
              const Offset(.7, .9),
              support: world.surface(world.volumes.first.id, 'floor'),
              snap: false,
            ),
          ),
          isNull,
        );
        final desk = world.entities.values.last;
        final caster = friend ? 'friend/friend-1' : desk.id;
        final source = friend ? const Offset(.3, .3) : const Offset(.7, .9);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        selectRoomEditTool(tester, RoomEditTool.scissors);
        await tester.pumpAndSettle();
        selectRoomEditTool(tester, RoomEditTool.move);
        await tester.pumpAndSettle();
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final camera = scene.camera!;
        camera.setTarget(Vector3(1.5, 0, -.75));
        camera.setPosition(Vector3(1.5, 5, -.75));
        camera.setUp(Vector3(0, 0, -1));
        camera.orthographicScale = 1.7;
        world.showRoomColors.value = false;
        await tester.pumpAndSettle();
        final view = find.byKey(const Key('room-world'));
        Offset screen(Offset point) =>
            tester.getTopLeft(view) +
            camera.projectToScreen(
              Vector3(point.dx, 0, -point.dy),
              tester.getSize(view),
            )!;
        final before = world.encode();
        final original = scene.meshes
            .singleWhere((m) => m.id.startsWith('@blob/$caster/'))
            .blobShadow!
            .center;
        for (final cancel in [true, false]) {
          final drag = await tester.startGesture(screen(source));
          await tester.pump();
          expect(scene.meshes.any((m) => m.id.startsWith('@move/')), true);
          expect(
            scene.meshes.any((m) => m.id.startsWith('@blob/$caster/')),
            true,
          );
          await drag.moveTo(screen(const Offset(2.2, .9)));
          await tester.pump();
          final shadow = scene.meshes.singleWhere(
            (m) => m.id.startsWith('@blob/$caster/'),
          );
          final heldCenter = shadow.blobShadow!.center;
          expect(shadow.id, contains('/${world.volumes.last.id}/floor/'));
          expect(heldCenter.dx, greaterThan(2));
          expect(shadow.visible, true);
          expect(shadow.material.opacity, .38);
          expect(shadow.position.length, 0);
          final floorHeight = world
              .surface(world.volumes.last.id, 'floor')!
              .frame
              .point(Offset.zero, .012)
              .y;
          expect(
            shadow.geometry.vertices.every(
              (v) => (v.y - floorHeight).abs() < 1e-9,
            ),
            true,
          );
          expect(world.encode(), before);
          if (cancel) {
            await drag.cancel();
          } else {
            await drag.up();
          }
          await tester.pumpAndSettle();
          expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
          final resting = scene.meshes.singleWhere(
            (m) => m.id.startsWith('@blob/$caster/'),
          );
          expect(resting.blobShadow!.center, cancel ? original : heldCenter);
          expect(
            resting.id,
            contains(
              '/${cancel ? world.volumes.first.id : world.volumes.last.id}/floor/',
            ),
          );
          if (cancel) expect(world.encode(), before);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
