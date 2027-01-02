import 'dart:math' as math;
import 'package:flutter/material.dart';

Color selectionHeat(int count, int maximum) {
  final t = ((count - 1) / math.max(1, maximum - 1)).clamp(0.0, 1.0);
  const colors = [
    Color(0xff71c69b),
    Color(0xffb8d777),
    Color(0xffffd16e),
    Color(0xffef766b),
  ];
  const stops = [0.0, .4, .7, 1.0];
  for (var i = 1; i < stops.length; i++) {
    if (t <= stops[i]) {
      return Color.lerp(
        colors[i - 1],
        colors[i],
        (t - stops[i - 1]) / (stops[i] - stops[i - 1]),
      )!;
    }
  }
  return colors.last;
}

/// Compact score HUD; only the newly confirmed face advances the chain count.
class SelectionHud extends StatelessWidget {
  const SelectionHud({
    super.key,
    required this.count,
    required this.maximum,
    required this.points,
    required this.pending,
    required this.remaining,
  });
  final int count, maximum, points, pending, remaining;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 500;
    final color = count == 0
        ? const Color(0xffb3bfd3)
        : selectionHeat(count, maximum);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    Widget stat(IconData icon, String value, String label, Key key) =>
        Semantics(
          label: label,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: FittedBox(
                  child: Text(
                    value,
                    key: key,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
    return SizedBox(
      width: double.infinity,
      height: compact ? 64 : 104,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 20,
            width: 88,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stat(
                  Icons.bolt_rounded,
                  '$points',
                  '$points points',
                  const Key('unfold-points'),
                ),
                if (pending > 0)
                  Text(
                    '+$pending',
                    key: const Key('unfold-pending-points'),
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            right: 20,
            width: 64,
            child: stat(
              Icons.layers_outlined,
              '$remaining',
              '$remaining faces remaining',
              const Key('unfold-remaining'),
            ),
          ),
          Semantics(
            label: '$count faces selected',
            child: ExcludeSemantics(
              child: AnimatedSwitcher(
                duration: duration,
                transitionBuilder: (child, animation) {
                  final incoming = child.key == ValueKey(count);
                  final scale =
                      Tween<double>(
                        begin: incoming ? 1.5 : .65,
                        end: 1,
                      ).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                        ),
                      );
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: scale, child: child),
                  );
                },
                child: count == 0
                    ? const SizedBox.shrink(key: ValueKey(0))
                    : Text(
                        '$count',
                        key: ValueKey(count),
                        style: TextStyle(
                          fontSize:
                              (compact ? 36 : 54) *
                              (1 + .05 * math.min(8, math.max(0, count - 1))),
                          height: 1,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          letterSpacing: -2,
                          color: const Color(0xfffff7e5),
                          shadows: [
                            Shadow(
                              color: color.withValues(alpha: .35),
                              blurRadius: 15,
                              offset: const Offset(0, 3),
                            ),
                            const Shadow(
                              color: Color(0x66000000),
                              offset: Offset(2, 3),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
