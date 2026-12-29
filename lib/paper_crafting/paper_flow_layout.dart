import 'dart:math' as math;
import 'package:flutter/painting.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;

/// Shared geometry for drawing, hit testing, spacing and paper-stack ordering.
/// Angles are measured from edge-on (0) to face-on (90).
class PaperFlowLayout {
  PaperFlowLayout(Size viewport, {double neighborAngle = 25, double range = 3})
    : side =
          math.max(24.0, math.min(viewport.width, viewport.height) * .66) *
          2 /
          3,
      neighborAngle = neighborAngle.clamp(2.0, 85.0),
      range = range.clamp(1.0, 5.0) {
    final next = _geometry(1);
    // Keep the nearest two sheets visible in short landscape viewports, while
    // reserving a larger pull-out gap wherever the viewport has room.
    gap = math.max(
      8.0,
      math.min(
        math.max(24.0, side * .18),
        (viewport.height - side) / 2 - next.bounds.height - 4,
      ),
    );
    // Account for the actual perspective-projected edge, including thickness.
    separation = side / 2 - next.bounds.top + gap;
  }

  final double side, neighborAngle, range;
  late final double separation, gap;
  double get thickness => math.max(3.0, side * .025);
  double get stride => math.max(8.0, math.min(16.0, side * .08));
  static double _smooth(double t) => t * t * (3 - 2 * t);

  PaperFlowPose _geometry(double distance) {
    final away = distance.abs();
    final retract = _smooth(away.clamp(0.0, 1.0));
    final angle = away <= 1
        ? 90 + (neighborAngle - 90) * retract
        : 2 + (neighborAngle - 2) * (1 - (away - 1) / range).clamp(0.0, 1.0);
    // Opposite rotations expose the edge facing the center on both stacks.
    final rotation = -distance.sign * (90 - angle) * math.pi / 180;
    final depth = -side * (.62 * retract + .045 * math.max(0.0, away - 1));
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, -1 / (side * 5))
      ..translateByDouble(0, 0, depth, 1)
      ..rotateX(rotation);
    return PaperFlowPose(distance, angle, depth, matrix, side, thickness);
  }

  PaperFlowPose pose(double distance) {
    final pose = _geometry(distance);
    final away = distance.abs();
    pose.offset =
        distance.sign *
        (away <= 1
            ? separation * _smooth(away)
            : separation + (away - 1) * stride);
    return pose;
  }

  /// The sheet nearest the center slides beneath the rest of its stack.
  /// Paint outward from the center so the farther sheets' edges stay visible,
  /// including while a sheet is being pulled out or inserted. Perspective depth
  /// controls recession, not stack ownership. The fully centered sheet is clear
  /// of both stacks, so it needs no special foreground promotion.
  List<({int index, PaperFlowPose pose})> layers(double focus) =>
      [
        for (var index = focus.floor() - 7; index <= focus.ceil() + 7; index++)
          (index: index, pose: pose(index - focus)),
      ]..sort((a, b) {
        final stackOrder = a.pose.distance.abs().compareTo(
          b.pose.distance.abs(),
        );
        return stackOrder != 0 ? stackOrder : a.index.compareTo(b.index);
      });
}

class PaperFlowPose {
  PaperFlowPose(
    this.distance,
    this.angle,
    this.depth,
    this.transform,
    double side,
    double thickness,
  ) {
    final half = side / 2;
    final corners = [
      Offset(-half, -half),
      Offset(half, -half),
      Offset(half, half),
      Offset(-half, half),
    ];
    front = [for (final p in corners) _project(p, 0)];
    back = [for (final p in corners) _project(p, -thickness)];
    final all = [...front, ...back];
    bounds = Rect.fromLTRB(
      all.map((p) => p.dx).reduce(math.min),
      all.map((p) => p.dy).reduce(math.min),
      all.map((p) => p.dx).reduce(math.max),
      all.map((p) => p.dy).reduce(math.max),
    );
  }
  final double distance, angle, depth;
  final Matrix4 transform;
  late final List<Offset> front, back;
  late final Rect bounds;
  double offset = 0;
  Rect get projectedBounds => bounds.shift(Offset(0, offset));
  Offset _project(Offset p, double z) {
    final w =
        transform.entry(3, 0) * p.dx +
        transform.entry(3, 1) * p.dy +
        transform.entry(3, 2) * z +
        transform.entry(3, 3);
    return Offset(
      (transform.entry(0, 0) * p.dx +
              transform.entry(0, 1) * p.dy +
              transform.entry(0, 2) * z +
              transform.entry(0, 3)) /
          w,
      (transform.entry(1, 0) * p.dx +
              transform.entry(1, 1) * p.dy +
              transform.entry(1, 2) * z +
              transform.entry(1, 3)) /
          w,
    );
  }
}
