import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';

/// Give behavioral fixtures real destinations instead of setting an activity.
String? assignFixtureFurniture(
  RoomBuilderController world,
  String friend,
  DayPhase slot,
  RoomItem item,
) {
  var entity = world.entities.values.where((e) => e.item == item).firstOrNull;
  if (entity == null) {
    final floor =
        world.entities[world.friends[friend]!.homeVolume] ??
        world.volumes.first;
    final bounds = floor.object.region.bounds;
    search:
    for (var y = bounds.top + .35; y < bounds.bottom - .25; y += .2) {
      for (var x = bounds.left + .3; x < bounds.right - .25; x += .2) {
        final proposal = world.preview(
          item,
          Offset(x, y),
          support: world.surface(floor.id, 'floor'),
        );
        if (!proposal.valid) continue;
        expect(world.place(proposal), isNull);
        entity = world.entities.values.last;
        break search;
      }
    }
    expect(entity, isNotNull, reason: 'Fixture needs a free $item location');
  }
  return world.setActivityLocation(
    friend,
    slot,
    ActivityLocation(entity!.id, Offset.zero),
  );
}
