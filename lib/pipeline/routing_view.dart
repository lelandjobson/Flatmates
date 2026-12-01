import 'package:flutter/material.dart';
import '../papercut/models.dart';
import 'model.dart';
import 'painter.dart';

Offset pipelinePipPosition(Port port, Size size) => Offset(
  24 + (size.width - 48) * (port.dx + 1) / 2,
  24 + (size.height - 48) * (port.dy + 1) / 2,
);

/// Routing is drawn separately from paper so camera motion and material edits
/// never become routing operations. Only the links being edited animate.
class PipelineRoutingView extends StatefulWidget {
  const PipelineRoutingView({
    super.key,
    required this.scene,
    required this.active,
    this.preview,
    this.fromPort,
  });
  final PipelinePaperPainter scene;
  final Set<String> active;
  final Offset? preview;
  final Port? fromPort;
  @override
  State<PipelineRoutingView> createState() => _PipelineRoutingViewState();
}

class _PipelineRoutingViewState extends State<PipelineRoutingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flow;
  @override
  void initState() {
    super.initState();
    _flow = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _sync();
  }

  void _sync() {
    final moving =
        widget.preview != null ||
        widget.active.any(widget.scene.assignments.containsKey);
    if (moving && !_flow.isAnimating) _flow.repeat();
    if (!moving && _flow.isAnimating) _flow.stop();
  }

  @override
  void didUpdateWidget(covariant PipelineRoutingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: _flow,
      builder: (_, _) => CustomPaint(
        painter: PipelineRoutingPainter(
          scene: widget.scene,
          active: widget.active,
          phase: _flow.value,
          preview: widget.preview,
          fromPort: widget.fromPort,
        ),
      ),
    ),
  );
}

class PipelineRoutingPainter extends CustomPainter {
  PipelineRoutingPainter({
    required this.scene,
    required this.active,
    this.phase = 0,
    this.preview,
    this.fromPort,
  });
  final PipelinePaperPainter scene;
  final Set<String> active;
  final double phase;
  final Offset? preview;
  final Port? fromPort;
  void _dots(
    Canvas canvas,
    Offset from,
    Offset to,
    Color color, {
    bool animate = false,
  }) {
    final delta = to - from;
    if (delta.distance < 1) return;
    final direction = delta / delta.distance;
    // Small dots with generous gaps, rather than short dashes.
    for (
      double distance = animate ? phase * 14 : 0;
      distance < delta.distance;
      distance += 14
    ) {
      canvas.drawCircle(
        from + direction * distance,
        animate ? 1.7 : 1.3,
        Paint()..color = color,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final piece in scene.papers) {
      final center = scene.project(
        pipelineSceneBounds([piece], null).center,
        size,
      );
      final input = scene.inputs[piece.id],
          output = scene.assignments[piece.id];
      if (input != null) {
        _dots(
          canvas,
          pipelinePipPosition(input, size),
          center,
          kPapercutPink.withValues(alpha: .25),
        );
      }
      if (output != null) {
        final editing = active.contains(piece.id);
        _dots(
          canvas,
          center,
          pipelinePipPosition(output, size),
          const Color(0xffffb56b).withValues(alpha: editing ? .95 : .28),
          animate: editing,
        );
      }
      if (preview != null && active.contains(piece.id) && fromPort == null) {
        _dots(canvas, center, preview!, const Color(0xffffc487), animate: true);
      }
    }
    if (preview != null && fromPort != null) {
      _dots(
        canvas,
        pipelinePipPosition(fromPort!, size),
        preview!,
        const Color(0xffffc487),
        animate: true,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PipelineRoutingPainter oldDelegate) => true;
}
