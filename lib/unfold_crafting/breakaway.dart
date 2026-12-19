import 'package:flutter/animation.dart';
import 'package:vector_math/vector_math_64.dart';

import 'model.dart';
import 'peel.dart';

/// A departing connected pattern, independent of the sheet camera/placement.
class BreakawayPiece {
  BreakawayPiece(
    this.model,
    this.pattern,
    Vector3 right,
    Vector3 up, {
    this.unfold = false,
    this.pushAway = false,
    this.initialVertices = const {},
    this.initialOpacities = const {},
    this.initialPose = const PeelFrame(),
  }) : right = right.clone(),
       up = up.clone() {
    final vertices = pattern.faces
        .expand((f) => model.byId[f.id]!.vertices)
        .toList();
    center = vertices.reduce((a, b) => a + b) / vertices.length.toDouble();
    final outward = center - model.centroid;
    direction =
        (outward.length < 1e-6
                ? model.byId[pattern.faces.first.id]!.normal
                : outward)
            .normalized();
  }
  final UnfoldModel model;
  final UnfoldPattern pattern;
  final Vector3 right, up;
  final bool unfold, pushAway;
  final Map<String, List<Vector3>> initialVertices;
  final Map<String, double> initialOpacities;
  final PeelFrame initialPose;
  late final Vector3 center, direction;

  double distance(double progress) {
    if (!pushAway) return 0;
    final p = progress.clamp(0.0, 1.0);
    final impulse = Curves.easeOutCubic.transform((p / .6).clamp(0.0, 1.0));
    return (model.max - model.min).length * (.11 * impulse + .025 * p);
  }

  double opacity(double progress) =>
      1 - Curves.easeInOut.transform(progress.clamp(0.0, 1.0));

  List<Vector3> vertices(FlatFace face, double progress) {
    final original = initialVertices[face.id] ?? model.byId[face.id]!.vertices;
    final amount = unfold
        ? Curves.easeInOutCubic.transform(
            ((progress - .22) / .65).clamp(0.0, 1.0),
          )
        : 0.0;
    final offset = direction * distance(progress);
    final flatCenter = pattern.bounds.center;
    return [
      for (var i = 0; i < original.length; i++)
        original[i] * (1 - amount) +
            (center +
                    right * (face.ring[i].dx - flatCenter.dx) -
                    up * (face.ring[i].dy - flatCenter.dy)) *
                amount +
            offset,
    ];
  }
}
