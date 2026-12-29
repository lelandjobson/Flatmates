import 'dart:ui';
import '../room_builder/occupancy.dart';
import '../protoplane/geometry.dart';
import '../protoplane/models.dart' show rectangle;

const paperColors = <String, Color>{
  'white': Color(0xffe8dfc6),
  'charcoal': Color(0xff34363e),
  'red': Color(0xffc95351),
  'gold': Color(0xffe5bb48),
  'emerald': Color(0xff4a9470),
  'cobalt': Color(0xff497bb7),
  'stripes': Color(0xffffffff),
  'dots': Color(0xffffffff),
  'gingham': Color(0xffffffff),
  'sage': Color(0xff9ead8c),
  'rose': Color(0xffce9994),
  'blue': Color(0xff8faeba),
  'lilac': Color(0xffb2a0be),
  'ochre': Color(0xffd6b16e),
  'peach': Color(0xffd8af91),
};

enum CraftIconView { isometric, top }

enum CraftIconStyle { colored, wireframe, whiteFaces, silhouette }

class CraftDefinition {
  const CraftDefinition(
    this.id,
    this.label, {
    required this.shortName,
    this.inputs = const {},
    this.dimensions,
    this.flat = false,
    this.workSize = 0,
    this.occupancy,
    this.iconView = CraftIconView.isometric,
    this.readingEnergyCost = 25,
  });
  final String id, label, shortName;
  String get fullName => label;
  final Map<String, int> inputs;
  final (double, double, double)? dimensions;
  final bool flat;
  final int workSize;
  final OccupancyProfile? occupancy;
  final CraftIconView iconView;
  final double readingEnergyCost;
  bool get pattern => dimensions != null;
  double get assemblyWork => inputs.values.fold(0, (a, b) => a + b) * 10;
  List<Rect> get faces {
    final (w, h, d) = dimensions!;
    if (flat) return [Rect.fromLTWH(0, 0, w, h)];
    return [
      Rect.fromLTWH(d, d, w, h),
      Rect.fromLTWH(0, d, d, h),
      Rect.fromLTWH(w + d, d, d, h),
      Rect.fromLTWH(d, 0, w, d),
      Rect.fromLTWH(d, h + d, w, d),
      Rect.fromLTWH(d, h + 2 * d, w, h),
    ];
  }

  static final _outlines = <String, Region>{};
  Region get outline => _outlines.putIfAbsent(id, _outline);
  Region _outline() {
    var regions = <Region>[];
    for (final r in faces) {
      final next = rectangle(r.width, r.height, origin: r.topLeft);
      regions = regions.isEmpty ? [next] : regions.single.union(next);
    }
    return regions.single;
  }

  List<(Offset, Offset)> get hinges {
    if (flat) return [];
    final (w, h, d) = dimensions!;
    return [
      (Offset(d, d), Offset(d, d + h)),
      (Offset(d + w, d), Offset(d + w, d + h)),
      (Offset(d, d), Offset(d + w, d)),
      (Offset(d, d + h), Offset(d + w, d + h)),
      (Offset(d, h + 2 * d), Offset(d + w, h + 2 * d)),
    ];
  }
}

const craftDefinitions = <String, CraftDefinition>{
  'leg': CraftDefinition(
    'leg',
    'Leg',
    shortName: 'LEG',
    dimensions: (4, 30, 4),
  ),
  'smallPanel': CraftDefinition(
    'smallPanel',
    'Small panel',
    shortName: 'PNL-SM',
    dimensions: (30, 30, 4),
  ),
  'widePanel': CraftDefinition(
    'widePanel',
    'Wide panel',
    shortName: 'PNL-WD',
    dimensions: (60, 30, 4),
  ),
  'pillow': CraftDefinition(
    'pillow',
    'Cushion',
    shortName: 'CUSH',
    dimensions: (50, 30, 8),
  ),
  'desk': CraftDefinition(
    'desk',
    'Desk',
    shortName: 'DESK',
    inputs: {'leg': 4, 'widePanel': 1},
    workSize: 2,
  ),
  'chair': CraftDefinition(
    'chair',
    'Chair',
    shortName: 'CHAIR',
    inputs: {'leg': 4, 'smallPanel': 2},
  ),
  'bedBase': CraftDefinition(
    'bedBase',
    'Bed base',
    shortName: 'BED-BASE',
    inputs: {'leg': 4, 'widePanel': 1},
  ),
  'bed': CraftDefinition(
    'bed',
    'Bed',
    shortName: 'BED',
    inputs: {'bedBase': 1, 'widePanel': 1, 'pillow': 2},
  ),
  'twinBed': CraftDefinition(
    'twinBed',
    'Twin bed',
    shortName: 'BED-TWN',
    inputs: {'bedBase': 1, 'pillow': 1},
  ),
  'lamp': CraftDefinition(
    'lamp',
    'Lamp',
    shortName: 'LAMP',
    inputs: {'leg': 1, 'smallPanel': 2},
  ),
  'rug': CraftDefinition(
    'rug',
    'Rug',
    shortName: 'RUG',
    dimensions: (50, 40, 0),
    flat: true,
    iconView: CraftIconView.top,
  ),
  'carpetSmall': CraftDefinition(
    'carpetSmall',
    'Small carpet',
    shortName: 'RUG-SM',
    dimensions: (35, 25, 0),
    flat: true,
    workSize: 1,
  ),
  'carpetMedium': CraftDefinition(
    'carpetMedium',
    'Medium carpet',
    shortName: 'RUG-MD',
    dimensions: (50, 40, 0),
    flat: true,
    workSize: 2,
  ),
  'carpetLarge': CraftDefinition(
    'carpetLarge',
    'Large carpet',
    shortName: 'RUG-LG',
    dimensions: (70, 50, 0),
    flat: true,
    workSize: 3,
  ),
};
