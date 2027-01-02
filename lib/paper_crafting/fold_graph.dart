import 'package:vector_math/vector_math_64.dart';
import 'catalog.dart';

class FoldHinge {
  const FoldHinge(this.face, this.parent, this.origin, this.xAxis, this.sign);
  final int face, parent;
  final Vector3 origin;
  final bool xAxis;
  final double sign;
}

/// Authored box nets are trees. Sequential postorder deliberately leaves room
/// for a future collision-aware scheduler without changing gesture semantics.
class FoldGraph {
  FoldGraph(this.definition) {
    final net = definition.net!;
    for (final h in net.hinges) {
      hinges.add(
        FoldHinge(
          net.faces.indexWhere((f) => f.id == h.child),
          net.faces.indexWhere((f) => f.id == h.parent),
          Vector3(h.a.dx, h.a.dy, 0),
          (h.b.dx - h.a.dx).abs() > (h.b.dy - h.a.dy).abs(),
          h.angle.sign,
        ),
      );
    }
  }
  final CraftDefinition definition;
  final List<FoldHinge> hinges = [];
  List<FoldHinge> get order => [
    for (final h in definition.net!.order)
      hinges.firstWhere((v) => definition.net!.faces[v.face].id == h.child),
  ];

  static double pinchProgress(double initialDistance, double distance) =>
      initialDistance <= 0
      ? 0
      : (1.5 * (1 - distance / initialDistance)).clamp(0, 1);
  Map<int, Matrix4> pose(double progress) {
    final net = definition.net!, poses = definition.net!.pose(progress);
    return {for (final (i, f) in net.faces.indexed) i: poses[f.id]!};
  }
}
