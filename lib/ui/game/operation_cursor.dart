import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../gameplay/operation_event.dart';
import 'view_crosshair.dart';

/// Listens for operation opcodes and gives feedback at the point of action.
/// Preview validation alone does not pulse: only an attempted operation does.
class OperationCursor extends StatefulWidget {
  const OperationCursor({
    super.key,
    required this.events,
    this.visible = true,
    this.selectable = true,
    this.position,
    this.cursorBuilder,
  });
  final Stream<OperationEvent> events;
  final bool visible, selectable;
  final Offset? position;
  final Widget Function(Color color, bool selectable)? cursorBuilder;
  @override
  State<OperationCursor> createState() => _OperationCursorState();
}

class _OperationCursorState extends State<OperationCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController pulse =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 460),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) setState(() => active = false);
      });
  StreamSubscription<OperationEvent>? subscription;
  bool active = false;
  String? reason;
  @override
  void initState() {
    super.initState();
    subscribe();
  }

  void subscribe() {
    subscription = widget.events.listen((event) {
      switch (event.opcode) {
        case OperationOpcode.friendCollected:
        case OperationOpcode.volumeCreated:
          break;
        case OperationOpcode.assignmentRejected:
        case OperationOpcode.placementRejected:
        case OperationOpcode.deletionRejected:
        case OperationOpcode.drawingRejected:
        case OperationOpcode.cuttingRejected:
        case OperationOpcode.blueprintRejected:
          setState(() {
            active = true;
            reason = event.reason;
          });
          pulse.forward(from: 0);
      }
    });
  }

  @override
  void didUpdateWidget(OperationCursor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.events != widget.events) {
      subscription?.cancel();
      pulse.stop();
      active = false;
      reason = null;
      subscribe();
    }
  }

  @override
  void dispose() {
    subscription?.cancel();
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: pulse,
    builder: (context, _) {
      final reduced = MediaQuery.disableAnimationsOf(context);
      final intensity = active
          ? (reduced ? 1.0 : math.sin(math.pi * pulse.value))
          : 0.0;
      final color = Color.lerp(
        const Color(0xf2ffffff),
        const Color(0xffff554f),
        intensity,
      )!;
      return Semantics(
        liveRegion: true,
        label: active ? reason : null,
        child:
            widget.cursorBuilder?.call(
              color,
              active ? false : widget.selectable,
            ) ??
            ViewCrosshair(
              color: color,
              diameter:
                  kReticleDiameter * (1 + (reduced ? 0 : intensity * .16)),
              position: widget.position,
              visible: widget.visible || active,
              selectable: active ? false : widget.selectable,
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 100),
            ),
      );
    },
  );
}
