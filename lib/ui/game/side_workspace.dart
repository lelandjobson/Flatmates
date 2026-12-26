import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Inset non-world pages slide over the live viewport without changing its size.
class SideWorkspace extends StatelessWidget {
  const SideWorkspace({
    super.key,
    required this.animation,
    required this.insets,
    required this.onDismiss,
    required this.child,
    this.fromLeft = true,
    this.trailingTab,
    this.tabTop = 80,
  });
  final Animation<double> animation;
  final EdgeInsets insets;
  final VoidCallback onDismiss;
  final Widget child;
  final bool fromLeft;
  final Widget? trailingTab;
  final double tabTop;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final t = Curves.easeOutCubic.transform(animation.value);
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDismiss,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 9 * t, sigmaY: 9 * t),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: .18 * t),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: insets,
              child: FractionalTranslation(
                translation: Offset((fromLeft ? -1 : 1) * 1.08 * (1 - t), 0),
                child: AbsorbPointer(
                  absorbing:
                      animation.status == AnimationStatus.forward ||
                      animation.status == AnimationStatus.reverse,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 28),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: MediaQuery.removePadding(
                        context: context,
                        removeTop: true,
                        removeBottom: true,
                        removeLeft: true,
                        removeRight: true,
                        child: Material(
                          type: MaterialType.transparency,
                          child: trailingTab == null
                              ? child
                              : ColoredBox(
                                  color: const Color(0xff252b3e),
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            right: 48,
                                          ),
                                          child: child,
                                        ),
                                      ),
                                      Positioned(
                                        right: 0,
                                        top: tabTop,
                                        width: 48,
                                        child: trailingTab!,
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
