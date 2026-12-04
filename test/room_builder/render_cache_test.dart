import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/render_cache.dart';

void main() {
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
