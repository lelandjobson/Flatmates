import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flatmates/protoplane/dev_settings.dart';

void main() {
  test('rotation offset persists with zero fallback and a 45 degree limit', () {
    final settings = ProtoplaneSettings()..viewRotationOffset = math.pi / 4;
    expect(
      (ProtoplaneSettings()..load(settings.toJson())).viewRotationOffset,
      math.pi / 4,
    );
    expect(
      (ProtoplaneSettings()
            ..load(settings.toJson()..remove('viewRotationOffset')))
          .viewRotationOffset,
      0,
    );
    expect(
      () => ProtoplaneSettings().load(
        settings.toJson()..['viewRotationOffset'] = math.pi / 3,
      ),
      throwsFormatException,
    );
  });

  test('orthographic tilt, picking, pan and zoom stay consistent', () {
    final camera = Camera(name: 'iso', position: Vector3(10, 10, 10));
    final settings = ProtoplaneSettings();
    final controller = MapLookCameraController(
      camera: camera,
      vsync: const TestVSync(),
      orthographic: true,
      pitch: settings.viewTilt * math.pi / 2,
      yaw: -3 * math.pi / 4,
      distance: 50,
      ladderZoom: false,
    );
    addTearDown(controller.dispose);
    const size = Size(900, 700);
    controller.setViewportSize(size);
    expect(camera.projection, ProjectionType.orthographic);
    final direction = camera.forward;
    expect(direction.x.abs(), closeTo(direction.y.abs(), 1e-8));
    expect(direction.z.abs(), closeTo(direction.y.abs(), 1e-8));
    for (final tilt in [settings.viewTilt, .75, 1.0]) {
      controller.configureView(orthographic: true, pitch: tilt * math.pi / 2);
      final point = controller.lookAt + Vector3(2, 0, -3);
      final screen = camera.projectToScreen(point, size)!;
      final ray = camera.unprojectRay(screen, size)!;
      final hit = Camera.intersectPlane(
        ray: ray,
        point: Vector3.zero(),
        normal: Vector3(0, 1, 0),
      )!;
      expect((hit - point).length, lessThan(1e-7));
      const drag = Offset(35, -24);
      controller.pan(drag);
      expect(
        (camera.projectToScreen(point, size)! - screen - drag).distance,
        lessThan(1e-7),
      );
    }
    expect(camera.forward.y, closeTo(-1, 1e-8));
    // Simulate a framing transition that changed the visible distance before
    // the map controller received another gesture.
    camera.setPosition(camera.target - camera.forward * 35);
    camera.orthographicScale = 35 * math.tan(camera.fovDegrees * math.pi / 360);
    final framedScale = camera.orthographicScale;
    controller.pan(const Offset(20, 10));
    expect((camera.position - camera.target).length, closeTo(35, 1e-8));
    expect(camera.orthographicScale, framedScale);
    expect(controller.distance, closeTo(35, 1e-8));
    final scale = camera.orthographicScale;
    controller.zoomByScale(1.25);
    expect(camera.orthographicScale, lessThan(scale));
    settings.viewTilt = 1;
    final loaded = ProtoplaneSettings()..load(settings.toJson());
    expect(loaded.viewTilt, 1);
    expect(loaded.orthographicView, isTrue);
  });
}
