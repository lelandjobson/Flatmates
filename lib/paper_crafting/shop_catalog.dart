import 'catalog.dart';
import 'model.dart';

enum PaperShopCategory { paper, blueprints, supplies }

class PaperShopItem {
  const PaperShopItem(
    this.id,
    this.label,
    this.category,
    this.product,
    this.price, {
    this.limit = 9999,
  });
  final String id, label, product;
  final PaperShopCategory category;
  final int price, limit;

  bool available(PaperEconomy economy, {required bool housedFriends}) =>
      switch (category) {
        PaperShopCategory.paper => true,
        PaperShopCategory.blueprints => !economy.unlocked.contains(product),
        PaperShopCategory.supplies =>
          economy.coins == 0 &&
              (economy.personal.paper['white'] ?? 0) == 0 &&
              !housedFriends,
      };
}

final paperShopItems = <String, PaperShopItem>{
  for (final color in paperColors.keys)
    'paper/$color': PaperShopItem(
      'paper/$color',
      '${color[0].toUpperCase()}${color.substring(1)}',
      PaperShopCategory.paper,
      color,
      color == 'white' ? 1 : 2,
    ),
  'blueprint/twinBed': const PaperShopItem(
    'blueprint/twinBed',
    'Twin bed',
    PaperShopCategory.blueprints,
    'twinBed',
    25,
    limit: 1,
  ),
  'supplies': const PaperShopItem(
    'supplies',
    'Emergency supplies',
    PaperShopCategory.supplies,
    'white',
    0,
    limit: 1,
  ),
};

/// Session-only basket. No inventory or coins change until checkout succeeds.
class PaperShopCart {
  final quantities = <String, int>{};
  int get total => quantities.entries.fold(
    0,
    (sum, line) => sum + (paperShopItems[line.key]?.price ?? 0) * line.value,
  );
  void setQuantity(String id, int quantity) {
    final item = paperShopItems[id];
    if (item == null) return;
    final count = quantity.clamp(0, item.limit);
    if (count == 0) {
      quantities.remove(id);
    } else {
      quantities[id] = count;
    }
  }
}
