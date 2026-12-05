import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/blob_shadows.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';

void main() {
  test('blob controls are default on and independent of the sun', () {
    final renderer = SceneRendererController();
    addTearDown(renderer.dispose);
    expect(renderer.blobShadows.enabled, true);
    renderer.setShadows(true);
    renderer.updateBlobShadows(
      renderer.blobShadows.copyWith(
        enabled: false,
        blur: 2,
        size: -1,
        direction: 90,
        offset: .2,
      ),
    );
    expect(renderer.shadows, true);
    expect(renderer.blobShadows.blur, 1);
    expect(renderer.blobShadows.size, .5);
    renderer.resetSun();
    expect(renderer.blobShadows.direction, 90);
    expect(renderer.blobShadows.enabled, false);
  });

  test('cached receivers clip blobs, bridge floors, and track friends', () {
    final world = RoomBuilderController();
    final actors = RoomFriendSimulation();
    addTearDown(world.dispose);
    addTearDown(actors.dispose);
    for (final p in [const Offset(.75, .75), const Offset(2.25, .75)]) {
      expect(world.place(world.preview(RoomItem.square, p)), isNull);
    }
    expect(
      world.place(
        world.preview(
          RoomItem.desk,
          const Offset(1.5, .75),
          support: world.surface(world.volumes.first.id, 'floor'),
        ),
      ),
      isNull,
    );
    actors.sync(world);
    final shadows = RoomBlobShadows();
    const settings = BlobShadowSettings(offset: 0);
    shadows.rebuild(world, actors, settings);
    final desk = world.entities.values.firstWhere(
      (e) => e.item == RoomItem.desk,
    );
    final deskShadows = shadows.meshes
        .where((m) => m.id.startsWith('@blob/${desk.id}/'))
        .toList();
    expect(deskShadows.length, 2);
    expect(
      deskShadows.every((m) => !m.castsShadow && m.material.opacity == .38),
      true,
    );
    final builds = shadows.geometryBuilds;
    final oldGeometry = shadows.meshes.map((m) => m.geometry).toSet();
    shadows.rebuild(world, actors, settings.copyWith(blur: .2));
    expect(shadows.geometryBuilds, builds);
    expect(shadows.meshes.every((m) => oldGeometry.contains(m.geometry)), true);
    final actor = actors.actors['friend-1']!;
    final before = actor.body.position.clone();
    actor.body.position.x += .02;
    final update = shadows.updateFriends(world, actors, settings);
    expect(update.topology, false);
    expect(update.changed, isNotEmpty);
    expect(
      update.changed.every((m) => m.blobShadow!.center.dx == before.x + .02),
      true,
    );
    expect(shadows.geometryBuilds, builds);
    shadows.rebuild(
      world,
      actors,
      settings.copyWith(direction: 90, offset: .2),
    );
    expect(shadows.meshes.first.blobShadow!.center.dy, closeTo(.95, 1e-9));
    shadows.rebuild(world, actors, settings.copyWith(enabled: false));
    expect(shadows.meshes, isEmpty);
    shadows.rebuild(world, actors, settings);
    expect(shadows.geometryBuilds, builds);
    world.clear();
    actors.sync(world);
    shadows.rebuild(world, actors, settings);
    expect(shadows.meshes, isEmpty);
  });
}
