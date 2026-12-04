import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/store.dart';
import 'package:flatmates/pipeline/blueprints.dart' show pipelineBlueprints;
import 'package:flatmates/pipeline/examples.dart';
import 'package:flatmates/pipeline/engine.dart';

void main() {
  late RoomBuilderController world;
  setUp(() => world = RoomBuilderController(random: Random(4), roomSide: 1));
  tearDown(() => world.dispose());
  String room(Offset at, [RoomItem item = RoomItem.square]) {
    expect(world.place(world.preview(item, at)), isNull);
    return world.lastRoom!.id;
  }

  test(
    'partition fills a shared edge, supports openings and survives history',
    () {
      final first = room(const Offset(.5, .5));
      room(const Offset(1.5, .5));
      final before = world.stock[RoomItem.partition]!;
      final proposal = world.preview(RoomItem.partition, const Offset(1, .5));
      expect(proposal.valid, true);
      expect(proposal.entity!.object.region.area, closeTo(1, 1e-8));
      expect(world.place(proposal), isNull);
      final partition = world.entities.values.last;
      expect(partition.support, first);
      expect(world.stock[RoomItem.partition], before - 1);
      expect(
        world.preview(RoomItem.partition, const Offset(1.02, .5)).valid,
        false,
      );
      final surface = world.surface(partition.id, 'wall-0')!;
      expect(
        world.place(
          world.preview(RoomItem.door, const Offset(.5, .3), support: surface),
        ),
        isNull,
      );
      final door = world.entities.values.last;
      expect(door.support, partition.id);
      expect(
        world
            .surface(partition.id, 'wall-0')!
            .regions
            .fold<double>(0, (area, r) => area + r.area),
        closeTo(.79, 1e-8),
      );
      expect(world.visibleItems.map((e) => e.id), contains(door.id));
      final saved = RoomBuilderController.fromJson(jsonDecode(world.encode()));
      addTearDown(saved.dispose);
      expect(
        saved
            .surface(partition.id, 'wall-0')!
            .regions
            .fold<double>(0, (area, r) => area + r.area),
        closeTo(.79, 1e-8),
      );
      expect(world.delete(partition.id), isNull);
      expect(world.entities.containsKey(door.id), false);
      expect(world.stock[RoomItem.partition], before);
      world.history(false);
      expect(world.entities.containsKey(door.id), true);
      expect(
        world.draw(partition.id, 'wall-0', [
          const Offset(.1, .8),
          const Offset(.9, .8),
        ], cut: false),
        isNull,
      );
      expect(
        world.draw(partition.id, 'wall-0', [
          const Offset(.05, .1),
          const Offset(.25, .1),
          const Offset(.25, .3),
          const Offset(.05, .3),
          const Offset(.05, .1),
        ], cut: true),
        isNull,
      );
    },
  );

  test(
    'partition snaps to diagonal edges and rejects far or stale placements',
    () {
      room(const Offset(.5, .5), RoomItem.triangle);
      final candidate = attachedFootprints(
        world.lastRoom!.object.region,
        RoomItem.square,
      )[1];
      room(candidate.bounds.center);
      final host = world.rooms.first;
      final key = world.sharedWalls(host).single;
      final edge = world.baseSurface(host.id, key)!;
      final midpoint = edge.frame.point(const Offset(.5, 0));
      final proposal = world.preview(
        RoomItem.partition,
        Offset(midpoint.x, -midpoint.z),
      );
      expect(proposal.valid, true);
      expect(proposal.entity!.frame.u.x.abs(), closeTo(.5, 1e-8));
      expect(
        world.preview(RoomItem.partition, const Offset(100, 100)).valid,
        false,
      );
      expect(world.delete(world.rooms.last.id), isNull);
      expect(world.place(proposal), isNotNull);
      expect(
        world.preview(RoomItem.partition, const Offset(.5, .5)).valid,
        false,
      );
    },
  );

  test('partition owns the edge when its neighboring room is removed', () {
    final first = room(const Offset(.5, .5));
    final second = room(const Offset(1.5, .5));
    expect(
      world.place(world.preview(RoomItem.partition, const Offset(1, .5))),
      isNull,
    );
    final partition = world.entities.values.last;
    expect(world.delete(second), isNull);
    expect(world.surface(first, partition.face!)!.regions, isEmpty);
    expect(world.surface(partition.id, 'wall-0')!.regions, isNotEmpty);
    expect(world.delete(partition.id), isNull);
    expect(world.surface(first, partition.face!)!.regions, isNotEmpty);
  });

  test(
    'older worlds receive partition stock without rerolling other items',
    () {
      final data = world.toJson();
      (data['preset'] as Map).remove('partition');
      (data['stock'] as Map).remove('partition');
      final loaded = RoomBuilderController.fromJson(data);
      addTearDown(loaded.dispose);
      expect(loaded.stock[RoomItem.partition], 8);
      expect(loaded.stock[RoomItem.desk], world.stock[RoomItem.desk]);
    },
  );

  test('new partitions do not inherit hidden exterior wall openings', () {
    final first = room(const Offset(.5, .5));
    final wall = world.surface(first, 'wall-0-1')!;
    expect(
      world.place(
        world.preview(RoomItem.window, const Offset(.5, .5), support: wall),
      ),
      isNull,
    );
    room(const Offset(1.5, .5));
    expect(
      world.place(world.preview(RoomItem.partition, const Offset(1, .5))),
      isNull,
    );
    final partition = world.entities.values.last;
    expect(
      world.surface(partition.id, 'wall-0')!.regions.single.area,
      closeTo(1, 1e-8),
    );
  });

  test('preset is bounded, saved and restored without rerolling', () {
    expect(world.preset.values.every((n) => n >= 5 && n <= 10), isTrue);
    final initial = Map.of(world.preset);
    room(const Offset(.5, .5));
    expect(world.stock[RoomItem.square], initial[RoomItem.square]! - 1);
    final loaded = RoomBuilderController.fromJson(jsonDecode(world.encode()));
    addTearDown(loaded.dispose);
    expect(loaded.preset, initial);
    expect(loaded.adjacency, world.adjacency);
    world.clear();
    expect(world.stock, initial);
    expect(world.level, 1);
    world.history(false);
    expect(world.rooms.length, 1);
    world.history(true);
    expect(world.rooms, isEmpty);
  });
  test('all mixed room combinations share a unit face without overlapping', () {
    for (final a in [RoomItem.square, RoomItem.triangle]) {
      for (final b in [RoomItem.square, RoomItem.triangle]) {
        world.clear();
        room(const Offset(.5, .5), a);
        final anchor = world.lastRoom!.object.region;
        for (final candidate in attachedFootprints(anchor, b)) {
          expect(sharesFace(anchor, candidate), isTrue);
          expect(anchor.overlaps(candidate), isFalse);
          for (final (p, q) in edges(candidate.outer)) {
            expect((p - q).distance, closeTo(1, 1e-7));
          }
        }
        room(const Offset(.5, -.5), b);
        expect(world.adjacency.length, 1);
      }
    }
  });
  for (final item in [RoomItem.square, RoomItem.triangle]) {
    test(
      '${item.name} snapping stops at the default tolerance from the candidate center',
      () {
        room(const Offset(.5, .5));
        final center = world
            .preview(item, const Offset(.5, -1))
            .entity!
            .object
            .region
            .bounds
            .center;
        final boundary =
            center - const Offset(0, RoomBuilderController.roomSnapDistance);
        expect(world.preview(item, boundary).valid, isTrue);
        final outside = world.preview(item, boundary - const Offset(0, .01));
        expect(outside.valid, isFalse);
        expect(outside.entity, isNull);
        final before = world.encode();
        expect(world.place(outside), isNotNull);
        expect(world.encode(), before);
        expect(world.preview(item, center).valid, isTrue);
      },
    );
  }
  test('an occupied location does not snap to a distant outer room', () {
    world.stock[RoomItem.square] = 10;
    room(const Offset(.5, .5));
    room(const Offset(1.5, .5));
    room(const Offset(-.5, .5));
    room(const Offset(.5, 1.5));
    room(const Offset(.5, -.5));
    expect(world.preview(RoomItem.square, const Offset(.5, .5)).valid, isFalse);
    expect(world.preview(RoomItem.square, const Offset(2.5, .5)).valid, isTrue);
  });
  test('corner contact and partial edge do not count as shared faces', () {
    expect(
      sharesFace(rectangle(1, 1), rectangle(1, 1, origin: const Offset(1, 1))),
      isFalse,
    );
    expect(
      sharesFace(rectangle(1, 1), rectangle(1, 1, origin: const Offset(1, .5))),
      isFalse,
    );
  });
  test(
    'snapping skips occupied candidates, but cannot commit an occupied preview',
    () {
      room(const Offset(.5, .5));
      final occupied = world.preview(RoomItem.square, const Offset(1.5, .5));
      expect(world.place(occupied), isNull);
      final next = world.preview(RoomItem.square, const Offset(.5, .25));
      expect(next.valid, isTrue);
      expect(
        world.rooms.any(
          (room) => next.entity!.object.region.overlaps(room.object.region),
        ),
        isFalse,
      );
      final before = world.encode();
      expect(world.place(occupied), isNotNull);
      expect(world.encode(), before);
    },
  );
  test(
    'middle-room deletion is blocked; terminal deletion refunds and retains level',
    () {
      final a = room(const Offset(.5, .5));
      final b = room(const Offset(1.5, .5));
      final c = room(const Offset(2.5, .5));
      expect(world.level, 2);
      expect(world.delete(b), isNotNull);
      expect(world.delete(c), isNull);
      expect(world.level, 2);
      expect(world.lastRoom!.id, b);
      expect(world.adjacency, {(a, b)});
      world.history(false);
      expect(world.lastRoom!.id, c);
      world.history(true);
      expect(world.lastRoom!.id, b);
    },
  );
  test(
    'deletion uses graph connectivity, not original placement dependency',
    () {
      final a = room(const Offset(.5, .5));
      room(const Offset(1.5, .5));
      room(const Offset(1.5, 1.5));
      room(const Offset(.5, 1.5));
      expect(world.adjacency.length, 4);
      expect(world.delete(a), isNull);
      expect(world.rooms.length, 3);
    },
  );
  test('attachments require intact compatible support and cascade refunds', () {
    final id = room(const Offset(.5, .5));
    final floor = world.surface(id, 'floor')!;
    expect(
      world
          .preview(RoomItem.window, const Offset(.5, .5), support: floor)
          .valid,
      isFalse,
    );
    expect(
      world.place(
        world.preview(RoomItem.bed, const Offset(.5, .5), support: floor),
      ),
      isNull,
    );
    final bed = world.entities.values.last;
    expect(
      world.place(
        world.preview(
          RoomItem.pillow,
          const Offset(.5, .5),
          support: world.surface(bed.id, 'top'),
        ),
      ),
      isNull,
    );
    expect(world.delete(id), isNull);
    expect(world.entities, isEmpty);
    expect(world.stock, world.preset);
    world.history(false);
    expect(world.entities.length, 3);
  });
  test(
    'shared walls disappear and restore their cuts with deletion and history',
    () {
      final a = room(const Offset(.5, .5));
      expect(
        world.draw(a, 'wall-0-1', [
          const Offset(.2, .2),
          const Offset(.7, .2),
          const Offset(.7, .7),
          const Offset(.2, .7),
          const Offset(.2, .2),
        ], cut: true),
        isNull,
      );
      double area(String id, String key) =>
          world.surface(id, key)!.regions.fold(0.0, (s, r) => s + r.area);
      expect(area(a, 'wall-0-1'), closeTo(.75, 1e-6));
      final b = room(const Offset(1.5, .5));
      expect(area(a, 'wall-0-1'), 0);
      expect(area(b, 'wall-0-0'), 0);
      expect(
        world.draw(a, 'wall-0-1', [
          const Offset(.1, .1),
          const Offset(.2, .2),
        ], cut: false),
        isNotNull,
      );
      expect(world.delete(b), isNull);
      expect(area(a, 'wall-0-1'), closeTo(.75, 1e-6));
      world.history(false);
      expect(area(a, 'wall-0-1'), 0);
      expect(area(b, 'wall-0-0'), 0);
      world.history(true);
      expect(area(a, 'wall-0-1'), closeTo(.75, 1e-6));
    },
  );
  test('exterior architecture openings restore when deleted', () {
    final a = room(const Offset(.5, .5));
    room(const Offset(1.5, .5));
    expect(
      world.place(
        world.preview(
          RoomItem.door,
          const Offset(.5, .35),
          support: world.surface(a, 'wall-0-3'),
        ),
      ),
      isNull,
    );
    final door = world.entities.values.last;
    double area() =>
        world.surface(a, 'wall-0-3')!.regions.fold(0, (n, r) => n + r.area);
    expect(area(), closeTo(1 - .3 * .7, 1e-7));
    expect(world.delete(door.id), isNull);
    expect(area(), closeTo(1, 1e-7));
  });
  test(
    'joining rooms hides wall attachments and reload/delete restores them',
    () {
      final a = room(const Offset(.5, .5));
      expect(
        world.place(
          world.preview(
            RoomItem.window,
            const Offset(.5, .5),
            support: world.surface(a, 'wall-0-1'),
          ),
        ),
        isNull,
      );
      final window = world.entities.values.last;
      expect(world.visibleItems, contains(window));
      final b = room(const Offset(1.5, .5));
      expect(world.visibleItems, isEmpty);
      expect(world.entities, contains(window.id));
      expect(
        world
            .preview(
              RoomItem.door,
              const Offset(.5, .3),
              support: world.surface(a, 'wall-0-1'),
            )
            .valid,
        isFalse,
      );
      final loaded = RoomBuilderController.fromJson(jsonDecode(world.encode()));
      addTearDown(loaded.dispose);
      expect(loaded.surface(a, 'wall-0-1')!.regions, isEmpty);
      expect(loaded.surface(b, 'wall-0-0')!.regions, isEmpty);
      expect(loaded.visibleItems, isEmpty);
      expect(loaded.delete(b), isNull);
      expect(loaded.visibleItems.map((e) => e.id), contains(window.id));
      expect(
        loaded
            .surface(a, 'wall-0-1')!
            .regions
            .fold<double>(0, (n, r) => n + r.area),
        closeTo(1 - .35 * .35, 1e-7),
      );
    },
  );
  test('cuts protect supported furniture and reject whole face removal', () {
    final a = room(const Offset(.5, .5));
    expect(
      world.place(
        world.preview(
          RoomItem.bed,
          const Offset(.5, .5),
          support: world.surface(a, 'floor'),
        ),
      ),
      isNull,
    );
    expect(
      world.draw(a, 'floor', [
        const Offset(.3, .3),
        const Offset(.7, .3),
        const Offset(.7, .7),
        const Offset(.3, .7),
        const Offset(.3, .3),
      ], cut: true),
      isNotNull,
    );
    expect(
      world.draw(a, 'roof', [
        Offset.zero,
        const Offset(1, 0),
        const Offset(1, 1),
        const Offset(0, 1),
        Offset.zero,
      ], cut: true),
      isNotNull,
    );
  });
  test(
    'direct cuts support notches and reject incomplete or self-crossing paths',
    () {
      final face = rectangle(1, 1);
      final cut = contourCut(
        [
          const Offset(.25, 0),
          const Offset(.25, .75),
          const Offset(.75, .75),
          const Offset(.75, 0),
        ],
        face,
        .125,
      );
      expect(cut?.area, closeTo(.375, 1e-6));
      expect(
        contourCut(
          [const Offset(.2, .2), const Offset(.8, .2), const Offset(.8, .8)],
          face,
          .125,
        ),
        isNull,
      );
      expect(
        contourCut(
          [
            Offset.zero,
            const Offset(1, 1),
            const Offset(1, 0),
            const Offset(0, 1),
            Offset.zero,
          ],
          face,
          .125,
        ),
        isNull,
      );
    },
  );
  test('stock exhaustion never changes graph', () {
    room(const Offset(.5, .5));
    var x = 1.5;
    while (world.stock[RoomItem.square]! > 0) {
      room(Offset(x, .5));
      x++;
    }
    final before = world.encode();
    expect(
      world.place(world.preview(RoomItem.square, Offset(x, .5))),
      isNotNull,
    );
    expect(world.encode(), before);
  });
  test('queued atomic saves keep the newest world and drafts', () async {
    final dir = await Directory.systemTemp.createTemp('room-store-');
    addTearDown(() => dir.delete(recursive: true));
    final store = RoomBuilderStore(dir);
    room(const Offset(.5, .5));
    final first = store.save(world);
    world.saveDraft(RoomItem.desk, deskExample());
    room(const Offset(1.5, .5));
    final second = store.save(world);
    await Future.wait([first, second]);
    final loaded = await store.load();
    addTearDown(loaded.dispose);
    expect(loaded.encode(), world.encode());
  });
  test('bad inventory save is rejected', () {
    final j = world.toJson();
    j['stock']['square'] = -1;
    expect(() => RoomBuilderController.fromJson(j), throwsFormatException);
  });
  for (final blueprint in pipelineBlueprints.where(
    (b) => [
      'room-square',
      'room-triangle',
      'column',
      'pillow',
      'partition',
    ].contains(b.id),
  )) {
    test('${blueprint.name} prepared recipe assembles', () {
      final result = evaluatePipeline(blueprintExample(blueprint));
      expect(result.errors, isEmpty);
    });
  }
  test(
    'pencil cannot cross a hole and existing ink clips to intact material',
    () {
      final id = room(const Offset(.5, .5));
      expect(
        world.draw(id, 'roof', [
          const Offset(.25, .25),
          const Offset(.75, .25),
          const Offset(.75, .75),
          const Offset(.25, .75),
          const Offset(.25, .25),
        ], cut: true),
        isNull,
      );
      expect(
        world.draw(id, 'roof', [
          const Offset(0, .5),
          const Offset(1, .5),
        ], cut: false),
        isNotNull,
      );
      final segments = intactSegments(
        const Offset(0, .5),
        const Offset(1, .5),
        world.surface(id, 'roof')!.regions,
      );
      expect(
        segments.fold(0.0, (n, e) => n + (e.$2 - e.$1).distance),
        closeTo(.5, 1e-6),
      );
    },
  );

  test(
    'an earlier preview still attaches to the original room after unrelated placement',
    () {
      final first = room(const Offset(.5, .5));
      final pending = world.preview(RoomItem.triangle, const Offset(-.5, .5));
      final newer = room(const Offset(1.5, .5));
      expect(world.place(pending), isNull);
      final added = world.lastRoom!;
      expect(world.adjacency, contains((first, added.id)));
      expect(world.adjacency, isNot(contains((newer, added.id))));
      expect(
        added.object.region.containsRegion(pending.entity!.object.region),
        isTrue,
      );
    },
  );
  test('can extend an older middle room and the original room', () {
    final first = room(const Offset(.5, .5));
    final middle = room(const Offset(1.5, .5));
    room(const Offset(2.5, .5));
    final branch = room(const Offset(1.5, -.5));
    expect(world.adjacency, contains((middle, branch)));
    final originalBranch = room(const Offset(-.5, .5));
    expect(world.adjacency, contains((first, originalBranch)));
  });
  test('candidate cache refreshes after delete, undo, redo and clear', () {
    room(const Offset(.5, .5));
    final proposal = world.preview(RoomItem.square, const Offset(1.5, .5));
    final added = room(const Offset(1.5, .5));
    bool snapsBack() {
      final entity = world
          .preview(RoomItem.square, const Offset(1.5, .5))
          .entity;
      return entity != null &&
          (entity.object.region.bounds.center - const Offset(1.5, .5))
                  .distance <
              1e-6;
    }

    expect(snapsBack(), isFalse);
    world.delete(added);
    expect(snapsBack(), isTrue);
    world.history(false);
    expect(snapsBack(), isFalse);
    world.history(true);
    expect(snapsBack(), isTrue);
    world.clear();
    expect(
      world
          .preview(RoomItem.square, const Offset(1.5, .5))
          .entity!
          .object
          .region
          .bounds
          .center,
      const Offset(.5, .5),
    );
    expect(world.place(proposal), isNull);
  });
  for (var squareSide = 0; squareSide < 4; squareSide++) {
    for (var triangleSide = 1; triangleSide < 3; triangleSide++) {
      test(
        'square connects to triangle edge $triangleSide after base edge $squareSide',
        () {
          final original = room(const Offset(.5, .5));
          final triangleFootprint = attachedFootprints(
            world.entities[original]!.object.region,
            RoomItem.triangle,
          )[squareSide];
          final triangle = room(
            triangleFootprint.bounds.center,
            RoomItem.triangle,
          );
          final target = attachedFootprints(
            world.entities[triangle]!.object.region,
            RoomItem.square,
          )[triangleSide];
          expect(
            target.overlaps(world.entities[original]!.object.region),
            isFalse,
          );
          // Place elsewhere so the triangle is not the most recent room.
          final elsewhere = attachedFootprints(
            world.entities[original]!.object.region,
            RoomItem.square,
          )[(squareSide + 2) % 4];
          room(elsewhere.bounds.center);
          final preview = world.preview(RoomItem.square, target.bounds.center);
          expect(preview.valid, isTrue);
          expect(preview.entity!.object.region.containsRegion(target), isTrue);
          expect(target.containsRegion(preview.entity!.object.region), isTrue);
          expect(world.place(preview), isNull);
          expect(world.adjacency, contains((triangle, world.lastRoom!.id)));
        },
      );
    }
  }
  for (var triangleSide = 0; triangleSide < 3; triangleSide++) {
    test('square can attach to initial triangle edge $triangleSide', () {
      final triangle = room(const Offset(.5, .5), RoomItem.triangle);
      final candidate = attachedFootprints(
        world.entities[triangle]!.object.region,
        RoomItem.square,
      )[triangleSide];
      final added = room(candidate.bounds.center);
      expect(world.adjacency, contains((triangle, added)));
      expect(
        world.entities[added]!.object.region.containsRegion(candidate),
        isTrue,
      );
    });
  }
  for (final shape in [RoomItem.square, RoomItem.triangle]) {
    for (final item in [RoomItem.door, RoomItem.window]) {
      test(
        '${item.name} fits every exterior wall of an older ${shape.name} room',
        () {
          final first = room(const Offset(.5, .5), shape);
          room(const Offset(.5, -.5));
          for (
            var side = 0;
            side < (shape == RoomItem.square ? 4 : 3);
            side++
          ) {
            final support = world.surface(first, 'wall-0-$side')!;
            if (support.regions.isEmpty) continue;
            final proposal = world.preview(
              item,
              const Offset(.5, .5),
              support: world.surface(first, 'wall-0-$side'),
            );
            expect(proposal.valid, isTrue);
            expect(world.place(proposal), isNull);
            expect(world.entities.values.last.support, first);
          }
        },
      );
    }
  }
}
