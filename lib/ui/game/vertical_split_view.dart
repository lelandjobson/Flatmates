import 'dart:math' as math;
import 'package:flutter/material.dart';

/// A real, animated viewport resize: projection and picking use the upper region.
/// The world stays mounted when the interchangeable detail panel opens/closes.
class VerticalSplitView extends StatefulWidget {
  const VerticalSplitView({
    super.key,
    required this.world,
    required this.panel,
    required this.expanded,
    this.onDismiss,
    this.dismissKey = const Key('close-split-panel'),
    this.panelColor = const Color(0xff1d2631),
    this.panelGradientEnd = const Color(0xff39234f),
  });
  final Widget world, panel;
  final bool expanded;
  final VoidCallback? onDismiss;
  final Key dismissKey;
  final Color panelColor, panelGradientEnd;

  @override
  State<VerticalSplitView> createState() => _VerticalSplitViewState();
}

class _VerticalSplitViewState extends State<VerticalSplitView> {
  Widget? _closingPanel;
  @override
  void didUpdateWidget(VerticalSplitView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded && !widget.expanded) _closingPanel = oldWidget.panel;
    if (widget.expanded) _closingPanel = null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => TweenAnimationBuilder<double>(
      tween: Tween(end: widget.expanded ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 360),
      curve: Curves.easeInOutCubic,
      child: widget.world,
      builder: (context, progress, child) {
        final height = constraints.maxHeight;
        final panelHeight = math.min(height * .58, 410.0) * progress;
        return Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: height - panelHeight,
              child: ClipRect(child: child),
            ),
            if (widget.expanded || _closingPanel != null)
              Positioned(
                top: height - panelHeight,
                left: 0,
                right: 0,
                height: math.min(height * .58, 410.0),
                child: Offstage(
                  offstage: progress == 0,
                  child: TickerMode(
                    enabled: progress > 0,
                    child: IgnorePointer(
                      ignoring: !widget.expanded,
                      child: DecoratedBox(
                        key: const Key('split-panel-background'),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              widget.panelColor,
                              widget.panelGradientEnd,
                            ],
                          ),
                        ),
                        child: widget.expanded
                            ? widget.panel
                            : (_closingPanel ?? widget.panel),
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.onDismiss != null &&
                (widget.expanded || _closingPanel != null))
              Positioned(
                top: height - panelHeight - 48,
                right: math.max(8, MediaQuery.paddingOf(context).right),
                width: 56,
                height: 48,
                child: Offstage(
                  offstage: progress == 0,
                  child: IgnorePointer(
                    ignoring: !widget.expanded,
                    child: Opacity(
                      opacity: progress,
                      child: Material(
                        color: widget.panelColor,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(14),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: IconButton(
                          key: widget.dismissKey,
                          tooltip: 'Close selection',
                          onPressed: widget.onDismiss,
                          color: Colors.white,
                          icon: const Icon(Icons.close),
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
  );
}
