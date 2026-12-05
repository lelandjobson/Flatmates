import 'dart:ui' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/render_cache.dart';
import 'package:flatmates/room_builder/presentation.dart' as presentation;
import 'package:flatmates/rendering/gpu/geometry_adapter.dart';

void main() {
  test(
    'item batches preserve GPU triangles, normals, rotation and selection',
    () {
      final world = RoomBuilderController(), cache = RoomRenderCache();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final room = world.rooms.single.id;
      for (final item in [
        RoomItem.desk,
        RoomItem.chair,
        RoomItem.bed,
        RoomItem.door,
        RoomItem.window,
        RoomItem.column,
      ]) {
        final support = world.surface(
          room,
          item.isOpening ? 'wall-0-0' : 'floor',
        )!;
        for (var turns = 0; turns < 4; turns++) {
          final entity = world
              .preview(
                item,
                support.frame.region.bounds.center,
                support: support,
                quarterTurns: turns,
              )
              .entity!;
          final original = presentation
              .itemMeshes(entity)
              .map((m) => packGeometry(m.geometry))
              .toList();
          final batched = cache.itemMeshes(entity);
          expect(batched, hasLength(1));
          final mesh = batched.single;
          final packed = packGeometry(mesh.geometry);
          expect(
            packed.positions,
            original.expand((m) => m.positions).toList(),
          );
          expect(packed.normals, original.expand((m) => m.normals).toList());
          expect(packed.uvs, original.expand((m) => m.uvs).toList());
          expect(packed.colors, original.expand((m) => m.colors).toList());
          final indices = <int>[];
          var offset = 0;
          for (final part in original) {
            indices.addAll(part.indices.map((i) => i + offset));
            offset += part.positions.length ~/ 3;
          }
          expect(packed.indices, indices);
          expect(mesh.id.split('/').first, entity.id);
          expect(mesh.castsShadow, true);
          expect(mesh.material.opacity, 1);
          expect(cache.itemMeshes(entity), same(batched));
          final geometry = mesh.geometry;
          const selected = Color(0xffe07b70);
          expect(cache.itemMeshes(entity, tint: selected), same(batched));
          expect(mesh.material.color, selected);
          expect(mesh.geometry, same(geometry));
          cache.itemMeshes(entity);
          expect(mesh.material.color, presentation.roomWallColor);
          // Translucent ghosts retain separately sorted parts.
          final preview = cache.previewMeshes(entity);
          expect(preview.length, original.length);
          expect(
            preview.every((m) => !m.castsShadow && m.material.opacity == .45),
            true,
          );
        }
      }
    },
  );

  test(
    'surface geometry is reused until cuts, deletion or history change it',
    () {
      final world = RoomBuilderController(roomSide: 1),
          cache = RoomRenderCache();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      final first = world.rooms.first.id;
      world.place(world.preview(RoomItem.square, const Offset(1.5, .5)));
      RoomSurface a() => world.surface(first, 'wall-0-3')!;
      double area(RoomSurface s) => s.regions.fold(0, (n, r) => n + r.area);
      final original = cache.surfaceGeometry(a());
      expect(cache.surfaceGeometry(a()), same(original));
      final surfaces = world.surfaces;
      final volumes = world.volumeGraph;
      final rooms = world.roomGraph;
      final objects = world.objectGraph;
      expect(
        world.draw(first, a().key, [
          const Offset(.1, .1),
          const Offset(.2, .1),
        ], cut: false),
        isNull,
      );
      expect(world.marks, hasLength(1));
      expect(world.surfaces, same(surfaces));
      expect(world.volumeGraph, same(volumes));
      expect(world.roomGraph, same(rooms));
      expect(world.objectGraph, same(objects));
      expect(cache.surfaceGeometry(a()), same(original));
      final preview = world.preview(
        RoomItem.door,
        const Offset(.5, .3),
        support: a(),
      );
      expect(world.place(preview), isNull);
      final door = world.entities.values.last.id;
      expect(area(a()), lessThan(1));
      expect(cache.surfaceGeometry(a()), isNot(same(original)));
      final cut = cache.surfaceGeometry(a());
      expect(cache.surfaceGeometry(a()), same(cut));
      expect(world.delete(door), isNull);
      expect(area(a()), closeTo(1, 1e-7));
      expect(cache.surfaceGeometry(a()), isNot(same(cut)));
      world.history(false);
      expect(area(a()), lessThan(1));
      world.history(true);
      expect(area(a()), closeTo(1, 1e-7));
      world.clear();
      expect(world.surfaces, isEmpty);
      world.history(false);
      expect(area(a()), closeTo(1, 1e-7));
    },
  );

  test('preview cache follows snap location and committed entity identity', () {
    final world = RoomBuilderController(roomSide: 1), cache = RoomRenderCache();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
    final right = world.preview(RoomItem.square, const Offset(1.5, .5));
    final before = cache.previewMeshes(right.entity!);
    final nearby = world.preview(RoomItem.square, const Offset(1.51, .5));
    expect(cache.previewMeshes(nearby.entity!), same(before));
    final left = world.preview(RoomItem.square, const Offset(-.5, .5));
    expect(cache.previewMeshes(left.entity!), isNot(same(before)));
    expect(world.place(right), isNull);
    final next = world.preview(RoomItem.square, const Offset(2.5, .5));
    expect(next.entity!.id, isNot(right.entity!.id));
    expect(
      cache
          .previewMeshes(next.entity!)
          .every((m) => m.id.startsWith(next.entity!.id)),
      isTrue,
    );
  });
}
