import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../papercut/models.dart';
import '../pipeline/blueprints.dart';
import '../pipeline/connections.dart';
import '../pipeline/controls.dart';
import '../pipeline/pipe_view.dart';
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
    definition = resolvePendingConnections(definition);
    setState(() {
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
              for (final kind in ModuleKind.values.where(
                (k) => const [
                  ModuleKind.paper,
                  ModuleKind.cut,
                  ModuleKind.fold,
                  ModuleKind.craft,
                ].contains(k),
              ))
                ListTile(
                  leading: Icon(pipelineModuleIcon(kind)),
                  title: Text(kind.label),
                  subtitle: Text(switch (kind) {
                    ModuleKind.paper => 'Buy one rectangular sheet per run',
                    ModuleKind.cut => 'Program cuts with the scissors',
                    ModuleKind.fold =>
                      'Fold paper flat and preserve its layers',
                    ModuleKind.craft => 'Assemble paper over a blueprint',
                    _ => kind.label,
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
              leading: const Icon(Icons.alt_route),
              title: const Text('Connections'),
              onTap: () => Navigator.pop(context, 'connections'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Clear module'),
              subtitle: const Text(
                'Incoming pipes stay open until reconnected.',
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
    if (action == 'connections') {
      final port = await showModalBottomSheet<Port>(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final port in Port.values)
                ListTile(
                  title: Text('${port.label} connection'),
                  onTap: () => Navigator.pop(context, port),
                ),
            ],
          ),
        ),
      );
      if (mounted && port != null) _connect(node, port);
    }
    if (action == 'remove') _clearModule(node);
  }

  void _clearModule(PipelineNode node) {
    if (_running) return;
    _replace(clearPipelineModule(_definition, node.id));
  }

  void _applyConnection(ConnectionChoice choice) {
    if (_running) return;
    try {
      _replace(
        choice.disconnect
            ? disconnectPipeline(_definition, choice.link)
            : connectPipeline(_definition, choice.link),
      );
    } on FormatException catch (e) {
      _message(e.message.toString());
    }
  }

  Future<void> _connect(PipelineNode node, Port port) async {
    if (_running) return;
    final choices = connectionChoices(_definition, node, port);
    if (choices.isEmpty) {
      _message('This port cannot connect in that direction.');
      return;
    }
    final choice = await showModalBottomSheet<ConnectionChoice>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text('${node.kind.label} · ${port.label}')),
            for (final option in choices)
              ListTile(
                minTileHeight: 56,
                title: Text(option.label(_definition)),
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (mounted && choice != null) _applyConnection(choice);
  }

  Future<void> _gap(List<ConnectionChoice> choices, Offset position) async {
    if (_running || choices.isEmpty) return;
    // Border ports retain an explicit direction chooser. Interior crossings
    // cycle their two physical pipes directly from the matrix.
    if (choices.length == 1) {
      _applyConnection(choices.single);
      return;
    }
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final local = overlay.globalToLocal(position);
    final choice = await showMenu<ConnectionChoice>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(local.dx, local.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final option in choices)
          PopupMenuItem<ConnectionChoice>(
            value: option,
            height: 56,
            child: Text(
              option.label(_definition),
              style: const TextStyle(fontSize: 15),
            ),
          ),
      ],
    );
    if (mounted && choice != null) _applyConnection(choice);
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
      title: const Tooltip(
        message: 'Pipeline crafting',
        child: Icon(Icons.account_tree_outlined),
      ),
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
        : LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: viewport.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          // Fit both dimensions, with room for the controls.
                          // Compact windows can scroll vertically while the
                          // board always fits and remains centered horizontally.
                          final side = math.min(
                            constraints.maxWidth,
                            math.max(336.0, viewport.maxHeight - 210),
                          );
                          return SizedBox(
                            height: math.max(side, viewport.maxHeight - 180),
                            child: Center(
                              child: SizedBox.square(
                                key: const Key('pipeline-matrix-camera'),
                                dimension: side,
                                child: SizedBox.expand(
                                  key: const Key('pipeline-matrix-board'),
                                  child: _matrix(Size.square(side)),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_storageError != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          _storageError!,
                          maxLines: 3,
                          style: const TextStyle(
                            color: kPapercutPink,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              PipelineQuantity(
                                Icons.timer_outlined,
                                '${_evaluation.timing.parallelTurns}',
                                'Turns per batch',
                                color: kPapercutGreen,
                              ),
                              PipelineQuantity(
                                Icons.precision_manufacturing_outlined,
                                '${_evaluation.timing.workTurns}',
                                'Work turns',
                                color: kPapercutGreen,
                              ),
                            ],
                          ),
                          Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              PipelineQuantity(
                                Icons.monetization_on_outlined,
                                '${_account.money}',
                                'Money',
                              ),
                              PipelineQuantity(
                                Icons.note_add_outlined,
                                '−${_evaluation.cost}',
                                'Paper cost',
                              ),
                              PipelineQuantity(
                                Icons.recycling,
                                '+${_evaluation.refund}',
                                'Recycling refund',
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (!_evaluation.valid)
                                IconButton(
                                  tooltip: 'Needs attention',
                                  onPressed: _showIssues,
                                  icon: const Icon(
                                    Icons.info_outline,
                                    color: kPapercutPink,
                                  ),
                                ),
                              Tooltip(
                                message: _committing
                                    ? 'Saving batch'
                                    : _running
                                    ? 'Cancel batch'
                                    : 'Run one batch',
                                child: FilledButton(
                                  key: const Key('pipeline-run'),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(96, 56),
                                  ),
                                  onPressed: _running
                                      ? (_committing ? null : _cancel)
                                      : (_evaluation.valid && _accountReady
                                            ? _run
                                            : null),
                                  child: Icon(
                                    _committing
                                        ? Icons.hourglass_top
                                        : _running
                                        ? Icons.stop
                                        : Icons.play_arrow,
                                    size: 30,
                                  ),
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
                                    : (_evaluation.order.indexOf(
                                                _activeNode ?? '',
                                              ) +
                                              _flow.value) /
                                          math.max(1, _evaluation.order.length),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
  );

  Widget _matrix(Size size) {
    final cells = _definition.cells;
    if (cells.isEmpty) return const Center(child: Text('No board cells'));
    final xs = cells.map((c) => c.x).toList()..sort();
    final ys = cells.map((c) => c.y).toList()..sort();
    final columns = xs.last - xs.first + 1, rows = ys.last - ys.first + 1;
    const gap = 36.0, border = 24.0;
    final tile = math.min(
      (size.width - border * 2 - gap * (columns - 1)) / columns,
      (size.height - border * 2 - gap * (rows - 1)) / rows,
    );
    final rects = <Cell, Rect>{
      for (final c in cells)
        c: Rect.fromLTWH(
          border + (c.x - xs.first) * (tile + gap),
          border + (c.y - ys.first) * (tile + gap),
          tile,
          tile,
        ),
    };
    final groups = <Cell, List<(Cell, Cell)>>{};
    final anchors = <Cell, Offset>{};
    final candidates = <(Cell, Cell)>[];
    for (final cell in cells) {
      for (final port in [Port.e, Port.se, Port.s, Port.sw]) {
        final other = neighbor(cell, port);
        if (!cells.contains(other)) continue;
        final a = _definition.at(cell), b = _definition.at(other);
        if (a == null && b == null) continue;
        final group = (x: cell.x + other.x, y: cell.y + other.y);
        groups.putIfAbsent(group, () => []).add((cell, other));
        anchors[group] = (rects[cell]!.center + rects[other]!.center) / 2;
        candidates.add((cell, other));
      }
    }
    return Stack(
      children: [
        Positioned.fill(
          child: PipelinePipes(
            definition: _definition,
            rects: rects,
            active: _activeNode,
            progress: _flow.value,
            candidates: [
              ...candidates,
              for (final node in _definition.nodes)
                if (Port.values.any(
                  (p) => !cells.contains(neighbor(node.cell, p)),
                ))
                  (
                    node.cell,
                    neighbor(node.cell, _borderPort(rects[node.cell]!, size)),
                  ),
            ],
          ),
        ),
        for (final cell in cells)
          Positioned.fromRect(rect: rects[cell]!, child: _tile(cell)),
        for (final entry in groups.entries)
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: anchors[entry.key]!,
              width: 48,
              height: 48,
            ),
            child: _connectionPad(
              'gap-${entry.key.x}-${entry.key.y}',
              entry.value.length > 1
                  ? 'Cycle corner pipes: A, B, both, none'
                  : 'Toggle pipe',
              () {
                final pairs = entry.value.toList()
                  ..sort((a, b) => a.$1.x.compareTo(b.$1.x));
                _replace(cyclePipelineConnections(_definition, pairs));
              },
            ),
          ),
        for (final node in _definition.nodes)
          if (Port.values.any((p) => !cells.contains(neighbor(node.cell, p))))
            Positioned.fromRect(
              rect: Rect.fromCenter(
                center: _borderAnchor(rects[node.cell]!, size),
                width: 48,
                height: 48,
              ),
              child: _connectionButton('border-${node.id}', [
                for (final port in Port.values)
                  if (!cells.contains(neighbor(node.cell, port)))
                    ...connectionChoices(_definition, node, port),
              ], border: true),
            ),
      ],
    );
  }

  Widget _connectionButton(
    String key,
    List<ConnectionChoice> choices, {
    bool border = false,
  }) {
    return _connectionPad(
      key,
      border ? 'Border connections' : 'Module connection',
      () => _gap(choices, _lastPipeTouch),
      enabled: choices.isNotEmpty,
    );
  }

  Offset _lastPipeTouch = Offset.zero;
  Widget _connectionPad(
    String key,
    String label,
    VoidCallback action, {
    bool enabled = true,
  }) => Semantics(
    button: true,
    label: label,
    onTap: _running || !enabled ? null : action,
    child: Tooltip(
      message: label,
      child: GestureDetector(
        key: ValueKey(key),
        behavior: HitTestBehavior.opaque,
        onTapUp: _running || !enabled
            ? null
            : (details) {
                _lastPipeTouch = details.globalPosition;
                action();
              },
        child: const SizedBox.expand(),
      ),
    ),
  );

  Widget _tile(Cell cell) {
    final node = _definition.at(cell);
    final result = node == null ? null : _evaluation.nodes[node.id];
    final active = node?.id == _activeNode && node != null;
    return Material(
      color: kPapercutBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: active
              ? kPapercutGreen
              : result?.errors.isNotEmpty == true
              ? kPapercutPink
              : Colors.white30,
          width: active ? 2 : 1,
        ),
      ),
      child: InkWell(
        key: ValueKey('module-${cell.x}-${cell.y}'),
        onTap: _running ? null : () => _openCell(cell),
        onLongPress: node == null || _running ? null : () => _manageNode(node),
        child: node == null
            ? const Center(
                child: Icon(Icons.add, color: Colors.white38, size: 28),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  final target = (constraints.maxWidth / 2).clamp(28.0, 44.0);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 7, 32, 0),
                              child: Tooltip(
                                message: node.kind.label,
                                child: Icon(
                                  pipelineModuleIcon(node.kind),
                                  size: 22,
                                  semanticLabel: node.kind.label,
                                ),
                              ),
                            ),
                            Expanded(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: PipelinePaperPainter(
                                    papers: result?.pieces ?? [],
                                    grid: false,
                                    showLabels: false,
                                    blueprint: node.kind == ModuleKind.craft
                                        ? blueprintById(node.blueprintId)
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: ClipOval(
                          child: SizedBox.square(
                            dimension: target,
                            child: IconButton(
                              key: ValueKey('clear-${node.id}'),
                              tooltip: 'Clear module',
                              padding: EdgeInsets.zero,
                              onPressed: _running
                                  ? null
                                  : () => _clearModule(node),
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 19,
                                color: Colors.white54,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

Offset _borderAnchor(Rect rect, Size size) {
  final distances = [
    rect.top,
    size.width - rect.right,
    size.height - rect.bottom,
    rect.left,
  ];
  final side = distances.indexOf(distances.reduce(math.min));
  return switch (side) {
    0 => Offset(rect.center.dx, 24),
    1 => Offset(size.width - 24, rect.center.dy),
    2 => Offset(rect.center.dx, size.height - 24),
    _ => Offset(24, rect.center.dy),
  };
}

Port _borderPort(Rect rect, Size size) {
  final distances = [
    rect.top,
    size.width - rect.right,
    size.height - rect.bottom,
    rect.left,
  ];
  return [Port.n, Port.e, Port.s, Port.w][distances.indexOf(
    distances.reduce(math.min),
  )];
}
