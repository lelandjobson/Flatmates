import 'model.dart';

/// Production time is independent of animation duration and money. Placement
/// commands share one setup turn per node, regardless of their count.
class PipelineTimingPolicy {
  const PipelineTimingPolicy();

  int operationTurns(PipelineCommand command) => switch (command.kind) {
    CommandKind.cut || CommandKind.fold || CommandKind.unfold => 1,
    CommandKind.move || CommandKind.rotate => 0,
  };

  int setupTurns(PipelineNode node) =>
      node.commands.any(
        (command) =>
            command.kind == CommandKind.move ||
            command.kind == CommandKind.rotate,
      )
      ? 1
      : 0;

  int nodeTurns(PipelineNode node) =>
      (node.kind == ModuleKind.paper || node.kind == ModuleKind.craft ? 1 : 0) +
      setupTurns(node) +
      node.commands.fold(
        0,
        (turns, command) => turns + operationTurns(command),
      );
}

class NodeTiming {
  const NodeTiming(this.start, this.duration);
  final int start;
  final int duration;
  int get finish => start + duration;
}

class PipelineTiming {
  const PipelineTiming(this.nodes);
  final Map<String, NodeTiming> nodes;
  int get workTurns => nodes.values.fold(0, (sum, n) => sum + n.duration);
  int get parallelTurns => nodes.values.fold(
    0,
    (latest, n) => n.finish > latest ? n.finish : latest,
  );
}

/// Call only after graph validation, with its deterministic topological order.
/// Merges wait for all predecessors; independent branches can work concurrently.
PipelineTiming schedulePipeline(
  PipelineDefinition definition,
  List<String> order, {
  PipelineTimingPolicy policy = const PipelineTimingPolicy(),
}) {
  final nodes = <String, NodeTiming>{};
  for (final id in order) {
    var start = 0;
    for (final link in definition.links.where((l) => l.to == id)) {
      final finished = nodes[link.from]!.finish;
      if (finished > start) start = finished;
    }
    nodes[id] = NodeTiming(start, policy.nodeTurns(definition.node(id)!));
  }
  return PipelineTiming(Map.unmodifiable(nodes));
}
