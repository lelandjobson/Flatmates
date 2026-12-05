import 'dart:math' as math;
import 'dart:ui';

import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';

MapLookCameraController _look({double distance = 50}) {
  final camera = Camera(
    name: 'zoom',
    position: Vector3(10, 20, 10),
    target: Vector3.zero(),
  );
  return MapLookCameraController(
    camera: camera,
    vsync: const TestVSync(),
    lookAt: Vector3.zero(),
    distance: distance,
    minDistance: 22,
    maxDistance: 100,
    ladderZoom: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'orthographic close zoom keeps the eye outside geometry and pan retains magnification',
    () {
      final camera = Camera(
        name: 'close orthographic',
        position: Vector3(3, 4, 3),
      );
      final look = MapLookCameraController(
        camera: camera,
        vsync: const TestVSync(),
        orthographic: true,
        orthographicEyeDistance: 8,
        distance: 4.8,
        minDistance: .6,
        maxDistance: 30,
        ladderZoom: false,
        strictZoomBounds: true,
      );
      addTearDown(look.dispose);
      const size = Size(390, 700);
      look.setViewportSize(size);
      final eye = camera.position.clone();
      look.zoomByScale(8);
      expect(look.distance, closeTo(.6, 1e-8));
      expect(camera.position, eye);
      expect(
        camera.orthographicScale,
        closeTo(.6 * math.tan(math.pi / 6), 1e-8),
      );
      final point = camera.target;
      final before = camera.projectToScreen(point, size)!;
      final scale = camera.orthographicScale;
      look.pan(const Offset(20, -15));
      expect(
        (camera.projectToScreen(point, size)! - before - const Offset(20, -15))
            .distance,
        lessThan(1e-6),
      );
      expect(look.distance, closeTo(.6, 1e-8));
      expect(camera.orthographicScale, scale);
      look.zoomByScale(.5);
      expect(look.distance, closeTo(1.2, 1e-8));
      expect(camera.orthographicScale, closeTo(scale * 2, 1e-8));
      expect((camera.position - camera.target).length, closeTo(8, 1e-8));
      for (final yaw in [0.0, math.pi / 2, math.pi, -math.pi / 2]) {
        look.restorePose(lookAt: Vector3.zero(), distance: .6, yaw: yaw);
        final hit = camera.intersectGround(size.center(Offset.zero), size)!;
        expect(hit.length, lessThan(1e-6));
        final top = Vector4(0, 1, 0, 1);
        camera.viewMatrix.transform(top);
        expect(-top.z, greaterThan(camera.near));
      }
    },
  );

  test('scroll zoom is slower than the old 0.0025 sensitivity', () {
    final look = _look();
    addTearDown(look.dispose);
    look.zoomByScroll(80);
    expect(
      look.distance,
      closeTo(50 * math.exp(80 * look.zoomSensitivity), 1e-6),
    );
    expect(look.zoomSensitivity, lessThan(0.0025));
    expect(look.distance, lessThan(50 * math.exp(80 * 0.0025)));
  });

  test('endZoom stops at the last live distance', () {
    final look = _look();
    addTearDown(look.dispose);
    look.zoomByScroll(80);
    final afterScroll = look.distance;
    look.endZoom();
    expect(look.targetDistance, closeTo(afterScroll, 1e-6));
  });

  test('animateDistance springs toward a look-inside radius', () {
    final look = _look(distance: 42);
    addTearDown(look.dispose);
    look.animateDistance(26);
    expect(look.targetDistance, 26);
  });
}
