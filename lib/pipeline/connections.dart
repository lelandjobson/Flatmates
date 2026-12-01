import 'engine.dart';
import 'model.dart';

/// One edit, including initial routing, shared by the matrix and node editor.
/// Assembly pieces have already been consumed and must not become outputs.
PipelineDefinition connectPipeline(
  PipelineDefinition definition,
  PipelineLink link, {
  bool assignUnassigned = true,
}) {
  final next = definition.clone()..links.add(link);
  final errors = validateGraph(next);
  if (errors.isNotEmpty) throw FormatException(errors.first);
  if (assignUnassigned && (link.to != null || link.pending)) {
    final source = next.node(link.from)!;
    final preview = evaluatePipeline(definition).nodes[link.from];
    for (final piece in preview?.pieces ?? <PipelinePaper>[]) {
      if (!source.outputs.containsKey(piece.id) &&
          !source.assembly.contains(piece.id)) {
        source.outputs[piece.id] = link.port;
      }
    }
  }
  return next;
}

PipelineDefinition disconnectPipeline(
  PipelineDefinition definition,
  PipelineLink link,
) {
  final next = definition.clone();
  next.links.removeWhere((l) => l.from == link.from && l.port == link.port);
  next.node(link.from)?.outputs.removeWhere((_, port) => port == link.port);
  return next;
}

class ConnectionChoice {
  const ConnectionChoice(this.link, {this.disconnect = false});
  final PipelineLink link;
  final bool disconnect;

  String label(PipelineDefinition d) {
    String name(String id) {
      final node = d.node(id)!;
      return '${node.kind.label} (${node.cell.x + 1}, ${node.cell.y + 1})';
    }

    final destination = link.pending
        ? 'Open ${link.port.label} end'
        : link.to == null
        ? 'Inventory · ${link.port.label}'
        : name(link.to!);
    return '${disconnect ? 'Disconnect' : 'Connect'} ${name(link.from)} → $destination';
  }
}

/// Directions that are actually legal, or the existing link to disconnect.
List<ConnectionChoice> connectionChoices(
  PipelineDefinition d,
  PipelineNode a,
  Port port,
) {
  final existing = d.links
      .where(
        (l) =>
            l.from == a.id && l.port == port ||
            l.to == a.id && l.port.opposite == port,
      )
      .firstOrNull;
  if (existing != null) return [ConnectionChoice(existing, disconnect: true)];
  final b = d.at(neighbor(a.cell, port));
  final export =
      !d.cells.contains(neighbor(a.cell, port)) && a.kind == ModuleKind.craft;
  final links = b == null
      ? [
          if (!export ||
              !d.links.any((l) => l.from == a.id && l.to == null && !l.pending))
            PipelineLink(a.id, port, null, pending: !export),
        ]
      : [
          PipelineLink(a.id, port, b.id),
          PipelineLink(b.id, port.opposite, a.id),
        ];
  return [
    for (final link in links)
      if (validateGraph(d.clone()..links.add(link)).isEmpty)
        ConnectionChoice(link),
  ];
}

/// Complete compatible open ends after a module is placed. Conflicting ends
/// remain visible and continue to block production, instead of disappearing.
PipelineDefinition resolvePendingConnections(PipelineDefinition definition) {
  var next = definition.clone();
  for (var i = 0; i < next.links.length; i++) {
    final link = next.links[i];
    if (!link.pending) continue;
    final source = next.node(link.from)!;
    final destination = next.at(neighbor(source.cell, link.port));
    if (destination == null) continue;
    final trial = next.clone();
    trial.links[i] = PipelineLink(link.from, link.port, destination.id);
    if (validateGraph(trial).isEmpty) next = trial;
  }
  return next;
}

