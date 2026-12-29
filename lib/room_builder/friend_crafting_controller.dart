part of 'controller.dart';

extension FriendCrafting on RoomBuilderController {
  /// Activity follows the current destination, never an independent saved choice.
  ScheduledActivity scheduledActivity(RoomFriend friend, DayPhase slot) =>
      activityAtLocation(scheduledLocation(friend, slot));

  ScheduledActivity activityAtLocation(ActivityLocation? location) =>
      activityForAssignmentItem(
        activityLocationPoint(location) == null
            ? null
            : entities[location?.entityId]?.item,
      );

  ActivityLocation? scheduledLocation(RoomFriend friend, DayPhase slot) {
    final explicit = friend.schedule[slot]!.location;
    if (explicit != null) return explicit;
    final home = residencyLocation(friend);
    if (home != null) return home;
    final floor = surface(friend.homeVolume ?? '', 'floor');
    if (floor == null || floor.regions.isEmpty) return null;
    final local = floor.frame.local(
      Vector3(friend.position.dx, floor.frame.origin.y, -friend.position.dy),
    );
    if (floor.regions.any((r) => r.contains(local))) {
      return ActivityLocation(floor.owner, local);
    }
    final triangle = floor.regions.first.triangles.first;
    return ActivityLocation(
      floor.owner,
      triangle.reduce((a, b) => a + b) / triangle.length.toDouble(),
    );
  }

  Vector3? activityLocationPoint(ActivityLocation? location) {
    if (location == null ||
        !location.local.dx.isFinite ||
        !location.local.dy.isFinite) {
      return null;
    }
    if (location.isGround) {
      return Vector3(location.local.dx, 0, -location.local.dy);
    }
    final entity = entities[location.entityId];
    if (entity == null) return null;
    if (entity.item.isRoom) {
      final floor = surface(entity.id, 'floor');
      if (floor == null ||
          !floor.regions.any((r) => r.contains(location.local))) {
        return null;
      }
      return floor.frame.point(location.local);
    }
    if (entity.item.category != 2) return null;
    final occupied = occupancy.placements(entity.id).firstOrNull;
    if (occupied != null) return occupancy.point(occupied);
    return entity.frame.point(
      entity.object.region.bounds.center,
      entity.item.height,
    );
  }

  String activityLocationLabel(ActivityLocation? location) {
    if (location?.isGround == true) {
      return locationRoom(location) == null ? 'Outside' : 'Room';
    }
    final entity = entities[location?.entityId];
    return entity == null
        ? 'Choose location'
        : entity.item.isRoom
        ? 'Room'
        : entity.item.label;
  }

  /// A spot acquires room membership from actual floor geometry, not a home ID.
  ActivityLocation locationAtGround(Offset point) {
    for (final floor in surfaces.where(
      (s) => s.key == 'floor' && entities[s.owner]?.item.isRoom == true,
    )) {
      final local = floor.frame.local(
        Vector3(point.dx, floor.frame.origin.y, -point.dy),
      );
      if (floor.regions.any((r) => r.contains(local))) {
        return ActivityLocation(floor.owner, local);
      }
    }
    return ActivityLocation.ground(point);
  }

  int restBenefit(ActivityLocation? location) =>
      switch (entities[location?.entityId]?.item) {
        RoomItem.bed || RoomItem.twinBed => 6,
        RoomItem.pillow || RoomItem.bedBase => 4,
        _ => locationRoom(location) == null ? 1 : 3,
      };

  int dailyFriendIncome(RoomFriend friend) => friendRoom(friend) == null
      ? 0
      : 5 +
            (friend.happiness >= 90
                ? 2
                : friend.happiness >= 70
                ? 1
                : 0);

  /// Projected player income: nightly contribution plus affordable scheduled rent.
  int estimatedFriendIncome(RoomFriend friend) {
    if (paper == null || !friend.collected) return 0;
    final daytimeRent = friend.daytimeSlots.fold(0.0, (total, slot) {
      final rent = locationRent(scheduledLocation(friend, slot));
      return total +
          (rent <= friend.spendingLimit ? rent / friend.daytimeCount : 0);
    });
    final nightRent = locationRent(residencyLocation(friend));
    return dailyFriendIncome(friend) +
        daytimeRent.floor() +
        (nightRent <= friend.spendingLimit ? nightRent : 0);
  }

  ({int throughput, double quality}) workEnvironment(
    ActivityLocation? location,
  ) => switch (entities[location?.entityId]?.item) {
    RoomItem.desk => (throughput: 2, quality: 1.25),
    RoomItem.bed => (throughput: 1, quality: .8),
    _ => (throughput: 1, quality: 1.0),
  };

