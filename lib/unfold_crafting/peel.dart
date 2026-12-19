import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart';

import 'model.dart';
import 'session.dart';

/// Rigid face motion: paper never stretches as it peels around a hinge.
class PeelTransform {
  PeelTransform(this.rotation, this.translation);
  PeelTransform.identity()
    : rotation = Quaternion.identity(),
      translation = Vector3.zero();
  final Quaternion rotation;
  final Vector3 translation;
  Vector3 apply(Vector3 point) =>
      rotation.asRotationMatrix().transformed(point) + translation;
  PeelTransform then(PeelTransform local) =>
      PeelTransform(rotation * local.rotation, apply(local.translation));
  PeelTransform get inverse {
    final q = rotation.conjugated();
    return PeelTransform(q, q.asRotationMatrix().transformed(-translation));
  }

  static PeelTransform mix(PeelTransform a, PeelTransform b, double t) {
    final x = a.rotation, y = b.rotation;
    final sign = x.x * y.x + x.y * y.y + x.z * y.z + x.w * y.w < 0 ? -1.0 : 1.0;
    final q = Quaternion(
      x.x * (1 - t) + y.x * t * sign,
      x.y * (1 - t) + y.y * t * sign,
      x.z * (1 - t) + y.z * t * sign,
      x.w * (1 - t) + y.w * t * sign,
    )..normalize();
    return PeelTransform(q, a.translation * (1 - t) + b.translation * t);
  }
}

class PeelFrame {
  const PeelFrame({this.transforms = const {}, this.angles = const {}});
  final Map<String, PeelTransform> transforms;
  // Canonical child -> signed opening angle, independent of the active root.
  final Map<String, double> angles;
  PeelTransform transform(String id) =>
      transforms[id] ?? PeelTransform.identity();
  Map<String, List<Vector3>> vertices(UnfoldModel model) => {
    for (final entry in transforms.entries)
      entry.key: model.byId[entry.key]!.vertices
          .map(entry.value.apply)
          .toList(),
  };
}

class _PeelHinge {
  _PeelHinge(this.parent, this.child, this.origin, this.axis, this.target);
  final String parent, child;
  final Vector3 origin, axis;
  final double target;
  PeelTransform rotation(double angle) {
    final q = Quaternion.axisAngle(axis, angle);
    return PeelTransform(q, origin - q.asRotationMatrix().transformed(origin));
  }
}

/// Re-root the player's attachment tree at the current face (or the single pin).
/// Interpolate hinge angles, not vertex positions, keeping established seams
/// joined throughout the motion. Leave 12% of each fold for a soft curled peel.
class PeelMotion {
  PeelMotion(UnfoldSession session, this.from)
    : root = session.pinnedFace ?? session.currentFace {
    for (final entry in session.selectionParents.entries) {
      if (!session.selectedFaces.contains(entry.key) ||
          !session.selectedFaces.contains(entry.value)) {
        continue;
      }
      final parent = session.model.byId[entry.value]!,
          child = session.model.byId[entry.key]!;
      final edge = session.graph.neighbors[parent.id]?[child.id];
      if (edge == null) continue;
      final origin = parent.vertices[edge.$1];
      final axis =
          (parent.vertices[(edge.$1 + 1) % parent.vertices.length] - origin)
              .normalized();
      final angle = math.atan2(
        axis.dot(child.normal.cross(parent.normal)),
        child.normal.dot(parent.normal),
      );
      final hinge = _PeelHinge(parent.id, child.id, origin, axis, angle * .88);
      hinges[child.id] = hinge;
      (neighbors[parent.id] ??= []).add(child.id);
      (neighbors[child.id] ??= []).add(parent.id);
    }
    if (root == null) return;
    final queue = [root!];
    final seen = {root!};
    for (var i = 0; i < queue.length; i++) {
      final parent = queue[i];
      for (final child in neighbors[parent] ?? <String>[]) {
        if (!seen.add(child)) continue;
        queue.add(child);
        order.add((parent, child));
        final hinge = hinges[child]?.parent == parent
            ? hinges[child]!
            : hinges[parent]!;
        final angle = from.angles[hinge.child] ?? 0;
        final base = hinge.rotation(parent == hinge.parent ? angle : -angle);
        // A new face starts on the object, including when a pin holds a peeled
        // branch away from it. Ease that attachment into the moving strip.
        corrections[child] = from
            .transform(parent)
            .then(base)
            .inverse
            .then(from.transform(child));
      }
    }
  }
  final PeelFrame from;
  final String? root;
  final hinges = <String, _PeelHinge>{};
  final neighbors = <String, List<String>>{};
  final order = <(String, String)>[];
  final corrections = <String, PeelTransform>{};

  PeelFrame frame(double progress) {
    if (root == null) return const PeelFrame();
    final t = progress.clamp(0.0, 1.0);
    final angles = {
      for (final hinge in hinges.values)
        hinge.child:
            (from.angles[hinge.child] ?? 0) * (1 - t) + hinge.target * t,
    };
    final poses = <String, PeelTransform>{
      root!: PeelTransform.mix(
        from.transform(root!),
        PeelTransform.identity(),
        t,
      ),
    };
    for (final (parent, child) in order) {
      final hinge = hinges[child]?.parent == parent
          ? hinges[child]!
          : hinges[parent]!;
      final angle = angles[hinge.child]! * (parent == hinge.parent ? 1 : -1);
      poses[child] = poses[parent]!
          .then(hinge.rotation(angle))
          .then(
            PeelTransform.mix(corrections[child]!, PeelTransform.identity(), t),
          );
    }
    return PeelFrame(transforms: poses, angles: angles);
  }
}
