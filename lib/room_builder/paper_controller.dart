part of 'controller.dart';

extension PaperWorld on RoomBuilderController {
  int architectureCost(RoomItem item) => switch (item) {
    RoomItem.square => 5,
    RoomItem.triangle => 4,
    _ => 1,
  };
  void activatePaperEconomy() =>
      _change(enablePaperEconomy, geometryChanged: false);
  void enablePaperEconomy() {
    if (paper != null) return;
    final e = PaperEconomy(starterSupplies: false);
    e.coins = crafting.account.money;
    e.personal.paper['white'] = 0;
    for (final item in RoomItem.values) {
      final quantity = stock[item] ?? 0;
      if (item.category < 2) {
        e.personal.paper['white'] =
            e.personal.paper['white']! + quantity * architectureCost(item);
      } else if (quantity > 0) {
        final value = CraftItem(item.name);
        final fit = math.min(quantity, e.personal.inventory.roomFor(value));
        if (fit > 0) e.personal.inventory.add(value, fit);
        if (quantity > fit) {
          e.personal.inventory.overflow.add(ItemStack(value, quantity - fit));
        }
      }
    }
    for (final stack in crafting.account.inventory.values) {
      // Keep legacy variations as distinct, withdrawable items as well.
      final value = CraftItem(
        stack.product.blueprintId,
        null,
        stack.product.standard ? '' : stack.product.signature,
      );
      e.personal.inventory.overflow.add(ItemStack(value, stack.quantity));
    }
    for (final friend in friends.values) {
      e.archivedPrograms[friend.id] = friend.pipeline.toJson();
    }
    for (final entity in entities.values) {
      if (entity.item.category < 2) {
        e.paidArchitecture[entity.id] = architectureCost(entity.item);
      } else {
        e.placed[entity.id] = CraftItem(entity.item.name);
      }
    }
    paper = e;
    syncWorkAreas();
  }

  void syncWorkAreas() {
    final economy = paper;
    if (economy == null) return;
    for (final e in entities.values) {
      final size = craftDefinitions[e.item.name]?.workSize ?? 0;
      if (size > 0) {
        economy.spaces.putIfAbsent(e.id, () => CraftSpace(e.id, size));
      }
    }
    economy.ensureAreaDesignators();
  }

  bool canSupply(RoomItem item) {
    final e = paper;
    if (e == null) return (stock[item] ?? 0) > 0;
    if (item.category < 2) {
      return (e.personal.paper['white'] ?? 0) >= architectureCost(item);
    }
    final selected = placementItem;
    if (selected != null && selected.kind == item.name) {
      return (e.spaces[placementInventory]?.inventory.count(selected) ?? 0) > 0;
    }
    return e.personal.inventory.stacks.any(
      (s) => s.item.kind == item.name && s.count > 0,
    );
  }

  Map<RoomItem, int> get availableStock => paper == null
      ? stock
      : {
          for (final item in RoomItem.values)
            item: item.category < 2
                ? (paper!.personal.paper['white'] ?? 0) ~/
                      architectureCost(item)
                : [
                        ...paper!.personal.inventory.stacks,
                        ...paper!.personal.inventory.overflow,
                      ]
                      .where((s) => s.item.kind == item.name)
                      .fold(0, (n, s) => n + s.count),
        };
  void consumePlacement(RoomEntity placed) {
    final e = paper!;
    if (placed.item.category < 2) {
      final cost = architectureCost(placed.item);
      e.personal.paper['white'] = e.personal.paper['white']! - cost;
      e.paidArchitecture[placed.id] = cost;
    } else {
      final inventory =
          e.spaces[placementInventory]?.inventory ?? e.personal.inventory;
      final item =
          placementItem ??
          inventory.stacks
              .firstWhere((s) => s.item.kind == placed.item.name)
              .item;
      if (!inventory.take(item)) {
        throw StateError('Item is no longer available');
      }
      e.placed[placed.id] = item;
    }
    syncWorkAreas();
  }

  void refundPlacement(RoomEntity e) {
    final economy = paper!;
    final cost = economy.paidArchitecture.remove(e.id) ?? 0;
    economy.personal.paper.update(
      'white',
      (n) => n + cost,
      ifAbsent: () => cost,
    );
    final item = economy.placed.remove(e.id);
    if (item != null) economy.personal.inventory.add(item);
    economy.spaces.remove(e.id);
    economy.rents.remove(e.id);
  }

