import 'package:flutter/material.dart';
import '../papercut/models.dart';
import 'model.dart';

String pipeKey(Cell a, Cell b) {
  if (a.y > b.y || (a.y == b.y && a.x > b.x)) (a, b) = (b, a);
  return '${a.x},${a.y}/${b.x},${b.y}';
}

/// Paint all pipes together so crossings have a stable over/under order, even
/// while a connection fades out or the user reverses a transition halfway.
class PipelinePipes extends StatefulWidget {
  const PipelinePipes({
    super.key,
    required this.definition,
    required this.rects,
    required this.candidates,
    this.active,
    this.progress = 0,
  });
  final PipelineDefinition definition;
  final Map<Cell, Rect> rects;
  final List<(Cell, Cell)> candidates;
  final String? active;
  final double progress;
  @override
  State<PipelinePipes> createState() => _PipelinePipesState();
}

class _PipelinePipesState extends State<PipelinePipes>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  Map<String, double> _from = {}, _to = {};
  Map<String, double> _targets() => {
    for (final link in widget.definition.links)
      if (widget.definition.node(link.from) case final node?)
        pipeKey(node.cell, neighbor(node.cell, link.port)): 1,
  };
  Map<String, double> get _levels {
    final t = Curves.easeInOutCubic.transform(_animation.value);
    return {
      for (final key in {..._from.keys, ..._to.keys})
        key: (_from[key] ?? 0) * (1 - t) + (_to[key] ?? 0) * t,
    };
  }

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1,
    );
    _from = _to = _targets();
  }

  @override
  void didUpdateWidget(covariant PipelinePipes oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _targets();
    if (next.length != _to.length ||
        next.keys.any((k) => !_to.containsKey(k))) {
      _from = _levels;
      _to = next;
      _animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (_, _) => CustomPaint(
      painter: PipelinePipePainter(
        definition: widget.definition,
        rects: widget.rects,
        candidates: widget.candidates,
        levels: _levels,
        active: widget.active,
        progress: widget.progress,
      ),
    ),
  );
}

class PipelinePipePainter extends CustomPainter {
  PipelinePipePainter({
    required this.definition,
    required this.rects,
    required this.candidates,
    required this.levels,
    this.active,
    this.progress = 0,
  });
  final PipelineDefinition definition;
  final Map<Cell, Rect> rects;
  final List<(Cell, Cell)> candidates;
  final Map<String, double> levels;
  final String? active;
  final double progress;
  Offset _port(Rect r, Port p) =>
      r.center + Offset(p.dx * r.width / 2, p.dy * r.height / 2);
  @override
  void paint(Canvas canvas, Size size) {
    final pairs = <String, (Cell, Cell)>{
      for (final pair in candidates) pipeKey(pair.$1, pair.$2): pair,
    };
    // Include active border pipes, and retain removed border pipes during fade.
    for (final node in definition.nodes) {
      for (final port in Port.values) {
        final b = neighbor(node.cell, port),
            key = pipeKey(node.cell, neighbor(node.cell, port));
        if (!rects.containsKey(b) && levels.containsKey(key)) {
          pairs[key] = (node.cell, b);
        }
      }
    }
    final ordered = pairs.entries.toList()
      ..sort((a, b) {
        // Backslash below slash, independent of activation or creation order.
        int layer((Cell, Cell) p) =>
            (p.$2.x - p.$1.x) * (p.$2.y - p.$1.y) < 0 ? 1 : 0;
        final layerOrder = layer(a.value).compareTo(layer(b.value));
        return layerOrder != 0 ? layerOrder : a.key.compareTo(b.key);
      });
    for (final entry in ordered) {
      final (a, b) = entry.value;
      final first = rects[a];
      if (first == null) continue;
      final port = Port.values.firstWhere((p) => neighbor(a, p) == b);
      final start = _port(first, port);
      final end = rects[b] != null
          ? _port(rects[b]!, port.opposite)
          : start + Offset(port.dx * 24.0, port.dy * 24.0);
      final delta = end - start;
      if (delta.distance < 0.01) continue;
      final normal = Offset(-delta.dy, delta.dx) / delta.distance;
      final t = levels[entry.key] ?? 0;
      final edge = Color.lerp(Colors.white24, const Color(0xffffd3a0), t)!;
      // Opaque background sleeve masks the lower pipe at diagonal crossings.
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = kPapercutBackground
          ..strokeWidth = 18,
      );
      if (t > 0) {
        canvas.drawLine(
          start,
          end,
          Paint()
            ..color = const Color(0xffff7900).withValues(alpha: t * .55)
            ..strokeWidth = 12
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
      }
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = kPapercutBackground
          ..strokeWidth = 10,
      );
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = const Color(0xffff850e).withValues(alpha: t * .75)
          ..strokeWidth = 8,
      );
      for (final side in [-1.0, 1.0]) {
        final offset = normal * (5 * side);
        canvas.drawLine(
          start + offset,
          end + offset,
          Paint()
            ..color = edge
            ..strokeWidth = 1.6,
        );
      }
      final link = definition.links.where((l) {
        final node = definition.node(l.from);
        return node != null &&
            pipeKey(node.cell, neighbor(node.cell, l.port)) == entry.key;
      }).firstOrNull;
      if (link != null && link.from == active) {
        final forward = definition.node(link.from)!.cell == a;
        final point = Offset.lerp(
          start,
          end,
          forward ? progress : 1 - progress,
        )!;
        canvas.drawCircle(
          point,
          3,
          Paint()
            ..color = const Color(0xffffead0)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
        );
      }
      if (link?.pending == true) {
        // An open cap remains visibly distinct from a completed pipe.
        final cap = definition.node(link!.from)!.cell == a ? end : start;
        canvas.drawCircle(cap, 3, Paint()..color = kPapercutBackground);
      }
    }
  }

  @override
  bool shouldRepaint(covariant PipelinePipePainter oldDelegate) => true;
}
