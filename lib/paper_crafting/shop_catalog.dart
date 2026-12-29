import 'catalog.dart';
import 'model.dart';

enum PaperShopCategory { paper, supplies }

class PaperShopItem {
  const PaperShopItem(
    this.id,
    this.label,
    this.category,
    this.product,
    this.price, {
    this.limit = 9999,
    this.packSize = 1,
  });
  final String id, label, product;
  final PaperShopCategory category;
  final int price, limit, packSize;

  bool available(PaperEconomy economy, {required bool housedFriends}) =>
      switch (category) {
        PaperShopCategory.paper => true,
        PaperShopCategory.supplies =>
          economy.coins == 0 &&
              (economy.personal.paper['white'] ?? 0) == 0 &&
              !housedFriends,
      };
}

const patternedPapers = {'stripes', 'dots', 'gingham'};

class PaperCollection {
  const PaperCollection(this.id, this.label, this.papers);
  final String id, label;
  final List<String> papers;
}

const paperCollections = [
  PaperCollection('basic', 'Basic colors', [
    'white',
    'charcoal',
    'red',
    'gold',
    'emerald',
    'cobalt',
  ]),
  PaperCollection('pastel', 'Pastel', [
    'sage',
    'rose',
    'blue',
    'lilac',
    'ochre',
    'peach',
  ]),
  PaperCollection('patterned', 'Patterned', ['stripes', 'dots', 'gingham']),
];

final paperShopItems = <String, PaperShopItem>{
  for (final color in paperColors.keys)
    'paper/$color': PaperShopItem(
      'paper/$color',
      '${color[0].toUpperCase()}${color.substring(1)}',
      PaperShopCategory.paper,
      color,
      color == 'white'
          ? 1
          : patternedPapers.contains(color)
          ? 3
          : 2,
      packSize: 10,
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
