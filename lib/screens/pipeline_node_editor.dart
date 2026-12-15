import 'dart:math' as math;
import 'dart:async';
import '../gameplay/operation_event.dart';
import '../ui/game/operation_cursor.dart';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import '../papercut/models.dart';
import '../pipeline/blueprints.dart';
import '../pipeline/connections.dart';
import '../pipeline/controls.dart';
import '../pipeline/engine.dart';
import '../pipeline/geometry.dart';
import '../pipeline/grid.dart';
import '../pipeline/model.dart';
import '../pipeline/limits.dart';
import '../pipeline/painter.dart';
import '../pipeline/routing_view.dart';
import '../pipeline/timing.dart';
import '../ui/fm_screen.dart';

enum _EditorTool { select, cut, fold, measure }

class PipelineNodeEditor extends StatefulWidget {
  const PipelineNodeEditor({
    super.key,
    required this.definition,
    required this.nodeId,
    this.embedded = false,
    this.onChanged,
    this.friendSkill,
  });
  final PipelineDefinition definition;
  final int? friendSkill;
  final String nodeId;

  /// Compact, fixed-blueprint workspace for the room-builder overlay.
  final bool embedded;
  final ValueChanged<PipelineDefinition>? onChanged;
  @override
  State<PipelineNodeEditor> createState() => _PipelineNodeEditorState();
}