/// Cycle a physical crossing: A, B, both, none. Illegal states are skipped.
/// Existing directions and piece assignments survive whenever a pipe stays on.
/// New pipes prefer the first endpoint as source; the reverse is tried if needed.
PipelineDefinition cyclePipelineConnections(
  PipelineDefinition definition,
  List<(Cell, Cell)> pairs,
) {
  assert(pairs.length <= 2);
  PipelineLink? existing((Cell, Cell) pair) => definition.links.where((l) {
    final from = definition.node(l.from)?.cell;
    if (from == null) return false;
    final to = neighbor(from, l.port);
    return (from == pair.$1 && to == pair.$2) ||
        (from == pair.$2 && to == pair.$1);
  }).firstOrNull;
  final links = pairs.map(existing).toList();
  var mask = 0;
  for (var i = 0; i < links.length; i++) {
    if (links[i] != null) mask |= 1 << i;
  }
  final states = 1 << pairs.length;
  for (var step = 1; step < states; step++) {
    final nextMask = (mask + step) % states;
    var next = definition.clone();
    for (var i = 0; i < pairs.length; i++) {
      if (nextMask & (1 << i) == 0 && links[i] != null) {
        next = disconnectPipeline(next, links[i]!);
      }
    }
    var valid = true;
    for (var i = 0; i < pairs.length; i++) {
      if (nextMask & (1 << i) == 0 || links[i] != null) continue;
      final (a, b) = pairs[i];
      final source = next.at(a) ?? next.at(b);
      if (source == null) {
        valid = false;
        break;
      }
      final target = source.cell == a ? b : a;
      final port = Port.values.firstWhere(
        (p) => neighbor(source.cell, p) == target,
      );
      final choices = connectionChoices(next, source, port);
      if (choices.isEmpty || choices.first.disconnect) {
        valid = false;
        break;
      }
      next = connectPipeline(next, choices.first.link);
    }
    if (valid && validateGraph(next).isEmpty) return next;
  }
  return definition.clone();
}

/// Clearing a destination leaves its upstream pipes open, preserving their
/// assignments and preventing a batch from silently recycling those pieces.
PipelineDefinition clearPipelineModule(
  PipelineDefinition definition,
  String id,
) {
  final next = definition.clone();
  next.nodes.removeWhere((node) => node.id == id);
  next.links.removeWhere((link) => link.from == id);
  for (var i = 0; i < next.links.length; i++) {
    final link = next.links[i];
    if (link.to == id) {
      next.links[i] = PipelineLink(link.from, link.port, null, pending: true);
    }
  }
  return next;
}

/// A piece gesture assigns only the selected material. Matrix connections keep
/// using [connectPipeline]'s default of collecting all unassigned material.
PipelineDefinition routePipelinePieces(
  PipelineDefinition definition,
  String nodeId,
  Set<String> pieces,
  Port port,
) {
  final node = definition.node(nodeId)!;
  final available =
      evaluatePipeline(
        definition,
      ).nodes[nodeId]?.pieces.map((p) => p.id).toSet() ??
      <String>{};
  if (pieces.isEmpty || !available.containsAll(pieces)) {
    throw const FormatException('Select available paper to connect.');
  }
  if (definition.links.any((l) => l.to == nodeId && l.port.opposite == port)) {
    throw const FormatException('This pip is an input. Choose an output.');
  }
  var next = definition.clone();
  var link = next.links
      .where((l) => l.from == nodeId && l.port == port)
      .firstOrNull;
  if (link == null) {
    final target = next.at(neighbor(node.cell, port));
    if (target == null &&
        !next.cells.contains(neighbor(node.cell, port)) &&
        node.kind == ModuleKind.craft) {
      throw const FormatException(
        'Inventory pipes carry completed crafts. Route paper to another module.',
      );
    }
    link = PipelineLink(nodeId, port, target?.id, pending: target == null);
    next = connectPipeline(next, link, assignUnassigned: false);
  }
  if (link.to == null && !link.pending) {
    throw const FormatException('This pipe exports completed crafts.');
  }
  for (final id in pieces) {
    next.node(nodeId)!.outputs[id] = port;
    next.node(nodeId)!.assembly.remove(id);
  }
  return next;
}
