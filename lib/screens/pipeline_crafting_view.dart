import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../papercut/models.dart';
import '../pipeline/blueprints.dart';
import '../pipeline/engine.dart';
import '../pipeline/examples.dart';
import '../pipeline/model.dart';
import '../pipeline/painter.dart';
import '../pipeline/store.dart';
import '../ui/fm_screen.dart';
import 'pipeline_node_editor.dart';

class PipelineCraftingView extends StatefulWidget {
  const PipelineCraftingView({super.key, this.store});
  final PipelineStore? store;
  @override
  State<PipelineCraftingView> createState() => _PipelineCraftingViewState();
}

class _PipelineCraftingViewState extends State<PipelineCraftingView>
    with SingleTickerProviderStateMixin {
  late PipelineDefinition _definition;
  late PipelineEvaluation _evaluation;
  PipelineAccount _account = PipelineAccount();
  PipelineStore? _store;
  bool _loading = true,
      _running = false,
      _committing = false,
      _accountReady = false;
  int _runGeneration = 0;
  String? _activeNode;
  String? _storageError;
  final List<PipelineDefinition> _undo = [], _redo = [];
  Future<void> _writes = Future.value();
  late final AnimationController _flow;

  @override
  void initState() {
    super.initState();
    _definition = deskExample();
    _evaluation = evaluatePipeline(_definition);
    _flow =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 500),
        )..addListener(() {
          if (mounted) setState(() {});
        });
    _load();
  }

  Future<void> _load() async {
    try {
      _store = widget.store ?? await PipelineStore.open();
      try {
        final account = await _store!.loadAccount();
        if (!mounted) return;
        _account = account;
        _accountReady = true;
      } catch (e) {
        _storageError =
            'Could not load the test account. It has been preserved. $e';
      }
      try {
        final draft = await _store!.loadDraft();
        if (!mounted) return;
        if (draft != null) {
          _definition = draft;
          _evaluation = evaluatePipeline(draft);
        }
      } catch (e) {
        _storageError =
            'Could not load the last setup. Its file has been preserved. $e';
      }
    } catch (e) {
      _storageError = 'Local storage is unavailable. $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _runGeneration++;
    _flow.dispose();
    super.dispose();
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _saveDraft() {
    final draft = _definition.clone();
    _writes = _writes.then((_) async {
      try {
        await _store?.saveDraft(draft);
      } catch (e) {
        if (mounted) {
          setState(
            () => _storageError = 'Could not save the current setup: $e',
          );
        }
      }
    });
  }

  void _replace(PipelineDefinition definition) {
    if (_running) return;
    setState(() {
      _undo.add(_definition.clone());
      _redo.clear();
      _definition = definition;
      _evaluation = evaluatePipeline(_definition);
    });
    _saveDraft();
  }

  void _edit(void Function(PipelineDefinition) edit) {
    final next = _definition.clone();
    edit(next);
    _replace(next);
  }

  void _history(bool redo) {
    if (_running) return;
    final from = redo ? _redo : _undo;
    if (from.isEmpty) return;
    setState(() {
      (redo ? _undo : _redo).add(_definition.clone());
      _definition = from.removeLast();
      _evaluation = evaluatePipeline(_definition);
    });
    _saveDraft();
  }

  Future<void> _openCell(Cell cell) async {
    if (_running || _loading) return;
    var node = _definition.at(cell);
    if (node == null) {
      final kind = await showModalBottomSheet<ModuleKind>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Place a module')),
              for (final kind in ModuleKind.values)
                ListTile(
                  leading: Icon(_icon(kind)),
                  title: Text(kind.label),
                  subtitle: Text(switch (kind) {
                    ModuleKind.paper => 'Buy one rectangular sheet per run',
                    ModuleKind.cut => 'Program cuts with the scissors',
                    ModuleKind.fold =>
                      'Fold paper flat and preserve its layers',
                    ModuleKind.craft => 'Assemble paper over a blueprint',
                  }),
                  onTap: () => Navigator.pop(context, kind),
                ),
            ],
          ),
        ),
      );
      if (kind == null || !mounted) return;
      final id = 'module-${DateTime.now().microsecondsSinceEpoch}';
      _edit((d) => d.nodes.add(PipelineNode(id: id, cell: cell, kind: kind)));
      node = _definition.node(id)!;
    }
    final edited = await Navigator.push<PipelineDefinition>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            PipelineNodeEditor(definition: _definition, nodeId: node!.id),
      ),
    );
    if (!mounted || edited == null || edited.revision == _definition.revision) {
      return;
    }
    _replace(edited);
  }

  Future<void> _manageNode(PipelineNode node) async {
    if (_running) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(node.kind.label)),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Open module'),
              onTap: () => Navigator.pop(context, 'open'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remove module'),
              subtitle: const Text(
                'Connections are removed; undo is available.',
              ),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'open') {
      _openCell(node.cell);
    }
    if (action == 'remove') {
      _edit((d) {
        d.nodes.removeWhere((n) => n.id == node.id);
        final removed = d.links
            .where((l) => l.from == node.id || l.to == node.id)
            .toList();
        for (final l in removed) {
          d.node(l.from)?.outputs.removeWhere((_, p) => p == l.port);
        }
        d.links.removeWhere((l) => l.from == node.id || l.to == node.id);
      });
    }
  }

  Future<void> _connect(PipelineNode node, Port port) async {
    if (_running) return;
    final cell = neighbor(node.cell, port);
    final target = _definition.at(cell);
    final existing = _definition.links
        .where(
          (l) =>
              (l.from == node.id && l.port == port) ||
              (l.to == node.id && l.port.opposite == port),
        )
        .firstOrNull;
    final outside = !_definition.cells.contains(cell);
    if (existing == null && target == null && !outside) {
      _message('Place a module in this neighboring cell first.');
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text('${node.kind.label} · ${port.label} port')),
            if (existing != null)
              ListTile(
                leading: const Icon(Icons.link_off),
                title: const Text('Disconnect'),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
            if (existing == null && target != null) ...[
              ListTile(
                leading: const Icon(Icons.arrow_forward),
                title: Text('Send to ${target.kind.label}'),
                onTap: () => Navigator.pop(context, 'send'),
              ),
              ListTile(
                leading: const Icon(Icons.arrow_back),
                title: Text('Receive from ${target.kind.label}'),
                onTap: () => Navigator.pop(context, 'receive'),
              ),
            ],
            if (existing == null && outside && node.kind == ModuleKind.craft)
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Export craft to inventory'),
                onTap: () => Navigator.pop(context, 'send'),
              ),
            if (existing == null && outside && node.kind != ModuleKind.craft)
              const ListTile(
                title: Text('Only Craft modules export to inventory.'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final next = _definition.clone();
    if (action == 'remove') {
      next.links.removeWhere(
        (l) => l.from == existing!.from && l.port == existing.port,
      );
      next
          .node(existing!.from)
          ?.outputs
          .removeWhere((_, p) => p == existing.port);
    } else {
      next.links.add(
        action == 'send'
            ? PipelineLink(node.id, port, target?.id)
            : PipelineLink(target!.id, port.opposite, node.id),
      );
    }
    final errors = validateGraph(next);
    if (errors.isNotEmpty) {
      _message(errors.first);
      return;
    }
    _replace(next);
  }

  Future<void> _run() async {
    if (_running || _loading || !_accountReady) return;
    final snapshot = _definition.clone();
    final result = evaluatePipeline(snapshot);
    if (!result.valid) {
      _showIssues();
      return;
    }
    if (_account.money < result.cost) {
      _message('You need ${result.cost} money to buy this batch’s paper.');
      return;
    }
    final generation = ++_runGeneration;
    final runId = 'run-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _running = true;
      _activeNode = null;
    });
    try {
      for (final id in result.order) {
        if (!mounted || generation != _runGeneration) return;
        setState(() => _activeNode = id);
        await _flow.forward(from: 0).orCancel;
      }
      if (!mounted || generation != _runGeneration) return;
      setState(() => _committing = true);
      final next = _account.clone()
        ..settle(runId, result, _definition.revision);
      await _store!.saveAccount(next);
      if (!mounted) return;
      setState(() => _account = next);
      _message(
        'Produced ${result.products.length} craft(s) · paper −${result.cost} · recycling +${result.refund}',
      );
    } on TickerCanceled {
      /* Canceled batches have no settlement. */
    } catch (e) {
      _message('The batch was not committed: $e');
    } finally {
      if (mounted && generation == _runGeneration) {
        setState(() {
          _running = false;
          _committing = false;
          _activeNode = null;
        });
      }
    }
  }

  void _cancel() {
    if (_committing) return;
    _runGeneration++;
    _flow.stop(canceled: true);
    setState(() {
      _running = false;
      _activeNode = null;
    });
  }

  Future<void> _save() async {
    final controller = TextEditingController(text: _definition.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save pipeline'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // Dialog route animations can retain the text field until their next frame.
    if (name == null || !mounted) return;
    final next = _definition.clone()..name = name.trim();
    try {
      await _store!.save(next);
      if (!mounted) return;
      _replace(next);
      _message('Saved ${next.name}');
    } catch (e) {
      _message('Could not save: $e');
    }
  }

  Future<void> _loadNamed() async {
    try {
      await _writes;
      final entries = await _store!.list();
      if (!mounted) return;
      final path = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('Saved pipelines')),
              if (entries.isEmpty)
                const ListTile(title: Text('No saved pipelines yet.')),
              for (final e in entries)
                ListTile(
                  title: Text(e.name),
                  onTap: () => Navigator.pop(context, e.path),
                ),
            ],
          ),
        ),
      );
      if (path == null) return;
      final loaded = await _store!.load(path);
      if (mounted) _replace(loaded);
    } catch (e) {
      _message('Could not load the setup. The current setup is unchanged. $e');
    }
  }

  Future<void> _examples() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.65,
          child: ListView(
            children: [
              const ListTile(
                title: Text('Example workshops'),
                subtitle: Text(
                  'Open a programmed workshop to inspect, change, and run.',
                ),
              ),
              ListTile(
                title: const Text('Folded rug · fold and cut'),
                onTap: () => Navigator.pop(context, 'folded'),
              ),
              for (final b in pipelineBlueprints)
                ListTile(
                  title: Text(b.name),
                  onTap: () => Navigator.pop(context, b.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || id == null) return;
    _replace(
      id == 'folded' ? foldExample() : blueprintExample(blueprintById(id)!),
    );
  }

  void _showIssues() => showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Before running')),
          for (final message in _evaluation.errors)
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(message),
            ),
          for (final node in _definition.nodes)
            if (_evaluation.nodes[node.id]?.errors.isNotEmpty == true)
              ListTile(
                title: Text(
                  '${node.kind.label} · ${node.cell.x + 1}, ${node.cell.y + 1}',
                ),
                subtitle: Text(
                  _evaluation.nodes[node.id]!.errors.toSet().join('\n'),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(context);
                  _openCell(node.cell);
                },
              ),
        ],
      ),
    ),
  );

  Future<void> _inventory() async {
    final reset = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.65,
          child: ListView(
            children: [
              ListTile(
                title: const Text('Pipeline test inventory'),
                subtitle: Text(
                  '${_account.money} money · separate from the main game',
                ),
              ),
              for (final entry in _account.inventory.values)
                ListTile(
                  leading: const Icon(Icons.inventory_2_outlined),
                  title: Text(
                    '${blueprintById(entry.product.blueprintId)!.name} × ${entry.quantity}',
                  ),
                  subtitle: Text(
                    entry.product.standard
                        ? 'Standard craft'
                        : 'Silhouette variation · ${stableHash(entry.product.signature)}',
                  ),
                ),
              if (_account.inventory.isEmpty)
                const ListTile(
                  title: Text('Run a workshop to produce your first craft.'),
                ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.restart_alt),
                title: const Text('Reset test account'),
                subtitle: const Text(
                  'Clear these crafts and restore 1,000 money. Setups are kept.',
                ),
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      ),
    );
    if (reset == true && mounted && !_running) {
      final next = PipelineAccount();
      try {
        await _store!.saveAccount(next);
        if (mounted) {
          setState(() {
            _account = next;
            _accountReady = true;
            _storageError = null;
          });
        }
      } catch (e) {
        _message('Could not reset the test account: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) => FmScreen(
    backgroundColor: kPapercutBackground,
    appBar: AppBar(
      leading: BackButton(
        onPressed: _committing
            ? null
            : () {
                if (_running) _cancel();
                context.goNamed('dev_routes');
              },
      ),
      title: const Text('Pipeline crafting'),
      backgroundColor: kPapercutBackground,
      actions: [
        IconButton(
          tooltip: 'Test inventory',
          onPressed: _loading || _running ? null : _inventory,
          icon: const Icon(Icons.inventory_2_outlined),
        ),
        PopupMenuButton<String>(
          enabled: !_loading && !_running,
          onSelected: (value) {
            switch (value) {
              case 'new':
                _replace(PipelineDefinition());
              case 'examples':
                _examples();
              case 'save':
                _save();
              case 'load':
                _loadNamed();
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'new', child: Text('New pipeline')),
            PopupMenuItem(value: 'examples', child: Text('Example workshops')),
            PopupMenuItem(value: 'save', child: Text('Save as…')),
            PopupMenuItem(value: 'load', child: Text('Load…')),
          ],
        ),
      ],
    ),
    content: _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _definition.name,
                        style: const TextStyle(fontSize: 18),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Undo',
                      onPressed: _running || _undo.isEmpty
                          ? null
                          : () => _history(false),
                      icon: const Icon(Icons.undo),
                    ),
                    IconButton(
                      tooltip: 'Redo',
                      onPressed: _running || _redo.isEmpty
                          ? null
                          : () => _history(true),
                      icon: const Icon(Icons.redo),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Tap a module to program it. Tap its edge or corner to connect. Long-press to remove.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: LayoutBuilder(
                          builder: (context, constraints) =>
                              _matrix(constraints.biggest),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_storageError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    _storageError!,
                    maxLines: 3,
                    style: const TextStyle(color: kPapercutPink, fontSize: 12),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Text(
                      '${_evaluation.timing.parallelTurns} turns per batch · ${_evaluation.timing.workTurns} work turns',
                      style: const TextStyle(
                        color: kPapercutGreen,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_account.money} money  ·  Paper −${_evaluation.cost}  ·  Recycling +${_evaluation.refund}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (!_evaluation.valid)
                          TextButton.icon(
                            onPressed: _showIssues,
                            icon: const Icon(
                              Icons.info_outline,
                              color: kPapercutPink,
                            ),
                            label: const Text('Needs attention'),
                          ),
                        FilledButton.icon(
                          key: const Key('pipeline-run'),
                          onPressed: _running
                              ? (_committing ? null : _cancel)
                              : (_evaluation.valid && _accountReady
                                    ? _run
                                    : null),
                          icon: Icon(_running ? Icons.stop : Icons.play_arrow),
                          label: Text(
                            _committing
                                ? 'Saving batch…'
                                : _running
                                ? 'Cancel batch'
                                : 'Run one batch',
                          ),
                        ),
                      ],
                    ),
                    if (_running)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(
                          value: _committing
                              ? null
                              : (_evaluation.order.indexOf(_activeNode ?? '') +
                                        _flow.value) /
                                    math.max(1, _evaluation.order.length),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
  );

  Widget _matrix(Size size) {
    final cells = _definition.cells;
    if (cells.isEmpty) return const Center(child: Text('No board cells'));
    final xs = cells.map((c) => c.x).toList()..sort();
    final ys = cells.map((c) => c.y).toList()..sort();
    final columns = xs.last - xs.first + 1, rows = ys.last - ys.first + 1;
    final step = math.min(size.width / columns, size.height / rows);
    final origin = Offset(
      (size.width - columns * step) / 2,
      (size.height - rows * step) / 2,
    );
    final rects = <Cell, Rect>{
      for (final c in cells)
        c: Rect.fromLTWH(
          origin.dx + (c.x - xs.first) * step + 12,
          origin.dy + (c.y - ys.first) * step + 12,
          step - 24,
          step - 24,
        ),
    };
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _PipePainter(_definition, rects, _activeNode, _flow.value),
          ),
        ),
        for (final c in cells)
          Positioned.fromRect(rect: rects[c]!, child: _tile(c, rects[c]!.size)),
      ],
    );
  }

  Widget _tile(Cell cell, Size size) {
    final node = _definition.at(cell);
    if (node == null) {
      return Material(
        color: Colors.white.withValues(alpha: 0.025),
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Colors.white12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: InkWell(
          onTap: () => _openCell(cell),
          child: const Center(child: Icon(Icons.add, color: Colors.white24)),
        ),
      );
    }
    final state = _evaluation.nodes[node.id];
    final error = state?.errors.isNotEmpty == true;
    final active = _activeNode == node.id;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Material(
            color: kPapercutBackground,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: BorderSide(
                color: active
                    ? kPapercutGreen
                    : error
                    ? kPapercutPink.withValues(alpha: 0.65)
                    : Colors.white38,
                width: active ? 2 : 1,
              ),
            ),
            child: InkWell(
              onTap: () => _openCell(cell),
              onLongPress: () => _manageNode(node),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(_icon(node.kind), size: 13, color: Colors.white70),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            node.kind.label,
                            style: const TextStyle(fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: IgnorePointer(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: PipelinePaperPainter(
                          papers: state?.pieces ?? [],
                          grid: false,
                          showLabels: false,
                          blueprint: node.kind == ModuleKind.craft
                              ? blueprintById(node.blueprintId)
                              : null,
                        ),
                      ),
                    ),
                  ),
                  if (size.height >= 125)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Text(
                        node.kind == ModuleKind.craft
                            ? blueprintById(node.blueprintId)?.name ?? ''
                            : '${state?.pieces.length ?? 0} pieces',
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white54,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (size.height < 125) const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
        for (final port in Port.values)
          Positioned(
            left: (size.width - 22) / 2 + port.dx * (size.width - 22) / 2,
            top: (size.height - 22) / 2 + port.dy * (size.height - 22) / 2,
            child: SizedBox(
              width: 22,
              height: 22,
              child: Material(
                color: kPapercutBackground,
                borderRadius: BorderRadius.circular(4),
                child: InkWell(
                  onTap: () => _connect(node, port),
                  child: Tooltip(
                    message: '${port.label} connection',
                    child: Icon(
                      Icons.circle_outlined,
                      size: 11,
                      color:
                          _definition.links.any(
                            (l) =>
                                l.from == node.id && l.port == port ||
                                l.to == node.id && l.port.opposite == port,
                          )
                          ? kPapercutGreen
                          : Colors.white30,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

IconData _icon(ModuleKind kind) => switch (kind) {
  ModuleKind.paper => Icons.note_add_outlined,
  ModuleKind.cut => Icons.content_cut,
  ModuleKind.fold => Icons.flip,
  ModuleKind.craft => Icons.dashboard_outlined,
};

class _PipePainter extends CustomPainter {
  _PipePainter(this.definition, this.rects, this.active, this.progress);
  final PipelineDefinition definition;
  final Map<Cell, Rect> rects;
  final String? active;
  final double progress;
  Offset _port(Rect r, Port p) =>
      r.center + Offset(p.dx * r.width / 2, p.dy * r.height / 2);
  @override
  void paint(Canvas canvas, Size size) {
    for (final link in definition.links) {
      final from = definition.node(link.from);
      if (from == null || rects[from.cell] == null) continue;
      final start = _port(rects[from.cell]!, link.port);
      final to = link.to == null ? null : definition.node(link.to!);
      final end = to == null
          ? start + Offset(link.port.dx * 28.0, link.port.dy * 28.0)
          : _port(rects[to.cell]!, link.port.opposite);
      final color = link.from == active ? kPapercutGreen : Colors.white38;
      // A dark under-stroke makes diagonal crossings visibly independent.
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = kPapercutBackground
          ..strokeWidth = 7,
      );
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = color
          ..strokeWidth = 2,
      );
      final delta = end - start;
      final direction = delta / delta.distance;
      final normal = Offset(-direction.dy, direction.dx);
      final middle = Offset.lerp(start, end, 0.6)!;
      canvas.drawPath(
        Path()
          ..moveTo(middle.dx, middle.dy)
          ..lineTo(
            (middle - direction * 6 + normal * 3).dx,
            (middle - direction * 6 + normal * 3).dy,
          )
          ..lineTo(
            (middle - direction * 6 - normal * 3).dx,
            (middle - direction * 6 - normal * 3).dy,
          )
          ..close(),
        Paint()..color = color,
      );
      if (active == link.from) {
        final point = Offset.lerp(start, end, progress)!;
        canvas.drawRect(
          Rect.fromCenter(center: point, width: 7, height: 7),
          Paint()..color = kPapercutYellow,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PipePainter oldDelegate) => true;
}
