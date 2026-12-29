import 'dart:math' as math;
import 'package:flutter/material.dart';

/// A compact status row with a leading label and values below its track.
class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.label,
    required this.semantics,
    required this.value,
    required this.start,
    required this.end,
    required this.color,
    this.showLowerLimit = true,
  }) : assert(end > start);

  final Widget label;
  final String semantics;
  final int value, start, end;
  final Color color;
  final bool showLowerLimit;

  @override
  Widget build(BuildContext context) {
    final labelWidth = math.max(
      24.0,
      MediaQuery.textScalerOf(context).scale(20),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SizedBox(
              width: labelWidth,
              child: Center(child: label),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: LinearProgressIndicator(
                value: ((value - start) / (end - start)).clamp(0, 1),
                minHeight: 6,
                borderRadius: BorderRadius.circular(4),
                color: color,
                backgroundColor: Colors.white12,
                semanticsLabel: '$semantics $value, $start to $end',
              ),
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.only(left: labelWidth + 8, top: 3),
          child: Row(
            children: [
              if (showLowerLimit)
                Text('$start', style: const TextStyle(color: Colors.white54)),
              Expanded(
                child: Text(
                  '$value',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text('$end', style: const TextStyle(color: Colors.white54)),
            ],
          ),
        ),
      ],
    );
  }
}
