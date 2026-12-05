import 'dart:collection';
import 'package:flutter/material.dart';

class ControlSet {
  const ControlSet({
    required this.label,
    required this.icon,
    required this.child,
  });
  final String label;
  final IconData icon;
  final Widget child;
}

/// Arrow navigation through an ordered, wrapping list. Each panel stays mounted
/// so paging between toolsets preserves its scroll positions and selection.
class ControlSetSwitcher extends StatefulWidget {
  const ControlSetSwitcher({
    super.key,
    required this.sets,
    required this.onChanged,
    this.initialIndex = 0,
    this.height = 153.6,
  }) : assert(sets.length > 0);
  final List<ControlSet> sets;
  final ValueChanged<int> onChanged;
  final int initialIndex;
  final double height;
  @override
  State<ControlSetSwitcher> createState() => _ControlSetSwitcherState();
}

class _ControlSetSwitcherState extends State<ControlSetSwitcher>
    with SingleTickerProviderStateMixin {
  late int index = widget.initialIndex;
  int? previous;
  int direction = 1;
  final pending = Queue<int>();
  late final AnimationController animation =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 240),
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          setState(() => previous = null);
          if (pending.isNotEmpty) advance(pending.removeFirst());
        }
      });
  void advance(int step) {
    if (widget.sets.length < 2) return;
    if (animation.isAnimating) {
      pending.add(step);
      return;
    }
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() {
      previous = reduced ? null : index;
      direction = step;
      index = (index + step) % widget.sets.length;
    });
    widget.onChanged(index);
    if (!reduced) animation.forward(from: 0);
  }

  @override
  void didUpdateWidget(ControlSetSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialIndex != oldWidget.initialIndex &&
        widget.initialIndex != index) {
      pending.clear();
      previous = index;
      final target = widget.initialIndex;
      direction =
          (target - index + widget.sets.length) % widget.sets.length == 1
          ? 1
          : -1;
      index = target;
      animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        height: widget.height,
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: IconButton(
                key: const Key('previous-controls'),
                tooltip: 'Previous controls',
                onPressed: widget.sets.length > 1 ? () => advance(-1) : null,
                icon: const Icon(Icons.chevron_left),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              ),
            ),
            Expanded(
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) {
                    final progress = Curves.easeInOutCubic.transform(
                      animation.value,
                    );
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        for (var i = 0; i < widget.sets.length; i++)
                          Offstage(
                            offstage: i != index && i != previous,
                            child: TickerMode(
                              enabled: i == index || i == previous,
                              child: IgnorePointer(
                                ignoring: i != index || animation.isAnimating,
                                child: ExcludeSemantics(
                                  excluding:
                                      i != index || animation.isAnimating,
                                  child: FractionalTranslation(
                                    key: ValueKey('control-set-$i'),
                                    translation: Offset(
                                      i == index
                                          ? direction * (1 - progress)
                                          : -direction * progress,
                                      0,
                                    ),
                                    child: widget.sets[i].child,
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
            ),
            SizedBox(
              width: 48,
              child: IconButton(
                key: const Key('next-controls'),
                tooltip: 'Next controls',
                onPressed: widget.sets.length > 1 ? () => advance(1) : null,
                icon: const Icon(Icons.chevron_right),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              ),
            ),
          ],
        ),
      ),
      SizedBox(
        height: 40,
        child: Center(
          child: Tooltip(
            message: widget.sets[index].label,
            child: Semantics(
              label: widget.sets[index].label,
              child: Icon(
                widget.sets[index].icon,
                key: const Key('active-control-set'),
                size: 24,
                color: const Color(0xffe9b975),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
