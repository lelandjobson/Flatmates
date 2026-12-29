import 'dart:math' as math;
import 'model.dart';
import 'catalog.dart';
import 'shop_catalog.dart';

/// One exchange unit is a ten-sheet pack or one crafted item.
class StoreTrade {
  const StoreTrade(this.source, {this.paper, this.item});
  final String source;
  final String? paper;
  final CraftItem? item;
  int get batch => paper == null ? 1 : 10;
  String get label => paper != null
      ? '${paperShopItems['paper/$paper']?.label ?? paper} · 10 sheets'
      : item!.fullName;
  int get price {
    if (paper != null) return paperShopItems['paper/$paper']?.price ?? 0;
    if (item == null || !craftDefinitions.containsKey(item!.kind)) return 0;
    double sheets(String kind) {
      final definition = craftDefinitions[kind]!;
      if (definition.pattern) {
        return definition.faces.fold<double>(
              0,
              (sum, face) => sum + face.width * face.height,
            ) /
            10000;
      }
      return definition.inputs.entries.fold<double>(
        0,
        (sum, input) => sum + sheets(input.key) * input.value,
      );
    }

    final colors = item!.colors;
    final paperValue =
        colors.fold<double>(
          0,
          (sum, color) =>
              sum + (paperShopItems['paper/$color']?.price ?? 1) / 10,
        ) /
        math.max(1, colors.length);
    return math.max(1, (sheets(item!.kind) * paperValue).ceil());
  }

  int available(PaperEconomy economy) {
    final space = economy.spaces[source];
    if (space == null) return 0;
    if (paper != null) return (space.paper[paper] ?? 0) ~/ batch;
    return item == null ? 0 : space.inventory.count(item!);
  }

  String? sell(PaperEconomy economy, int lots) {
    if (price <= 0) return 'This item cannot be sold';
    if (lots < 1 || lots > available(economy)) {
      return paper != null
          ? 'Paper is sold in batches of 10'
          : 'Item is no longer available';
    }
    if (paper != null) {
      final stock = economy.spaces[source]!.paper;
      stock[paper!] = stock[paper!]! - lots * batch;
    } else {
      if (!economy.spaces[source]!.inventory.take(item!, lots)) {
        return 'Item is no longer available';
      }
    }
    economy.coins += price * lots;
    return null;
  }
}
