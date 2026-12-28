import 'package:flatmates/ui/rotation_gizmo.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/catalog.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'view_test.dart' show app, screenshot;
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/mesh.dart';

void main() {
  test('rotating changes fit, collision, rendering, saves and history', () {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
    final floor = world.surface(world.rooms.first.id, 'floor')!;
    final invalid = world.preview(
      RoomItem.desk,
      const Offset(.1875, .5),
      support: floor,
      snap: false,
    );
    expect(invalid.valid, false);
    expect(invalid.entity, isNotNull);
    final turned = world.preview(
      RoomItem.desk,
      const Offset(.1875, .5),
      support: floor,
      quarterTurns: 1,
      snap: false,
    );
    expect(turned.valid, true);
    expect(turned.entity!.object.region.bounds.width, closeTo(.25, 1e-8));
    expect(turned.entity!.object.region.bounds.height, closeTo(.48, 1e-8));
    expect(world.place(turned), isNull);
    final desk = world.entities.values.last;
    expect(desk.quarterTurns, 1);
    final top = itemMeshes(desk).singleWhere((m) => m.id.endsWith('/top'));
    for (final p in top.geometry.vertices) {
      expect(desk.object.region.contains(desk.frame.local(p)), true);
    }
    expect(
      world
          .preview(
            RoomItem.desk,
            const Offset(.5, .5),
            support: floor,
            snap: false,
          )
          .valid,
      false,
    );
    final loaded = RoomBuilderController.fromJson(jsonDecode(world.encode()));
    addTearDown(loaded.dispose);
    expect(loaded.entities[desk.id]!.quarterTurns, 1);
    world.history(false);
    expect(world.entities.containsKey(desk.id), false);
    world.history(true);
    expect(world.entities[desk.id]!.quarterTurns, 1);
    final legacy = desk.toJson()..remove('quarterTurns');
    expect(RoomEntity.fromJson(legacy).quarterTurns, 0);
  });

  test(
    'directional square furniture rotates its details and completes a full turn',
    () {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      final floor = world.surface(world.rooms.first.id, 'floor')!;
      RoomEntity chair(int turns) => world
          .preview(
            RoomItem.chair,
            const Offset(.5, .5),
            support: floor,
            quarterTurns: turns,
          )
          .entity!;
      final original = itemMeshes(chair(0)).last.geometry.vertices;
      final turned = itemMeshes(chair(1)).last.geometry.vertices;
      expect(turned, isNot(equals(original)));
      expect(itemMeshes(chair(4)).last.geometry.vertices, equals(original));
      expect(chair(4).quarterTurns, 0);
      for (final item in [
        RoomItem.door,
        RoomItem.window,
        RoomItem.column,
        RoomItem.partition,
        RoomItem.square,
      ]) {
        expect(item.placementActions, isEmpty);
      }
    },
  );

  test('missing or incompatible support retains a rejected footprint', () {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    final missing = world.preview(
      RoomItem.bed,
      const Offset(3, 4),
      quarterTurns: 1,
    );
    expect(missing.valid, false);
    expect(
      (missing.entity!.object.region.bounds.center - const Offset(3, 4))
          .distance,
      lessThan(1e-8),
    );
    expect(world.place(missing), isNotNull);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    final floor = world.surface(world.rooms.first.id, 'floor')!;
    final door = world.preview(
      RoomItem.door,
      const Offset(.75, .75),
      support: floor,
      quarterTurns: 1,
    );
    expect(door.valid, false);
    expect(door.entity!.quarterTurns, 0);
    expect(world.place(door), isNotNull);
  });

  for (final size in [const Size(320, 568), const Size(844, 390)]) {
    testWidgets(
      'invalid footprint and rotation action fit $size without placing',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        void select(RoomItem item) => tester
            .widget<RoomCatalog>(find.byType(RoomCatalog))
            .onSelected(item);
        select(RoomItem.bed);
        await tester.pumpAndSettle();
        Iterable<Mesh> footprint() => tester
            .widget<SceneView>(find.byType(SceneView))
            .scene
            .meshes
            .where((m) => m.id == '@placement-footprint');
        expect(footprint(), hasLength(1));
        expect(footprint().single.material.color, const Color(0xffed8277));
        final rotate = find.byKey(const ValueKey('placement-rotate'));
        expect(rotate.hitTestable(), findsOneWidget);
        expect(tester.getSize(rotate).shortestSide, greaterThanOrEqualTo(48));
        final rect = tester.getRect(rotate);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(size.width));
        await tester.tap(rotate);
        await tester.pumpAndSettle();
        expect(world.entities, isEmpty);
        expect(find.byType(RotationGizmo), findsOneWidget);
        tester
            .widget<RotationGizmo>(find.byType(RotationGizmo))
            .onRotationChanged(23.5);
        await tester.pump();
        expect(
          tester.widget<RotationGizmo>(find.byType(RotationGizmo)).rotationDeg,
          closeTo(23.5, 1e-8),
        );
        expect(world.entities, isEmpty);
        await screenshot(tester, 'invalid-placement-${size.width.toInt()}');
        select(RoomItem.window);
        await tester.pumpAndSettle();
        expect(rotate, findsNothing);
        expect(footprint(), hasLength(1));
        select(RoomItem.square);
        await tester.pumpAndSettle();
        expect(footprint(), isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
