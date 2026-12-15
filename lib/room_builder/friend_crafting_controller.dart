part of 'controller.dart';

extension FriendCrafting on RoomBuilderController {
  ActivityLocation? scheduledLocation(RoomFriend friend, DayPhase slot) {
    final explicit = friend.schedule[slot]!.location;
    if (explicit != null) return explicit;
    final floor = surface(friend.homeVolume ?? '', 'floor');
    return floor == null
        ? null
        : ActivityLocation(
            floor.owner,
            floor.frame.local(
              Vector3(
                friend.position.dx,
                floor.frame.origin.y,
                -friend.position.dy,
              ),
            ),
          );
  }

  Vector3? activityLocationPoint(ActivityLocation? location) {
    final entity = entities[location?.entityId];
    if (entity == null || location == null) return null;
    if (entity.item.isRoom) {
      final floor = surface(entity.id, 'floor');
      if (floor == null ||
          !floor.regions.any((r) => r.contains(location.local))) {
        return null;
      }
      return floor.frame.point(location.local);
    }
    if (entity.item.category != 2) return null;
    return entity.frame.point(
      entity.object.region.bounds.center,
      entity.item.height,
    );
  }

  String activityLocationLabel(ActivityLocation? location) {
    final entity = entities[location?.entityId];
    return entity == null
        ? 'Choose location'
        : entity.item.isRoom
        ? 'Floor'
        : entity.item.label;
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
      for (final slot in DayPhase.values) {
        final record = crafting.records
            .where(
              (r) => r.day == day && r.phase == slot && r.friend == friend.id,
            )
            .firstOrNull;
        if (record != null) {
          yield (work: record, complete: true);
        } else if (friend.schedule[slot]!.activity == ScheduledActivity.work) {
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

  String? setFriendActivity(
    String id,
    DayPhase slot,
    ScheduledActivity activity,
  ) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    final friend = friends[id];
    if (friend == null || !friend.collected) return 'Choose a collected friend';
    _change(() {
      friend.schedule[slot]!.activity = activity;
      _chooseActivities();
    }, geometryChanged: false);
    return null;
  }

  String? setActivityLocation(
    String id,
    DayPhase slot,
    ActivityLocation location,
  ) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    final friend = friends[id];
    if (friend == null || !friend.collected) return 'Choose a collected friend';
    if (activityLocationPoint(location) == null) {
      return 'Choose furniture or intact floor';
    }
    if (_scheduledDestination(friend, location) == null) {
      return 'Choose a reachable location';
    }
    _change(() {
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
        friend.schedule[slot]!.activity != ScheduledActivity.work) {
      result.errors.add('Schedule this friend to work');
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

  void _completeScheduledWork(RoomFriend friend) {
    final run = '$day/${phase.name}/${friend.id}';
    if (crafting.account.settledRuns.contains(run)) return;
    final result = evaluateFriendWork(friend.id, phase);
    final location = scheduledLocation(friend, phase);
    final environment = workEnvironment(location);
    final products = <String, int>{};
    if (result.valid) {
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
        phase: phase,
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
    if (productionBusy) return;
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
