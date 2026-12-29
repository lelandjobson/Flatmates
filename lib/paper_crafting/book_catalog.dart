import 'dart:ui';

/// Authored pages: one, two or four individually readable craft illustrations.
class CraftBook {
  const CraftBook(
    this.id,
    this.title,
    this.color,
    this.pages, {
    required this.legacyRecipe,
  });
  final String id, title, legacyRecipe;
  final Color color;
  final List<List<String>> pages;
  Iterable<String> get crafts => pages.expand((page) => page);
}

const craftBooks = <String, CraftBook>{
  'bedroom': CraftBook('bedroom', 'Bedroom', Color(0xff82596c), [
    ['bedBase', 'pillow'],
    ['bed', 'twinBed'],
  ], legacyRecipe: 'twinBed'),
  'lighting': CraftBook('lighting', 'Lighting', Color(0xff897443), [
    ['lamp'],
  ], legacyRecipe: 'lamp'),
  'rugs': CraftBook('rugs', 'Rugs', Color(0xff4e7773), [
    ['rug', 'carpetSmall', 'carpetMedium', 'carpetLarge'],
  ], legacyRecipe: 'rug'),
};

CraftBook? bookForCraft(String craft) {
  for (final book in craftBooks.values) {
    if (book.crafts.contains(craft)) return book;
  }
  return null;
}
