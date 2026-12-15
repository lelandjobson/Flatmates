import 'dart:math' as math;
import 'dart:ui';

import 'geometry.dart';
import 'model.dart';

/// A single supporting edge leaves its tangent free. Corners lock both axes.
class PaperSnap {
  const PaperSnap(this.position, this.tangent, this.edges, this.length);
  final Offset position;
  final Offset? tangent;
  final int edges;
  final double length;
  Offset follow(Offset desired) => tangent == null
      ? position
      : position + tangent! * dot2(desired - position, tangent!);
}

class _Constraint {
  const _Constraint(this.normal, this.distance);
  final Offset normal;
  final double distance;
}

/// Translation candidates solve one or two edge constraints together, then
/// rank the complete contact arrangement instead of the nearest single vertex.
/// The two-line solve follows Boost.Geometry's Cartesian Cramer's rule.
PaperSnap? snapPaper(
  PaperPiece moving,
  List<PaperPiece> pieces,
  Offset desired,
  double reach, {
  PaperSnap? lock,
}) {
  if (reach <= 0) return null;
  final moved = moving.copyWith(position: desired);
  final targets = pieces
      .where(
        (p) =>
            p.id != moving.id &&
            p.count == moving.count &&
            p.bounds.overlaps(moved.bounds.inflate(reach * 2)),
      )
      .toList();
  if (targets.isEmpty) return null;
  final edges = mergeCuts(moved.cuts);
  final targetEdges = mergeCuts(targets.expand((p) => p.cuts));
  final constraints = <_Constraint>[];
  final candidates = <(Offset, Offset?)>[];
  final seen = <String>{};
  void add(Offset shift, Offset? tangent) {
    if (shift.distance > reach + unfoldEpsilon) return;
    final key =
        '${(shift.dx / unfoldEpsilon).round()}/${(shift.dy / unfoldEpsilon).round()}';
    if (seen.add(key)) candidates.add((shift, tangent));
  }

  for (final a in edges) {
    final u = (a.b - a.a) / a.length;
    for (final b in targetEdges) {
      for (final p in [a.a, a.b]) {
        for (final q in [b.a, b.b]) {
          add(q - p, null);
        }
        add(closestOnCut(p, b) - p, (b.b - b.a) / b.length);
      }
      for (final q in [b.a, b.b]) {
        add(q - closestOnCut(q, a), u);
      }
      if (cross2(u, (b.b - b.a) / b.length).abs() > unfoldEpsilon) continue;
      final normal = Offset(-u.dy, u.dx);
      final distance = dot2(b.a - a.a, normal);
      if (distance.abs() > reach) continue;
      final x = dot2(b.a - a.a, u), y = dot2(b.b - a.a, u);
      if (math.max(x, y) < -reach || math.min(x, y) > a.length + reach) {
        continue;
      }
      add(normal * distance, u);
      if (!constraints.any(
        (c) =>
            (c.normal - normal).distance < unfoldEpsilon &&
            (c.distance - distance).abs() < unfoldEpsilon,
      )) {
        constraints.add(_Constraint(normal, distance));
      }
    }
  }
  constraints.sort((a, b) => a.distance.abs().compareTo(b.distance.abs()));
  // Bound pair search in heavily subdivided furniture; scoring still considers
  // all edges, and ordinary vertex/edge candidates above remain uncapped.
  final count = math.min(32, constraints.length);
  for (var i = 0; i < count; i++) {
    for (var j = i + 1; j < count; j++) {
      final a = constraints[i], b = constraints[j];
      final determinant = cross2(a.normal, b.normal);
      if (determinant.abs() < unfoldEpsilon) continue;
      add(
        Offset(
          (a.distance * b.normal.dy - a.normal.dy * b.distance) / determinant,
          (a.normal.dx * b.distance - a.distance * b.normal.dx) / determinant,
        ),
        null,
      );
    }
  }

  PaperSnap score(Offset shift, Offset? tangent) {
    var contacts = 0;
    var length = 0.0;
    for (final a in edges) {
      final u = (a.b - a.a) / a.length;
      var shared = 0.0;
      for (final b in targetEdges) {
        if (cross2(u, b.a - a.a - shift).abs() > unfoldEpsilon ||
            cross2(u, b.b - a.a - shift).abs() > unfoldEpsilon) {
          continue;
        }
        final x = dot2(b.a - a.a - shift, u), y = dot2(b.b - a.a - shift, u);
        shared += math.max(
          0,
          math.min(a.length, math.max(x, y)) - math.max(0, math.min(x, y)),
        );
      }
      if (shared > unfoldEpsilon) contacts++;
      length += shared;
    }
    return PaperSnap(desired + shift, tangent, contacts, length);
  }

  bool invalid(PaperSnap snap) {
    final piece = moving.copyWith(position: snap.position);
    if (overlappingStockIds([
      for (final p in pieces)
        if (p.id != moving.id) p,
      piece,
    ]).contains(moving.id)) {
      return true;
    }
    return targets.any(
      (other) =>
          piece.bounds.overlaps(other.bounds) &&
          piece.rings.any((a) => other.rings.any((b) => ringsOverlap(a, b))),
    );
  }

  bool touches(PaperSnap snap) {
    if (snap.edges > 0) return true;
    final shift = snap.position - desired;
    for (final a in edges) {
      final shifted = CutSegment(a.a + shift, a.b + shift);
      for (final b in targetEdges) {
        if ([
              shifted.a,
              shifted.b,
            ].any((p) => (p - closestOnCut(p, b)).distance <= unfoldEpsilon) ||
            [b.a, b.b].any(
              (p) => (p - closestOnCut(p, shifted)).distance <= unfoldEpsilon,
            )) {
          return true;
        }
      }
    }
    return false;
  }

  final ranked =
      [for (final c in candidates) score(c.$1, c.$2)].where(touches).toList()
        ..sort((a, b) {
          final edges = b.edges.compareTo(a.edges);
          if (edges != 0) return edges;
          final length = b.length.compareTo(a.length);
          if ((a.length - b.length).abs() > unfoldEpsilon) return length;
          return (a.position - desired).distance.compareTo(
            (b.position - desired).distance,
          );
        });
  PaperSnap? best;
  for (final candidate in ranked) {
    if (!invalid(candidate)) {
      best = candidate;
      break;
    }
  }
  best ??= ranked.firstOrNull;
  if (lock != null) {
    final held = lock.follow(desired);
    if ((held - desired).distance <= reach * 1.8) {
      final retained = score(held - desired, lock.tangent);
      // Allow acquiring a second edge while sliding on the first. Otherwise
      // retain the lock until the wider release radius is crossed.
      if (retained.edges >= lock.edges &&
          touches(retained) &&
          !invalid(retained) &&
          (best == null || retained.edges >= best.edges)) {
        return retained;
      }
    }
  }
  return best;
}
