part of 'controller.dart';

extension RoomResidencies on RoomBuilderController {
  ActivityLocation? residencyLocation(RoomFriend friend) {
    final home = friend.residency;
    if (home == null || !_validHomeTile(home)) return null;
    if (home.bedId != null && entities.containsKey(home.bedId)) {
      return ActivityLocation(home.bedId!, Offset.zero);
    }
    final floor = surface(home.tileId, 'floor')!;
    return ActivityLocation(
      home.tileId,
      floor.frame.local(Vector3(home.point.dx, 0, -home.point.dy)),
    );
  }

  bool _validHomeTile(FriendResidency home) {
    final tile = entities[home.tileId];
    if (tile?.item.isRoom != true) return false;
    final floor = surface(home.tileId, 'floor');
    if (floor == null) return false;
    final local = floor.frame.local(Vector3(home.point.dx, 0, -home.point.dy));
    return floor.regions.any((r) => r.contains(local));
  }

  bool needsResidency(RoomFriend friend) =>
      friend.collected &&
      (friend.residency == null || !_validHomeTile(friend.residency!));

  List<RoomAlert> get alerts => [
    for (final friend in friends.values)
      if (needsResidency(friend))
        RoomAlert(
          friendId: friend.id,
          description: '${friend.displayName} · Residency needed',
        ),
  ];
  bool get canAdvancePhase =>
      !productionBusy && !friends.values.any(needsResidency);

  bool _bedInTile(RoomEntity bed, String tile) {
    if (bed.item != RoomItem.bed && bed.item != RoomItem.twinBed) return false;
    final center = bed.frame.point(bed.object.region.bounds.center);
    final floor = surface(tile, 'floor');
    return floor != null &&
        floor.regions.any((r) => r.contains(floor.frame.local(center)));
  }

  String? _availableBed(String tile, String friendId, {String? preferred}) {
    bool available(RoomEntity bed) =>
        _bedInTile(bed, tile) &&
        !friends.values.any(
          (f) =>
              f.collected && f.id != friendId && f.residency?.bedId == bed.id,
        );
    final bed = entities[preferred];
    if (bed != null && available(bed)) return bed.id;
    return entities.values.where(available).firstOrNull?.id;
  }

  String? assignResidency(
    String friendId,
    String tileId,
    Offset point, {
    String? bedId,
    bool floorOnly = false,
  }) {
    if (productionBusy) return 'Wait for crafting to finish';
    final friend = friends[friendId];
    final home = FriendResidency(tileId: tileId, point: point, bedId: bedId);
    String? issue;
    if (friend == null || !friend.collected) {
      issue = 'Choose a discovered friend';
    } else if (!point.dx.isFinite ||
        !point.dy.isFinite ||
        !_validHomeTile(home)) {
      issue = 'Choose an intact floor tile';
    } else if (bedId != null &&
        (entities[bedId] == null || !_bedInTile(entities[bedId]!, tileId))) {
      issue = 'Choose a bed on this tile';
    } else if (bedId != null &&
        friends.values.any(
          (f) => f.collected && f.id != friendId && f.residency?.bedId == bedId,
        )) {
      issue = 'Bed already assigned';
    }
    if (issue != null) {
      return _reject(OperationOpcode.assignmentRejected, issue);
    }
    _change(() {
      friend!.residency = FriendResidency(
        tileId: tileId,
        point: point,
        bedId: floorOnly ? null : bedId ?? _availableBed(tileId, friendId),
        floorOnly: floorOnly,
      );
      _reconcileActivities();
    }, geometryChanged: false);
    return null;
  }

  String? clearResidency(String friendId) {
    if (productionBusy) return 'Wait for crafting to finish';
    final friend = friends[friendId];
    if (friend == null || !friend.collected) {
      return 'Choose a discovered friend';
    }
    if (friend.residency == null) return null;
    _change(() {
      friend.residency = null;
      _reconcileActivities();
    }, geometryChanged: false);
    return null;
  }

  // Deleting a home requires reassignment; a lost bed falls back to the floor.
  // Existing assignments get first choice before floor sleepers claim new beds.
  void _reconcileResidencies() {
    final claimed = <String>{};
    for (final friend in friends.values) {
      final home = friend.residency;
      if (home == null) continue;
      if (!friend.collected || !_validHomeTile(home)) {
        friend.residency = null;
        continue;
      }
      final bed = entities[home.bedId];
      if (bed == null ||
          !_bedInTile(bed, home.tileId) ||
          !claimed.add(bed.id)) {
        friend.residency = FriendResidency(
          tileId: home.tileId,
          point: home.point,
          floorOnly: home.floorOnly,
        );
      }
    }
    for (final friend in friends.values) {
      final home = friend.residency;
      if (home == null || home.bedId != null || home.floorOnly) continue;
      friend.residency = FriendResidency(
        tileId: home.tileId,
        point: home.point,
        bedId: _availableBed(home.tileId, friend.id),
      );
    }
  }
}
