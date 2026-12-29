import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/map_transform_gesture.dart';

void main() {
  test('clockwise and counterclockwise twists emit one quarter turn', () {
    for (final direction in [1, -1]) {
      final gesture = MapTransformGesture();
      expect(gesture.update(scale: 1.02, rotation: direction * .1), (
        zoom: 1.0,
        turn: 0,
      ));
      expect(gesture.update(scale: 1.03, rotation: direction * .4), (
        zoom: 1.0,
        turn: direction,
      ));
      expect(gesture.update(scale: 1.4, rotation: direction * 1.5), (
        zoom: 1.0,
        turn: 0,
      ));
      expect(gesture.update(scale: .8, rotation: -direction * .6), (
        zoom: 1.0,
        turn: 0,
      ));
      gesture.reset();
      expect(
        gesture.update(scale: 1, rotation: direction * .4).turn,
        direction,
      );
    }
  });

  test('pinch applies withheld scale and never switches to a turn', () {
    final gesture = MapTransformGesture();
    expect(gesture.update(scale: 1.03, rotation: .02).zoom, 1);
    expect(gesture.update(scale: 1.2, rotation: .04), (zoom: 1.2, turn: 0));
    expect(gesture.update(scale: 1.5, rotation: .8), (zoom: 1.25, turn: 0));
    expect(gesture.update(scale: 1, rotation: 1).zoom, closeTo(2 / 3, 1e-9));
  });

  test('ambiguous diagonal movement waits for dominant intent', () {
    final gesture = MapTransformGesture();
    expect(gesture.update(scale: math.exp(.2), rotation: .2), (
      zoom: 1.0,
      turn: 0,
    ));
    expect(gesture.update(scale: math.exp(.3), rotation: .4), (
      zoom: 1.0,
      turn: 0,
    ));
    expect(gesture.update(scale: math.exp(.3), rotation: .5).turn, 1);
  });

  test('angle branch cut and touch noise do not create an opposite turn', () {
    final gesture = MapTransformGesture();
    expect(gesture.update(scale: 1, rotation: -2 * math.pi + .02).turn, 0);
    expect(gesture.update(scale: 1, rotation: -2 * math.pi + .4).turn, 1);
  });

  test('invalid samples and disabled rotation never turn', () {
    final gesture = MapTransformGesture();
    for (final scale in [0.0, -1.0, double.nan, double.infinity]) {
      expect(gesture.update(scale: scale, rotation: 1), (zoom: 1.0, turn: 0));
    }
    expect(gesture.update(scale: 1.2, rotation: 1, allowRotation: false), (
      zoom: 1.2,
      turn: 0,
    ));
    expect(gesture.update(scale: 1.2, rotation: 2).turn, 0);
  });

  test('twist travel threshold is halved from 18 to 9 degrees', () {
    final gesture = MapTransformGesture();
    expect(gesture.update(scale: 1, rotation: 8.9 * math.pi / 180).turn, 0);
    expect(gesture.update(scale: 1, rotation: 9.1 * math.pi / 180).turn, 1);
  });

  test('finger and thumb accept 70–110 degree travel, in both directions', () {
    for (final direction in [-1, 1]) {
      for (final slant in [-20, 0, 20]) {
        final gesture = MapTransformGesture()
          ..startTouches(Offset.zero, const Offset(120, 0));
        final radians = slant * math.pi / 180;
        var turns = 0;
        for (var step = 1; step <= 10; step++) {
          final fraction = step / 10;
          final change = gesture.updateTouches(
            Offset(0, -65.0 * direction) * fraction,
            const Offset(120, 0) +
                Offset(
                      60 * math.cos(radians),
                      60 * math.sin(radians) * direction,
                    ) *
                    fraction,
          );
          expect(change.zoom, 1);
          turns += change.turn;
        }
        expect(turns, direction, reason: 'travel slant $slant');
      }
    }
  });

  test('either finger can anchor a perpendicular swipe within 20 degrees', () {
    for (final anchorFirst in [true, false]) {
      for (final direction in [-1, 1]) {
        for (final slant in [-20, 0, 20]) {
          final gesture = MapTransformGesture()
            ..startTouches(Offset.zero, const Offset(120, 0));
          final travel = Offset(
            26 * math.tan(slant * math.pi / 180),
            26.0 * direction * (anchorFirst ? 1 : -1),
          );
          final change = gesture.updateTouches(
            anchorFirst ? Offset.zero : travel,
            const Offset(120, 0) + (anchorFirst ? travel : Offset.zero),
          );
          expect(change, (zoom: 1.0, turn: direction));
        }
      }
    }
  });

  test('stationary pivot rejects motion outside its angular tolerance', () {
    for (final slant in [-21, 21]) {
      final gesture = MapTransformGesture()
        ..startTouches(Offset.zero, const Offset(120, 0));
      final travel = Offset(26 * math.tan(slant * math.pi / 180), 26);
      expect(
        gesture.updateTouches(Offset.zero, const Offset(120, 0) + travel).turn,
        0,
      );
    }
  });

  test(
    'orthogonal travel with no line rotation remains a translated pinch',
    () {
      final gesture = MapTransformGesture()
        ..startTouches(Offset.zero, const Offset(120, 0));
      expect(
        gesture.updateTouches(const Offset(-20, -20), const Offset(140, -20)),
        (zoom: 4 / 3, turn: 0),
      );
    },
  );
}
