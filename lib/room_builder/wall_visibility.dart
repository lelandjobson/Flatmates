import 'dart:math' as math;
import 'dart:ui';
import 'model.dart';
import 'graphs.dart';
import 'friend_navigation.dart' show pointSegmentDistance;
import 'package:vector_math/vector_math_64.dart' show Vector3;

typedef SceneHideTarget = ({String owner, String? face});

/// Detect a sustained oscillation using prominent direction reversals and total
/// travel relative to the viewport. Small reversals do not accumulate jitter.
/// One gesture can hide only the target captured when it began.
class PanShakeDetector {
  static const defaultTravelFraction = .2;
  static const defaultDuration = Duration(milliseconds: 500);
  double _width = 1, _travelFraction = defaultTravelFraction;
  Duration _duration = defaultDuration;
  Duration? _last, _started;
  Offset _position = Offset.zero, _axis = Offset.zero;
  double _extreme = 0, _legStart = 0, _travel = 0, _peak = 0;
  int _direction = 1, _reversals = 0;
  bool _fired = false;

  void reset({
    Duration? time,
    double? viewportWidth,
    double? travelFraction,
    Duration? minimumDuration,
  }) {
    if (viewportWidth != null) _width = viewportWidth;
    if (travelFraction != null) _travelFraction = travelFraction;
    if (minimumDuration != null) _duration = minimumDuration;
    _last = time;
    _started = null;
    _position = _axis = Offset.zero;
    _extreme = _legStart = _travel = _peak = 0;
    _direction = 1;
    _reversals = 0;
    _fired = false;
  }

  bool add(Offset delta, Duration time) {
    if (_fired || delta == Offset.zero || _width <= 0) return false;
    final previous = _last;
    if (previous == null) {
      _last = time;
      return false;
    }
    if (time <= previous) return false;
    // Pauses or very slow movement cannot build a shake indefinitely.
    final window = Duration(
      microseconds: math.max(1000000, _duration.inMicroseconds * 2),
    );
    if (time - previous > const Duration(milliseconds: 200) ||
        (_started != null && time - _started! > window)) {
      reset(time: time);
      return false;
    }
    _last = time;
    _started ??= previous;
    _position += delta;
    final threshold = _width * _travelFraction;
    final prominence = threshold * .1;
    if (_axis == Offset.zero) {
      if (_position.distance < prominence) return false;
      _axis = _position / _position.distance;
    }
    final along = _position.dx * _axis.dx + _position.dy * _axis.dy;
    _peak = math.max(_peak, along.abs());
    final across = (_position.dx * _axis.dy - _position.dy * _axis.dx).abs();
    if (across > math.max(prominence * 2, _peak * .5)) {
      reset(time: time); // Turning a corner is not an oscillation.
      return false;
    }
    if ((along - _extreme) * _direction >= 0) {
      _extreme = along;
    } else if ((_extreme - along) * _direction >= prominence) {
      _travel += (_extreme - _legStart).abs();
      _legStart = _extreme;
      _extreme = along;
      _direction = -_direction;
      _reversals++;
    }
    final travel = _travel + (_extreme - _legStart).abs();
    return _fired =
        _reversals >= 2 &&
        time - _started! >= _duration &&
        travel >= threshold &&
        along.abs() <= travel * .5;
  }
}

/// Proximity is measured from the zoom's virtual eye, independently of the
/// physical orthographic eye kept outside the room for clipping safety.
class RoomProximityFade {
  final _opacity = <SceneHideTarget, double>{};
  static double atDistance(double distance, double volumeWidth) =>
      .05 + .95 * (distance / (volumeWidth * 1.5)).clamp(0.0, 1.0);

  double _regionDistance(Offset point, Iterable<Region> regions) {
    var distance = double.infinity;
    for (final region in regions) {
      if (region.contains(point)) return 0;
      for (final ring in region.rings) {
        for (final (a, b) in edges(ring)) {
          distance = math.min(distance, pointSegmentDistance(point, a, b));
        }
      }
    }
    return distance;
  }

