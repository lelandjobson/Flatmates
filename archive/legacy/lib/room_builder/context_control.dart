import 'package:flutter/material.dart';

/// Thoughts and actions share one anchor, shrinking out before the other grows in.
class RoomContextControl extends StatefulWidget {
  const RoomContextControl({
    super.key,
    required this.showActions,
    required this.thought,
    required this.actions,
  });
  final bool showActions;
  final Widget thought, actions;
  static const duration = Duration(milliseconds: 260);

  @override
  State<RoomContextControl> createState() => _RoomContextControlState();
}

class _RoomContextControlState extends State<RoomContextControl>
    with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
    vsync: this,
    duration: RoomContextControl.duration,
    value: widget.showActions ? 1 : 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      animation.value = widget.showActions ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(RoomContextControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showActions == widget.showActions) return;
    final target = widget.showActions ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      animation.value = target;
    } else {
      animation.animateTo(
        target,
        duration:
            RoomContextControl.duration * (target - animation.value).abs(),
      );
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (context, _) {
      Widget layer(bool actions, Widget child) {
        final progress =
            (actions ? animation.value * 2 - 1 : 1 - animation.value * 2).clamp(
              0.0,
              1.0,
            );
        return IgnorePointer(
          ignoring: widget.showActions != actions || progress == 0,
          child: ExcludeSemantics(
            excluding: widget.showActions != actions || progress == 0,
            child: Offstage(
              offstage: progress == 0,
              child: Transform.scale(
                key: ValueKey(
                  actions ? 'context-action-scale' : 'context-thought-scale',
                ),
                scale: Curves.easeOutCubic.transform(progress),
                child: child,
              ),
            ),
          ),
        );
      }

      return Stack(
        fit: StackFit.expand,
        children: [
          layer(false, Center(child: widget.thought)),
          layer(true, widget.actions),
        ],
      );
    },
  );
}
