import 'dart:math' as math;
import 'dart:ui';
import 'package:vector_math/vector_math_64.dart';
import '../geometry/geometry.dart';
import 'line_pattern.dart';
export 'line_pattern.dart';

enum MeshEdgeCategory {
  walls('Walls'),
  floors('Floors'),
  furniture('Furniture'),
  friends('Friends'),
  floorSeams('Floor seams');

  const MeshEdgeCategory(this.label);
  final String label;
}

/// Session-only appearance; widths are logical pixels in the room's ortho view.
class MeshEdgeSettings {
  const MeshEdgeSettings({
    this.enabled = true,
    this.width = 1,
    this.color = const Color(0xff444444),
    this.pattern = LinePattern.solid,
    this.categories = const {},
  });
  final bool enabled;
  final double width;
  final Color color;
  final LinePattern pattern;
  final Map<MeshEdgeCategory, MeshEdgeSettings> categories;

  MeshEdgeSettings category(MeshEdgeCategory category) =>
      categories[category] ??
      MeshEdgeSettings(
        width: width,
        color: color,
        pattern: category == MeshEdgeCategory.floorSeams
            ? LinePattern.dotted
            : pattern,
      );

  MeshEdgeSettings withCategory(
    MeshEdgeCategory category,
    MeshEdgeSettings style,
  ) => copyWith(categories: Map.unmodifiable({...categories, category: style}));

  MeshEdgeSettings copyWith({
    bool? enabled,
    double? width,
    Color? color,
    LinePattern? pattern,
    Map<MeshEdgeCategory, MeshEdgeSettings>? categories,
  }) => MeshEdgeSettings(
    enabled: enabled ?? this.enabled,
    width: width != null && width.isFinite ? width.clamp(.25, 4) : this.width,
    color: (color ?? this.color).withValues(alpha: 1),
    pattern: pattern ?? this.pattern,
    categories: categories ?? this.categories,
  );
}

class MeshEdge {
  MeshEdge(this.a, this.b, this.faces, {this.category});
  final Vector3 a, b;
  final List<int> faces;
  final MeshEdgeCategory? category;
}

class MeshEdges {
  MeshEdges(this.segments, this.byFace);
  final List<MeshEdge> segments;
  final Map<int, List<MeshEdge>> byFace;
}

final _cache = Expando<MeshEdges>();

/// Local-space boundary/crease topology, shared by Canvas and GPU. Weak keys
/// release retired geometry. No camera, material or appearance in this cache.
MeshEdges meshEdges(Geometry geometry) =>
    _cache[geometry] ??= _extract(geometry);

const _epsilon = 1e-7;
int _q(double value) => (value / _epsilon).round();

class _Span {
  _Span(this.start, this.end, this.face);
  final double start, end;
  final int face;
}

class _Line {
  _Line(this.origin, this.direction);
  final Vector3 origin, direction;
  final spans = <_Span>[];
}

MeshEdges _extract(Geometry geometry) {
  final normals = <int, Vector3>{};
  final lines = <(int, int, int, int, int, int), _Line>{};
  for (final (index, face) in geometry.faces.indexed) {
    if (face.length < 3) continue;
    final points = [for (final i in face) geometry.vertices[i]];
    final normal = Vector3.zero();
    for (var i = 1; i < points.length - 1; i++) {
      normal.add((points[i] - points[0]).cross(points[i + 1] - points[0]));
    }
    if (normal.length2 < 1e-16) continue;
    normals[index] = normal..normalize();
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      var direction = b - a;
      if (direction.length < _epsilon) continue;
      direction.normalize();
      // Canonical orientation, independent of duplicated vertices/winding.
      final first = direction.storage.firstWhere((v) => v.abs() > _epsilon);
      if (first < 0) direction = -direction;
      // Boost's projected-point strategy: project onto the supporting line.
      // Group collinear edges, then sweep their endpoint parameters. This also
      // resolves long edges meeting several shorter edges in cut-wall slabs.
      final origin = a - direction * a.dot(direction);
      final key = (
        _q(direction.x),
        _q(direction.y),
        _q(direction.z),
        _q(origin.x),
        _q(origin.y),
        _q(origin.z),
      );
      final line = lines.putIfAbsent(key, () => _Line(origin, direction));
      final ta = a.dot(line.direction), tb = b.dot(line.direction);
      line.spans.add(_Span(math.min(ta, tb), math.max(ta, tb), index));
    }
  }
  final result = <MeshEdge>[];
  final byFace = <int, List<MeshEdge>>{};
  final creaseCos = math.cos(30 * math.pi / 180);
  for (final line in lines.values) {
    final events = <int, List<(int, int)>>{};
    final positions = <int, double>{};
    for (final span in line.spans) {
      final start = _q(span.start), end = _q(span.end);
      if (start == end) continue;
      events.putIfAbsent(start, () => []).add((span.face, 1));
      events.putIfAbsent(end, () => []).add((span.face, -1));
      positions[start] = span.start;
      positions[end] = span.end;
    }
    final stops = events.keys.toList()..sort();
    final active = <int, int>{};
    for (var i = 0; i < stops.length - 1; i++) {
      final stop = stops[i];
      for (final (face, delta) in events[stop]!) {
        final count = (active[face] ?? 0) + delta;
        if (count == 0) {
          active.remove(face);
        } else {
          active[face] = count;
        }
      }
      final faces = active.keys.toList();
      var keep = faces.length == 1;
      for (var a = 0; !keep && a < faces.length; a++) {
        for (var b = a + 1; b < faces.length; b++) {
          if (normals[faces[a]]!.dot(normals[faces[b]]!).abs() < creaseCos) {
            keep = true;
            break;
          }
        }
      }
      if (!keep) continue;
      final edge = MeshEdge(
        line.origin + line.direction * positions[stop]!,
        line.origin + line.direction * positions[stops[i + 1]]!,
        faces,
      );
      result.add(edge);
      for (final face in faces) {
        byFace.putIfAbsent(face, () => []).add(edge);
      }
    }
  }
  return MeshEdges(result, byFace);
}
