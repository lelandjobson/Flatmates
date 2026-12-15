import 'dart:math' as math;
import 'dart:ui';

import '../gridcraft/fold.dart';
import '../papercut/paper.dart';
import 'blueprints.dart';
import 'geometry.dart';
import 'model.dart';
import 'timing.dart';

class NodeEvaluation {
  NodeEvaluation(this.nodeId);
  final String nodeId;
  final List<PipelinePaper> inputs = [];
  final Map<String, Port> origins = {};
  List<PipelinePaper> pieces = [];
  final Map<Port, List<PipelinePaper>> outputs = {};
  final List<String> errors = [];
  List<PipelinePaper> recycled = [];
  CraftMatch? craft;
  int refund = 0;
}

class PipelineEvaluation {
  PipelineEvaluation(this.revision);
  final String revision;
  final Map<String, NodeEvaluation> nodes = {};
  final List<String> errors = [];
  final List<String> order = [];
  int cost = 0;
  int refund = 0;
  final List<CraftProduct> products = [];
  PipelineTiming timing = const PipelineTiming({});
  bool get valid =>
      errors.isEmpty && nodes.values.every((n) => n.errors.isEmpty);
  Iterable<String> get messages sync* {
    yield* errors;
    for (final n in nodes.values) {
      for (final e in n.errors) {
        yield '${n.nodeId}: $e';
      }
    }
  }
}

class CraftProduct {
  const CraftProduct(this.blueprintId, this.standard, this.signature);
  final String blueprintId;
  final bool standard;
  final String signature;
  // The full signature prevents hash collisions from combining variants.
  String get key =>
      '$blueprintId/${standard ? 'standard' : 'variation'}/$signature';
  Map<String, dynamic> toJson() => {
    'blueprint': blueprintId,
    'standard': standard,
    'signature': signature,
  };
  factory CraftProduct.fromJson(Map<String, dynamic> j) => CraftProduct(
    j['blueprint'] as String,
    j['standard'] as bool,
    j['signature'] as String,
  );
}

List<String> validateGraph(PipelineDefinition definition) {
  final errors = <String>[];
  final ids = <String>{};
  final positions = <Cell>{};
  if (definition.cells.isEmpty) {
    errors.add('The board has no cells.');
  }
  for (final n in definition.nodes) {
    if (!ids.add(n.id) || n.id.isEmpty) {
      errors.add('Module ids must be unique and nonempty.');
    }
    if (!positions.add(n.cell) || !definition.cells.contains(n.cell)) {
      errors.add('Each module needs its own board cell.');
    }
    if (n.width < 1 || n.height < 1 || n.width > 24 || n.height > 24) {
      errors.add('${n.id}: sheet dimensions must be 1–24.');
    }
  }
  final ports = <String>{};
  for (final link in definition.links) {
    final from = definition.node(link.from);
    if (from == null) {
      errors.add('A connection starts at a missing module.');
      continue;
    }
    if (!ports.add('${link.from}/${link.port.name}')) {
      errors.add('${from.id}: a port has more than one connection.');
    }
    final cell = neighbor(from.cell, link.port);
    if (link.pending) {
      if (link.to != null) {
        errors.add('An unfinished connection cannot have a destination.');
      }
      continue;
    }
    if (link.to == null) {
      if (definition.cells.contains(cell) || from.kind != ModuleKind.craft) {
        errors.add('Only a Craft port facing outside the board can export.');
      }
      continue;
    }
    final to = definition.node(link.to!);
    if (to == null || to.cell != cell) {
      errors.add('Connections must join adjacent modules.');
      continue;
    }
    if (!ports.add('${to.id}/${link.port.opposite.name}')) {
      errors.add('${to.id}: a port has more than one connection.');
    }
    if (to.kind == ModuleKind.paper) {
      errors.add('Add Paper has no input ports.');
    }
  }
  if (_order(definition).length != definition.nodes.length) {
    errors.add('Connections cannot form a loop.');
  }
  return errors;
}

