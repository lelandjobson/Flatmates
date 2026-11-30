import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../papercut/models.dart';
import '../pipeline/blueprints.dart';
import '../pipeline/engine.dart';
import '../pipeline/geometry.dart';
import '../pipeline/model.dart';
import '../pipeline/painter.dart';
import '../pipeline/timing.dart';
import '../ui/fm_screen.dart';

enum _EditorTool { select, cut, fold }

class PipelineNodeEditor extends StatefulWidget {
  const PipelineNodeEditor({
    super.key,
    required this.definition,
    required this.nodeId,
  });
  final PipelineDefinition definition;
  final String nodeId;
  @override
  State<PipelineNodeEditor> createState() => _PipelineNodeEditorState();
}

class _PipelineNodeEditorState extends State<PipelineNodeEditor>
    with SingleTickerProviderStateMixin {
  late PipelineDefinition _definition;
  late PipelineEvaluation _evaluation;
  final List<PipelineDefinition> _undo = [], _redo = [];
  final Set<String> _selected = {};
  _EditorTool _tool = _EditorTool.select;
  Port? _assignPort;
  bool _assemble = false;
  bool _snap = true;
  bool _labels = true;
  final List<Offset> _stroke = [];
  List<Offset> _animationStroke = [];
  late final AnimationController _animation;
  Offset _pan = Offset.zero;
  Offset _center = const Offset(3, 3);
  double _zoom = 1, _gestureZoom = 1;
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
    _animation.dispose();
    super.dispose();
  }

  void _edit(void Function() action) {
    setState(() {
      _undo.add(_definition.clone());
      _redo.clear();
      action();
      _evaluation = evaluatePipeline(_definition);
      if (_node.kind == ModuleKind.paper) _fitPaper();
      _selected.removeWhere((id) => !_result.pieces.any((p) => p.id == id));
    });
  }

  void _history(bool redo) {
    final source = redo ? _redo : _undo;
    if (source.isEmpty) return;
    setState(() {
      (redo ? _undo : _redo).add(_definition.clone());
      _definition = source.removeLast();
      _evaluation = evaluatePipeline(_definition);
      _selected.clear();
      _stroke.clear();
    });
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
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

  Offset _snapped(Offset p) =>
      _snap ? Offset((p.dx * 4).round() / 4, (p.dy * 4).round() / 4) : p;
  void _fitPaper() {
    final bounds = pipelineSceneBounds(
      _result.pieces,
      _node.kind == ModuleKind.craft ? blueprintById(_node.blueprintId) : null,
    );
    _center = bounds.center;
    _pan = Offset.zero;
    _zoom = math.min(1, 8 / math.max(1, math.max(bounds.width, bounds.height)));
  }

  PipelinePaperPainter _painter() => PipelinePaperPainter(
    papers: _papers,
    blueprint: _node.kind == ModuleKind.craft
        ? blueprintById(_node.blueprintId)
        : null,
    selected: _selected,
    assignments: _node.outputs,
    assembly: _node.assembly,
    inputs: _result.origins,
    zoom: _zoom,
    center: _center,
    pan: _pan,
    showLabels: _labels,
    toolPoints: _animationStroke.isNotEmpty ? _animationStroke : _stroke,
    folder: _tool == _EditorTool.fold,
    toolProgress: _animation.isAnimating ? _animation.value : 1,
  );
  PipelinePaper? _hit(Offset p) => _result.pieces.reversed
      .where((paper) => paperRegions(paper).any((r) => r.contains(p)))
      .firstOrNull;

  void _command(PipelineCommand command) {
    try {
      final before = _result.pieces;
      final after = applyCommand(before, command, _node.kind);
      _edit(() {
        _node.commands.add(command);
        // Routing applies to final pieces. A split requires explicit assignment
        // of its children; do not guess which child should inherit an output.
        final surviving = after.map((p) => p.id).toSet();
        _node.outputs.removeWhere((id, _) => !surviving.contains(id));
        _node.assembly.removeWhere((id) => !surviving.contains(id));
      });
      if (command.kind == CommandKind.cut || command.kind == CommandKind.fold) {
        setState(() => _animationStroke = command.points.take(2).toList());
        _animation.forward(from: 0);
      }
    } on FormatException catch (e) {
      _message(e.message.toString());
    }
  }

  void _tap(Offset world) {
    if (_animation.isAnimating) return;
    if (_tool != _EditorTool.select) {
      if (_selected.isEmpty) {
        final hit = _hit(world);
        if (hit != null) setState(() => _selected.add(hit.id));
        _message(
          'Select paper first, then mark the ${_tool == _EditorTool.cut ? 'cut endpoints' : 'crease endpoints and flap side'}.',
        );
        return;
      }
      setState(() => _stroke.add(_snapped(world)));
      final needed = _tool == _EditorTool.cut ? 2 : 3;
      if (_stroke.length == needed) {
        _command(
          PipelineCommand(
            id: _id(),
            kind: _tool == _EditorTool.cut ? CommandKind.cut : CommandKind.fold,
            targets: _selected.toList(),
            points: List.of(_stroke),
          ),
        );
        setState(() => _stroke.clear());
      }
      return;
    }
    final hit = _hit(world);
    if (hit == null) {
      setState(() => _selected.clear());
      return;
    }
    _pick(hit);
  }

  void _pick(PipelinePaper hit) {
    if (_assignPort != null || _assemble) {
      _edit(() {
        if (_assemble) {
          if (!_node.assembly.remove(hit.id)) _node.assembly.add(hit.id);
          _node.outputs.remove(hit.id);
        } else {
          if (_node.outputs[hit.id] == _assignPort) {
            _node.outputs.remove(hit.id);
          } else {
            _node.outputs[hit.id] = _assignPort!;
          }
          _node.assembly.remove(hit.id);
        }
      });
    } else {
      setState(() {
        if (!_selected.remove(hit.id)) _selected.add(hit.id);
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
              const ListTile(
                title: Text('Paper pieces'),
                subtitle: Text('Select stacked pieces individually here.'),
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
                  subtitle: Text(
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

  Future<void> _port(Port port) async {
    final incoming = _definition.links
        .where((l) => l.to == _node.id && l.port.opposite == port)
        .firstOrNull;
    if (incoming != null) {
      setState(() {
        _tool = _EditorTool.select;
        _assignPort = null;
        _assemble = false;
        _selected
          ..clear()
          ..addAll(
            _result.origins.entries
                .where((e) => e.value == port)
                .map((e) => e.key),
          );
      });
      _message(
        '${port.label} input from ${_definition.node(incoming.from)!.kind.label}. Configure routing in that module.',
      );
      return;
    }
    var outgoing = _definition.links
        .where((l) => l.from == _node.id && l.port == port)
        .firstOrNull;
    if (outgoing == null) {
      final destination = _definition.at(neighbor(_node.cell, port));
      final outside = !_definition.cells.contains(neighbor(_node.cell, port));
      if (destination == null && !(outside && _node.kind == ModuleKind.craft)) {
        _message('Place a module in this neighboring cell first.');
        return;
      }
      final link = PipelineLink(_node.id, port, destination?.id);
      final trial = _definition.clone()..links.add(link);
      final errors = validateGraph(trial);
      if (errors.isNotEmpty) {
        _message(errors.first);
        return;
      }
      _edit(() => _definition.links.add(link));
      outgoing = link;
    }
    if (outgoing.to == null) {
      _message('Completed crafts leave through ${port.label}.');
      return;
    }
    setState(() {
      _tool = _EditorTool.select;
      _stroke.clear();
      _assemble = false;
      _assignPort = _assignPort == port ? null : port;
    });
  }

  String get _hint {
    if (_assignPort != null) {
      return 'Tap pieces to send ${_assignPort!.label}. Tap again to recycle.';
    }
    if (_assemble) {
      return 'Tap pieces to include in the craft. Unused paper is recycled.';
    }
    if (_tool == _EditorTool.cut) {
      return 'Select paper, then tap the two endpoints of a cut.';
    }
    if (_tool == _EditorTool.fold) {
      return _stroke.length == 2
          ? 'Tap the side of the crease to fold over.'
          : 'Select paper, then tap the two ends of a crease.';
    }
    return 'Tap to select · drag selected paper · pinch to zoom · drag empty space to pan';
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
      backgroundColor: kPapercutBackground,
      appBar: AppBar(
        backgroundColor: kPapercutBackground,
        leading: BackButton(
          onPressed: () => Navigator.pop(context, _definition),
        ),
        title: Text(
          '${_node.kind.label} · ${_node.cell.x + 1}, ${_node.cell.y + 1}',
        ),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: _undo.isEmpty ? null : () => _history(false),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: _redo.isEmpty ? null : () => _history(true),
            icon: const Icon(Icons.redo),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _definition),
            child: const Text('Done'),
          ),
        ],
      ),
      content: Column(
        children: [
          Text(
            '${const PipelineTimingPolicy().nodeTurns(_node)} turns per batch${const PipelineTimingPolicy().setupTurns(_node) == 1 ? ' · includes 1 setup turn' : ''}',
            style: const TextStyle(color: kPapercutGreen, fontSize: 12),
          ),
          if (_node.kind == ModuleKind.paper) _sourceControls(),
          if (_node.kind == ModuleKind.craft)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _node.blueprintId,
                      items: pipelineBlueprints
                          .map(
                            (b) => DropdownMenuItem(
                              value: b.id,
                              child: Text(b.name),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          _edit(() => _node.blueprintId = value);
                        }
                      },
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _assemble = !_assemble;
                      _assignPort = null;
                      _tool = _EditorTool.select;
                    }),
                    icon: Icon(
                      _assemble ? Icons.check_circle : Icons.dashboard_outlined,
                    ),
                    label: const Text('Assemble'),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Text(
              _hint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: _assignPort != null || _assemble
                    ? kPapercutGreen
                    : Colors.white70,
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) => _tap(
                          _painter().unproject(details.localPosition, size),
                        ),
                        onScaleStart: (details) {
                          _gestureStart = _painter().unproject(
                            details.localFocalPoint,
                            size,
                          );
                          _gestureZoom = _zoom;
                          _multitouch = false;
                          _moving =
                              _tool == _EditorTool.select &&
                              _assignPort == null &&
                              !_assemble &&
                              _selected.contains(_hit(_gestureStart!)?.id);
                        },
                        onScaleUpdate: (details) {
                          setState(() {
                            if (details.pointerCount > 1) {
                              _multitouch = true;
                              _moving = false;
                              _drag = Offset.zero;
                              _zoom = (_gestureZoom * details.scale).clamp(
                                0.25,
                                5,
                              );
                            } else if (_moving && !_multitouch) {
                              _drag = _snapped(
                                _painter().unproject(
                                      details.localFocalPoint,
                                      size,
                                    ) -
                                    _gestureStart!,
                              );
                            } else if (_tool == _EditorTool.select) {
                              _pan += details.focalPointDelta;
                            }
                          });
                        },
                        onScaleEnd: (_) {
                          final drag = _drag;
                          setState(() {
                            _drag = Offset.zero;
                            _moving = false;
                          });
                          if (drag.distance > 1e-6) {
                            _command(
                              PipelineCommand(
                                id: _id(),
                                kind: CommandKind.move,
                                targets: _selected.toList(),
                                points: [drag],
                              ),
                            );
                          }
                        },
                        child: CustomPaint(painter: _painter()),
                      ),
                    ),
                    for (final port in Port.values)
                      Align(
                        alignment: Alignment(
                          port.dx.toDouble(),
                          port.dy.toDouble(),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: _portButton(port),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          if (_selected.isNotEmpty &&
              _tool == _EditorTool.select &&
              _assignPort == null &&
              !_assemble)
            SizedBox(
              height: 42,
              child: Row(
                children: [
                  const Icon(Icons.rotate_right, size: 18),
                  Expanded(
                    child: Slider(
                      value: _rotation,
                      min: -math.pi,
                      max: math.pi,
                      label: '${(_rotation * 180 / math.pi).round()}°',
                      onChanged: (v) => setState(
                        () => _rotation = _snap
                            ? (v * 12 / math.pi).round() * math.pi / 12
                            : v,
                      ),
                      onChangeEnd: (v) {
                        final angle = _rotation;
                        final pivot = _selectionCenter();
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
                  Text('${(_rotation * 180 / math.pi).round()}°'),
                ],
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _toolButton(
                  _EditorTool.select,
                  Icons.near_me_outlined,
                  'Select',
                ),
                if (_node.kind == ModuleKind.cut)
                  _toolButton(_EditorTool.cut, Icons.content_cut, 'Scissors'),
                if (_node.kind == ModuleKind.fold) ...[
                  _toolButton(_EditorTool.fold, Icons.flip, 'Fold'),
                  IconButton(
                    tooltip: 'Unfold selected paper',
                    onPressed: _selected.isEmpty
                        ? null
                        : () => _command(
                            PipelineCommand(
                              id: _id(),
                              kind: CommandKind.unfold,
                              targets: _selected.toList(),
                              points: [_selectionCenter()],
                            ),
                          ),
                    icon: const Icon(Icons.unfold_more),
                  ),
                ],
                IconButton(
                  tooltip: 'Snap to grid',
                  color: _snap ? kPapercutGreen : Colors.white38,
                  onPressed: () => setState(() => _snap = !_snap),
                  icon: const Icon(Icons.grid_4x4),
                ),
                IconButton(
                  tooltip: 'Show routing labels',
                  onPressed: () => setState(() => _labels = !_labels),
                  icon: const Icon(Icons.label_outline),
                ),
                IconButton(
                  tooltip: 'Fit workspace',
                  onPressed: () => setState(_fitPaper),
                  icon: const Icon(Icons.center_focus_strong),
                ),
                IconButton(
                  tooltip: 'Recorded operations',
                  onPressed: _operations,
                  icon: const Icon(Icons.format_list_numbered),
                ),
                IconButton(
                  tooltip: 'Paper pieces',
                  onPressed: _pieceTray,
                  icon: const Icon(Icons.layers_outlined),
                ),
                if (_stroke.isNotEmpty || _assignPort != null || _assemble)
                  IconButton(
                    tooltip: 'Cancel tool or assignment',
                    onPressed: () => setState(() {
                      _stroke.clear();
                      _assignPort = null;
                      _assemble = false;
                      _tool = _EditorTool.select;
                    }),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              'Recycles ${_result.recycled.length} piece(s) · +${_result.refund} money / run',
              style: const TextStyle(fontSize: 12, color: Colors.white60),
            ),
          ),
          if (_result.errors.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 70),
              child: SingleChildScrollView(
                child: Text(
                  _result.errors.toSet().join('\n'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xffffb3ba),
                  ),
                ),
              ),
            ),
          if (_result.craft?.valid == true)
            Text(
              _result.craft!.standard
                  ? 'Standard craft ready'
                  : 'Silhouette variation ready',
              style: const TextStyle(color: kPapercutGreen),
            ),
        ],
      ),
    ),
  );

  Widget _toolButton(_EditorTool tool, IconData icon, String label) =>
      TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: _tool == tool ? kPapercutGreen : Colors.white70,
        ),
        onPressed: () => setState(() {
          _tool = tool;
          _assignPort = null;
          _assemble = false;
          _stroke.clear();
        }),
        icon: Icon(icon),
        label: Text(label),
      );

  Widget _portButton(Port port) {
    final input = _definition.links.any(
      (l) => l.to == _node.id && l.port.opposite == port,
    );
    final output = _definition.links
        .where((l) => l.from == _node.id && l.port == port)
        .firstOrNull;
    final count = _node.outputs.values.where((p) => p == port).length;
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(46, 42),
        padding: const EdgeInsets.all(7),
        backgroundColor: kPapercutBackground.withValues(alpha: 0.95),
        foregroundColor: _assignPort == port
            ? kPapercutGreen
            : input
            ? kPapercutPink
            : Colors.white,
        side: BorderSide(
          color: _assignPort == port ? kPapercutGreen : Colors.white38,
        ),
      ),
      onPressed: () => _port(port),
      child: Text(
        '${port.label}\n${input
            ? 'IN'
            : output?.to == null && output != null
            ? 'OUT'
            : output != null
            ? '$count →'
            : '+'}',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 10),
      ),
    );
  }

  Widget _sourceControls() => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      const Text('Sheet'),
      DropdownButton<int>(
        value: _node.width,
        items: [
          for (var i = 1; i <= 24; i++)
            DropdownMenuItem(value: i, child: Text('$i')),
        ],
        onChanged: (v) {
          if (v != null) _edit(() => _node.width = v);
        },
      ),
      const Text('×'),
      DropdownButton<int>(
        value: _node.height,
        items: [
          for (var i = 1; i <= 24; i++)
            DropdownMenuItem(value: i, child: Text('$i')),
        ],
        onChanged: (v) {
          if (v != null) _edit(() => _node.height = v);
        },
      ),
      for (final color in [kPapercutYellow, kPapercutPink, kPapercutGreen])
        IconButton(
          tooltip: 'Paper color',
          onPressed: () => _edit(() => _node.color = color.toARGB32()),
          icon: Icon(
            _node.color == color.toARGB32() ? Icons.check_circle : Icons.circle,
            color: color,
          ),
        ),
      Text(
        '${_node.width * _node.height} money / run',
        style: const TextStyle(fontSize: 12),
      ),
    ],
  );
}
