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

/// Immutable shared-edge graph; touching furniture parts remain separate islands.
class FaceGraph {
  FaceGraph(List<SourceFace> faces) {
    for (final face in faces) {
      neighbors[face.id] = {};
    }
    for (var i = 0; i < faces.length; i++) {
      for (final b in faces.skip(i + 1)) {
        final a = faces[i], edge = sharedEdge(faces[i], b);
        if (edge == null) continue;
        neighbors[a.id]![b.id] = edge;
        neighbors[b.id]![a.id] = (edge.$2, edge.$1);
      }
    }
  }
  final neighbors = <String, Map<String, (int, int)>>{};
  Map<String, int> distances(String root, {Set<String> excluded = const {}}) {
    final result = <String, int>{root: 0}, queue = [root];
    for (var i = 0; i < queue.length; i++) {
      for (final next in neighbors[queue[i]]!.keys) {
        if (excluded.contains(next) || result.containsKey(next)) continue;
        result[next] = result[queue[i]]! + 1;
        queue.add(next);
      }
    }
    return result;
  }
}

/// Honor the player's attachment tree. A conflicting hinge becomes a cut,
/// rather than silently replacing their chosen fold with a different tree.
List<UnfoldPattern> unfoldWalk(
  List<SourceFace> faces,
  Map<String, String> parents,
) {
  final groups = <List<FlatFace>>[], hinges = <List<NetHinge>>[];
  final groupOf = <String, int>{}, sources = {for (final f in faces) f.id: f};
  for (final face in faces) {
    final parent = sources[parents[face.id]];
    final group = parent == null ? null : groupOf[parent.id];
    final edge = parent == null ? null : sharedEdge(parent, face);
    if (group != null && edge != null) {
      final flat = _flattenAcross(
        parent!,
        groups[group].firstWhere((f) => f.id == parent.id),
        face,
        edge.$1,
      );
      if (!groups[group].any((f) => ringsOverlap(f.ring, flat.ring))) {
        groups[group].add(flat);
        hinges[group].add(NetHinge(parent.id, face.id, edge.$1, edge.$2));
        groupOf[face.id] = group;
        continue;
      }
    }
    groupOf[face.id] = groups.length;
    groups.add(unfoldFaces([face])!.faces.toList());
    hinges.add([]);
  }
  return List.generate(groups.length, (i) {
    final pattern = UnfoldPattern(groups[i], hinges[i]);
    final center = pattern.bounds.center;
    return pattern.transformed((p) => p - center);
  });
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