List<String> _order(PipelineDefinition d) {
  final incoming = {for (final n in d.nodes) n.id: 0};
  for (final l in d.links) {
    if (l.to != null && incoming.containsKey(l.to)) {
      incoming[l.to!] = incoming[l.to!]! + 1;
    }
  }
  final ready = incoming.keys.where((k) => incoming[k] == 0).toList()..sort();
  final result = <String>[];
  while (ready.isNotEmpty) {
    final id = ready.removeAt(0);
    result.add(id);
    for (final l in d.links.where((l) => l.from == id && l.to != null)) {
      if (!incoming.containsKey(l.to)) continue;
      incoming[l.to!] = incoming[l.to!]! - 1;
      if (incoming[l.to] == 0) {
        ready.add(l.to!);
        ready.sort();
      }
    }
  }
  return result;
}

PipelineEvaluation evaluatePipeline(PipelineDefinition d) {
  final result = PipelineEvaluation(d.revision);
  result.errors.addAll(validateGraph(d));
  if (result.errors.isNotEmpty) return result;
  if (d.nodes.isEmpty) {
    result.errors.add('Place an Add Paper module to begin.');
    return result;
  }
  result.order.addAll(_order(d));
  result.timing = schedulePipeline(d, result.order);
  for (final id in result.order) {
    final node = d.node(id)!;
    final evaluated = NodeEvaluation(id);
    result.nodes[id] = evaluated;
    for (final link in d.links.where((l) => l.to == id)) {
      final parent = result.nodes[link.from]!;
      if (parent.errors.isNotEmpty) {
        evaluated.errors.add('Fix ${link.from} before running this module.');
      }
      final delivered = parent.outputs[link.port] ?? <PipelinePaper>[];
      evaluated.inputs.addAll(delivered);
      for (final p in delivered) {
        evaluated.origins[p.id] = link.port.opposite;
      }
      if (delivered.isEmpty && parent.errors.isEmpty) {
        evaluated.errors.add(
          '${link.port.opposite.label} input has no assigned paper.',
        );
      }
    }
    evaluated.pieces = [...evaluated.inputs];
    if (node.createsPaper) {
      result.cost += node.width * node.height;
      evaluated.pieces.add(
        PipelinePaper(
          id: '${node.id}:paper',
          sheet: PapercutSheet(
            pieces: [
              PapercutPiece(
                id: 'paper',
                color: Color(node.color),
                vertices: rectangle(
                  0,
                  0,
                  node.width.toDouble(),
                  node.height.toDouble(),
                ),
              ),
            ],
          ),
        ),
      );
    } else if (evaluated.inputs.isEmpty && evaluated.errors.isEmpty) {
      evaluated.errors.add('Connect an input and assign paper upstream.');
    }
    final commandIds = <String>{};
    if (evaluated.errors.isEmpty) {
      for (final command in node.commands) {
        try {
          if (!commandIds.add(command.id)) {
            throw const FormatException('Duplicate operation id.');
          }
          evaluated.pieces = applyCommand(evaluated.pieces, command, node.kind);
        } on FormatException catch (e) {
          evaluated.errors.add(
            'Operation ${node.commands.indexOf(command) + 1}: ${e.message}',
          );
          break;
        }
      }
    }
    final available = {for (final p in evaluated.pieces) p.id: p};
    for (final link in d.links.where((l) => l.from == id && l.pending)) {
      evaluated.errors.add(
        'Naked ${link.port.label} connection: place a compatible module or disconnect it.',
      );
    }
    for (final piece in evaluated.pieces) {
      for (final input in evaluated.inputs) {
        if (piece.id == input.id || piece.id.startsWith('${input.id}/')) {
          evaluated.origins[piece.id] = evaluated.origins[input.id]!;
          break;
        }
      }
    }
    for (final id in {...node.outputs.keys, ...node.assembly}) {
      if (!available.containsKey(id)) {
        evaluated.errors.add(
          'A selected piece changed upstream. Reassign its output or assembly.',
        );
      }
    }
    if (node.outputs.keys.any(node.assembly.contains)) {
      evaluated.errors.add('A piece cannot be both assembled and sent onward.');
    }
    for (final entry in node.outputs.entries) {
      final link = d.links
          .where(
            (l) =>
                l.from == id &&
                l.port == entry.value &&
                (l.to != null || l.pending),
          )
          .firstOrNull;
      if (link == null) {
        evaluated.errors.add(
          '${entry.value.label} needs a connection to a neighboring module.',
        );
        continue;
      }
      if (available[entry.key] != null) {
        evaluated.outputs
            .putIfAbsent(entry.value, () => [])
            .add(available[entry.key]!);
      }
    }
    if (node.assemblesCraft) {
      final blueprint = blueprintById(node.blueprintId);
      if (blueprint == null) {
        evaluated.errors.add('Choose an available blueprint.');
      } else {
        evaluated.craft = matchCraft(blueprint, [
          for (final id in node.assembly)
            if (available[id] != null) available[id]!,
        ]);
        if (!evaluated.craft!.valid) {
          evaluated.errors.add(evaluated.craft!.reason);
        }
      }
      final exports = d.links
          .where((l) => l.from == id && l.to == null && !l.pending)
          .length;
      if (exports != 1) {
        evaluated.errors.add(
          'Connect exactly one outward port to export the craft.',
        );
      }
      if (evaluated.craft?.valid == true && exports == 1) {
        result.products.add(
          CraftProduct(
            node.blueprintId,
            evaluated.craft!.standard,
            evaluated.craft!.signature,
          ),
        );
      }
    } else if (node.assembly.isNotEmpty) {
      evaluated.errors.add('Only Craft modules assemble paper.');
    }
    evaluated.recycled = evaluated.pieces
        .where(
          (p) =>
              !node.outputs.containsKey(p.id) && !node.assembly.contains(p.id),
        )
        .toList();
    evaluated.refund = evaluated.recycled.fold(
      0,
      (sum, p) => sum + (p.area * 0.5 + 1e-8).floor(),
    );
    result.refund += evaluated.refund;
  }
  return result;
}

