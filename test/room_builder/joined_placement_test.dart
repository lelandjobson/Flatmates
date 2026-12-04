import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';

void main() {
  late RoomBuilderController world;
  setUp(() {
    world = RoomBuilderController();
    for (final point in [const Offset(.75, .75), const Offset(2.25, .75)]) {
      expect(world.place(world.preview(RoomItem.square, point)), isNull);
    }
  });
  tearDown(() => world.dispose());
  RoomSurface floor(int index) =>
      world.surface(world.rooms[index].id, 'floor')!;
  RoomPlacement bed({int anchor = 0, int turns = 0}) => world.preview(
    RoomItem.bed,
    const Offset(1.5, .75),
    support: floor(anchor),
    quarterTurns: turns,
  );

  test('beds span the joined floor from either anchor and orientation', () {
    for (final anchor in [0, 1]) {
      for (final turns in [0, 1, 2, 3]) {
        expect(bed(anchor: anchor, turns: turns).valid, true);
      }
    }
    expect(world.place(bed(turns: 1)), isNull);
    final placed = world.entities.values.last;
    expect(world.supportingRooms(placed), world.rooms.map((r) => r.id).toSet());
    final loaded = RoomBuilderController.fromJson(jsonDecode(world.encode()));
    addTearDown(loaded.dispose);
    expect(
      loaded.supportingRooms(loaded.entities[placed.id]!),
      world.supportingRooms(placed),
    );
    world.history(false);
    expect(bed().valid, true);
    world.history(true);
    expect(bed(anchor: 1).valid, false);
  });

  test('objects on the adjacent floor block placement across the seam', () {
    expect(
      world.place(
        world.preview(
          RoomItem.desk,
          const Offset(1.75, .75),
          support: floor(1),
        ),
      ),
      isNull,
    );
    expect(bed(turns: 1).issue, 'Items cannot overlap');
    expect(world.delete(world.entities.values.last.id), isNull);
    expect(world.place(bed()), isNull);
    expect(
      world
          .preview(RoomItem.chair, const Offset(1.6875, .75), support: floor(1))
          .issue,
      'Items cannot overlap',
    );
  });

  test(
    'partitions block seam placement and cannot be built through furniture',
    () {
      expect(
        world.place(world.preview(RoomItem.partition, const Offset(1.5, .75))),
        isNull,
      );
      final partition = world.entities.values.last.id;
      expect(bed().issue, 'The item intersects a wall');
      expect(world.delete(partition), isNull);
      final proposal = bed();
      expect(proposal.valid, true);
      expect(world.place(proposal), isNull);
      expect(
        world.preview(RoomItem.partition, const Offset(1.5, .75)).valid,
        false,
      );
    },
  );

  test(
    'a wide opening allows low furniture while intact wall material blocks taller items',
    () {
      expect(
        world.place(world.preview(RoomItem.partition, const Offset(1.5, .75))),
        isNull,
      );
      final partition = world.entities.values.last.id;
      expect(
        world.draw(partition, 'wall-0', [
          const Offset(.25, 0),
          const Offset(1.25, 0),
          const Offset(1.25, .5),
          const Offset(.25, .5),
          const Offset(.25, 0),
        ], cut: true),
        isNull,
      );
      expect(bed().valid, true);
      expect(
        world
            .preview(
              RoomItem.column,
              const Offset(1.5, .75),
              support: floor(0),
              snap: false,
            )
            .issue,
        'The item intersects a wall',
      );
    },
  );

  test(
    'floor holes and outer boundaries still reject unsupported footprints',
    () {
      final second = world.rooms[1].id;
      expect(
        world.draw(second, 'floor', [
          const Offset(1.55, .5),
          const Offset(1.9, .5),
          const Offset(1.9, 1),
          const Offset(1.55, 1),
          const Offset(1.55, .5),
        ], cut: true),
        isNull,
      );
      expect(bed().valid, false);
      expect(
        world
            .preview(RoomItem.bed, const Offset(3, .75), support: floor(1))
            .valid,
        false,
      );
    },
  );

  test(
    'edits cannot remove secondary support; deletion follows all supporting rooms',
    () {
      final second = world.rooms[1].id;
      expect(world.place(bed()), isNull);
      final placed = world.entities.values.last;
      expect(
        world.place(
          world.preview(
            RoomItem.pillow,
            const Offset(1.5, .75),
            support: world.surface(placed.id, 'top'),
          ),
        ),
        isNull,
      );
      final pillow = world.entities.values.last;
      expect(
        world.draw(second, 'floor', [
          const Offset(1.55, .5),
          const Offset(1.9, .5),
          const Offset(1.9, 1),
          const Offset(1.55, 1),
          const Offset(1.55, .5),
        ], cut: true),
        isNotNull,
      );
      expect(world.dependents(second), containsAll([placed.id, pillow.id]));
      expect(world.delete(second), isNull);
      expect(world.entities.containsKey(placed.id), false);
      expect(world.entities.containsKey(pillow.id), false);
      world.history(false);
      expect(world.entities.containsKey(pillow.id), true);
    },
  );

  test('stale seam previews are revalidated after adding a partition', () {
    final proposal = bed();
    expect(proposal.valid, true);
    expect(
      world.place(world.preview(RoomItem.partition, const Offset(1.5, .75))),
      isNull,
    );
    expect(world.place(proposal), isNotNull);
  });

  test('joined triangular edges support furniture across diagonals', () {
    world.clear();
    expect(world.place(world.preview(RoomItem.triangle, Offset.zero)), isNull);
    final triangle = world.rooms.single;
    final next = attachedFootprints(triangle.object.region, RoomItem.square)[1];
    expect(
      world.place(world.preview(RoomItem.square, next.bounds.center)),
      isNull,
    );
    final edge = world.baseSurface(
      triangle.id,
      world.sharedWalls(triangle).single,
    )!;
    final midpoint = edge.frame.point(const Offset(.75, 0));
    final point = Offset(midpoint.x, -midpoint.z);
    expect(world.preview(RoomItem.bed, point, support: floor(0)).valid, true);
    expect(world.place(world.preview(RoomItem.partition, point)), isNull);
    expect(world.preview(RoomItem.bed, point, support: floor(1)).valid, false);
  });
}
