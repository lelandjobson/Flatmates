import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';

/// Day-flow fixtures explicitly satisfy the residency prerequisite.
void assignFixtureResidencies(RoomBuilderController world) {
  for (final friend in world.friends.values.where((f) => f.collected)) {
    if (!world.needsResidency(friend)) continue;
    final tile = world.entities[friend.homeVolume] ?? world.volumes.first;
    expect(
      world.assignResidency(
        friend.id,
        tile.id,
        tile.object.region.bounds.center,
      ),
      isNull,
    );
  }
}
