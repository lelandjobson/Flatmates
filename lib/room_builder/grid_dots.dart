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
    this.target, {
    required this.surface,
    this.elapsed = Duration.zero,
  });
  final RoomSurface surface;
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

/// Corner markers share the highest remaining dot opacity on their own face.
Iterable<({RoomSurface surface, double opacity})> gridDotFaces(
  Iterable<GridDotLayer> layers,
) {
  final faces = <(String, String), ({RoomSurface surface, double opacity})>{};
  for (final layer in layers) {
    final key = (layer.surface.owner, layer.surface.key);
    final previous = faces[key];
    if (previous == null || layer.opacity > previous.opacity) {
      faces[key] = (surface: layer.surface, opacity: layer.opacity);
    }
  }
  return faces.values;
}

/// Visual fades only: snapping continues to use the current faceSpacing.
/// Common dots stay steady during refinement; departing faces retain their frames.
class RoomGridDots extends ChangeNotifier {
  static const previewDistance = 6.0;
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
    GridDotLayer fadeOut(GridDotLayer layer) => layer.target == 0
        ? layer
        : GridDotLayer(
            layer.id,
            layer.points,
            layer.opacity,
            0,
            surface: layer.surface,
          );
    if (surface == null) {
      if (_surface == null && !(reducedMotion && _layers.isNotEmpty)) return;
      _surface = null;
      _shape = null;
      _spacing = null;
      final outgoing = reducedMotion
          ? <GridDotLayer>[]
          : _layers.where((l) => l.opacity > 0).map(fadeOut).toList();
      _layers
        ..clear()
        ..addAll(outgoing);
      notifyListeners();
      return;
    }
    final id = (surface.owner, surface.key);
    Object shapeOf(RoomSurface s) => Object.hash(
      Object.hashAll(s.frame.region.rings.expand((r) => r)),
      Object.hashAll(
        s.regions.map((r) => Object.hashAll(r.rings.map(Object.hashAll))),
      ),
      (s.frame.origin.x, s.frame.origin.y, s.frame.origin.z),
      (s.frame.u.x, s.frame.u.y, s.frame.u.z),
      (s.frame.v.x, s.frame.v.y, s.frame.v.z),
    );
    final shape = shapeOf(surface);
    final reset = id != _surface || shape != _shape;
    if (!reset && spacing == _spacing && !(reducedMotion && animating)) return;
    final next = {for (final p in faceDots(surface, spacing)) _key(p): p};
    if (reducedMotion) {
      _layers
        ..clear()
        ..add(
          GridDotLayer(_nextId++, next.values.toList(), 1, 1, surface: surface),
        );
    } else {
      final result = <GridDotLayer>[];
      for (final layer in _layers) {
        if ((layer.surface.owner, layer.surface.key) != id) {
          if (layer.opacity > 0) result.add(fadeOut(layer));
          continue;
        }
        final shapeChanged = shapeOf(layer.surface) != shape;
        final kept = <Offset>[], removed = <Offset>[];
        for (final p in layer.points) {
          if (next.remove(_key(p)) != null) {
            kept.add(p);
          } else if (!shapeChanged) {
            // Cut-away material must not retain obsolete targets while fading.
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
              surface: surface,
              elapsed: target == layer.target ? layer.elapsed : Duration.zero,
            ),
          );
        }

        add(kept, 1);
        add(removed, 0);
      }
      if (next.isNotEmpty) {
        result.add(
          GridDotLayer(_nextId++, next.values.toList(), 0, 1, surface: surface),
        );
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