class _PipelineNodeEditorState extends State<PipelineNodeEditor>
    with SingleTickerProviderStateMixin {
  final _operationEvents = StreamController<OperationEvent>.broadcast(
    sync: true,
  );
  Offset? _operationAt;
  late PipelineDefinition _definition;
  late PipelineEvaluation _evaluation;
  final List<PipelineDefinition> _undo = [], _redo = [];
  final Set<String> _selected = {};
  _EditorTool _tool = _EditorTool.select;
  bool _linking = false;
  Port? _routeFromPort;
  Offset? _routePreview;
  bool _assemble = false, _routing = false, _rotating = false;
  bool _drawing = false, _measuring = false;
  final Set<int> _pointers = {};
  Offset? _pointerStart;
  double _gestureSpacing = 1;
  List<Offset> _measurement = [], _measurementBeforeGesture = [];
  bool _snap = true;
  bool _labels = false;
  final List<Offset> _stroke = [];
  List<Offset> _animationStroke = [];
  late final AnimationController _animation;
  Offset _pan = Offset.zero;
  Offset _center = const Offset(3, 3);
  double _zoom = 1, _gestureZoom = 1, _gestureScale = 1;
  Offset _pinchAnchor = Offset.zero;
  int _pointerCount = 0;
  Size? _viewportSize;
  Offset? _gestureStart;
  Offset _drag = Offset.zero;
  bool _moving = false;
  double _rotation = 0;
  bool _multitouch = false;
  PipelineNode get _node => _definition.node(widget.nodeId)!;
  NodeEvaluation get _result =>
      _evaluation.nodes[widget.nodeId] ?? NodeEvaluation(widget.nodeId);
  List<PipelinePaper> get _papers => _result.pieces.map((p) {
    if (!_selected.contains(p.id)) return p;
    var position = p.position + _drag;
    if (_rotation != 0) {
      final pivot = _selectionCenter();
      final d = position - pivot;
      position =
          pivot +
          Offset(
            d.dx * math.cos(_rotation) - d.dy * math.sin(_rotation),
            d.dx * math.sin(_rotation) + d.dy * math.cos(_rotation),
          );
    }
    return p.placed(position, p.rotation + _rotation);
  }).toList();

  @override
  void initState() {
    super.initState();
    _definition = widget.definition.clone();
    _evaluation = evaluatePipeline(_definition);
    _fitPaper();
    _animation =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 320),
          )
          ..addListener(() {
            if (mounted) setState(() {});
          })
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed && mounted) {
              setState(() => _animationStroke = []);
            }
          });
  }

  @override
  void dispose() {
    _operationEvents.close();
    _animation.dispose();
    super.dispose();
  }

  bool _edit(void Function() action) {
    final before = _definition.clone();
    action();
    final issue = widget.friendSkill == null
        ? null
        : friendPipelineIssue(_definition, widget.friendSkill!);
    if (issue != null) {
      _definition = before;
      _message(issue);
      return false;
    }
    setState(() {
      _undo.add(before);
      _redo.clear();
      _evaluation = evaluatePipeline(_definition);
      _selected.removeWhere((id) => !_result.pieces.any((p) => p.id == id));
    });
    widget.onChanged?.call(_definition.clone());
    return true;
  }

  bool _allows(CommandKind command) =>
      widget.friendSkill == null || moduleAllows(_node.kind, command);

  void _history(bool redo) {
    final source = redo ? _redo : _undo;
    if (source.isEmpty) return;
    setState(() {
      (redo ? _undo : _redo).add(_definition.clone());
      _definition = source.removeLast();
      _evaluation = evaluatePipeline(_definition);
      _selected.clear();
      _stroke.clear();
      _measurement.clear();
      _rotating = false;
      _routing = false;
      _routePreview = null;
    });
    widget.onChanged?.call(_definition.clone());
  }

  void _message(String text) {
    if (widget.embedded) {
      _operationEvents.add(
        OperationEvent(OperationOpcode.blueprintRejected, reason: text),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  String _id() => 'op-${DateTime.now().microsecondsSinceEpoch}';
  Offset _selectionCenter() {
    final points = _result.pieces
        .where((p) => _selected.contains(p.id))
        .expand(paperRegions)
        .expand((r) => r.ring)
        .toList();
    if (points.isEmpty) return const Offset(3, 3);
    final xs = points.map((p) => p.dx).toList()..sort();
    final ys = points.map((p) => p.dy).toList()..sort();
    return Offset((xs.first + xs.last) / 2, (ys.first + ys.last) / 2);
  }

  Offset _snapped(Offset p, {double? spacing}) {
    if (!_snap) return p;
    final step =
        spacing ??
        pipelineGridSpacing(
          _painter().scale(_viewportSize ?? const Size(360, 400)),
        );
    return Offset((p.dx / step).round() * step, (p.dy / step).round() * step);
  }

  Offset _measurementSnap(Offset p, Size size) {
    final vertices = <Offset>[
      for (final paper in _result.pieces)
        for (final region in paperRegions(paper))
          for (final ring in region.rings) ...ring,
      if (blueprintById(_node.blueprintId) case final blueprint?)
        for (final region in blueprint.parts)
          for (final ring in region.rings) ...ring,
    ];
    Offset? best;
    var distance = 14 / _painter().scale(size);
    for (final vertex in vertices) {
      final candidate = (vertex - p).distance;
      if (candidate < distance) {
        best = vertex;
        distance = candidate;
      }
    }
    final step = pipelineGridSpacing(_painter().scale(size));
    return best ??
        Offset((p.dx / step).round() * step, (p.dy / step).round() * step);
  }

  void _commitLine(CommandKind kind, List<Offset> points) {
    final id = _id();
    final targets = <String>[];
    for (final paper in _result.pieces) {
      if (_selected.isNotEmpty && !_selected.contains(paper.id)) continue;
      try {
        applyCommand(
          [paper],
          PipelineCommand(
            id: id,
            kind: kind,
            targets: [paper.id],
            points: points,
          ),
          _node.kind,
        );
        targets.add(paper.id);
      } on FormatException {
        /* Unintersected paper is left alone. */
      }
    }
    if (targets.isEmpty) {
      _message(
        'Draw across paper to ${kind == CommandKind.cut ? 'cut' : 'fold'} it.',
      );
      return;
    }
    _command(
      PipelineCommand(id: id, kind: kind, targets: targets, points: points),
    );
  }

  void _fitPaper() {
    final bounds = pipelineSceneBounds(
      _result.pieces,
      _node.assemblesCraft ? blueprintById(_node.blueprintId) : null,
    );
    _center = bounds.center;
    _pan = Offset.zero;
    final viewport = _viewportSize ?? const Size(360, 400);
    final available = Size(
      math.max(40, viewport.width - 136),
      math.max(40, viewport.height - 136),
    );
    _zoom =
        (math.min(
                  available.width / math.max(1, bounds.width),
                  available.height / math.max(1, bounds.height),
                ) /
                (math.min(viewport.width, viewport.height) / 11))
            .clamp(0.05, 8.0);
  }

  void _zoomAt(double zoom, Offset focal, Size size) {
    final anchor = _painter().unproject(focal, size);
    _zoom = zoom.clamp(0.05, 8.0);
    _pan =
        focal -
        size.center(Offset.zero) -
        (anchor - _center) * _painter().scale(size);
  }

  void _cameraStep(double factor) {
    final size = _viewportSize;
    if (size != null) {
      setState(() => _zoomAt(_zoom * factor, size.center(Offset.zero), size));
    }
  }

  PipelinePaperPainter _painter() => PipelinePaperPainter(
    papers: _papers,
    blueprint: _node.assemblesCraft ? blueprintById(_node.blueprintId) : null,
    selected: _selected,
    assignments: _node.outputs.map((k, v) => MapEntry(k, _displayPort(v))),
    assembly: _node.assembly,
    inputs: _result.origins.map((k, v) => MapEntry(k, _displayPort(v))),
    zoom: _zoom,
    center: _center,
    pan: _pan,
    showLabels: _labels,
    toolPoints: _animationStroke.isNotEmpty ? _animationStroke : _stroke,
    folder: _tool == _EditorTool.fold,
    toolProgress: _animation.isAnimating ? _animation.value : 1,
    measurement: _measurement,
  );
  PipelinePaper? _hit(Offset p) => _result.pieces.reversed
      .where((paper) => paperRegions(paper).any((r) => r.contains(p)))
      .firstOrNull;

  void _command(PipelineCommand command) {
    if (!_allows(command.kind)) return;
    try {
      final before = _result.pieces;
      final after = applyCommand(before, command, _node.kind);
      final accepted = _edit(() {
        _node.commands.add(command);
        // Routing applies to final pieces. A split requires explicit assignment
        // of its children; do not guess which child should inherit an output.
        final surviving = after.map((p) => p.id).toSet();
        _node.outputs.removeWhere((id, _) => !surviving.contains(id));
        _node.assembly.removeWhere((id) => !surviving.contains(id));
      });
      if (accepted &&
          (command.kind == CommandKind.cut ||
              command.kind == CommandKind.fold)) {
        setState(() => _animationStroke = command.points.take(2).toList());
        _animation.forward(from: 0);
      }
    } on FormatException catch (e) {
      _message(e.message.toString());
    }
  }

  void _tap(Offset world) {
    if (_animation.isAnimating) return;
    if (_tool == _EditorTool.fold && _stroke.length == 2) {
      _commitLine(CommandKind.fold, [..._stroke, _snapped(world)]);
      setState(() => _stroke.clear());
      return;
    }
    if (_tool == _EditorTool.measure) return;
    final hit = _hit(world);
    if (hit == null) {
      setState(() {
        _selected.clear();
        _rotating = false;
        _routing = false;
        _measurement.clear();
      });
      return;
    }
    _pick(hit);
    if (!_routing && !_assemble) setState(() => _tool = _EditorTool.select);
  }

  void _pick(PipelinePaper hit) {
    if (_assemble) {
      _edit(() {
        if (!_node.assembly.remove(hit.id)) _node.assembly.add(hit.id);
        _node.outputs.remove(hit.id);
      });
    } else {
      setState(() {
        if (!_selected.remove(hit.id)) _selected.add(hit.id);
        if (_selected.isEmpty) _routing = false;
      });
    }
  }

  Future<void> _pieceTray() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, updateTray) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: const Text('Paper pieces'),
                subtitle: widget.embedded
                    ? null
                    : const Text('Select stacked pieces individually here.'),
              ),
              for (var i = 0; i < _result.pieces.length; i++)
                ListTile(
                  leading: Checkbox(
                    value: _selected.contains(_result.pieces[i].id),
                    onChanged: (_) {
                      _pick(_result.pieces[i]);
                      updateTray(() {});
                    },
                  ),
                  title: Text(
                    'Piece ${i + 1} · ${_result.pieces[i].area.toStringAsFixed(2)} area',
                  ),
                  subtitle: widget.embedded
                      ? null
                      : Text(
                          _node.assembly.contains(_result.pieces[i].id)
                              ? 'Assembly'
                              : _node.outputs[_result.pieces[i].id]?.label ??
                                    'Recycling',
                        ),
                  onTap: () {
                    _pick(_result.pieces[i]);
                    updateTray(() {});
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Port> get _ports => Port.values;

  Port _displayPort(Port p) => _ports.where((v) => v == p).firstOrNull ?? p;
  bool _isInput(Port port) =>
      _definition.links.any((l) => l.to == _node.id && l.port.opposite == port);
  bool _usedPort(Port port) =>
      _isInput(port) ||
      _definition.links.any((l) => l.from == _node.id && l.port == port);
  Port? _pipAt(Offset local, Size size) {
    if (widget.embedded) return null;
    for (final port in _ports) {
      if ((_routing || _usedPort(port)) &&
          (local - pipelinePipPosition(port, size)).distance <= 24) {
        return port;
      }
    }
    return null;
  }

  void _routePieces(Port port) {
    try {
      final next = routePipelinePieces(
        _definition,
        _node.id,
        Set.of(_selected),
        port,
      );
      _edit(() => _definition = next);
    } on FormatException catch (e) {
      _message(e.message.toString());
    }
  }

  void _tapPip(Port port) {
    if (_routing && !_isInput(port)) {
      _routePieces(port);
      return;
    }
    setState(() {
      _selected
        ..clear()
        ..addAll(
          _isInput(port)
              ? _result.origins.entries
                    .where((e) => e.value == port)
                    .map((e) => e.key)
              : _node.outputs.entries
                    .where((e) => e.value == port)
                    .map((e) => e.key),
        );
      _tool = _EditorTool.select;
      _assemble = false;
    });
  }

  String get _hint {
    if (_routing) {
      return 'Drag selected paper to an edge pip to connect it. Dragging from a pip to paper works too. Inputs cannot receive outputs.';
    }
    if (_assemble) {
      return 'Tap pieces to include in the craft. Unused paper is recycled.';
    }
    if (_tool == _EditorTool.cut) {
      return 'Drag a line across paper to cut. Pinch to zoom; selected paper limits which pieces are cut.';
    }
    if (_tool == _EditorTool.fold) {
      return _stroke.length == 2
          ? 'Tap the side of the crease to fold over.'
          : 'Drag a crease across paper, then tap the flap side.';
    }
    return _node.assemblesCraft
        ? 'Drag paper to move; tap for rotation. Drag empty space to measure, snapping to vertices and grid points. Pinch to pan and zoom.'
        : 'Drag paper to move; tap for rotation. Pinch to zoom, drag empty space to pan. Select paper and tap Link to route it. Paper settings are below.';
  }

  Future<void> _operations() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: 380,
          child: ListView(
            children: [
              const ListTile(
                title: Text('Recorded operations'),
                subtitle: Text(
                  'Remove an operation and re-record any affected steps.',
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  PipelineQuantity(
                    Icons.timer_outlined,
                    '${const PipelineTimingPolicy().nodeTurns(_node)}',
                    'Turns per batch',
                  ),
                  PipelineQuantity(
                    Icons.recycling,
                    '${_result.recycled.length}',
                    'Recycled pieces',
                  ),
                  PipelineQuantity(
                    Icons.monetization_on_outlined,
                    '+${_result.refund}',
                    'Recycling refund',
                  ),
                ],
              ),
              for (var i = 0; i < _node.commands.length; i++)
                ListTile(
                  title: Text('${i + 1}. ${_node.commands[i].kind.name}'),
                  subtitle: Text(
                    '${_node.commands[i].targets.length} selected piece(s)',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () {
                      _edit(() => _node.commands.removeAt(i));
                      Navigator.pop(context);
                    },
                  ),
                ),
              if (_node.outputs.keys.any(
                    (id) => !_result.pieces.any((p) => p.id == id),
                  ) ||
                  _node.assembly.any(
                    (id) => !_result.pieces.any((p) => p.id == id),
                  ))
                ListTile(
                  title: const Text('Clear missing-piece assignments'),
                  leading: const Icon(Icons.link_off),
                  onTap: () {
                    _edit(() {
                      final ids = _result.pieces.map((p) => p.id).toSet();
                      _node.outputs.removeWhere((id, _) => !ids.contains(id));
                      _node.assembly.removeWhere((id) => !ids.contains(id));
                    });
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<PipelineDefinition>(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) Navigator.pop(context, _definition);
    },
    child: FmScreen(
      backgroundColor: widget.embedded
          ? Colors.transparent
          : kPapercutBackground,
      appBar: AppBar(
        backgroundColor: widget.embedded
            ? Colors.transparent
            : kPapercutBackground,
        automaticallyImplyLeading: !widget.embedded,
        leading: widget.embedded
            ? null
            : BackButton(onPressed: () => Navigator.pop(context, _definition)),
        title: Tooltip(
          message: _node.kind.label,
          child: Icon(pipelineModuleIcon(_node.kind)),
        ),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: _undo.isEmpty ? null : () => _history(false),
            icon: const Icon(Icons.undo),
          ),
          _moreTools(),
          IconButton(
            tooltip: widget.embedded ? 'Close blueprint' : 'Done',
            onPressed: () => Navigator.pop(context, _definition),
            icon: Icon(widget.embedded ? Icons.close : Icons.check),
          ),
        ],
      ),
      content: Column(
        children: [
          if (widget.friendSkill != null)
            Text(
              '${pipelineActions(_definition)}/${friendPipelineCells(widget.friendSkill!).length * 3} actions',
              key: const Key('friend-action-count'),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                if (_viewportSize != size) {
                  _viewportSize = size;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(_fitPaper);
                  });
                }
                return Stack(
                  children: [
                    Positioned.fill(child: _workspace(size)),
                    if (widget.embedded)
                      Positioned.fill(
                        child: OperationCursor(
                          events: _operationEvents.stream,
                          visible: false,
                          position: _operationAt,
                        ),
                      ),
                    if (!widget.embedded)
                      Positioned.fill(
                        child: PipelineRoutingView(
                          scene: _painter(),
                          active: _routing ? Set.of(_selected) : const {},
                          preview: _routePreview,
                          fromPort: _routeFromPort,
                        ),
                      ),
                    for (final port in _ports)
                      if (!widget.embedded && (_routing || _usedPort(port)))
                        Positioned.fromRect(
                          rect: Rect.fromCenter(
                            center: pipelinePipPosition(port, size),
                            width: 48,
                            height: 48,
                          ),
                          child: _pip(port),
                        ),
                    if (_selected.isNotEmpty &&
                        !_assemble &&
                        _tool == _EditorTool.select)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 64,
                        child: _selectionActions(),
                      ),
                  ],
                );
              },
            ),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            children: [
              PipelineScaleIndicator(
                key: const Key('pipeline-grid-scale'),
                pixelsPerUnit: _painter().scale(
                  _viewportSize ?? const Size(360, 400),
                ),
              ),
              if (_node.createsPaper)
                IconButton(
                  tooltip: 'Paper settings',
                  onPressed: _paperSettings,
                  icon: const Icon(Icons.note_add_outlined),
                ),
              if (_node.kind == ModuleKind.cut)
                _toolButton(_EditorTool.cut, Icons.content_cut, 'Scissors'),
              if (_node.kind == ModuleKind.fold)
                _toolButton(_EditorTool.fold, Icons.flip, 'Fold'),
              if (_node.assemblesCraft) ...[
                if (!widget.embedded)
                  IconButton(
                    tooltip: 'Blueprint',
                    onPressed: _chooseBlueprint,
                    icon: const Icon(Icons.view_quilt_outlined),
                  ),
                _toolButton(_EditorTool.measure, Icons.straighten, 'Measure'),
                IconButton(
                  tooltip: 'Assemble',
                  color: _assemble ? kPapercutGreen : null,
                  onPressed: () => setState(() {
                    _assemble = !_assemble;
                    _routing = false;
                    _tool = _EditorTool.select;
                  }),
                  icon: const Icon(Icons.dashboard_outlined),
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );

  Widget _moreTools() => PopupMenuButton<String>(
    tooltip: 'More tools',
    icon: Icon(
      Icons.more_vert,
      color: _result.errors.isNotEmpty ? kPapercutPink : null,
    ),
    onSelected: (action) {
      switch (action) {
        case 'redo':
          _history(true);
        case 'pieces':
          _pieceTray();
        case 'operations':
          _operations();
        case 'fit':
          setState(_fitPaper);
        case 'zoom-in':
          _cameraStep(1.3);
        case 'zoom-out':
          _cameraStep(1 / 1.3);
        case 'snap':
          setState(() => _snap = !_snap);
        case 'labels':
          setState(() => _labels = !_labels);
        case 'help':
          _message(_hint);
        case 'issues':
          showModalBottomSheet<void>(
            context: context,
            builder: (_) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final error in _result.errors.toSet())
                    ListTile(title: Text(error)),
                ],
              ),
            ),
          );
      }
    },
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'redo',
        enabled: _redo.isNotEmpty,
        child: const ListTile(leading: Icon(Icons.redo), title: Text('Redo')),
      ),
      const PopupMenuItem(
        value: 'pieces',
        child: ListTile(
          leading: Icon(Icons.layers_outlined),
          title: Text('Paper pieces'),
        ),
      ),
      if (!widget.embedded)
        const PopupMenuItem(
          value: 'operations',
          child: ListTile(
            leading: Icon(Icons.history),
            title: Text('Recorded operations'),
          ),
        ),
      const PopupMenuItem(
        value: 'fit',
        child: ListTile(
          leading: Icon(Icons.center_focus_strong),
          title: Text('Fit workspace'),
        ),
      ),
      const PopupMenuItem(value: 'zoom-in', child: Text('Zoom in')),
      const PopupMenuItem(value: 'zoom-out', child: Text('Zoom out')),
      CheckedPopupMenuItem(
        value: 'snap',
        checked: _snap,
        child: const Text('Snap to grid'),
      ),
      if (!widget.embedded)
        CheckedPopupMenuItem(
          value: 'labels',
          checked: _labels,
          child: const Text('Routing labels'),
        ),
      if (_result.errors.isNotEmpty)
        const PopupMenuItem(value: 'issues', child: Text('Needs attention')),
      if (!widget.embedded)
        const PopupMenuItem(value: 'help', child: Text('Workspace help')),
    ],
  );

  Widget _selectionActions() => Center(
    child: Material(
      key: const Key('piece-actions'),
      color: kPapercutBackground.withValues(alpha: .96),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.white24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_rotating && !_routing)
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  Expanded(
                    child: Slider(
                      key: const Key('piece-rotation'),
                      value: _rotation,
                      min: -math.pi,
                      max: math.pi,
                      onChanged: (v) => setState(
                        () => _rotation = _snap
                            ? (v * 12 / math.pi).round() * math.pi / 12
                            : v,
                      ),
                      onChangeEnd: (_) {
                        final angle = _rotation, pivot = _selectionCenter();
                        setState(() => _rotation = 0);
                        if (angle.abs() > 1e-6) {
                          _command(
                            PipelineCommand(
                              id: _id(),
                              kind: CommandKind.rotate,
                              targets: _selected.toList(),
                              points: [pivot],
                              angle: angle,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text('${(_rotation * 180 / math.pi).round()}°'),
                  ),
                ],
              ),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PipelineQuantity(
                Icons.layers_outlined,
                '${_selected.length}',
                'Selected pieces',
              ),
              if (!widget.embedded)
                IconButton(
                  tooltip: 'Link pieces',
                  color: _routing ? Colors.orangeAccent : null,
                  onPressed: () => setState(() {
                    _routing = !_routing;
                    _rotating = false;
                    _tool = _EditorTool.select;
                    _stroke.clear();
                    _routePreview = null;
                    _linking = false;
                  }),
                  icon: const Icon(Icons.link),
                ),
              if (_routing && _selected.any(_node.outputs.containsKey))
                IconButton(
                  tooltip: 'Unlink pieces',
                  onPressed: () => _edit(() {
                    for (final id in _selected) {
                      _node.outputs.remove(id);
                    }
                  }),
                  icon: const Icon(Icons.link_off),
                ),
              if (!_routing && _allows(CommandKind.rotate))
                IconButton(
                  tooltip: 'Rotate',
                  color: _rotating ? kPapercutGreen : null,
                  onPressed: () => setState(() => _rotating = !_rotating),
                  icon: const Icon(Icons.rotate_right),
                ),
              if ((_node.kind == ModuleKind.fold ||
                      _node.kind == ModuleKind.unfold) &&
                  !_routing &&
                  _allows(CommandKind.unfold))
                IconButton(
                  tooltip: 'Unfold',
                  onPressed: () => _command(
                    PipelineCommand(
                      id: _id(),
                      kind: CommandKind.unfold,
                      targets: _selected.toList(),
                      points: [_selectionCenter()],
                    ),
                  ),
                  icon: const Icon(Icons.unfold_more),
                ),
              IconButton(
                tooltip: 'Deselect',
                onPressed: () => setState(() {
                  _selected.clear();
                  _rotating = false;
                  _routing = false;
                  _routePreview = null;
                }),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Future<void> _paperSettings() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sourceControls(() => refresh(() {})),
              IconButton(
                tooltip: 'Close settings',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.check),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _chooseBlueprint() => showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final b in pipelineBlueprints)
            ListTile(
              title: Text(b.name),
              selected: _node.blueprintId == b.id,
              onTap: () {
                _edit(() => _node.blueprintId = b.id);
                setState(_fitPaper);
                Navigator.pop(context);
              },
            ),
        ],
      ),
    ),
  );

  Widget _workspace(Size size) => Listener(
    onPointerDown: (event) {
      if (widget.embedded) setState(() => _operationAt = event.localPosition);
      if (_pointers.isEmpty) {
        _pointerStart = _painter().unproject(event.localPosition, size);
        _multitouch = false;
        _measurementBeforeGesture = List.of(_measurement);
      }
      _pointers.add(event.pointer);
      if (_pointers.length > 1) {
        setState(() {
          _multitouch = true;
          _moving = false;
          _drawing = false;
          _measuring = false;
          _drag = Offset.zero;
          _stroke.clear();
          _measurement = List.of(_measurementBeforeGesture);
        });
      }
    },
    onPointerUp: (event) => _pointers.remove(event.pointer),
    onPointerCancel: (event) {
      _pointers.remove(event.pointer);
      setState(() {
        _multitouch = true;
        _drawing = false;
        _moving = false;
        _measuring = false;
        _drag = Offset.zero;
        _linking = false;
        _routePreview = null;
        _stroke.clear();
        _measurement = List.of(_measurementBeforeGesture);
      });
    },
    onPointerSignal: (event) {
      if (event is PointerScrollEvent) {
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {
          setState(
            () => _zoomAt(
              _zoom * math.exp(-event.scrollDelta.dy * .002),
              event.localPosition,
              size,
            ),
          );
        });
      }
    },
    child: GestureDetector(
      key: const Key('pipeline-workspace'),
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        if (!_multitouch) {
          final pip = _pipAt(details.localPosition, size);
          if (pip != null) {
            _tapPip(pip);
          } else {
            _tap(_painter().unproject(details.localPosition, size));
          }
        }
      },
      onScaleStart: (details) {
        _gestureStart =
            _pointerStart ??
            _painter().unproject(details.localFocalPoint, size);
        _pinchAnchor = _painter().unproject(details.localFocalPoint, size);
        _gestureZoom = _zoom;
        _gestureScale = 1;
        _pointerCount = details.pointerCount;
        _gestureSpacing = pipelineGridSpacing(_painter().scale(size));
        _multitouch =
            _multitouch ||
            details.pointerCount > 1 ||
            details.pointerCount == 0;
        if (_multitouch || _assemble || _animation.isAnimating) {
          return;
        }
        if (_routing) {
          final localStart = _painter().project(_gestureStart!, size);
          final pip = _pipAt(localStart, size), hit = _hit(_gestureStart!);
          if (pip != null || hit != null) {
            setState(() {
              if (hit != null && pip == null && !_selected.contains(hit.id)) {
                _selected
                  ..clear()
                  ..add(hit.id);
              }
              _routeFromPort = pip;
              _routePreview = details.localFocalPoint;
              _linking = true;
            });
          }
          return;
        }
        final hit = _hit(_gestureStart!);
        setState(() {
          _measurementBeforeGesture = List.of(_measurement);
          _measuring =
              _tool == _EditorTool.measure ||
              (_tool == _EditorTool.select &&
                  hit == null &&
                  _node.assemblesCraft);
          _drawing =
              _tool == _EditorTool.cut ||
              (_tool == _EditorTool.fold && _stroke.length != 2);
          if (_measuring) {
            final start = _measurementSnap(_gestureStart!, size);
            _measurement = [start, start];
          } else if (_drawing) {
            final start = _snapped(_gestureStart!, spacing: _gestureSpacing);
            _stroke
              ..clear()
              ..addAll([start, start]);
          } else if (_tool == _EditorTool.select && hit != null) {
            if (!_selected.contains(hit.id)) {
              _selected
                ..clear()
                ..add(hit.id);
            }
            _moving = _allows(CommandKind.move);
          }
        });
      },
      onScaleUpdate: (details) {
        setState(() {
          if (details.pointerCount > 1 || details.pointerCount == 0) {
            if (_pointerCount != details.pointerCount) {
              _gestureZoom = _zoom;
              _gestureScale = details.scale;
              _pinchAnchor = _painter().unproject(
                details.localFocalPoint,
                size,
              );
            }
            _multitouch = true;
            _moving = false;
            _drawing = false;
            _measuring = false;
            _drag = Offset.zero;
            _linking = false;
            _routePreview = null;
            _stroke.clear();
            _zoom = (_gestureZoom * details.scale / _gestureScale).clamp(
              .05,
              8.0,
            );
            _pan =
                details.localFocalPoint -
                size.center(Offset.zero) -
                (_pinchAnchor - _center) * _painter().scale(size);
          } else if (!_multitouch) {
            final world = _painter().unproject(details.localFocalPoint, size);
            if (_linking) {
              final pip = _pipAt(details.localFocalPoint, size);
              _routePreview = _routeFromPort == null && pip != null
                  ? pipelinePipPosition(pip, size)
                  : details.localFocalPoint;
            } else if (_measuring) {
              _measurement[1] = _measurementSnap(world, size);
            } else if (_drawing) {
              _stroke[1] = _snapped(world, spacing: _gestureSpacing);
            } else if (_moving) {
              _drag = _snapped(
                world - _gestureStart!,
                spacing: _gestureSpacing,
              );
            } else if (_tool == _EditorTool.select && !_routing && !_assemble) {
              _pan += details.focalPointDelta;
            }
          }
          _pointerCount = details.pointerCount;
        });
      },
      onScaleEnd: (_) {
        if (_linking) {
          final preview = _routePreview;
          final port =
              _routeFromPort ??
              (preview == null ? null : _pipAt(preview, size));
          final hit = preview == null
              ? null
              : _hit(_painter().unproject(preview, size));
          final fromPip = _routeFromPort != null;
          setState(() {
            _linking = false;
            _routePreview = null;
            _routeFromPort = null;
          });
          if (!_multitouch && port != null && (!fromPip || hit != null)) {
            if (fromPip && hit != null && !_selected.contains(hit.id)) {
              _selected
                ..clear()
                ..add(hit.id);
            }
            _routePieces(port);
          }
          return;
        }

        final drag = _drag, line = List<Offset>.of(_stroke), drawing = _drawing;
        setState(() {
          _drag = Offset.zero;
          _moving = false;
          _drawing = false;
          _measuring = false;
        });
        if (_multitouch) return;
        if (drag.distance > 1e-6) {
          _command(
            PipelineCommand(
              id: _id(),
              kind: CommandKind.move,
              targets: _selected.toList(),
              points: [drag],
            ),
          );
        } else if (drawing) {
          if (line.length == 2 &&
              (line[1] - line[0]).distance * _painter().scale(size) >= 6) {
            if (_tool == _EditorTool.cut) {
              _commitLine(CommandKind.cut, line);
              setState(() => _stroke.clear());
            }
            // A folded crease waits for a tap on the flap side.
          } else {
            setState(() => _stroke.clear());
          }
        }
      },
      child: CustomPaint(painter: _painter()),
    ),
  );

  Widget _toolButton(_EditorTool tool, IconData icon, String label) =>
      IconButton(
        tooltip: label,
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          foregroundColor: _tool == tool ? kPapercutGreen : Colors.white70,
        ),
        onPressed: () => setState(() {
          _tool = _tool == tool ? _EditorTool.select : tool;
          _routing = false;
          _rotating = false;
          _assemble = false;
          _stroke.clear();
        }),
        icon: Icon(icon, size: 24),
      );

  Widget _pip(Port port) {
    final input = _isInput(port), used = _usedPort(port);
    final label =
        '${port.label} ${input
            ? 'input'
            : used
            ? 'output'
            : 'connect'}';
    final color = input
        ? kPapercutPink
        : used
        ? Colors.orangeAccent
        : Colors.white38;
    return Semantics(
      label: label,
      onTap: () => _tapPip(port),
      child: IgnorePointer(
        child: Tooltip(
          message: label,
          child: Center(
            child: Container(
              key: ValueKey('pip-${port.name}'),
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: used ? color : kPapercutBackground,
                border: Border.all(color: color, width: 1.5),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sourceControls([VoidCallback? refresh]) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      const Tooltip(
        message: 'Paper dimensions',
        child: Icon(Icons.crop_portrait),
      ),
      SizedBox(
        width: 64,
        child: DropdownButton<int>(
          isExpanded: true,
          value: _node.width,
          items: [
            for (var i = 1; i <= 24; i++)
              DropdownMenuItem(value: i, child: Text('$i')),
          ],
          onChanged: (v) {
            if (v != null) {
              _edit(() => _node.width = v);
              setState(_fitPaper);
              refresh?.call();
            }
          },
        ),
      ),
      const Text('×'),
      SizedBox(
        width: 64,
        child: DropdownButton<int>(
          isExpanded: true,
          value: _node.height,
          items: [
            for (var i = 1; i <= 24; i++)
              DropdownMenuItem(value: i, child: Text('$i')),
          ],
          onChanged: (v) {
            if (v != null) {
              _edit(() => _node.height = v);
              setState(_fitPaper);
              refresh?.call();
            }
          },
        ),
      ),
      for (final color in [kPapercutYellow, kPapercutPink, kPapercutGreen])
        IconButton(
          tooltip: 'Paper color',
          onPressed: () {
            _edit(() => _node.color = color.toARGB32());
            refresh?.call();
          },
          icon: Icon(
            _node.color == color.toARGB32() ? Icons.check_circle : Icons.circle,
            color: color,
          ),
        ),
      PipelineQuantity(
        Icons.monetization_on_outlined,
        '${_node.width * _node.height}',
        'Paper cost per batch',
      ),
    ],
  );
}
