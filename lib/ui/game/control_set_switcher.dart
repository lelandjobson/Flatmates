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

/// Persistent toolset icons. Selecting the open set closes it; hidden panels
/// stay mounted to preserve their scroll positions and selection.
class ControlSetSwitcher extends StatefulWidget {
  const ControlSetSwitcher({
    super.key,
    required this.sets,
    required this.onChanged,
    required this.selectedIndex,
    this.height = 153.6,
    this.panelBuilder,
    this.toolbarBuilder,
    this.panelSpacing = 0,
  }) : assert(sets.length > 0),
       assert(
         selectedIndex == null ||
             (selectedIndex >= 0 && selectedIndex < sets.length),
       );

  final List<ControlSet> sets;
  final ValueChanged<int?> onChanged;
  final int? selectedIndex;
  final double height;
  final Widget Function(BuildContext, int, Widget)? panelBuilder;
  final Widget Function(BuildContext, Widget)? toolbarBuilder;
  final double panelSpacing;

  @override
  State<ControlSetSwitcher> createState() => _ControlSetSwitcherState();
}

class _ControlSetSwitcherState extends State<ControlSetSwitcher>
    with SingleTickerProviderStateMixin {
  late int? current = widget.selectedIndex;
  int? previous;
  int direction = 1;
  bool opening = false;
  late final AnimationController animation =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 240),
        value: 1,
      )..addStatusListener((status) {
        if (status != AnimationStatus.completed) return;
        setState(() => previous = null);
        // Coalesce rapid taps to the latest requested panel after this slide.
        transition();
      });

  void transition() {
    if (animation.isAnimating || current == widget.selectedIndex) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() {
      final next = widget.selectedIndex;
      previous = reduced ? null : current;
      opening = current == null;
      if (current != null && next != null) {
        direction = next > current! ? 1 : -1;
      }
      current = next;
    });
    if (!reduced) animation.forward(from: 0);
  }

  @override
  void didUpdateWidget(ControlSetSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    transition();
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
      Offstage(
        offstage: current == null && previous == null,
        child: SizedBox(
          height: widget.height,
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
                        key: ValueKey('control-set-$i'),
                        offstage: i != current && i != previous,
                        child: TickerMode(
                          enabled: i == current || i == previous,
                          child: IgnorePointer(
                            ignoring:
                                animation.isAnimating ||
                                i != widget.selectedIndex,
                            child: ExcludeSemantics(
                              excluding:
                                  animation.isAnimating ||
                                  i != widget.selectedIndex,
                              child: FractionalTranslation(
                                key: ValueKey('control-set-slide-$i'),
                                translation: i == current
                                    ? (opening
                                          ? Offset(0, 1 - progress)
                                          : Offset(
                                              direction * (1 - progress),
                                              0,
                                            ))
                                    : (current == null
                                          ? Offset(0, progress)
                                          : Offset(-direction * progress, 0)),
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child:
                                      widget.panelBuilder?.call(
                                        context,
                                        i,
                                        widget.sets[i].child,
                                      ) ??
                                      widget.sets[i].child,
                                ),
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
      ),
      if (widget.panelSpacing > 0 && (current != null || previous != null))
        SizedBox(height: widget.panelSpacing),
      Builder(
        builder: (context) {
          final toolbar = LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < widget.sets.length; i++)
                      Semantics(
                        selected: i == widget.selectedIndex,
                        child: IconButton(
                          key: ValueKey('control-set-toggle-$i'),
                          tooltip: widget.sets[i].label,
                          isSelected: i == widget.selectedIndex,
                          color: i == widget.selectedIndex
                              ? const Color(0xffe9b975)
                              : Colors.white54,
                          onPressed: () => widget.onChanged(
                            i == widget.selectedIndex ? null : i,
                          ),
                          icon: Icon(widget.sets[i].icon),
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
          return widget.toolbarBuilder?.call(context, toolbar) ?? toolbar;
        },
      ),
    ],
  );
}
