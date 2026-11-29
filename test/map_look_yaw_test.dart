import 'dart:math' as math;
import 'package:flutter/animation.dart';

import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';

MapLookCameraController _look() {
  final camera = Camera(
    name: 'yaw',
    position: Vector3(10, 20, 10),
    target: Vector3.zero(),
  );
  return MapLookCameraController(
    camera: camera,
    vsync: const TestVSync(),
    lookAt: Vector3.zero(),
    distance: 50,
    minDistance: 22,
    maxDistance: 100,
    ladderZoom: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('turn lasts 350ms and follows a decelerating cubic', (
    tester,
  ) async {
    final look = _look();
    addTearDown(look.dispose);
    final start = look.yaw, target = start - math.pi / 2;
    look.rotateClockwise();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 175));
    expect(
      look.yaw,
      closeTo(
        start + (target - start) * Curves.easeOutCubic.transform(.5),
        .00001,
      ),
    );
    expect((look.yaw - start).abs(), greaterThan((target - look.yaw).abs()));
    await tester.pump(const Duration(milliseconds: 175));
    expect(look.yaw, closeTo(target, .00001));
    await tester.pump(const Duration(milliseconds: 200));
    expect(look.yaw, closeTo(target, .00001));
  });

  testWidgets('rotation offset updates the current view and every corner', (
    tester,
  ) async {
    final look = _look();
    addTearDown(look.dispose);
    final start = look.yaw;
    look.configureView(
      orthographic: true,
      pitch: look.pitch,
      yawOffset: math.pi / 8,
    );
    expect(look.yaw, closeTo(start + math.pi / 8, 1e-9));
    for (var turn = 1; turn <= 4; turn++) {
      look.rotateClockwise();
      expect(
        look.targetYaw,
        closeTo(start + math.pi / 8 - turn * math.pi / 2, 1e-9),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }
    look.configureView(
      orthographic: true,
      pitch: look.pitch,
      yawOffset: math.pi / 4,
    );
    expect(look.yaw, closeTo(start + math.pi / 4 - 2 * math.pi, 1e-9));
    look.rotateCounterClockwise();
    expect(
      look.targetYaw,
      closeTo(start + math.pi / 4 - 3 * math.pi / 2, 1e-9),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  test('next corner from a diagonal stays on traditional corners', () {
    const rest = MapLookCameraController.defaultYaw;
    expect(mapLookNextCornerYaw(rest, 1), closeTo(rest + math.pi / 2, 1e-9));
    expect(mapLookNextCornerYaw(rest, -1), closeTo(rest - math.pi / 2, 1e-9));
    expect(mapLookNextCornerYaw(rest + 0.2, -1), closeTo(rest, 1e-9));
  });

  test('one rotate aims at the next corner', () {
    final look = _look();
    addTearDown(look.dispose);
    final start = look.yaw;
    look.rotateClockwise();
    expect(look.targetYaw, closeTo(start - math.pi / 2, 1e-6));
  });

  test('a second click queues one more corner and keeps the first target', () {
    final look = _look();
    addTearDown(look.dispose);
    final start = look.yaw;
    look.rotateClockwise();
    look.rotateClockwise();
    expect(look.targetYaw, closeTo(start - math.pi, 1e-6));
  });

  test('a third rapid click does not queue a third corner', () {
    final look = _look();
    addTearDown(look.dispose);
    final start = look.yaw;
    look.rotateClockwise();
    look.rotateClockwise();
    look.rotateClockwise();
    expect(look.targetYaw, closeTo(start - math.pi, 1e-6));
  });

  test('opposite click retargets to the next corner the other way', () {
    final look = _look();
    addTearDown(look.dispose);
    final start = look.yaw;
    look.rotateClockwise();
    look.rotateCounterClockwise();
    expect(look.targetYaw, closeTo(start + math.pi / 2, 1e-6));
  });
}
