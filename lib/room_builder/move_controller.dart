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
    if (friend.supportLocation == null &&
        (friend.position - point).distance < geometryEpsilon) {
      return null;
    }
    final volume = volumes.firstWhere((v) => v.object.region.contains(point));
    _change(() {
      traversal.remove(id);
      friend.supportLocation = null;
      friend.posture = OccupancyPosture.stand;
      friend.position = point;
      friend.homeVolume = volume.id;
      friend.activity = FriendActivity.idle;
    }, geometryChanged: false);
    return null;
  }

  RoomPlacement previewMoveAgainstWall(
    String id,
    RoomSurface wall,
    double along,
    Vector3 eye,
  ) {
    final original = entities[id];
    if (original == null || !canPickUp(id)) {
      return const RoomPlacement(null, 'Choose furniture');
    }
    final turns = original.quarterTurns;
    final size = original.item.size;
    final target = wallFloorTarget(
      wall,
      along,
      eye,
      halfAlong: (turns.isOdd ? size.height : size.width) / 2,
      halfDepth: (turns.isOdd ? size.width : size.height) / 2,
    );
    return target == null
        ? const RoomPlacement(null, 'Choose a supporting floor')
        : previewMove(
            id,
            target.point,
            support: target.floor,
            snap: false,
            alignment: target.alignment,
          );
  }

  RoomPlacement previewMove(
    String id,
    Offset point, {
    RoomSurface? support,
    bool snap = true,
    int? quarterTurns,
    double? alignment,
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
      quarterTurns: quarterTurns ?? original.quarterTurns,
      alignment: alignment ?? original.alignment,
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
      quarterTurns: next.quarterTurns,
      alignment: next.alignment,
    );
    if (!proposal.valid) return RoomPlacement(moved, proposal.issue);
    if (group.contains(support?.owner)) {
      return RoomPlacement(moved, 'Choose a different support');
    }
    final moving = _movedGroup(original, moved);
    if (!ridersFit(moving)) {
      return RoomPlacement(moved, 'Leave space for the occupied furniture');
    }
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
          (f) =>
              f.collected &&
              f.homeVolume != null &&
              !group.contains(f.supportLocation?.owner),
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
        id: _translatedEntity(
          entities[id]!,
          delta,
          pivot: original.frame.point(original.object.region.bounds.center),
          turns: (moved.quarterTurns - original.quarterTurns) % 4,
          alignment: moved.alignment - original.alignment,
        ),
    };
  }

  RoomEntity _translatedEntity(
    RoomEntity e,
    Vector3 delta, {
    Vector3? pivot,
    int turns = 0,
    double alignment = 0,
  }) => RoomEntity(
    e.item,
    turns == 0 && alignment == 0
        ? e.object
        : e.object.copyWith(
            region: mapRegion(
              e.object.region,
              (p) => rotatePlacementPoint(
                p,
                e.frame.local(pivot!),
                turns,
                alignment,
              ),
            ),
          ),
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
    quarterTurns: (e.quarterTurns + turns) % 4,
    alignment: e.alignment + alignment,
  );

  String? rotateFurniture(String id) {
    final entity = entities[id];
    if (productionBusy) return 'Wait for crafting to finish';
    if (entity == null ||
        !entity.item.placementActions.contains(PlacementAction.rotate)) {
      return 'Choose furniture to rotate';
    }
    return moveFurniture(
      id,
      previewMove(
        id,
        entity.object.region.bounds.center,
        support: entity.support == null
            ? null
            : surface(entity.support!, entity.face!),
        snap: false,
        quarterTurns: (entity.quarterTurns + 1) % 4,
      ),
    );
  }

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
      quarterTurns: next.quarterTurns,
      alignment: next.alignment,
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
        original.support == moved.support &&
        original.quarterTurns == moved.quarterTurns &&
        (original.alignment - moved.alignment).abs() < geometryEpsilon) {
      return null;
    }
    final group = _movedGroup(original, moved);
    final turns = (moved.quarterTurns - original.quarterTurns) % 4;
    final alignment = moved.alignment - original.alignment;
    _change(() {
      if (turns != 0 || alignment != 0) {
        List<double> rotateVector(Vector3 v) {
          final xy = rotatePlacementPoint(
            Offset(v.x, v.y),
            Offset.zero,
            turns,
            alignment,
          );
          return [xy.dx, xy.dy, v.z];
        }

        for (var i = 0; i < marks.length; i++) {
          final mark = marks[i];
          final owner = entities[mark.room];
          if (!group.containsKey(mark.room) || owner == null) continue;
          marks[i] = FaceMark(
            mark.id,
            mark.room,
            mark.face,
            mark.meshFrame != null
                ? mark.points
                : [
                    for (final p in mark.points)
                      rotatePlacementPoint(
                        p,
                        owner.object.region.bounds.center,
                        turns,
                        alignment,
                      ),
                  ],
            cut: mark.cut,
            meshFrame: mark.meshFrame == null
                ? null
                : CraftPlane.fromJson(
                    mark.meshFrame!.toJson()
                      ..['origin'] = rotateVector(mark.meshFrame!.origin)
                      ..['u'] = rotateVector(mark.meshFrame!.u)
                      ..['v'] = rotateVector(mark.meshFrame!.v),
                  ),
          );
        }
      }
      entities.addAll(group);
    });
    return null;
  }
}
