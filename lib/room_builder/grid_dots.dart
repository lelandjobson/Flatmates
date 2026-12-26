import 'package:flutter/foundation.dart';
import 'dart:ui';
import 'dot_stroke.dart';
import 'model.dart';

/// A batch of dots sharing one fade. Membership stays fixed between grid changes
/// so the GPU can animate coverage without uploading geometry every frame.
class GridDotLayer {
  GridDotLayer(
    this.id,
    this.points,
    this.from,
    this.target, [
    this.elapsed = Duration.zero,
  ]);
  final int id;
  final List<Offset> points;
  final double from, target;
  Duration elapsed;
  double get opacity =>
      from +
      (target - from) *
          (elapsed.inMicroseconds / RoomGridDots.duration.inMicroseconds).clamp(
            0.0,
            1.0,
          );
  bool get animating => from != target && elapsed < RoomGridDots.duration;
}

/// Visual refinement only: snapping continues to use the current faceSpacing.
/// Common/coarse dots never blink when the finer subdivision is exchanged.
class RoomGridDots extends ChangeNotifier {
  static const duration = Duration(milliseconds: 200);
  final List<GridDotLayer> _layers = [];
  Iterable<GridDotLayer> get layers => _layers;
  bool get animating => _layers.any((l) => l.animating);
  (String, String)? _surface;
  Object? _shape;
  double? _spacing;
  int _nextId = 0;

  (int, int) _key(Offset p) =>
      ((p.dx / geometryEpsilon).round(), (p.dy / geometryEpsilon).round());

  void update(
    RoomSurface? surface,
    double spacing, {
    bool reducedMotion = false,
  }) {
    if (surface == null) {
      if (_surface == null) return;
      _surface = null;
      _shape = null;
      _spacing = null;
      _layers.clear();
      notifyListeners();
      return;
    }
    final id = (surface.owner, surface.key);
    final shape = Object.hash(
      Object.hashAll(surface.frame.region.rings.expand((r) => r)),
      Object.hashAll(
        surface.regions.map((r) => Object.hashAll(r.rings.map(Object.hashAll))),
      ),
    );
    final reset = id != _surface || shape != _shape;
    if (!reset && spacing == _spacing && !(reducedMotion && animating)) return;
    final next = {for (final p in faceDots(surface, spacing)) _key(p): p};
    if (reset || reducedMotion) {
      _layers
        ..clear()
        ..add(GridDotLayer(_nextId++, next.values.toList(), 1, 1));
    } else {
      final result = <GridDotLayer>[];
      for (final layer in _layers) {
        final kept = <Offset>[], removed = <Offset>[];
        for (final p in layer.points) {
          if (next.remove(_key(p)) != null) {
            kept.add(p);
          } else {
            removed.add(p);
          }
        }
        void add(List<Offset> points, double target) {
          if (points.isEmpty || (layer.opacity == 0 && target == 0)) return;
          result.add(
            GridDotLayer(
              _nextId++,
              points,
              target == layer.target ? layer.from : layer.opacity,
              target,
              target == layer.target ? layer.elapsed : Duration.zero,
            ),
          );
        }

        add(kept, 1);
        add(removed, 0);
      }
      if (next.isNotEmpty) {
        result.add(GridDotLayer(_nextId++, next.values.toList(), 0, 1));
      }
      _layers
        ..clear()
        ..addAll(result);
    }
    _surface = id;
    _shape = shape;
    _spacing = spacing;
    notifyListeners();
  }

  void advance(Duration delta) {
    if (!animating || delta <= Duration.zero) return;
    for (final layer in _layers.where((l) => l.animating)) {
      layer.elapsed += delta;
    }
    _layers.removeWhere((l) => !l.animating && l.target == 0);
    notifyListeners();
  }
}
