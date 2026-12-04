import 'dart:math' as math;
import 'package:flutter_scene/scene.dart' as gpu;
import 'package:vector_math/vector_math.dart' as vm;
import '../scene/camera.dart';

/// The app uses right-handed, -Z view depth. Scene's projections use +Z depth
/// and its stock lookAt also reverses screen X. Keep our X/Y basis and convert
/// only view depth, preserving both screen positions and the gameplay rays.
gpu.Camera gpuCamera(Camera source) => _CameraSnapshot(source);

class _CameraSnapshot extends gpu.Camera {
  _CameraSnapshot(Camera source)
    : position = vm.Vector3(
        source.position.x,
        source.position.y,
        source.position.z,
      ),
      forward = vm.Vector3(
        source.forward.x,
        source.forward.y,
        source.forward.z,
      ),
      up = vm.Vector3(source.up.x, source.up.y, source.up.z),
      _view = vm.Matrix4.fromList(source.viewMatrix.storage),
      projection = source.projection == ProjectionType.orthographic
          ? gpu.OrthographicProjection(
              size: gpu.OrthographicSize.height(source.orthographicScale * 2),
              near: source.near,
              far: source.far,
            )
          : gpu.PerspectiveProjection(
              fovRadiansY: source.fovDegrees * math.pi / 180,
              near: source.near,
              far: source.far,
            ) {
    for (var i = 0; i < 4; i++) {
      _view.setEntry(2, i, -_view.entry(2, i));
    }
  }
  @override
  final vm.Vector3 position, forward, up;
  @override
  vm.Vector3 get right => forward.cross(up).normalized();
  @override
  final gpu.CameraProjection projection;
  final vm.Matrix4 _view;
  @override
  vm.Matrix4 getViewMatrix() => _view.clone();
}
