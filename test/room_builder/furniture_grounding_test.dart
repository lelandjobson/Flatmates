import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/render_cache.dart';
import 'package:flatmates/room_builder/blob_shadows.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/mesh_edges.dart';

double bottom(Iterable<Mesh> meshes) => meshes
    .expand(
      (m) =>
          m.geometry.vertices.map((p) => m.transformMatrix.transformed3(p).y),
    )
    .reduce(math.min);
double top(Iterable<Mesh> meshes) => meshes
    .expand(
      (m) =>
          m.geometry.vertices.map((p) => m.transformMatrix.transformed3(p).y),
    )
    .reduce(math.max);

void main() {
  test(
    'bottom strokes and thin crafts clear rendered floors and shadows in both material paths',
    () {
      final world = RoomBuilderController();
      final actors = RoomFriendSimulation();
      addTearDown(world.dispose);
      addTearDown(actors.dispose);
      world.place(world.preview(RoomItem.floor, const Offset(.75, .75)));
      final floor = world.surface(world.volumes.single.id, 'floor')!;
      final cache = RoomRenderCache();
      final floorTop = cache
          .surfaceGeometry(floor)
          .expand((g) => g.vertices)
          .map((p) => p.y)
          .reduce(math.max);
      for (final kind in RoomItem.values.where(
        (i) => !i.isWallStructure && !i.isOpening,
      )) {
        for (var turns = 0; turns < 4; turns++) {
          final entity = world
              .preview(
                kind,
                const Offset(.75, .75),
                support: floor,
                quarterTurns: turns,
              )
              .entity!;
          for (final colored in [false, true]) {
            // A distinct cache exercises both batched and per-part colored meshes.
            final render = RoomRenderCache();
            final meshes = render.itemMeshes(
              entity,
              colors: colored ? ['sage'] : null,
            );
            final low = bottom(meshes);
            expect(
              low,
              greaterThan(floorTop + .002),
              reason: '${kind.name}, rotation $turns, colored=$colored',
            );
            final lowerEdges = [
              for (final m in meshes)
                for (final edge in meshEdges(m.geometry).segments)
                  if ((m.transformMatrix.transformed3(edge.a).y - low).abs() <
                          1e-8 &&
                      (m.transformMatrix.transformed3(edge.b).y - low).abs() <
                          1e-8)
                    edge,
            ];
            expect(lowerEdges, isNotEmpty, reason: kind.name);
            final geometry = meshes.map((m) => m.geometry).toList();
            final topology = geometry.map(meshEdges).toList();
            final again = render.itemMeshes(
              entity,
              colors: colored ? ['rose'] : null,
            );
            for (var i = 0; i < meshes.length; i++) {
              expect(again[i].geometry, same(geometry[i]));
              expect(meshEdges(again[i].geometry), same(topology[i]));
            }
          }
        }
      }
    },
  );

  test(
    'stacked pillow, furniture-top shadows and previews share the raised presentation',
    () {
      final world = RoomBuilderController();
      final actors = RoomFriendSimulation();
      addTearDown(world.dispose);
      addTearDown(actors.dispose);
      world.place(world.preview(RoomItem.floor, const Offset(.75, .75)));
      world.moveFriend('friend-1', const Offset(.2, .2));
      expect(
        world.place(
          world.preview(
            RoomItem.bed,
            const Offset(.75, .9),
            support: world.surface(world.volumes.single.id, 'floor'),
          ),
        ),
        isNull,
      );
      final bed = world.entities.values.singleWhere(
        (e) => e.item == RoomItem.bed,
      );
      expect(
        world.place(
          world.preview(
            RoomItem.pillow,
            const Offset(.75, .9),
            support: world.surface(bed.id, 'top'),
          ),
        ),
        isNull,
      );
      final pillow = world.entities.values.singleWhere(
        (e) => e.item == RoomItem.pillow,
      );
      final cache = RoomRenderCache();
      final bedTop =
          bed.frame.point(bed.object.region.bounds.center, bed.item.height).y +
          cache.itemMeshes(bed).first.position.y;
      expect(bottom(cache.itemMeshes(pillow)), closeTo(bedTop, 1e-9));
      expect(
        bottom(cache.previewMeshes(pillow)),
        closeTo(bottom(cache.itemMeshes(pillow)), 1e-9),
      );
      actors.sync(world);
      final shadows = RoomBlobShadows()
        ..rebuild(world, actors, const BlobShadowSettings());
      final pillowShadow = shadows.meshes.where(
        (m) => m.id.startsWith('@blob/${pillow.id}/'),
      );
      expect(bottom(pillowShadow), closeTo(bedTop + .002, 1e-9));
      final floorShadow = shadows.meshes.where(
        (m) => m.id.startsWith('@blob/${bed.id}/'),
      );
      expect(bottom(cache.itemMeshes(bed)), greaterThan(top(floorShadow)));
    },
  );
}
