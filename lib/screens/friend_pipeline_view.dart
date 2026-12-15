import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../room_builder/controller.dart';
import '../room_builder/friends.dart';
import '../pipeline/model.dart';
import '../pipeline/limits.dart';
import '../pipeline/engine.dart';
import '../pipeline/connections.dart';
import '../pipeline/controls.dart';
import '../pipeline/pipe_view.dart';
import '../pipeline/painter.dart';
import '../pipeline/blueprints.dart';
import 'pipeline_node_editor.dart';

class FriendPipelineView extends StatefulWidget {
  const FriendPipelineView({
    super.key,
    required this.world,
    required this.friendId,
  });
  final RoomBuilderController world;
  final String friendId;
  @override
  State<FriendPipelineView> createState() => _FriendPipelineViewState();
}

class _FriendPipelineViewState extends State<FriendPipelineView> {
  RoomFriend get friend => widget.world.friends[widget.friendId]!;
  PipelineDefinition get definition => friend.pipeline;
  final undo = <PipelineDefinition>[], redo = <PipelineDefinition>[];
  void change(PipelineDefinition next, {bool history = true}) {
    final before = definition.clone();
    final issue = widget.world.saveFriendPipeline(friend.id, next);
    if (issue != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(issue)));
      return;
    }
    setState(() {
      if (history) {
        undo.add(before);
        redo.clear();
      }
    });
  }

  void restore(bool forward) {
    final source = forward ? redo : undo;
    if (source.isEmpty) return;
    (forward ? undo : redo).add(definition.clone());
    change(source.removeLast(), history: false);
  }

  Future<void> open(Cell cell) async {
    var node = definition.at(cell);
    if (node == null) {
      final kind = await showModalBottomSheet<ModuleKind>(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final kind in ModuleKind.values)
                ListTile(
                  leading: Icon(pipelineModuleIcon(kind)),
                  title: Text(kind.label),
                  onTap: () => Navigator.pop(context, kind),
                ),
            ],
          ),
        ),
      );
      if (!mounted || kind == null) return;
      final next = definition.clone();
      node = PipelineNode(
        id: 'node-${DateTime.now().microsecondsSinceEpoch}',
        cell: cell,
        kind: kind,
      );
      next.nodes.add(node);
      if (kind == ModuleKind.craft) {
        final export = Port.values
            .where((p) => !next.cells.contains(neighbor(cell, p)))
            .firstOrNull;
        if (export != null) next.links.add(PipelineLink(node.id, export, null));
      }
      change(resolvePendingConnections(next));
      if (definition.node(node.id) == null) return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PipelineNodeEditor(
          definition: definition,
          nodeId: node!.id,
          friendSkill: friend.skillLevel,
          onChanged: change,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> manage(PipelineNode node) async {
    final remove = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.delete_outline),
          title: const Text('Remove module'),
          onTap: () => Navigator.pop(context, true),
        ),
      ),
    );
    if (remove == true && mounted) {
      change(clearPipelineModule(definition, node.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final evaluation = evaluatePipeline(definition);
    return Scaffold(
      appBar: AppBar(
        title: Text('${friend.emoji} Crafting'),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: undo.isEmpty ? null : () => restore(false),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: redo.isEmpty ? null : () => restore(true),
            icon: const Icon(Icons.redo),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              children: [
                Text('Skill ${friend.skillLevel}'),
                Text(
                  '${definition.nodes.length}/${friend.moduleCapacity} modules',
                ),
                Text(
                  '${pipelineActions(definition)}/${friend.actionBudget} actions',
                  key: const Key('pipeline-action-budget'),
                ),
              ],
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => Center(
                  child: SizedBox.square(
                    dimension: math.min(box.maxWidth, box.maxHeight),
                    child: LayoutBuilder(
                      builder: (context, size) => board(size.biggest),
                    ),
                  ),
                ),
              ),
            ),
            if (!evaluation.valid)
              TextButton.icon(
                icon: const Icon(Icons.error_outline),
                label: const Text('Needs attention'),
                onPressed: () => showModalBottomSheet(
                  context: context,
                  builder: (context) => SafeArea(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final issue in evaluation.messages)
                          ListTile(title: Text(issue)),
                      ],
                    ),
                  ),
                ),
              ),
            Text(
              'Materials ${evaluation.cost} · Outputs ${evaluation.products.length}',
            ),
          ],
        ),
      ),
    );
  }

  Widget board(Size size) {
    final evaluation = evaluatePipeline(definition);
    final cells = definition.cells;
    final columns = cells.map((c) => c.x).reduce(math.max) + 1;
    final rows = cells.map((c) => c.y).reduce(math.max) + 1;
    const gap = 28.0, margin = 22.0;
    final side = math.max(
      20.0,
      math.min(
        (size.width - margin * 2 - gap * (columns - 1)) / columns,
        (size.height - margin * 2 - gap * (rows - 1)) / rows,
      ),
    );
    final width = columns * side + (columns - 1) * gap;
    final height = rows * side + (rows - 1) * gap;
    final rects = {
      for (final cell in cells)
        cell: Rect.fromLTWH(
          (size.width - width) / 2 + cell.x * (side + gap),
          (size.height - height) / 2 + cell.y * (side + gap),
          side,
          side,
        ),
    };
    final groups = <Cell, List<(Cell, Cell)>>{};
    for (final cell in cells) {
      for (final port in [Port.e, Port.se, Port.s, Port.sw]) {
        final other = neighbor(cell, port);
        if (!cells.contains(other) ||
            definition.at(cell) == null && definition.at(other) == null) {
          continue;
        }
        groups
            .putIfAbsent((x: cell.x + other.x, y: cell.y + other.y), () => [])
            .add((cell, other));
      }
    }
    return Stack(
      children: [
        Positioned.fill(
          child: PipelinePipes(
            definition: definition,
            rects: rects,
            candidates: groups.values.expand((p) => p).toList(),
          ),
        ),
        for (final cell in cells)
          Positioned.fromRect(
            rect: rects[cell]!,
            child: Material(
              color: const Color(0xff303c3c),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: ValueKey('friend-module-${cell.x}-${cell.y}'),
                onTap: () => open(cell),
                onLongPress: definition.at(cell) == null
                    ? null
                    : () => manage(definition.at(cell)!),
                child: definition.at(cell) == null
                    ? const Center(child: Icon(Icons.add))
                    : Stack(
                        children: [
                          Positioned(
                            left: 6,
                            top: 5,
                            child: Icon(
                              pipelineModuleIcon(definition.at(cell)!.kind),
                              size: 18,
                            ),
                          ),
                          Positioned(
                            right: 6,
                            top: 5,
                            child: Text(
                              '${definition.at(cell)!.commands.length + (definition.at(cell)!.createsPaper ? 1 : 0) + definition.at(cell)!.assembly.length}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          Positioned.fill(
                            top: 25,
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: PipelinePaperPainter(
                                  papers:
                                      evaluation
                                          .nodes[definition.at(cell)!.id]
                                          ?.pieces ??
                                      [],
                                  grid: false,
                                  showLabels: false,
                                  blueprint: definition.at(cell)!.assemblesCraft
                                      ? blueprintById(
                                          definition.at(cell)!.blueprintId,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        for (final pairs in groups.values)
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center:
                  (rects[pairs.first.$1]!.center +
                      rects[pairs.first.$2]!.center) /
                  2,
              width: 28,
              height: 28,
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              tooltip: 'Toggle connection',
              icon: const Icon(Icons.more_horiz, size: 16),
              onPressed: () =>
                  change(cyclePipelineConnections(definition, pairs)),
            ),
          ),
      ],
    );
  }
}
