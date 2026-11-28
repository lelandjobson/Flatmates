import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';

void main() {
  for (final pitch in [math.pi / 2, 52 * math.pi / 180, .3]) {
    for (final yaw in [0.0, math.pi / 2, math.pi, -math.pi / 4]) {
      test('pan follows the drag at pitch $pitch and yaw $yaw', () {
        final camera = Camera(
          name: 'pan',
          position: Vector3(0, 10, 0),
          up: pitch == math.pi / 2 ? Vector3(0, 0, -1) : Vector3(0, 1, 0),
        );
        final controller = MapLookCameraController(
          camera: camera,
          vsync: const TestVSync(),
          pitch: pitch,
          yaw: yaw,
          distance: 50,
          ladderZoom: false,
        );
        addTearDown(controller.dispose);
        const viewport = Size(900, 700);
        controller.setViewportSize(viewport);
        for (final delta in [
          const Offset(0, 30),
          const Offset(0, -30),
          const Offset(30, 0),
          const Offset(-30, 0),
          const Offset(20, -15),
        ]) {
          final point = controller.lookAt;
          final before = camera.projectToScreen(point, viewport)!;
          controller.pan(delta);
          final after = camera.projectToScreen(point, viewport)!;
          final movement = after - before;
          expect(
            movement.dx * delta.dx + movement.dy * delta.dy,
            greaterThan(0),
          );
          // Perspective changes scale when translating along the ground at an
          // oblique angle, but must preserve the drag's screen direction.
          expect(
            movement.dx * delta.dy - movement.dy * delta.dx,
            closeTo(0, 1e-6),
          );
          if (pitch == math.pi / 2) {
            expect(movement.dx, closeTo(delta.dx, 1e-6));
            expect(movement.dy, closeTo(delta.dy, 1e-6));
          }
          expect(controller.lookAt.y, 0);
        }
      });
    }
  }
}
