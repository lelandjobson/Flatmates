import 'dart:ui';

import 'geometry.dart';
import 'model.dart';

(int, int)? sharedEdge(SourceFace a, SourceFace b) {
  if (a.part != b.part) return null;
  for (var i = 0; i < a.vertices.length; i++) {
    final p = a.vertices[i], q = a.vertices[(i + 1) % a.vertices.length];
    for (var j = 0; j < b.vertices.length; j++) {
      final r = b.vertices[j], s = b.vertices[(j + 1) % b.vertices.length];
      if (((p - r).length < unfoldEpsilon && (q - s).length < unfoldEpsilon) ||
          ((p - s).length < unfoldEpsilon && (q - r).length < unfoldEpsilon)) {
        return (i, j);
      }
    }
  }
  return null;
}

List<List<SourceFace>> faceComponents(List<SourceFace> faces) {
  final remaining = faces.toList(), groups = <List<SourceFace>>[];
  while (remaining.isNotEmpty) {
    final group = [remaining.removeAt(0)];
    for (var i = 0; i < group.length; i++) {
      final neighbors = remaining
          .where((f) => sharedEdge(group[i], f) != null)
          .toList();
      group.addAll(neighbors);
      remaining.removeWhere(neighbors.contains);
    }
    groups.add(group);
  }
  return groups;
}

/// Preserve a whole connected selection when a valid net is found. Otherwise
/// grow connected, non-overlapping subnets until every selected face is covered.
/// Bounded search is deliberate: this does not claim a globally minimal cut tree.
List<UnfoldPattern> unfoldSelection(List<SourceFace> faces, {int variant = 0}) {
  final result = <UnfoldPattern>[];
  for (final component in faceComponents(faces)) {
    final whole = unfoldFaces(component, variant: variant);
    if (whole != null) {
      result.add(whole);
      continue;
    }
    final remaining = component.toList();
    while (remaining.isNotEmpty) {
      final group = [remaining.removeAt(variant % remaining.length)];
      var net = unfoldFaces(group)!;
      var grew = true;
      while (grew) {
        grew = false;
        for (final face in remaining.toList()) {
          if (!group.any((f) => sharedEdge(f, face) != null)) continue;
          final candidate = unfoldFaces([...group, face], variant: variant);
          if (candidate == null) continue;
          group.add(face);
          remaining.remove(face);
          net = candidate;
          grew = true;
        }
      }
      result.add(net);
    }
  }
  return result;
}

/// Bounded search over hinge trees. Never silently unloads overlapping nets.
/// Each current furniture component has at most six rectangular faces.
UnfoldPattern? unfoldFaces(List<SourceFace> faces, {int variant = 0}) {
  if (faces.isEmpty) return null;
  var attempts = 0;
  final roots = [
    ...faces.skip(variant % faces.length),
    ...faces.take(variant % faces.length),
  ];
  for (final root in roots) {
    final origin = root.vertices.first;
    final u = (root.vertices[1] - origin).normalized();
    final v = root.normal.cross(u);
    final placed = <String, FlatFace>{
      root.id: FlatFace(root.id, [
        for (final p in root.vertices)
          Offset((p - origin).dot(u), (p - origin).dot(v)),
      ]),
    };
    final hinges = <NetHinge>[];
    bool search() {
      if (++attempts > 6000) return false;
      if (placed.length == faces.length) return true;
      for (final parent
          in faces.where((f) => placed.containsKey(f.id)).toList()) {
        for (final child in faces.where((f) => !placed.containsKey(f.id))) {
          final edge = sharedEdge(parent, child);
          if (edge == null) continue;
          final flat = _flattenAcross(
            parent,
            placed[parent.id]!,
            child,
            edge.$1,
          );
          if (placed.values.any((f) => ringsOverlap(flat.ring, f.ring))) {
            continue;
          }
          placed[child.id] = flat;
          hinges.add(NetHinge(parent.id, child.id, edge.$1, edge.$2));
          if (search()) return true;
          hinges.removeLast();
          placed.remove(child.id);
        }
      }
      return false;
    }

    if (search()) {
      final pattern = UnfoldPattern(placed.values.toList(), hinges);
      final center = pattern.bounds.center;
      return pattern.transformed((p) => p - center);
    }
  }
  return null;
}

FlatFace _flattenAcross(
  SourceFace parent,
  FlatFace flat,
  SourceFace child,
  int edge,
) {
  final a = parent.vertices[edge],
      b = parent.vertices[(edge + 1) % parent.vertices.length];
  final start = flat.ring[edge], end = flat.ring[(edge + 1) % flat.ring.length];
  final u = (b - a).normalized(), axis = (end - start) / (end - start).distance;
  var outward = Offset(-axis.dy, axis.dx);
  final middle =
      flat.ring.reduce((a, b) => a + b) / flat.ring.length.toDouble();
  if (dot2(middle - start, outward) > 0) outward = -outward;
  // A convex face lies on one side of its hinge. Distances to the hinge
  // preserve all lengths while placing it on the opposite side of its parent.
  return FlatFace(child.id, [
    for (final p in child.vertices)
      start +
          axis * (p - a).dot(u) +
          outward * ((p - a) - u * (p - a).dot(u)).length,
  ]);
}
