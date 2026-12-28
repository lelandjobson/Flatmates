import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import '../../debug/frame_timing_stats.dart';
import 'retro_settings.dart';
import '../blob_shadow.dart';
import '../mesh_edges.dart';
export '../mesh_edges.dart'
    show MeshEdgeSettings, MeshEdgeCategory, LinePattern;
export '../blob_shadow.dart';
export 'retro_settings.dart';

enum SceneBackend { canvas, gpu, auto }

class GpuRenderStats {
  const GpuRenderStats({
    this.draws = 0,
    this.encodeMs = 0,
    this.nodes = 0,
    this.triangles = 0,
    this.geometryUploads = 0,
    this.staticGeometryUploads = 0,
    this.updatedMeshes = 0,
    this.textureUploads = 0,
    this.textures = 0,
    this.syncMs = 0,
    this.renderScale = 1,
    this.renderWidth = 0,
    this.renderHeight = 0,
    this.guideDraws = 0,
  });
  final int draws, nodes, triangles, geometryUploads, textureUploads, textures;
  final int staticGeometryUploads, updatedMeshes;
  final double encodeMs, syncMs, renderScale;
  final int renderWidth, renderHeight, guideDraws;
}

/// Renderer preferences can be saved by Devtools; diagnostics remain transient.
class SceneRendererController extends ChangeNotifier {
  SceneRendererController({SceneBackend backend = SceneBackend.auto})
    : _requested = backend;
  SceneBackend _requested;
  SceneBackend get requested => _requested;
  SceneBackend active = SceneBackend.canvas;
  String? failure;
  bool _preparing = true;
  bool get preparing => _preparing && requested != SceneBackend.canvas;
  void beginPreparing() {
    if (_disposed || _preparing) return;
    _preparing = true;
    notifyListeners();
  }

  RetroRenderSettings _retro = const RetroRenderSettings();
  RetroRenderSettings get retro => _retro;
  void updateRetro(RetroRenderSettings value) {
    if (_disposed || identical(_retro, value)) return;
    _retro = value;
    notifyListeners();
  }

  void applyRetroPreset() => updateRetro(RetroRenderSettings.preset);
  void resetRetro() => updateRetro(const RetroRenderSettings());
  MeshEdgeSettings _meshEdges = const MeshEdgeSettings();
  MeshEdgeSettings get meshEdges => _meshEdges;
  MeshEdgeCategory _edgeCategory = MeshEdgeCategory.walls;
  MeshEdgeCategory get edgeCategory => _edgeCategory;
  void selectEdgeCategory(MeshEdgeCategory value) {
    if (_disposed || value == _edgeCategory) return;
    _edgeCategory = value;
    notifyListeners();
  }

  void updateMeshEdges(MeshEdgeSettings value) {
    if (_disposed || identical(_meshEdges, value)) return;
    _meshEdges = value;
    notifyListeners();
  }

  BlobShadowSettings _blobShadows = const BlobShadowSettings();
  BlobShadowSettings get blobShadows => _blobShadows;
  void updateBlobShadows(BlobShadowSettings value) {
    if (_disposed || identical(value, _blobShadows)) return;
    _blobShadows = value;
    notifyListeners();
  }

  bool _shadows = false;
  bool get shadows => _shadows;
  static const shadowResolutions = [512, 1024, 2048, 4096];
  int _shadowResolution = 1024;
  int get shadowResolution => _shadowResolution;

  void setShadowResolution(int value) {
    if (_disposed ||
        !shadowResolutions.contains(value) ||
        _shadowResolution == value) {
      return;
    }
    _shadowResolution = value;
    notifyListeners();
  }

  final _sunAngles = [0.0, 0.0, 0.0];
  double sunAngle(int axis) => _sunAngles[axis];
  // Fixed world axes, applied X then Y then Z to the original paper key light.
  Matrix4 get sunRotation => Matrix4.identity()
    ..rotateZ(_sunAngles[2] * math.pi / 180)
    ..rotateY(_sunAngles[1] * math.pi / 180)
    ..rotateX(_sunAngles[0] * math.pi / 180);
  Vector3 get sunDirection =>
      sunRotation.transform3(Vector3(-1, -2, -1)).normalized();
  void setShadows(bool value) {
    if (_disposed || _shadows == value) return;
    _shadows = value;
    notifyListeners();
  }

  void setSunAngle(int axis, double value) {
    if (_disposed || !value.isFinite) return;
    final next = value.clamp(-180.0, 180.0);
    if (_sunAngles[axis] == next) return;
    _sunAngles[axis] = next;
    notifyListeners();
  }

  void resetSun() {
    if (_disposed) return;
    _sunAngles.fillRange(0, 3, 0);
    notifyListeners();
  }

  final stats = ValueNotifier(const GpuRenderStats());
  bool _disposed = false, _sampling = false;
  final _sampler = FrameTimingSampler();
  final frameTimings = ValueNotifier(const FrameTimingSnapshot());
  void startFrameTimings() {
    if (_sampling || _disposed) return;
    _sampling = true;
    SchedulerBinding.instance.addTimingsCallback(_timings);
  }

  void _timings(List<FrameTiming> timings) {
    if (_disposed) return;
    final snapshot = _sampler.add(timings);
    if (snapshot != null) frameTimings.value = snapshot;
  }

  void publish(GpuRenderStats value) {
    if (!_disposed) stats.value = value;
  }

  void select(SceneBackend value) {
    if (_requested == value) return;
    _requested = value;
    failure = null;
    _preparing = value != SceneBackend.canvas;
    if (value == SceneBackend.canvas) active = SceneBackend.canvas;
    notifyListeners();
  }

  void report(SceneBackend value, {String? reason}) {
    if (_disposed || (active == value && failure == reason && !_preparing)) {
      return;
    }
    active = value;
    failure = reason;
    _preparing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_sampling) SchedulerBinding.instance.removeTimingsCallback(_timings);
    frameTimings.dispose();
    stats.dispose();
    super.dispose();
  }
}