List<PipelinePaper> applyCommand(
  List<PipelinePaper> papers,
  PipelineCommand command,
  ModuleKind kind,
) {
  if (command.targets.isEmpty ||
      command.targets.toSet().length != command.targets.length) {
    throw const FormatException('Select physical paper pieces.');
  }
  if (!command.angle.isFinite ||
      command.points.any((p) => !p.dx.isFinite || !p.dy.isFinite)) {
    throw const FormatException('Invalid operation coordinates.');
  }
  if (command.targets.any((id) => !papers.any((p) => p.id == id))) {
    throw const FormatException(
      'A referenced piece changed upstream. Remove or re-record this operation.',
    );
  }
  final needed = switch (command.kind) {
    CommandKind.move || CommandKind.rotate || CommandKind.unfold => 1,
    CommandKind.cut => 2,
    CommandKind.fold => 3,
  };
  if (command.points.length < needed) {
    throw const FormatException('The operation is incomplete.');
  }
  if (command.kind == CommandKind.cut && kind != ModuleKind.cut) {
    throw const FormatException('Scissors are available only in Cut modules.');
  }
  if ((command.kind == CommandKind.fold ||
          command.kind == CommandKind.unfold) &&
      kind != ModuleKind.fold &&
      kind != ModuleKind.unfold) {
    throw const FormatException('Folding is available only in Fold modules.');
  }
  final output = <PipelinePaper>[];
  for (final p in papers) {
    if (!command.targets.contains(p.id)) {
      output.add(p);
      continue;
    }
    switch (command.kind) {
      case CommandKind.move:
        output.add(p.placed(p.position + command.points.first, p.rotation));
      case CommandKind.rotate:
        final pivot = command.points.first;
        final delta = p.position - pivot;
        final rotated = Offset(
          delta.dx * math.cos(command.angle) -
              delta.dy * math.sin(command.angle),
          delta.dx * math.sin(command.angle) +
              delta.dy * math.cos(command.angle),
        );
        output.add(p.placed(pivot + rotated, p.rotation + command.angle));
      case CommandKind.cut:
        final sheet = cutThroughFolds(
          p.sheet,
          command.points.map(p.local).toList(),
          minPieceArea: 1e-8,
          pointTolerance: 1e-7,
          includePreviousCuts: true,
        );
        if (sheet == null) {
          throw const FormatException('The cut misses its selected paper.');
        }
        final groups = connectedSheets(sheet);
        if (groups.length == 1) {
          output.add(
            PipelinePaper(
              id: p.id,
              sheet: sheet,
              position: p.position,
              rotation: p.rotation,
            ),
          );
        } else {
          final signatures = groups.map(materialSignature).toList();
          for (var i = 0; i < groups.length; i++) {
            output.add(
              PipelinePaper(
                id: '${p.id}/${command.id}/${stableHash(signatures[i])}',
                sheet: groups[i],
                position: p.position,
                rotation: p.rotation,
              ),
            );
          }
        }
      case CommandKind.fold:
        final points = command.points.map(p.local).toList();
        final sheet = foldSheet(
          sheet: p.sheet,
          spanA: points[0],
          spanB: points[1],
          flapPoint: points[2],
          facing: FoldFacing.toward,
          minPieceArea: 1e-8,
          pointTolerance: 1e-7,
          includePreviousCuts: true,
        );
        if (sheet == null) {
          throw const FormatException(
            'The crease must cross the selected paper; choose a flap side.',
          );
        }
        output.add(
          PipelinePaper(
            id: p.id,
            sheet: sheet,
            position: p.position,
            rotation: p.rotation,
          ),
        );
      case CommandKind.unfold:
        final sheet = unfoldAt(
          p.sheet,
          p.local(command.points.first),
          reach: 1000,
        );
        if (sheet == null) {
          throw const FormatException('This piece has no fold to open.');
        }
        output.add(
          PipelinePaper(
            id: p.id,
            sheet: sheet,
            position: p.position,
            rotation: p.rotation,
          ),
        );
    }
  }
  if (output.map((p) => p.id).toSet().length != output.length) {
    throw const FormatException(
      'Ambiguous piece identities; re-record the cut.',
    );
  }
  final beforeArea = papers.fold<double>(0, (sum, p) => sum + p.area);
  final afterArea = output.fold<double>(0, (sum, p) => sum + p.area);
  if ((beforeArea - afterArea).abs() > math.max(1, beforeArea) * 1e-7) {
    throw const FormatException(
      'This operation could not preserve the paper area. Adjust the cut or fold.',
    );
  }
  return output;
}

