import 'model.dart';

/// Friend-owned boards record one operation type per module. Demo boards keep
/// their original tool behavior; these rules are applied explicitly by the game.
int pipelineActions(PipelineDefinition d) => d.nodes.fold(
  0,
  (n, node) =>
      n +
      node.commands.length +
      (node.createsPaper ? 1 : 0) +
      node.assembly.length,
);

bool moduleAllows(ModuleKind module, CommandKind command) => switch (module) {
  ModuleKind.cut => command == CommandKind.cut,
  ModuleKind.fold => command == CommandKind.fold,
  ModuleKind.move => command == CommandKind.move,
  ModuleKind.rotate => command == CommandKind.rotate,
  ModuleKind.unfold => command == CommandKind.unfold,
  _ => false,
};

Set<Cell> friendPipelineCells(int level) {
  final count = const [3, 6, 9, 16][level.clamp(1, 4) - 1];
  final columns = level >= 4 ? 4 : 3;
  return {for (var i = 0; i < count; i++) (x: i % columns, y: i ~/ columns)};
}

String? friendPipelineIssue(PipelineDefinition d, int level) {
  final cells = friendPipelineCells(level);
  if (d.cells.length != cells.length ||
      !d.cells.containsAll(cells) ||
      d.nodes.length > cells.length ||
      d.nodes.any((n) => !cells.contains(n.cell)) ||
      d.nodes.map((n) => n.cell).toSet().length != d.nodes.length) {
    return 'This skill level allows ${cells.length} module squares';
  }
  for (final node in d.nodes) {
    if (node.commands.any((c) => !moduleAllows(node.kind, c.kind)) ||
        (!node.assemblesCraft && node.assembly.isNotEmpty)) {
      return '${node.kind.label} modules allow only their own operation';
    }
  }
  if (pipelineActions(d) > cells.length * 3) {
    return 'This friend has ${cells.length * 3} actions across all modules';
  }
  return null;
}
