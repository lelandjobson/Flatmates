import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Matches the workstation's power-of-two grid levels, including subdivisions.
/// The visible grid, gesture snapping and scale indicator share this spacing.
double pipelineGridSpacing(double pixelsPerUnit) => math
    .pow(
      2,
      (math.log(32 / math.max(.001, pixelsPerUnit)) / math.ln2).round().clamp(
        -4,
        12,
      ),
    )
    .toDouble();

String pipelineGridLabel(double units) => units >= 1
    ? units.toStringAsFixed(0)
    : units.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '');

class PipelineScaleIndicator extends StatelessWidget {
  const PipelineScaleIndicator({super.key, required this.pixelsPerUnit});
  final double pixelsPerUnit;
  @override
  Widget build(BuildContext context) {
    final units = pipelineGridSpacing(pixelsPerUnit);
    final label = '${pipelineGridLabel(units)}u';
    return Tooltip(
      message: 'One grid cell = $label',
      child: Semantics(
        label: 'One grid cell equals ${pipelineGridLabel(units)} units',
        excludeSemantics: true,
        child: SizedBox(
          width: 96,
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 13, color: Colors.white70),
              ),
              const SizedBox(height: 3),
              SizedBox(
                width: units * pixelsPerUnit,
                height: 7,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Colors.white70),
                      left: BorderSide(color: Colors.white70),
                      right: BorderSide(color: Colors.white70),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
