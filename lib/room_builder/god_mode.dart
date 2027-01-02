part of 'controller.dart';

extension RoomGodMode on RoomBuilderController {
  /// Developer grants are kept when disabled; normal consumption then resumes.
  /// This preference lives outside gameplay history, like other Devtools tuning.
  void setGodMode(bool enabled) {
    if (_godMode == enabled) return;
    _godMode = enabled;
    _replenishGodSupplies();
    _craftingChanged();
  }

  void _replenishGodSupplies() {
    if (!godMode) return;
    final economy = paper;
    if (economy == null) {
      for (final item in RoomItem.values) {
        final grant = math.max(0, 999 - (stock[item] ?? 0));
        stock[item] = (stock[item] ?? 0) + grant;
        // Preserve the stock + placed = preset + produced save invariant.
        crafting.craftedStock.update(
          item.name,
          (n) => n + grant,
          ifAbsent: () => grant,
        );
      }
      return;
    }

    final space = economy.personal, old = economy.personal.inventory;
    final missing = craftDefinitions.keys
        .where((kind) => old.count(CraftItem(kind)) < 999)
        .length;
    final requiredSlots =
        space.occupiedInventorySlots +
        missing +
        paperColors.keys
            .where((color) => (space.paper[color] ?? 0) == 0)
            .length;
    if (old.stackLimit != 999 || old.capacity < requiredSlots) {
      // Consolidate legacy overflow without dropping colors, variants or stock.
      final grouped = <String, ItemStack>{};
      for (final stack in [...old.stacks, ...old.overflow]) {
        grouped
                .putIfAbsent(stack.item.key, () => ItemStack(stack.item, 0))
                .count +=
            stack.count;
      }
      final slots =
          grouped.values.fold<int>(0, (n, s) => n + (s.count / 999).ceil()) +
          craftDefinitions.length +
          paperColors.length +
          4;
      final expanded = CraftInventory(
        math.max(old.capacity, slots),
        stackLimit: 999,
      );
      for (final stack in grouped.values) {
        expanded.add(stack.item, stack.count);
      }
      space.inventory = expanded;
    }
    for (final kind in craftDefinitions.keys) {
      final item = CraftItem(kind);
      final missing = 999 - space.inventory.count(item);
      if (missing > 0) space.inventory.add(item, missing);
      economy.unlock(kind);
    }
    for (final color in paperColors.keys) {
      space.paper[color] = math.max(999, space.paper[color] ?? 0);
    }
  }
}