  Iterable<({WorkRecord work, bool complete})> get dailyCrafting sync* {
    for (final friend in friends.values.where((f) => f.collected)) {
      for (final slot in friend.daytimeSlots) {
        final record = crafting.records
            .where(
              (r) => r.day == day && r.phase == slot && r.friend == friend.id,
            )
            .firstOrNull;
        if (record != null) {
          yield (work: record, complete: true);
        } else if (scheduledActivity(friend, slot) == ScheduledActivity.work) {
          final location = scheduledLocation(friend, slot);
          final environment = workEnvironment(location);
          final products = <String, int>{};
          for (final node in friend.pipeline.nodes.where(
            (n) => n.assemblesCraft,
          )) {
            products.update(
              node.blueprintId,
              (n) => n + environment.throughput,
              ifAbsent: () => environment.throughput,
            );
          }
          yield (
            work: WorkRecord(
              day: day,
              phase: slot,
              friend: friend.id,
              location: location,
              quality: environment.quality,
              products: products,
            ),
            complete: false,
          );
        }
      }
    }
  }

  String? setDaytimeDivisions(String id, int count) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    final friend = friends[id];
    if (friend == null || !friend.collected) return 'Choose a collected friend';
    if (count < 1 || count > friend.maxDaytimeDivisions) {
      return 'Friend level too low';
    }
    if (friend.daytimeDivisions == count) return null;
    _change(() {
      friend.prepareDaytimeSlots(count);
      friend.daytimeDivisions = count;
      _chooseActivities();
    }, geometryChanged: false);
    return null;
  }

  String? setActivityLocation(
    String id,
    DayPhase slot,
    ActivityLocation? location,
  ) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    final friend = friends[id];
    if (friend == null || !friend.collected) return 'Choose a collected friend';
    if (location != null && activityLocationPoint(location) == null) {
      return 'Choose furniture or a ground location';
    }
    _change(() {
      friend.prepareDaytimeSlots(slot.index + 1);
      friend.schedule[slot]!.location = location;
      _chooseActivities();
    }, geometryChanged: false);
    return null;
  }

  String? saveFriendPipeline(String id, PipelineDefinition definition) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    final friend = friends[id];
    if (friend == null || !friend.collected) return 'Choose a collected friend';
    final issue = friendPipelineIssue(definition, friend.skillLevel);
    if (issue != null) return issue;
    _change(() => friend.pipeline = definition.clone(), geometryChanged: false);
    return null;
  }

  PipelineEvaluation evaluateFriendWork(String id, DayPhase slot) {
    final friend = friends[id]!;
    final result = evaluatePipeline(friend.pipeline);
    final issue = friendPipelineIssue(friend.pipeline, friend.skillLevel);
    if (issue != null) result.errors.add(issue);
    final location = scheduledLocation(friend, slot);
    if (!friend.collected ||
        scheduledActivity(friend, slot) != ScheduledActivity.work) {
      result.errors.add('Assign this friend to a desk');
    }
    if (location == null || _scheduledDestination(friend, location) == null) {
      result.errors.add('Choose a reachable work location');
    }
    if (result.products.isEmpty) result.errors.add('Complete a craft output');
    if (crafting.account.money < result.cost) {
      result.errors.add('Not enough money for materials');
    }
    return result;
  }

  void _completeScheduledWork(RoomFriend friend, int duration) {
    final slot = activeDaytimeSlot(friend);
    final run = '$day/$dayTick/${friend.id}';
    if (crafting.account.settledRuns.contains(run)) return;
    final result = evaluateFriendWork(friend.id, slot);
    final location = scheduledLocation(friend, slot);
    final environment = workEnvironment(location);
    final products = <String, int>{};
    if (result.valid) {
      if (friend.timedAmount('pipelineWork', 1, duration) == 0) return;
      crafting.account.settle(run, result, friend.pipeline.revision);
      for (final product in result.products) {
        final entry = crafting.account.inventory[product.key]!;
        entry.quantity += environment.throughput - 1;
        products.update(
          product.blueprintId,
          (n) => n + environment.throughput,
          ifAbsent: () => environment.throughput,
        );
        final item = product.standard
            ? RoomItem.buildable
                  .where((i) => i.blueprint == product.blueprintId)
                  .firstOrNull
            : null;
        if (item != null) {
          stock[item] = stock[item]! + environment.throughput;
          crafting.craftedStock.update(
            item.name,
            (n) => n + environment.throughput,
            ifAbsent: () => environment.throughput,
          );
          entry.quantity -= environment.throughput;
          if (entry.quantity == 0) {
            crafting.account.inventory.remove(product.key);
          }
        }
      }
    }
    crafting.records.add(
      WorkRecord(
        day: day,
        phase: slot,
        friend: friend.id,
        location: location,
        quality: environment.quality,
        products: products,
        issue: result.valid ? null : result.messages.first,
      ),
    );
  }

  /// Save the complete phase before exposing inventory or the next clock state.
  Future<void> advancePhasePersisted(
    Future<void> Function(RoomBuilderController) persist,
  ) async {
    if (!canAdvancePhase) return;
    endReading();
    productionBusy = true;
    _craftingChanged();
    RoomBuilderController? staged;
    try {
      staged = RoomBuilderController.fromJson(
        toJson(),
        expandedDemoInventory: true,
      );
      staged.advancePhase();
      await persist(staged);
      _restoreWorld(staged._worldJson());
      _undo.clear();
      _redo.clear();
    } finally {
      staged?.dispose();
      productionBusy = false;
      _craftingChanged();
    }
  }
}
