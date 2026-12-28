import 'dart:ui' show Offset;
import 'model.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'assignment_map.dart';
import 'assignment_theme.dart';
import 'controller.dart';
import 'friends.dart';

class AssignmentOccupant {
  AssignmentOccupant(this.friend, this.slots);
  final RoomFriend friend;
  final List<AssignmentSlot> slots;
}

class AssignmentDestination {
  AssignmentDestination(this.key, this.position, this.occupants, {this.floor});
  final String key;
  final Vector3 position;
  final List<AssignmentOccupant> occupants;
  final RoomSurface? floor;
}

/// Ownership links, independent of rendering and travel-route feasibility.
/// Reticle targets expose their existing occupants, including unavailable beds.
class FriendAssignmentLinks {
  FriendAssignmentLinks(this.destinations, {this.connectionKeys = const {}});
  final Set<String> connectionKeys;
  final List<AssignmentDestination> destinations;

  factory FriendAssignmentLinks.build(
    RoomBuilderController world,
    RoomFriend? selected, {
    bool includeAll = false,
    Map<AssignmentSlot, ActivityLocation> overrides = const {},
    ActivityLocation? candidate,
  }) {
    String key(ActivityLocation location) =>
        location.isGround ||
            world.entities[location.entityId]?.item.isRoom == true
        ? occupationZoneKey(location)
        : location.entityId;
    final destinations = <String, AssignmentDestination>{};
    final visible = <String>{};
    if (candidate != null && world.activityLocationPoint(candidate) != null) {
      visible.add(key(candidate));
    }
    for (final friend in world.friends.values.where((f) => f.collected)) {
      for (final slot in AssignmentSlot.values) {
        final location = friend.id == selected?.id
            ? overrides[slot] ?? explicitAssignment(world, friend, slot)
            : explicitAssignment(world, friend, slot);
        final point = world.activityLocationPoint(location);
        if (location == null || point == null) continue;
        final target = key(location);
        if (friend.id == selected?.id) visible.add(target);
        final destination = destinations.putIfAbsent(
          target,
          () => AssignmentDestination(
            target,
            point,
            [],
            floor: location.isGround
                ? RoomSurface(target, 'floor', groundFrame(target), [
                    rectangle(
                      .6,
                      .6,
                      origin: location.local - const Offset(.3, .3),
                    ),
                  ])
                : world.entities[location.entityId]?.item.isRoom == true
                ? world.surface(location.entityId, 'floor')
                : null,
          ),
        );
        final occupant = destination.occupants
            .where((o) => o.friend.id == friend.id)
            .firstOrNull;
        if (occupant != null) {
          occupant.slots.add(slot);
        } else {
          destination.occupants.add(AssignmentOccupant(friend, [slot]));
        }
      }
    }
    return FriendAssignmentLinks(
      includeAll
          ? destinations.values.toList()
          : [for (final target in visible) ?destinations[target]],
      connectionKeys: visible,
    );
  }
}