class InventoryEntry {
  InventoryEntry(this.product, this.quantity);
  final CraftProduct product;
  int quantity;
  Map<String, dynamic> toJson() => {
    'product': product.toJson(),
    'quantity': quantity,
  };
}

abstract interface class PipelineEconomy {
  int get money;
  Map<String, InventoryEntry> get inventory;
  void settle(String runId, PipelineEvaluation result, String currentRevision);
}

class PipelineAccount implements PipelineEconomy {
  PipelineAccount({this.money = 1000});
  @override
  int money;
  @override
  final Map<String, InventoryEntry> inventory = {};
  final Set<String> settledRuns = {};
  @override
  void settle(String runId, PipelineEvaluation result, String currentRevision) {
    if (settledRuns.contains(runId)) {
      throw const FormatException('This batch was already produced.');
    }
    if (!result.valid || result.revision != currentRevision) {
      throw const FormatException('The pipeline changed or needs repair.');
    }
    if (money < result.cost) {
      throw const FormatException(
        'Not enough money to buy the paper for this batch.',
      );
    }
    money += result.refund - result.cost;
    for (final p in result.products) {
      inventory.putIfAbsent(p.key, () => InventoryEntry(p, 0)).quantity++;
    }
    settledRuns.add(runId);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'money': money,
    'inventory': inventory.values.map((e) => e.toJson()).toList(),
    'runs': settledRuns.toList(),
  };
  factory PipelineAccount.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1 || j['money'] is! int || (j['money'] as int) < 0) {
      throw const FormatException('Invalid test account');
    }
    final a = PipelineAccount(money: j['money'] as int);
    for (final value in j['inventory'] as List) {
      final p = CraftProduct.fromJson(
        Map<String, dynamic>.from(value['product'] as Map),
      );
      final quantity = value['quantity'] as int;
      if (quantity < 1 ||
          blueprintById(p.blueprintId) == null ||
          a.inventory.containsKey(p.key)) {
        throw const FormatException('Invalid inventory');
      }
      a.inventory[p.key] = InventoryEntry(p, quantity);
    }
    a.settledRuns.addAll(List<String>.from(j['runs'] as List));
    return a;
  }
  PipelineAccount clone() => PipelineAccount.fromJson(toJson());
}