  void update({
    required bool enabled,
    required Vector3 eye,
    required double volumeWidth,
    required Iterable<RoomSurface> surfaces,
    required Iterable<ObjectGraphNode> objects,
  }) {
    _opacity.clear();
    if (!enabled) return;
    for (final surface in surfaces.where((s) => s.wall)) {
      final frame = surface.frame;
      final along = _regionDistance(frame.local(eye), surface.regions);
      final depth = (eye - frame.origin).dot(frame.normal);
      final normal = depth < 0 ? -depth : math.max(0.0, depth - .01);
      _opacity[(owner: surface.owner, face: surface.key)] = atDistance(
        math.sqrt(along * along + normal * normal),
        volumeWidth,
      );
    }
    for (final node in objects) {
      if (node.entity.item.isWallStructure) continue;
      final along = _regionDistance(Offset(eye.x, -eye.z), [node.footprint]);
      final vertical = eye.y < node.bottom
          ? node.bottom - eye.y
          : math.max(0.0, eye.y - node.top);
      _opacity[(owner: node.entity.id, face: null)] = atDistance(
        math.sqrt(along * along + vertical * vertical),
        volumeWidth,
      );
    }
  }

  double opacity(SceneHideTarget target) => _opacity[target] ?? 1;
  double entityOpacity(RoomEntity entity, Map<String, RoomEntity> entities) {
    var result = 1.0;
    RoomEntity? current = entity;
    final visited = <String>{};
    while (current != null && visited.add(current.id)) {
      result = math.min(result, opacity((owner: current.id, face: null)));
      if (current.support == null) break;
      result = math.min(
        result,
        opacity((owner: current.support!, face: current.face)),
      );
      current = entities[current.support];
    }
    return result;
  }

  double surfaceOpacity(
    RoomSurface surface,
    Map<String, RoomEntity> entities,
  ) => math.min(
    opacity((owner: surface.owner, face: surface.key)),
    entityOpacity(entities[surface.owner]!, entities),
  );
}

class _HiddenObject {
  _HiddenObject(this.distance, this.opacity);
  double distance, opacity;
  bool restoring = false;
}

/// Session-only cutaways. Geometry, world inventory and history stay intact.
class RoomVisibility {
  static const fadeSeconds = .2;
  static const restoreZoomRatio = 1.15;
  final _hidden = <SceneHideTarget, _HiddenObject>{};
  bool get hasHidden => _hidden.isNotEmpty;
  void clear() => _hidden.clear();
  bool get animating => _hidden.values.any((h) => h.restoring || h.opacity > 0);

  void hide(
    SceneHideTarget target,
    double distance, {
    bool reducedMotion = false,
  }) {
    _hidden[target] = _HiddenObject(distance, reducedMotion ? 0 : 1);
  }

  void zoom(
    double distance, {
    bool reducedMotion = false,
    bool forceRestore = false,
  }) {
    for (final h in _hidden.values) {
      h.distance = math.min(h.distance, distance);
      if (forceRestore || distance >= h.distance * restoreZoomRatio) {
        h.restoring = true;
        if (reducedMotion) h.opacity = 1;
      }
    }
    _hidden.removeWhere((_, h) => h.restoring && h.opacity >= 1);
  }

  void advance(double seconds) {
    for (final h in _hidden.values) {
      h.opacity = (h.opacity + (h.restoring ? 1 : -1) * seconds / fadeSeconds)
          .clamp(0.0, 1.0);
    }
    _hidden.removeWhere((_, h) => h.restoring && h.opacity >= 1);
  }

  void retainOwners(Set<String> owners) =>
      _hidden.removeWhere((target, _) => !owners.contains(target.owner));

  double opacity(SceneHideTarget target) => _hidden[target]?.opacity ?? 1;

  double entityOpacity(RoomEntity entity, Map<String, RoomEntity> entities) {
    var result = 1.0;
    RoomEntity? current = entity;
    final visited = <String>{};
    while (current != null && visited.add(current.id)) {
      result = math.min(result, opacity((owner: current.id, face: null)));
      if (current.support == null) break;
      result = math.min(
        result,
        opacity((owner: current.support!, face: current.face)),
      );
      current = entities[current.support];
    }
    return result;
  }

  double surfaceOpacity(
    RoomSurface surface,
    Map<String, RoomEntity> entities,
  ) => math.min(
    opacity((owner: surface.owner, face: surface.key)),
    entityOpacity(entities[surface.owner]!, entities),
  );
}
