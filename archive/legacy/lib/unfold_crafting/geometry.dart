import 'dart:math' as math;
import 'dart:ui';

import '../protoplane/geometry.dart' show Region;

const unfoldEpsilon = 1e-6;

double dot2(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
double cross2(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

Rect boundsOf(Iterable<Offset> points) {
  final p = points.toList();
  if (p.isEmpty) return Rect.zero;
  return Rect.fromLTRB(
    p.map((v) => v.dx).reduce(math.min),
    p.map((v) => v.dy).reduce(math.min),
    p.map((v) => v.dx).reduce(math.max),
    p.map((v) => v.dy).reduce(math.max),
  );
}

bool ringsOverlap(List<Offset> a, List<Offset> b) =>
    boundsOf(a).overlaps(boundsOf(b)) && Region(a).overlaps(Region(b));

class CutSegment {
  const CutSegment(this.a, this.b);
  final Offset a, b;
  double get length => (b - a).distance;
}

/// Boost.Geometry cartesian_segments separates collinearity from crossings.
/// Project collinear segments onto their supporting line, then union intervals.
/// Crossing lines remain separate straight cuts; touching intervals coalesce.
List<CutSegment> mergeCuts(Iterable<CutSegment> input) {
  final groups = <_CutLine>[];
  for (final segment in input) {
    if (segment.length <= unfoldEpsilon) continue;
    var u = (segment.b - segment.a) / segment.length;
    if (u.dx < -unfoldEpsilon || (u.dx.abs() <= unfoldEpsilon && u.dy < 0)) {
      u = -u;
    }
    final d = cross2(u, segment.a);
    _CutLine? line;
    for (final candidate in groups) {
      if (cross2(candidate.u, u).abs() < unfoldEpsilon &&
          (candidate.d - d).abs() < unfoldEpsilon) {
        line = candidate;
        break;
      }
    }
    if (line == null) {
      line = _CutLine(u, d);
      groups.add(line);
    }
    final x = dot2(segment.a, line.u), y = dot2(segment.b, line.u);
    line.intervals.add((math.min(x, y), math.max(x, y)));
  }
  final result = <CutSegment>[];
  for (final line in groups) {
    line.intervals.sort((a, b) => a.$1.compareTo(b.$1));
    var start = line.intervals.first.$1;
    var end = line.intervals.first.$2;
    void emit() {
      final origin = Offset(-line.u.dy, line.u.dx) * line.d;
      result.add(CutSegment(origin + line.u * start, origin + line.u * end));
    }

    for (final interval in line.intervals.skip(1)) {
      if (interval.$1 <= end + unfoldEpsilon) {
        end = math.max(end, interval.$2);
      } else {
        emit();
        start = interval.$1;
        end = interval.$2;
      }
    }
    emit();
  }
  return result;
}

class _CutLine {
  _CutLine(this.u, this.d);
  final Offset u;
  final double d;
  final List<(double, double)> intervals = [];
}

/// Cut geometry, rather than face subdivision or fold markings, defines a stack.
bool sameCuts(Iterable<CutSegment> a, Iterable<CutSegment> b) {
  final left = mergeCuts(a), right = mergeCuts(b);
  if (left.length != right.length) return false;
  return left.every(
    (s) => right.any(
      (t) =>
          ((s.a - t.a).distance < unfoldEpsilon &&
              (s.b - t.b).distance < unfoldEpsilon) ||
          ((s.a - t.b).distance < unfoldEpsilon &&
              (s.b - t.a).distance < unfoldEpsilon),
    ),
  );
}

Offset closestOnCut(Offset p, CutSegment s) {
  final d = s.b - s.a;
  final t = (dot2(p - s.a, d) / dot2(d, d)).clamp(0.0, 1.0);
  return s.a + d * t;
}
