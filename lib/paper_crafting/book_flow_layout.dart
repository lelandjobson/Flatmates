import 'dart:math' as math;
import 'package:flutter/painting.dart';
import '../ui/book/page_turn.dart';

/// The paper fan's horizontal counterpart, using the book's full slab bounds.
class BookFlowLayout {
  BookFlowLayout(Size viewport, {double neighborAngle = 25, double range = 3})
    : neighborAngle = neighborAngle.clamp(2.0, 85.0),
      range = range.clamp(1.0, 5.0),
      size = Size(
        math.min(
          198,
          math.min(viewport.width * .34, viewport.height * .78 / 1.618),
        ),
        math.min(
          320,
          math.min(viewport.width * .34 * 1.618, viewport.height * .78),
        ),
      ) {
    final next = pose(1);
    final gap = math.max(
      16.0,
      math.min(
        size.width * .36,
        (viewport.width - size.width) / 2 - next.bounds.width - 4,
      ),
    );
    separation = pose(0).bounds.right - next.bounds.left + gap;
  }
  final Size size;
  final double neighborAngle, range;
  late final double separation;
  double get thickness => math.max(6, size.width * .09);
  double get perspective => 1 / (size.width * 5);
  static double smooth(double t) => t * t * (3 - 2 * t);

  BookFlowPose pose(double distance) {
    final away = distance.abs(),
        retract = smooth(distance.abs().clamp(0.0, 1.0));
    final faceAngle = away <= 1
        ? 90 + (neighborAngle - 90) * retract
        : 2 + (neighborAngle - 2) * (1 - (away - 1) / range).clamp(0.0, 1.0);
    final angle = distance.sign * (90 - faceAngle) * math.pi / 180;
    final depth = -size.width * (.62 * retract + .045 * math.max(0, away - 1));
    final transform = bookVolumeProjection(
      angle: angle,
      perspective: perspective,
      depth: depth,
    );
    List<Offset> corners(double z) => [
      for (final x in [-size.width / 2, size.width / 2])
        for (final y in [-size.height / 2, size.height / 2])
          MatrixUtils.transformPoint(
            transform.clone()..translateByDouble(0, 0, z, 1),
            Offset(x, y),
          ),
    ];
    Rect bounds(List<Offset> points) => Rect.fromLTRB(
      points.map((p) => p.dx).reduce(math.min),
      points.map((p) => p.dy).reduce(math.min),
      points.map((p) => p.dx).reduce(math.max),
      points.map((p) => p.dy).reduce(math.max),
    );
    final front = corners(thickness / 2);
    return BookFlowPose(
      distance,
      angle,
      depth,
      bounds([...front, ...corners(-thickness / 2)]),
      bounds(front),
    );
  }

  // Thick book edges consume much more of the exposed strip than paper edges.
  // Leave the inner cover's center visible beneath the next slab, while keeping
  // neighboring slab bounds overlapping even at almost edge-on fan settings.
  final _stackSteps = <int, double>{};
  double _stackStep(int inner) => _stackSteps.putIfAbsent(inner, () {
    final near = pose(inner.toDouble()), far = pose(inner + 1.0);
    final exposeCover =
        near.frontBounds.center.dx - far.bounds.left + thickness * .5;
    return math.min(exposeCover, (near.bounds.width + far.bounds.width) * .4);
  });

  double offset(double distance) {
    final away = distance.abs();
    if (away <= 1) return distance.sign * separation * smooth(away);
    final whole = away.floor();
    var position = separation;
    for (var inner = 1; inner < whole; inner++) {
      position += _stackStep(inner);
    }
    position += (away - whole) * _stackStep(whole);
    return distance.sign * position;
  }

  /// Paint toward the outside: incoming covers slide beneath their side stack.
  List<int> layers(double focus) =>
      [
        for (var index = focus.floor() - 4; index <= focus.ceil() + 4; index++)
          index,
      ]..sort((a, b) {
        final order = (a - focus).abs().compareTo((b - focus).abs());
        return order != 0 ? order : a.compareTo(b);
      });
}

class BookFlowPose {
  const BookFlowPose(
    this.distance,
    this.angle,
    this.depth,
    this.bounds,
    this.frontBounds,
  );
  final double distance, angle, depth;
  final Rect bounds, frontBounds;
}
