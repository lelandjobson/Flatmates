import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'friend_desires.dart';

class ThoughtCloudNode {
  ThoughtCloudNode(this.desire, this.home, this.phase)
    : position = home,
      velocity = Offset(math.cos(phase), math.sin(phase)) * 3;
  final CraftDesire desire;
  final Offset home;
  final double phase;
  Offset position, velocity;
  double get diameter => 88 + desire.strength.clamp(0.0, 1.0) * 94;
  double get radius => diameter / 2;
}

/// Small D3-style force cloud: moving position targets, repulsion, damped
/// velocity and circle separation. Fixed steps keep refresh rates equivalent.
/// This is presentation state only; it never changes friend or world data.
class ThoughtCloud extends ChangeNotifier {
  ThoughtCloud(List<CraftDesire> desires) {
    final largest = desires.fold<double>(
      0,
      (v, d) => math.max(v, 88 + d.strength.clamp(0.0, 1.0) * 94),
    );
    final spread = desires.length < 2
        ? 0.0
        : (largest + 24) / (2 * math.sin(math.pi / desires.length));
    nodes = List.unmodifiable([
      for (final (i, desire) in desires.indexed)
        ThoughtCloudNode(
          desire,
          center +
              Offset(
                    math.cos(i * 2 * math.pi / desires.length - math.pi / 2),
                    math.sin(i * 2 * math.pi / desires.length - math.pi / 2),
                  ) *
                  spread,
          i * 2.399963229728653,
        ),
    ]);
    framingBounds =
        nodes.fold<Rect?>(null, (bounds, node) {
          final box = Rect.fromCircle(
            center: node.home,
            radius: node.radius + 46,
          );
          return bounds == null ? box : bounds.expandToInclude(box);
        }) ??
        Rect.fromCenter(center: center, width: 200, height: 200);
  }

  static const center = Offset(600, 500);
  static const step = 1 / 60;
  late final List<ThoughtCloudNode> nodes;
  late final Rect framingBounds;
  double _time = 0, _pending = 0;

  bool matches(List<CraftDesire> desires) =>
      nodes.length == desires.length &&
      nodes.indexed.every(
        (entry) =>
            entry.$2.desire.kind == desires[entry.$1].kind &&
            entry.$2.desire.strength == desires[entry.$1].strength,
      );

  void advance(double elapsed) {
    if (nodes.isEmpty || !elapsed.isFinite || elapsed <= 0) return;
    // Never catch up a whole background pause or a stalled UI frame.
    _pending += elapsed.clamp(0.0, .1);
    var changed = false;
    for (var i = 0; i < 6 && _pending + 1e-10 >= step; i++) {
      _pending = math.max(0, _pending - step);
      _tick();
      changed = true;
    }
    if (changed) notifyListeners();
  }

  void _tick() {
    _time += step;
    for (final node in nodes) {
      final drift = Offset(
        math.sin(_time * .23 + node.phase) * 32,
        math.cos(_time * .19 + node.phase * 1.7) * 26,
      );
      node.velocity += (node.home + drift - node.position) * (.8 * step);
    }
    for (var i = 0; i < nodes.length; i++) {
      for (var j = i + 1; j < nodes.length; j++) {
        final a = nodes[i], b = nodes[j];
        final delta = b.position - a.position;
        final distance = delta.distance;
        final direction = distance < .0001
            ? Offset(math.cos(a.phase + 1), math.sin(a.phase + 1))
            : delta / distance;
        final repel =
            direction * (90000 / math.max(2500, delta.distanceSquared) * step);
        a.velocity -= repel;
        b.velocity += repel;
      }
    }
    for (final node in nodes) {
      node.velocity *= math.exp(-1.4 * step);
      final speed = node.velocity.distance;
      if (speed > 18) node.velocity *= 18 / speed;
      node.position += node.velocity * step;
    }
    // Resolve overlaps without a bounce or a fresh random direction per frame.
    for (var pass = 0; pass < 3; pass++) {
      for (var i = 0; i < nodes.length; i++) {
        for (var j = i + 1; j < nodes.length; j++) {
          final a = nodes[i], b = nodes[j];
          final delta = b.position - a.position;
          final distance = delta.distance;
          final overlap = a.radius + b.radius + 14 - distance;
          if (overlap <= 0) continue;
          final direction = distance < .0001
              ? Offset(math.cos(a.phase + 1), math.sin(a.phase + 1))
              : delta / distance;
          final weight =
              b.radius * b.radius / (a.radius * a.radius + b.radius * b.radius);
          a.position -= direction * (overlap * weight);
          b.position += direction * (overlap * (1 - weight));
        }
      }
    }
  }
}
