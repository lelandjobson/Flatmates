import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_scene/scene.dart' as gpu;
import 'package:vector_math/vector_math.dart' as vm;
import '../../geometry/geometry.dart';
import '../scene/scene.dart';
import 'geometry_adapter.dart';
import 'renderer_controller.dart';

class _Entry {
  _Entry(this.source, this.mapping, this.node, this.material, this.triangles);
  final Geometry source;
  final Object mapping;
  final gpu.Node node;
  final gpu.PreprocessedMaterial material;
  final int triangles;
  gpu.PreprocessedMaterial? outline, shadowMaterial;
  gpu.LineSegmentsGeometry? edges, strokes;
}

/// Owns only presentation resources. Gameplay IDs and CPU geometry stay in Scene.
class GpuSceneAdapter {
  GpuSceneAdapter(this.source, this.controller) {
    sunNode.addComponent(
      gpu.DirectionalLightComponent.aimed(sun, vm.Vector3(-1, -2, -1)),
    );
    scene.add(sunNode);
    scene.toneMapping = gpu.ToneMappingMode.linear;
    scene.exposure = 1;
    scene.antiAliasingMode = gpu.AntiAliasingMode.msaa;
    scene.renderQuality
      // Scene's built-in adaptation measures time between paints; idle gaps
      // in this demand-driven view are not slow frames. Use Flutter timings.
      ..adaptive = false
      ..targetFrameRate = 60
      ..minRenderScale = .75
      ..maxRenderScale = 1
      ..adaptiveTiers = false;
  }
  final sun = gpu.DirectionalLight(
    intensity: 1,
    shadowMapResolution: 1024,
    shadowCascadeCount: 1,
    shadowMaxDistance: 30,
    shadowFadeRange: 2,
    shadowSoftness: .035,
    shadowDepthBias: .003,
    shadowNormalBias: .004,
    shadowCasterFaces: gpu.ShadowCasterFaces.both,
  );
  final sunNode = gpu.Node(name: 'room-sun');
  final Scene source;
  ui.Size viewport = const ui.Size(800, 800);
  final SceneRendererController controller;
  final gpu.Scene scene = gpu.Scene();
  final _entries = <String, _Entry>{};
  final _textures = <ui.Image, gpu.Texture2D>{};
  int geometryUploads = 0, textureUploads = 0;
  bool _disposed = false;
  final warmUpNodes = <gpu.Node>[];

  Future<void> _prepareWarmUp() async {
    if (warmUpNodes.isNotEmpty) return;
    final material = await gpu.loadFmatMaterial('assets/renderer/paper.fmat');
    if (_disposed) return;
    material.doubleSided = true;
    final triangle = gpu.MeshGeometry.fromArrays(
      positions: Float32List.fromList([-.1, -.1, 0, .1, -.1, 0, 0, .1, 0]),
      normals: Float32List.fromList([0, 0, 1, 0, 0, 1, 0, 0, 1]),
      texCoords: Float32List.fromList([-1, -1, -1, -1, -1, -1]),
      indices: [0, 2, 1],
      retainCpuData: false,
    );
    final line = gpu.LineSegmentsGeometry(
      gpu.LineSegmentData(
        positions: Float32List.fromList([-.1, 0, 0, .1, 0, 0]),
      ),
    );
    for (final geometry in [triangle, line]) {
      warmUpNodes.add(
        gpu.Node(mesh: gpu.Mesh(geometry, material))
          ..shadowCastingMode = gpu.ShadowCastingMode.off,
      );
    }
  }

