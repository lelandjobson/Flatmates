import 'dart:ui' as ui;
import 'package:flutter/material.dart';

LinearGradient workspaceGradient(Color base) => LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Color.lerp(base, const Color(0xff8a749b), .22)!,
    base,
    Color.lerp(base, const Color(0xff101826), .42)!,
  ],
  stops: const [0, .45, 1],
);

/// Inset panels over the live world, with synchronized blur and slide transitions.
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
    this.showTrailingTab = true,
    this.backgroundColor = const Color(0xff252b3e),
  });
  static const entranceDuration = Duration(milliseconds: 560);
  static const exitDuration = Duration(milliseconds: 440);
  final Animation<double> animation;
  final EdgeInsets insets;
  final VoidCallback onDismiss;
  final Widget child;
  final bool fromLeft, showTrailingTab;
  final Color backgroundColor;
  final Widget? trailingTab;
  final double tabTop;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final progress = Curves.easeOutCubic.transform(animation.value);
      final blur = progress, slide = progress;
      final radius = BorderRadius.circular(22);
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDismiss,
              child: BackdropFilter(
                key: const Key('workspace-panel-blur'),
                filter: ui.ImageFilter.blur(sigmaX: 9 * blur, sigmaY: 9 * blur),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: .18 * blur),
                ),
              ),
            ),
          ),
          Positioned.fill(
            left: insets.left,
            right: insets.right,
            top: insets.top,
            bottom: insets.bottom,
            child: FractionalTranslation(
              translation: Offset((fromLeft ? -1 : 1) * 1.08 * (1 - slide), 0),
              child: Opacity(
                opacity: slide == 0 ? 0 : 1,
                child: AbsorbPointer(
                  absorbing:
                      animation.status == AnimationStatus.forward ||
                      animation.status == AnimationStatus.reverse,
                  child: DecoratedBox(
                    key: const Key('workspace-panel-surface'),
                    decoration: BoxDecoration(
                      gradient: workspaceGradient(backgroundColor),
                      borderRadius: radius,
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 28),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: radius,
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
                              : Stack(
                                  children: [
                                    Positioned.fill(child: child!),
                                    if (showTrailingTab)
                                      Positioned(
                                        left: fromLeft ? null : 0,
                                        right: fromLeft ? 0 : null,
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
        ],
      );
    },
  );
}