  /// Mutate an isolated draft, then publish it through the existing history/save path.
  String? editPaper(String? Function(PaperEconomy) operation) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    if (paper == null) return 'Open the paper economy first';
    final next = PaperEconomy.fromJson(paper!.toJson());
    final issue = operation(next);
    if (issue != null) return issue;
    _change(() => paper = next, geometryChanged: false);
    return null;
  }

  bool get hasHousedFriends =>
      friends.values.any((f) => f.collected && f.homeVolume != null);

  String? paperShopIssue(Map<String, int> quantities) {
    if (productionBusy) return 'Wait for the phase to finish saving';
    final e = paper;
    if (e == null) return 'Open the paper economy first';
    if (quantities.isEmpty) return 'Choose an item';
    var total = 0;
    for (final line in quantities.entries) {
      final item = paperShopItems[line.key];
      if (item == null) return 'Item is no longer available';
      if (line.value < 1 || line.value > item.limit) {
        return 'Choose a quantity from 1–${item.limit}';
      }
      if (!item.available(e, housedFriends: hasHousedFriends)) {
        return item.category == PaperShopCategory.blueprints
            ? 'Blueprint already owned'
            : 'Supplies are not needed';
      }
      total += item.price * line.value;
    }
    return e.coins < total ? 'Not enough coins' : null;
  }

  /// Validate every line, then commit the entire order as one history/save event.
  String? checkoutPaperShop(Map<String, int> quantities) {
    final order = Map<String, int>.of(quantities);
    final issue = paperShopIssue(order);
    if (issue != null) return issue;
    return editPaper((e) {
      for (final line in order.entries) {
        final item = paperShopItems[line.key]!;
        e.coins -= item.price * line.value;
        if (item.category == PaperShopCategory.blueprints) {
          e.unlock(item.product);
        } else {
          e.personal.paper.update(
            item.product,
            (n) => n + line.value,
            ifAbsent: () => line.value,
          );
        }
      }
      return null;
    });
  }

  String? buyPaper(String color, int amount) =>
      checkoutPaperShop({'paper/$color': amount});
  String? buyBlueprint(String id) => checkoutPaperShop({'blueprint/$id': 1});
  String? emergencyPaper() => checkoutPaperShop({'supplies': 1});
  String? setRent(String id, int amount) => editPaper((e) {
    if ((!entities.containsKey(id) && !roomGraph.rooms.containsKey(id)) ||
        amount < 0 ||
        amount > 20) {
      return 'Choose a rent from 0–20';
    }
    e.rents[id] = amount;
    return null;
  });
  String? locationRoom(ActivityLocation? location) {
    if (location?.isGround == true) {
      final mapped = locationAtGround(location!.local);
      return mapped.isGround ? null : roomGraph.roomOfVolume[mapped.entityId];
    }
    final entity = entities[location?.entityId];
    if (entity == null) return null;
    return entity.item.isRoom
        ? roomGraph.roomOfVolume[entity.id]
        : objectGraph.nodes[entity.id]?.rooms.firstOrNull;
  }

  int locationRent(ActivityLocation? location) {
    if (paper == null) return 0;
    return (paper!.rents[locationRoom(location)] ?? 0) +
        (paper!.rents[location?.entityId] ?? 0);
  }

  void _income(String id, int amount) {
    paper!.coins += amount;
    paper!.revenue.update(
      '$day/$id',
      (n) => n + amount,
      ifAbsent: () => amount,
    );
  }

  void _paperPhase() {
    final e = paper!;
    final key = '$day/time/$dayTick';
    final duration = elapsedSixths;
    final night = isNight;
    if (e.settled.contains(key)) return;
    syncWorkAreas();
    _reconcileActivities();
    final workers = <String, List<RoomFriend>>{};
    final accepted = <RoomFriend, ActivityLocation>{};
    for (final f in friends.values.where((f) => f.collected)) {
      final location = activeLocation(f);
      if (location == null || _scheduledDestination(f, location) == null) {
        continue;
      }
      if (locationRent(location) > f.spendingLimit) {
        f.happiness = math.max(
          0,
          f.happiness - f.timedAmount('unaffordable', 5, duration),
        );
        continue;
      }
      if (activeActivity(f) == ScheduledActivity.work) {
        if (!e.spaces.containsKey(location.entityId)) continue;
        workers.putIfAbsent(location.entityId, () => []).add(f);
      }
      accepted[f] = location;
    }
    final worked = <String>{};
    for (final entry in workers.entries) {
      final used = PaperCraftEngine(
        e,
        e.spaces[entry.key]!,
        day: day,
      ).produce(e.balance.friendWork * entry.value.length * duration / 6);
      if (used > 0) worked.add(entry.key);
    }
    for (final entry in accepted.entries) {
      final f = entry.key, location = entry.value, activity = activeActivity(f);
      if (activity == ScheduledActivity.work &&
          !worked.contains(location.entityId)) {
        continue;
      }
      final rent = locationRent(location), limit = f.spendingLimit;
      final room = locationRoom(location);
      if (room != null) {
        _income(
          room,
          f.timedAmount('rent/$room', e.rents[room] ?? 0, duration),
        );
      }
      _income(
        location.entityId,
        f.timedAmount(
          'rent/${location.entityId}',
          e.rents[location.entityId] ?? 0,
          duration,
        ),
      );
      f.position =
          _scheduledDestination(f, location, requireFree: true) ?? f.position;
      final happy = switch (activity) {
        ScheduledActivity.play => 2,
        ScheduledActivity.rest => restBenefit(location),
        _ => 0,
      };
      f.happiness =
          (f.happiness +
                  f.timedAmount('happiness', happy, duration) -
                  f.timedAmount(
                    'rentPenalty',
                    rent > limit * .75 ? 2 : 0,
                    duration,
                  ))
              .clamp(0, 100);
      f.gainXp(f.timedAmount('experience', 10, duration));
    }
    e.settled.add(key);
    if (night) {
      for (final f in friends.values.where((f) => f.collected)) {
        f.badNights = f.happiness < 20 ? f.badNights + 1 : 0;
        if (f.badNights >= 3) {
          f.departedDay = day;
          f.collected = false;
          f.homeVolume = null;
          f.activity = null;
          continue;
        }
        final home = friendRoom(f);
        if (home != null) {
          _income(home, dailyFriendIncome(f));
        }
      }
      e.work = e.balance.personalWork;
      PaperCraftEngine(e, e.personal).completePersonalAssemblies();
    }
    _advanceClock(duration);
    _chooseActivities();
    _undo.clear();
    _redo.clear();
  }

  String? inviteFriend(String id, String roomId) {
    final f = friends[id], room = roomGraph.rooms[roomId];
    if (f == null ||
        f.departedDay == null ||
        day <= f.departedDay! + 1 ||
        room == null) {
      return 'This friend is not ready to return';
    }
    final limit = ((3 + 2 * (f.progressionLevel - 1)) * .9).floor();
    if ((paper?.rents[roomId] ?? 0) > limit) {
      return 'Offer a more affordable home';
    }
    final cell = navigationFor(roomId).nearest(
      entities[room.volumes.first]!.object.region.bounds.center,
      available: (p) => friendSpaceFree(p, id),
    );
    if (cell == null) return 'No free floor space';
    _change(() {
      f.collected = true;
      f.departedDay = null;
      f.badNights = 0;
      f.happiness = 40;
      f.homeVolume = room.volumes.first;
      f.position = FriendNavigation.at(cell);
    }, geometryChanged: false);
    return null;
  }

  String? encloseFloor(String id) {
    final floor = entities[id];
    if (floor?.item != RoomItem.floor || paper == null) {
      return 'Choose a square floor';
    }
    if ((paper!.personal.paper['white'] ?? 0) < 4) {
      return 'Four white sheets needed';
    }
    _change(() {
      entities[id] = RoomEntity(RoomItem.square, floor!.object, floor.frame);
      paper!.personal.paper['white'] = paper!.personal.paper['white']! - 4;
      paper!.paidArchitecture.update(id, (n) => n + 4, ifAbsent: () => 4);
    }, volumesChanged: true);
    _operationEvents.add(
      OperationEvent(OperationOpcode.entityPlaced, entityId: id),
    );
    return null;
  }
}
