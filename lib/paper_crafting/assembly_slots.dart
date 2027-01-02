import 'catalog.dart';

class AssemblySlotDefinition {
  const AssemblySlotDefinition(this.id, this.kind, [this.revision = 1]);
  final String id, kind;
  final int revision;
}

/// Slot references are pinned independently of the latest published part.
List<AssemblySlotDefinition> assemblySlots(String kind, [int? revision]) => [
  for (final slot in craftDefinition(kind, revision).content.slots)
    AssemblySlotDefinition(
      slot['id'],
      slot['part']['id'],
      slot['part']['revision'],
    ),
];
List<String> assemblyMaterialPaths(String kind, [int? revision]) {
  if (!craftDefinitions.containsKey(kind)) return ['body'];
  final d = craftDefinition(kind, revision);
  if (d.pattern) return ['body'];
  return [
    for (final slot in assemblySlots(kind, revision))
      for (final child in assemblyMaterialPaths(slot.kind, slot.revision))
        child == 'body' ? slot.id : '${slot.id}/$child',
  ];
}

String assemblyComponentPath(String kind, String mesh, [int? revision]) =>
    craftDefinition(kind, revision).content.presentation
            .where((m) => m['id'] == mesh)
            .firstOrNull?['component']
        as String? ??
    mesh;
String assemblyPartColor(
  String kind,
  String path,
  List<String> colors, [
  int? revision,
]) {
  if (!craftDefinitions.containsKey(kind)) {
    return colors.isEmpty ? 'white' : colors.first;
  }
  final index = assemblyMaterialPaths(
    kind,
    revision,
  ).indexOf(assemblyComponentPath(kind, path, revision));
  return colors.isEmpty
      ? 'white'
      : colors[index < 0 ? 0 : index.clamp(0, colors.length - 1)];
}
