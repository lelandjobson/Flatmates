import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Chooses radial (pinch) or tangential (twist) movement, then holds that choice
/// until the finger pair is released. Angles are clockwise in screen space.
class MapTransformGesture {
  static const twistThreshold = math.pi / 20;
  static const directionTolerance = 20 * math.pi / 180;
  static const stationarySlop = 2.0;
  static const pinchThreshold = .08;
  static const dominance = 1.5;
  _Intent _intent = _Intent.pending;
  double _appliedScale = 1;
  ({Offset first, Offset second})? _touchStart;

  bool get hasTouchPair =>
      _touchStart != null &&
      (_touchStart!.second - _touchStart!.first).distance >= 1;

  void reset() {
    _intent = _Intent.pending;
    _appliedScale = 1;
    _touchStart = null;
  }

  void startTouches(Offset first, Offset second) {
    reset();
    _touchStart = (first: first, second: second);
  }

  ({double zoom, int turn}) updateTouches(Offset first, Offset second) {
    final start = _touchStart;
    if (start == null || !hasTouchPair) return (zoom: 1, turn: 0);
    final initialLine = start.second - start.first;
    final line = second - first;
    final scale = line.distance / initialLine.distance;
    final rotation = line.direction - initialLine.direction;
    final angle = math.atan2(math.sin(rotation), math.cos(rotation));
    final firstTravel = first - start.first;
    final secondTravel = second - start.second;
    final firstStill = firstTravel.distance <= stationarySlop;
    final secondStill = secondTravel.distance <= stationarySlop;
    bool? twistMotion;
    if (firstStill != secondStill) {
      // Either contact can anchor the gesture. Accept both perpendicular
      // directions, including a natural inward/outward thumb slant.
      twistMotion = _nearPerpendicular(
        firstStill ? secondTravel : firstTravel,
        initialLine,
      );
    } else if (!firstStill &&
        !secondStill &&
        _nearPerpendicular(firstTravel, secondTravel) &&
        angle.abs() > 1e-6) {
      // Finger and thumb can travel at right angles while still twisting the
      // pair. A translated pinch with no line rotation remains a pinch.
      twistMotion = true;
    }
    return update(
      scale: scale,
      rotation: rotation,
      allowRotation: initialLine.distance >= 40 && line.distance >= 40,
      touchTwistMotion: twistMotion,
    );
  }

  static bool _nearPerpendicular(Offset a, Offset b) =>
      (a.dx * b.dx + a.dy * b.dy).abs() <=
      math.sin(directionTolerance) * a.distance * b.distance + 1e-9;

  ({double zoom, int turn}) update({
    required double scale,
    required double rotation,
    bool allowRotation = true,
    bool? touchTwistMotion,
  }) {
    if (!scale.isFinite || scale <= 0 || !rotation.isFinite) {
      return (zoom: 1, turn: 0);
    }
    if (_intent == _Intent.twist) return (zoom: 1, turn: 0);
    // Normalized arc length and radial change are comparable independently of
    // finger spacing. atan2 also removes the ±pi wrap in Flutter's line angle.
    final angle = math.atan2(math.sin(rotation), math.cos(rotation));
    final radial = math.log(scale).abs();
    if (_intent == _Intent.pending) {
      final twistMotion = touchTwistMotion ?? angle.abs() > radial * dominance;
      if (allowRotation && twistMotion) {
        if (angle.abs() >= twistThreshold) {
          _intent = _Intent.twist;
          return (zoom: 1, turn: angle > 0 ? 1 : -1);
        }
      } else if (!allowRotation ||
          (radial >= pinchThreshold && radial > angle.abs() * dominance)) {
        _intent = _Intent.pinch;
      }
    }
    if (_intent != _Intent.pinch) return (zoom: 1, turn: 0);
    final zoom = scale / _appliedScale;
    _appliedScale = scale;
    return (zoom: zoom, turn: 0);
  }
}

enum _Intent { pending, pinch, twist }