  Future<void> sync() async {
    if (_disposed) return;
    await _prepareWarmUp();
    if (_disposed) return;
    final watch = Stopwatch()..start();
    sun.castsShadow = controller.shadows;
    sun.shadowMapResolution = controller.shadowResolution;
    sunNode.localTransform = vm.Matrix4.fromList(
      controller.sunRotation.storage,
    );
    final meshes = [...source.meshes, ...source.gpuOverlays];
    final live = meshes.map((m) => m.id).toSet();
    for (final id in _entries.keys.where((id) => !live.contains(id)).toList()) {
      scene.remove(_entries.remove(id)!.node);
    }
    final images = <ui.Image>{};
    for (final mesh in meshes) {
      if (_disposed) return;
      if (mesh.cropBox != null ||
          mesh.groundOcclusion != null ||
          mesh.surfaceTexture != null) {
        throw UnsupportedError(
          'GPU adapter: unsupported material or clipping on ${mesh.id}',
        );
      }
      final mapping = (
        textureMappingKey(mesh.planarTexture),
        mesh.material.perFaceColors,
        mesh.material.exactPerFaceColors,
        mesh.material.strokeEdges,
        mesh.material.wireframe,
        mesh.gpuLineWidth != null,
      );
      var entry = _entries[mesh.id];
      if (entry == null ||
          !identical(entry.source, mesh.geometry) ||
          entry.mapping != mapping) {
        final material =
            entry?.material ??
            await gpu.loadFmatMaterial('assets/renderer/paper.fmat');
        if (_disposed) return;
        late gpu.Geometry geometry;
        late int triangles;
        if (mesh.gpuLineWidth != null) {
          final endpoints = Float32List.fromList([
            for (final face in mesh.geometry.faces)
              for (final i in face) ...mesh.geometry.vertices[i].storage,
          ]);
          geometry = gpu.LineSegmentsGeometry(
            gpu.LineSegmentData(positions: endpoints),
            width: mesh.gpuLineWidth!,
          );
          triangles = endpoints.length ~/ 3;
        } else {
          final data = packGeometry(
            mesh.geometry,
            texture: mesh.planarTexture,
            material: mesh.material,
          );
          geometry = gpu.MeshGeometry.fromArrays(
            positions: data.positions,
            normals: data.normals,
            texCoords: data.uvs,
            colors: data.colors,
            indices: data.indices,
            retainCpuData: false,
          );
          triangles = data.triangles;
        }
        geometryUploads++;
        if (entry != null) scene.remove(entry.node);
        final node = gpu.Node(name: mesh.id, mesh: gpu.Mesh(geometry, material))
          ..shadowCastingMode = gpu.ShadowCastingMode.off;
        entry = _Entry(mesh.geometry, mapping, node, material, triangles);
        if (geometry is gpu.LineSegmentsGeometry) entry.strokes = geometry;
        _entries[mesh.id] = entry;
        if (mesh.material.strokeEdges || mesh.material.wireframe) {
          final endpoints = <double>[];
          final seen = <(int, int)>{};
          for (final face in mesh.geometry.faces) {
            for (var i = 0; i < face.length; i++) {
              final a = face[i], b = face[(i + 1) % face.length];
              if (!seen.add(a < b ? (a, b) : (b, a))) continue;
              for (final index in [a, b]) {
                final p = mesh.geometry.vertices[index];
                endpoints.addAll([p.x, p.y, p.z]);
              }
            }
          }
          final edgeMaterial = await gpu.loadFmatMaterial(
            'assets/renderer/paper.fmat',
          );
          if (_disposed) return;
          edgeMaterial.doubleSided = true;
          edgeMaterial.depthLayer = 1;
          edgeMaterial.parameters.setFloat('unlit', 1);
          final edges = gpu.LineSegmentsGeometry(
            gpu.LineSegmentData(positions: Float32List.fromList(endpoints)),
          );
          entry.outline = edgeMaterial;
          entry.edges = edges;
          node.add(
            gpu.Node(
              name: '${mesh.id}/edges',
              mesh: gpu.Mesh(edges, edgeMaterial),
            )..shadowCastingMode = gpu.ShadowCastingMode.off,
          );
        }
        scene.add(node);
      }
      entry.node
        ..localTransform = vm.Matrix4.fromList(mesh.transformMatrix.storage)
        ..visible = mesh.visible && mesh.material.opacity > 0;
      if (mesh.gpuLineWidth != null) entry.strokes!.width = mesh.gpuLineWidth!;
      final receivesShadow =
          controller.shadows &&
          !mesh.gpuUnlit &&
          mesh.gpuLineWidth == null &&
          !mesh.material.wireframe &&
          !mesh.material.strokeEdges;
      if (receivesShadow && entry.shadowMaterial == null) {
        entry.shadowMaterial = await gpu.loadFmatMaterial(
          'assets/renderer/paper_shadow.fmat',
        );
        if (_disposed) return;
      }
      final material = receivesShadow ? entry.shadowMaterial! : entry.material;
      entry.node.mesh!.primitives.first.material = material;
      entry.node.shadowCastingMode =
          receivesShadow && mesh.castsShadow && entry.node.visible
          ? gpu.ShadowCastingMode.doubleSided
          : gpu.ShadowCastingMode.off;
      material.doubleSided = mesh.material.doubleSided;
      final tint =
          mesh.highlightColor ??
          (mesh.geometry.faceColors != null ||
                  mesh.material.perFaceColors != null
              ? const ui.Color(0xffffffff)
              : mesh.material.color);
      material.parameters
        ..setColor('tint', tint.withValues(alpha: 1))
        ..setFloat(
          'coverage',
          mesh.material.wireframe
              ? 0
              : (mesh.material.opacity * tint.a).clamp(0, 1),
        )
        ..setFloat('ambient', source.globalIllumination)
        ..setFloat('unlit', mesh.gpuUnlit ? 1 : 0)
        ..setFloat('highlighted', mesh.highlightColor == null ? 0 : 1);
      for (var i = 0; i < 4; i++) {
        final light = i < source.lights.length ? source.lights[i] : null;
        final d = i == 0 && light != null
            ? controller.sunDirection
            : light?.direction;
        material.parameters.setVec4(
          'light$i',
          vm.Vector4(
            -(d?.x ?? 0),
            -(d?.y ?? 1),
            -(d?.z ?? 0),
            light?.intensity ?? 0,
          ),
        );
      }
      entry.outline?.parameters
        ?..setColor('tint', tint.withValues(alpha: 1))
        ..setFloat('coverage', (mesh.material.opacity * tint.a).clamp(0, 1));
      // Keep edge strokes approximately one logical pixel wide as we zoom.
      if (entry.edges != null && source.camera != null) {
        entry.edges!.width =
            source.camera!.orthographicScale *
            2 /
            (viewport.height > 0 ? viewport.height : 800);
      }
      final image = mesh.planarTexture?.atlas.image;
      if (image != null) {
        images.add(image);
        var texture = _textures[image];
        if (texture == null) {
          // One upload per atlas revision. Never read pixels during navigation.
          texture = await gpu.Texture2D.fromImage(
            image,
            sampling: const gpu.TextureSampling(mipmaps: false),
            opaque: true,
          );
          if (_disposed) return;
          _textures[image] = texture;
          textureUploads++;
        }
        material.parameters.setTexture('paper', texture.gpuTexture);
      }
    }
    // Flutter GPU resources are native-finalized. Drop strong references as
    // soon as removed nodes/atlas revisions can no longer be submitted.
    _textures.removeWhere((image, _) => !images.contains(image));
    if (_disposed) return;
    controller.publish(
      GpuRenderStats(
        nodes: _entries.length,
        triangles: _entries.values.fold(
          0,
          (n, e) => n + e.triangles + (e.edges?.segmentCount ?? 0) * 2,
        ),
        geometryUploads: geometryUploads,
        textureUploads: textureUploads,
        textures: _textures.length,
        syncMs: watch.elapsedMicroseconds / 1000,
        renderScale: scene.renderScale,
        draws: scene.renderStats.latest?.counters.draws ?? 0,
        encodeMs: (scene.renderStats.latest?.cpuMicros ?? 0) / 1000,
      ),
    );
  }

  void dispose() {
    _disposed = true;
    scene.removeAll();
    _entries.clear();
    warmUpNodes.clear();
    _textures.clear();
    scene.dispose();
  }
}
