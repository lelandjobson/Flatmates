part of 'controller.dart';

extension RoomMoving on RoomBuilderController {
  bool canPickUp(String id) => entities[id]?.item.category == 2;

  String? friendDropIssue(String id, Offset point) {
    final friend = friends[id];
    if (friend == null || !friend.collected) return 'Choose a collected friend';
    final volume = volumes
        .where((v) => v.object.region.contains(point))
        .firstOrNull;
    if (volume == null ||
        !navigationFor(roomGraph.roomOfVolume[volume.id]!).safe(point)) {
      return 'Choose clear floor space';
    }
    if (!friendSpaceFree(point, id)) return 'Leave space for the other friend';
    return null;
  }

  String? moveFriend(String id, Offset point) {
    final issue = friendDropIssue(id, point);
    if (issue != null) {
      return _reject(OperationOpcode.assignmentRejected, issue);
    }
    final friend = friends[id]!;
    if ((friend.position - point).distance < geometryEpsilon) return null;
    final volume = volumes.firstWhere((v) => v.object.region.contains(point));
    _change(() {
      friend.position = point;
      friend.homeVolume = volume.id;
      friend.activity = FriendActivity.idle;
    }, geometryChanged: false);
    return null;
  }

  RoomPlacement previewMove(
    String id,
    Offset point, {
    RoomSurface? support,
    bool snap = true,
  }) {
    final original = entities[id];
    if (original == null || !canPickUp(id)) {
      return const RoomPlacement(null, 'Choose furniture');
    }
    final group = dependents(id);
    final proposal = preview(
      original.item,
      point,
      support: support,
      quarterTurns: original.quarterTurns,
      alignment: original.alignment,
      snap: snap,
      ignoredEntities: group,
      consumeStock: false,
    );
    final next = proposal.entity;
    if (next == null) return proposal;
    final moved = RoomEntity(
      original.item,
      original.object.copyWith(
        region: next.object.region,
        planeId: next.frame.id,
      ),
      next.frame,
      support: next.support,
      face: next.face,
      quarterTurns: original.quarterTurns,
      alignment: original.alignment,
    );
    if (!proposal.valid) return RoomPlacement(moved, proposal.issue);
    if (group.contains(support?.owner)) {
      return RoomPlacement(moved, 'Choose a different support');
    }
    final moving = _movedGroup(original, moved);
    for (final item in moving.values) {
      if (surfaces.any((wall) => _wallIntersectsItem(wall, item))) {
        return RoomPlacement(moved, 'The item intersects a wall');
      }
      for (final other in entities.values.where(
        (e) =>
            !group.contains(e.id) &&
            e.support != null &&
            !e.item.isWallStructure,
      )) {
        final mapped = _mapCoplanar(
          other.frame,
          other.object.region,
          item.frame,
        );
        if (mapped != null && mapped.overlaps(item.object.region)) {
          return RoomPlacement(moved, 'Items cannot overlap');
        }
      }
      if (item.frame.origin.y < .25) {
        final footprint = mapRegion(item.object.region, (p) {
          final q = item.frame.point(p);
          return Offset(q.x, -q.z);
        });
        for (final friend in friends.values.where(
          (f) => f.collected && f.homeVolume != null,
        )) {
          if (footprint.contains(friend.position) ||
              edges(footprint.outer).any(
                (edge) =>
                    pointSegmentDistance(friend.position, edge.$1, edge.$2) <
                    friendClearance,
              )) {
            return RoomPlacement(moved, 'Leave space for the friend');
          }
        }
      }
    }
    return RoomPlacement(moved);
  }

  Map<String, RoomEntity> _movedGroup(RoomEntity original, RoomEntity moved) {
    final delta =
        moved.frame.point(moved.object.region.bounds.center) -
        original.frame.point(original.object.region.bounds.center);
    return {
      original.id: moved,
      for (final id in dependents(original.id).where((id) => id != original.id))
        id: _translatedEntity(entities[id]!, delta),
    };
  }

  RoomEntity _translatedEntity(RoomEntity e, Vector3 delta) => RoomEntity(
    e.item,
    e.object,
    CraftPlane.fromJson(
      e.frame.toJson()
        ..['origin'] = [
          e.frame.origin.x + delta.x,
          e.frame.origin.y + delta.y,
          e.frame.origin.z + delta.z,
        ],
    ),
    support: e.support,
    face: e.face,
    quarterTurns: e.quarterTurns,
    alignment: e.alignment,
  );

  String? moveFurniture(String id, RoomPlacement proposal) {
    final original = entities[id], next = proposal.entity;
    if (original == null || next == null || !canPickUp(id) || !proposal.valid) {
      return _reject(
        OperationOpcode.placementRejected,
        proposal.issue ?? 'Choose furniture and a supporting surface',
      );
    }
    final fresh = previewMove(
      id,
      next.object.region.bounds.center,
      support: next.support == null ? null : surface(next.support!, next.face!),
      snap: false,
    );
    if (!fresh.valid) {
      return _reject(OperationOpcode.placementRejected, fresh.issue!);
    }
    final moved = fresh.entity!;
    final oldCenter = original.frame.point(
      original.object.region.bounds.center,
    );
    final newCenter = moved.frame.point(moved.object.region.bounds.center);
    if ((oldCenter - newCenter).length < geometryEpsilon &&
        original.support == moved.support) {
      return null;
    }
    final group = _movedGroup(original, moved);
    _change(() => entities.addAll(group));
    return null;
  }
}
