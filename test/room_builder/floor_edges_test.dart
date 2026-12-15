import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/render_cache.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/rendering/mesh_edges.dart';

void main() {
  test(
    'floor joins have one patterned top seam and no solid bottom duplicate',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      for (final p in [const Offset(.75, .75), const Offset(2.25, .75)]) {
        expect(world.place(world.preview(RoomItem.square, p)), isNull);
      }
      final cache = RoomRenderCache();
      void update() => cache.floorEdges.update(
        world.surfaces,
        world.volumeGraph,
        cache.surfaceGeometry,
      );
      List<MeshEdge> seams() => cache.floorEdges.topology.values
          .expand((t) => t.segments)
          .where((e) => e.category == MeshEdgeCategory.floorSeams)
          .toList();
      update();
      expect(seams(), hasLength(1));
      expect((seams().single.a - seams().single.b).length, closeTo(1.5, 1e-6));
      expect(
        seams().single.a.y,
        closeTo(
          world.surfaces
              .firstWhere((s) => s.key == 'floor')
              .frame
              .point(Offset.zero, .01)
              .y,
          1e-6,
        ),
      );
      for (final edge in cache.floorEdges.topology.values.expand(
        (t) => t.segments,
      )) {
        if ((edge.a.x - 1.5).abs() < 1e-7 &&
            (edge.b.x - 1.5).abs() < 1e-7 &&
            (edge.a.z - edge.b.z).abs() > 1e-7) {
          expect(edge.category, MeshEdgeCategory.floorSeams);
        }
      }
      final topology = cache.floorEdges.topology.values.first;
      update();
      expect(cache.floorEdges.topology.values.first, same(topology));
      final second = world.volumes.last.id;
      expect(
        world.draw(second, 'floor', [
          const Offset(1.5, .5),
          const Offset(2, .5),
          const Offset(2, 1),
          const Offset(1.5, 1),
          const Offset(1.5, .5),
        ], cut: true),
        isNull,
      );
      update();
      expect(
        seams().fold<double>(0, (n, e) => n + (e.a - e.b).length),
        closeTo(1, 1e-6),
      );
      // The neighbor's exposed edge alongside the missing floor remains solid.
      expect(
        cache.floorEdges.topology.values
            .expand((t) => t.segments)
            .any(
              (e) =>
                  e.category == null &&
                  (e.a.x - 1.5).abs() < 1e-7 &&
                  (e.b.x - 1.5).abs() < 1e-7 &&
                  ((e.a.z + e.b.z) / 2 + .75).abs() < 1e-7,
            ),
        true,
      );
      world.history(false);
      update();
      expect(seams(), hasLength(1));
    },
  );

  test(
    'collected friend bodies opt into reusable edges without edging animated eyes',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      final simulation = RoomFriendSimulation();
      addTearDown(simulation.dispose);
      world.friends.clear();
      for (var kind = 0; kind < 3; kind++) {
        final friend = RoomFriend(
          id: 'friend-${kind + 1}',
          kind: kind,
          level: kind + 1,
          discovery: Offset(kind.toDouble(), 0),
          collected: true,
        );
        world.friends[friend.id] = friend;
      }
      simulation.sync(world);
      for (final actor in simulation.actors.values) {
        expect(actor.body.creaseEdges, true);
        expect(actor.body.edgeCategory, MeshEdgeCategory.friends);
        expect(meshEdges(actor.body.geometry).segments, isNotEmpty);
        expect(actor.eyes.creaseEdges, false);
        final geometry = actor.body.geometry;
        simulation.tick(world, .02);
        expect(actor.body.geometry, same(geometry));
      }
    },
  );
}
