import 'package:flutter/material.dart';
import 'validity_transition.dart';

/// A disposable visual preview; its animation never delays a material drop.
class PaperDragPreview extends StatefulWidget {
  const PaperDragPreview({super.key, required this.color, this.valid = true});
  final Color color;
  final bool valid;

  @override
  State<PaperDragPreview> createState() => _PaperDragPreviewState();
}

class _PaperDragPreviewState extends State<PaperDragPreview>
    with SingleTickerProviderStateMixin {
  late final animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 680),
  );
  bool started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      animation.value = 1;
    } else if (!started) {
      animation.forward();
    }
    started = true;
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: ValidityTransition(
        valid: widget.valid,
        builder: (invalidAmount) => AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final elapsed = animation.value * 680;
            final growth = ((elapsed - 100) / 180).clamp(0.0, 1.0);
            final fill = ((elapsed - 280) / 400).clamp(0.0, 1.0);
            final color = Color.lerp(
              widget.color,
              invalidCraftColor,
              invalidAmount,
            )!;
            return Opacity(
              opacity: elapsed <= 100 ? 0 : 1,
              child: Transform.scale(
                scale: .12 + .88 * Curves.easeInCubic.transform(growth),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12 * fill),
                    border: Border.all(color: color, width: 1.2),
                    boxShadow: [
                      if (invalidAmount > 0)
                        BoxShadow(
                          color: invalidCraftColor.withValues(
                            alpha: .3 * invalidAmount,
                          ),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                    ],
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}
