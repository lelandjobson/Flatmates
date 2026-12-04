import 'package:flutter/material.dart';
import '../gameplay/operation_event.dart';
import '../ui/game/operation_cursor.dart';

/// The same square grows from the aim point into the global-focus boundary.
class RoomFocusReticle extends StatefulWidget {
  const RoomFocusReticle({
    super.key,
    required this.focused,
    required this.events,
    required this.selectable,
    this.pointer,
  });
  final bool focused, selectable;
  final Offset? pointer;
  final Stream<OperationEvent> events;
  @override
  State<RoomFocusReticle> createState() => _RoomFocusReticleState();
}

class _RoomFocusReticleState extends State<RoomFocusReticle>
    with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 150),
    value: widget.focused ? 1 : 0,
  );
  @override
  void didUpdateWidget(RoomFocusReticle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focused != widget.focused) {
      if (MediaQuery.disableAnimationsOf(context)) {
        animation.value = widget.focused ? 1 : 0;
      } else if (widget.focused) {
        animation.forward();
      } else {
        animation.reverse();
      }
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: animation,
      builder: (context, _) => OperationCursor(
        events: widget.events,
        selectable: widget.selectable,
        cursorBuilder: (color, selectable) => CustomPaint(
          painter: RoomFocusReticlePainter(
            progress: Curves.easeInOutCubic.transform(animation.value),
            color: color,
            selectable: selectable,
            pointer: widget.focused ? widget.pointer : null,
          ),
        ),
      ),
    ),
  );
}

class RoomFocusReticlePainter extends CustomPainter {
  RoomFocusReticlePainter({
    required this.progress,
    required this.color,
    required this.selectable,
    this.pointer,
  });
  final double progress;
  final Color color;
  final bool selectable;
  final Offset? pointer;
  double get strokeWidth => 2 * (1 + 2 * progress);
  Rect rectFor(Size size) => Rect.lerp(
    Rect.fromCenter(center: size.center(Offset.zero), width: 18, height: 18),
    (Offset.zero & size).deflate(6),
    progress,
  )!;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = rectFor(size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    if (progress > 0) {
      canvas.drawRect(
        rect,
        paint
          ..color = color.withValues(alpha: .5 * progress)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
      );
    }
    canvas.drawRect(
      rect,
      paint
        ..maskFilter = null
        ..color = color,
    );
    void cross(Offset at, double radius, Paint p) {
      canvas.drawLine(
        at - Offset(radius, radius),
        at + Offset(radius, radius),
        p,
      );
      canvas.drawLine(
        at + Offset(-radius, radius),
        at + Offset(radius, -radius),
        p,
      );
    }

    if (!selectable && progress < 1) {
      cross(
        size.center(Offset.zero),
        4,
        Paint()
          ..color = color.withValues(alpha: 1 - progress)
          ..strokeWidth = 2,
      );
    }
    if (pointer case final at?) {
      canvas.drawRect(
        Rect.fromCenter(center: at, width: 12, height: 12),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      if (!selectable) {
        cross(
          at,
          3,
          Paint()
            ..color = color
            ..strokeWidth = 2,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant RoomFocusReticlePainter old) =>
      progress != old.progress ||
      color != old.color ||
      selectable != old.selectable ||
      pointer != old.pointer;
}
