import 'dart:ui';
import '../room_builder/occupancy.dart';
import '../protoplane/geometry.dart';
import '../craft_content/definition.dart';
import '../craft_content/generated.dart';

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

/// Runtime facade over compiled content. Geometry is decoded once on demand.
class CraftDefinition {
  CraftDefinition(this.content);
  final ContentDefinition content;
  String get id => content.id;
  int get revision => content.revision;
  String get label => content.metadata['label'];
  String get shortName => content.metadata['shortName'];
  String get fullName => label;
  late final Map<String, int> inputs = {
    for (final slot in content.slots)
      slot['part']['id'] as String: content.slots
          .where((s) => s['part']['id'] == slot['part']['id'])
          .length,
  };
  NetDefinition? get net => content.net;
  (double, double, double)? get dimensions {
    final d = net?.dimensions;
    return d == null ? null : (d[0], d[1], d[2]);
  }

  bool get flat => pattern && net!.hinges.isEmpty;
  bool get pattern => content.isPart;
  int get workSize => content.metadata['workSize'] ?? 0;
  OccupancyProfile? get occupancy => content.room['occupancy'] == null
      ? null
      : OccupancyProfile.fromJson(content.room['occupancy']);
  CraftIconView get iconView => content.metadata['iconView'] == 'top'
      ? CraftIconView.top
      : CraftIconView.isometric;
  double get readingEnergyCost =>
      (content.metadata['readingEnergyCost'] as num? ?? 25).toDouble();
  double get assemblyWork => content.slots.length * 10.0;
  late final List<Region> faceRegions = [
    for (final f in net!.faces) Region.fromJson(f.polygon.toJson()),
  ];
  List<Rect> get faces => faceRegions.map((r) => r.bounds).toList();
  late final Region outline = Region.fromJson(net!.outline.toJson());
  List<(Offset, Offset)> get hinges => [
    for (final h in net!.hinges)
      (Offset(h.a.dx, h.a.dy), Offset(h.b.dx, h.b.dy)),
  ];
}

final _versions = <String, CraftDefinition>{};
CraftDefinition craftDefinition(String id, [int? revision]) {
  final content = revision == null
      ? contentRegistry.latest[id]!
      : contentRegistry.resolve(CraftRef(id, revision));
  return _versions.putIfAbsent(content.ref.key, () => CraftDefinition(content));
}

final craftDefinitions = <String, CraftDefinition>{
  for (final id in contentRegistry.latest.keys) id: craftDefinition(id),
};
