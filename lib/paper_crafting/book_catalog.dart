import 'dart:ui';

/// Authored pages: one, two or four individually readable craft illustrations.
class CraftBook {
  const CraftBook(
    this.id,
    this.title,
    this.price,
    this.color,
    this.pages, {
    required this.legacyRecipe,
  });
  final String id, title, legacyRecipe;
  final int price;
  final Color color;
  final List<List<String>> pages;
  Iterable<String> get crafts => pages.expand((page) => page);
}

const craftBooks = <String, CraftBook>{
  'bedroom': CraftBook('bedroom', 'Bedroom', 25, Color(0xff82596c), [
    ['bedBase', 'pillow'],
    ['bed', 'twinBed'],
  ], legacyRecipe: 'twinBed'),
  'lighting': CraftBook('lighting', 'Lighting', 12, Color(0xff897443), [
    ['lamp'],
  ], legacyRecipe: 'lamp'),
  'rugs': CraftBook('rugs', 'Rugs', 8, Color(0xff4e7773), [
    ['rug', 'carpetSmall', 'carpetMedium', 'carpetLarge'],
  ], legacyRecipe: 'rug'),
};

CraftBook? bookForCraft(String craft) {
  for (final book in craftBooks.values) {
    if (book.crafts.contains(craft)) return book;
  }
  return null;
}
