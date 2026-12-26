import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter_scene/gpu.dart' as device;
import 'package:flutter_scene/scene.dart' as gpu;
import 'package:vector_math/vector_math.dart' as vm;
import '../../geometry/geometry.dart';
import '../scene/scene.dart';
import '../mesh.dart' show Mesh;
import '../mesh_edges.dart';
import 'geometry_adapter.dart';
import 'camera_adapter.dart';
import 'renderer_controller.dart';

class _CreaseBatch {
  _CreaseBatch(this.category, this.geometry, this.material, this.node);
  final MeshEdgeCategory category;
  final gpu.LineSegmentsGeometry geometry;
  final gpu.PreprocessedMaterial material;
  final gpu.Node node;
}

class _Entry {
  _Entry(this.source, this.mapping, this.node, this.material, this.triangles);
  final Geometry source;
  final Object mapping;
  final gpu.Node node;
  final gpu.PreprocessedMaterial material;
  final int triangles;
  gpu.PreprocessedMaterial? outline, shadowMaterial;
  gpu.PreprocessedMaterial? retroMaterial, retroShadowMaterial, guideMaterial;
  gpu.Node? guideNode;
  gpu.Node? edgeNode;
  final creases = <_CreaseBatch>[];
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
  double pixelRatio = 1;
  bool _wasPixelated = false;
  gpu.Scene? guideScene;

  void configurePresentation() {
    final retro = controller.retro;
    scene.antiAliasingMode = retro.smoothing
        ? gpu.AntiAliasingMode.msaa
        : gpu.AntiAliasingMode.none;
    scene.filterQuality = retro.pixelation
        ? ui.FilterQuality.none
        : ui.FilterQuality.medium;
    if (retro.pixelation) {
      scene.renderScale = retro.renderScale(pixelRatio);
    } else if (_wasPixelated) {
      scene.renderScale = 1;
    }
    _wasPixelated = retro.pixelation;
  }

  final SceneRendererController controller;
  final gpu.Scene scene = gpu.Scene();
  final _entries = <String, _Entry>{};
  final _textures = <ui.Image, gpu.Texture2D>{};
  int geometryUploads = 0, textureUploads = 0, staticGeometryUploads = 0;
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
    final creaseMaterial = await gpu.loadFmatMaterial(
      'assets/renderer/mesh_edge.fmat',
    );
    if (_disposed) return;
    warmUpNodes.add(
      gpu.Node(mesh: gpu.Mesh(line, creaseMaterial))
        ..shadowCastingMode = gpu.ShadowCastingMode.off,
    );
    // Compile the optional surface pipelines during the existing loading phase,
    // rather than hitching on the first Retro preset tap.
    for (final path in [
      'assets/renderer/paper_shadow.fmat',
      'flutter_scene_generated/retro/paper.fmat',
      'flutter_scene_generated/retro/paper_shadow.fmat',
      'assets/renderer/guide_occluder.fmat',
      'assets/renderer/blob_shadow.fmat',
    ]) {
      final optional = await gpu.loadFmatMaterial(path);
      if (_disposed) return;
      optional.doubleSided = true;
      warmUpNodes.add(
        gpu.Node(mesh: gpu.Mesh(triangle, optional))
          ..shadowCastingMode = path.contains('paper')
              ? gpu.ShadowCastingMode.doubleSided
              : gpu.ShadowCastingMode.off,
      );
    }
  }

  /// Match the sample-count and directional-shadow variants used by both
  /// normal and retro rendering before allowing interaction with the scene.
  Future<void> warmUp() async {
    if (_disposed || source.camera == null) return;
    await _prepareWarmUp();
    final antialiasing = scene.antiAliasingMode, shadows = sun.castsShadow;
    try {
      sun.castsShadow = true;
      for (final aa in [gpu.AntiAliasingMode.msaa, gpu.AntiAliasingMode.none]) {
        if (_disposed) return;
        scene.antiAliasingMode = aa;
        await scene.warmUp(
          [gpu.RenderView(camera: gpuCamera(source.camera!))],
          includeOffscreen: true,
          extraNodes: warmUpNodes,
          sliceBudget: const Duration(milliseconds: 8),
        );
      }
    } finally {
      if (!_disposed) {
        sun.castsShadow = shadows;
        scene.antiAliasingMode = antialiasing;
      }
    }
  }

  Future<void> sync({Set<Mesh>? changedMeshes}) async {
    if (_disposed) return;
    await _prepareWarmUp();
    if (_disposed) return;
    final watch = Stopwatch()..start();
    configurePresentation();
    final retro = controller.retro;
    final separateGuides =
        retro.pixelation &&
        source.gpuOverlays.any((m) => m.gpuGuide && m.visible);
    if (separateGuides && guideScene == null) {
      guideScene = gpu.Scene()
        ..toneMapping = gpu.ToneMappingMode.linear
        ..exposure = 1
        ..antiAliasingMode = gpu.AntiAliasingMode.msaa;
      guideScene!.renderQuality.adaptive = false;
    } else if (!separateGuides && guideScene != null) {
      guideScene!.removeAll();
      guideScene!.dispose();
      guideScene = null;
      for (final entry in _entries.values) {
        entry.guideNode = null;
        entry.guideMaterial = null;
      }
    }
    final clip = source.camera == null
        ? vm.Matrix4.identity()
        : vm.Matrix4.fromList(
            source.camera!.viewProjectionMatrix(viewport).storage,
          );
    final inverseClip = vm.Matrix4.inverted(clip);
    final virtualSize = viewport * (pixelRatio / retro.pixelBlock(pixelRatio));
    final sunDirection = controller.sunDirection;
    sun.castsShadow = controller.shadows;
    sun.shadowMapResolution = controller.shadowResolution;
    sunNode.localTransform = vm.Matrix4.fromList(
      controller.sunRotation.storage,
    );
    final meshes =
        changedMeshes?.toList() ?? [...source.meshes, ...source.gpuOverlays];
    final live = meshes.map((m) => m.id).toSet();
    for (final id
        in changedMeshes != null
            ? <String>[]
            : _entries.keys.where((id) => !live.contains(id)).toList()) {
      final removed = _entries.remove(id)!;
      scene.remove(removed.node);
      if (removed.guideNode != null) guideScene?.remove(removed.guideNode!);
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
        mesh.blobShadow != null,
        mesh.creaseEdges,
        mesh.edgeCategory,
        mesh.edgeTopology,
      );
      var entry = _entries[mesh.id];
      if (entry == null ||
          !identical(entry.source, mesh.geometry) ||
          entry.mapping != mapping) {
        final material =
            entry?.material ??
            await gpu.loadFmatMaterial(
              mesh.blobShadow == null
                  ? 'assets/renderer/paper.fmat'
                  : 'assets/renderer/blob_shadow.fmat',
            );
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
        if (!mesh.id.startsWith('@friend/') &&
            !mesh.id.startsWith('@blob/friend/')) {
          staticGeometryUploads++;
        }
        if (entry != null) {
          scene.remove(entry.node);
          if (entry.guideNode != null) guideScene?.remove(entry.guideNode!);
        }
        final node = gpu.Node(name: mesh.id, mesh: gpu.Mesh(geometry, material))
          ..shadowCastingMode = gpu.ShadowCastingMode.off;
        entry = _Entry(mesh.geometry, mapping, node, material, triangles);
        if (geometry is gpu.LineSegmentsGeometry) entry.strokes = geometry;
        _entries[mesh.id] = entry;
        if (mesh.creaseEdges &&
            !mesh.material.strokeEdges &&
            !mesh.material.wireframe) {
          final groups = <MeshEdgeCategory, List<double>>{};
          for (final edge
              in (mesh.edgeTopology ?? meshEdges(mesh.geometry)).segments) {
            groups
                .putIfAbsent(edge.category ?? mesh.edgeCategory, () => [])
                .addAll([...edge.a.storage, ...edge.b.storage]);
          }
          for (final group in groups.entries) {
            final edgeMaterial = await gpu.loadFmatMaterial(
              'assets/renderer/mesh_edge.fmat',
            );
            if (_disposed) return;
            edgeMaterial.doubleSided = true;
            edgeMaterial.depthLayer = 1;
            final edges = gpu.LineSegmentsGeometry(
              gpu.LineSegmentData(positions: Float32List.fromList(group.value)),
            );
            final edgeNode = gpu.Node(
              name: '${mesh.id}/edges/${group.key.name}',
              mesh: gpu.Mesh(edges, edgeMaterial),
            )..shadowCastingMode = gpu.ShadowCastingMode.off;
            entry.creases.add(
              _CreaseBatch(group.key, edges, edgeMaterial, edgeNode),
            );
            node.add(edgeNode);
          }
        } else if (mesh.material.strokeEdges || mesh.material.wireframe) {
          final endpoints = <double>[];
          final seen = <(int, int)>{};
          for (final face in mesh.geometry.faces) {
            for (var i = 0; i < face.length; i++) {
              final a = face[i], b = face[(i + 1) % face.length];
              if (!seen.add(a < b ? (a, b) : (b, a))) continue;
              for (final index in [a, b]) {
                endpoints.addAll(mesh.geometry.vertices[index].storage);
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
          entry.edgeNode = gpu.Node(
            name: '${mesh.id}/edges',
            mesh: gpu.Mesh(edges, edgeMaterial),
          )..shadowCastingMode = gpu.ShadowCastingMode.off;
          node.add(entry.edgeNode!);
        }
        scene.add(node);
      }
      entry.node
        ..localTransform = vm.Matrix4.fromList(mesh.transformMatrix.storage)
        ..visible = mesh.visible && mesh.material.opacity > 0;
      if (mesh.gpuLineWidth != null) entry.strokes!.width = mesh.gpuLineWidth!;
      if (mesh.blobShadow case final blob?) {
        entry.material.parameters
          ..setVec4(
            'ellipse',
            vm.Vector4(
              blob.center.dx,
              -blob.center.dy,
              blob.radius.width,
              blob.radius.height,
            ),
          )
          ..setFloat('softness', blob.blur)
          ..setFloat('opacity', mesh.material.opacity);
        continue; // No lights, shadow casting, textures, or precision-guide copy.
      }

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
      final useRetro =
          retro.materialEffects &&
          !mesh.gpuGuide &&
          mesh.gpuLineWidth == null &&
          !mesh.material.wireframe &&
          !mesh.material.strokeEdges;
      if (useRetro &&
          (receivesShadow ? entry.retroShadowMaterial : entry.retroMaterial) ==
              null) {
        final loaded = await gpu.loadFmatMaterial(
          'flutter_scene_generated/retro/paper${receivesShadow ? '_shadow' : ''}.fmat',
        );
        if (_disposed) return;
        if (receivesShadow) {
          entry.retroShadowMaterial = loaded;
        } else {
          entry.retroMaterial = loaded;
        }
      }
      final material = useRetro
          ? (receivesShadow ? entry.retroShadowMaterial! : entry.retroMaterial!)
          : (receivesShadow ? entry.shadowMaterial! : entry.material);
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
        ..setFloat('saturation', mesh.colorSaturation)
        ..setFloat('selection_glow', mesh.selectionGlow)
        ..setColor('selection_color', mesh.selectionColor)
        ..setFloat('highlighted', mesh.highlightColor == null ? 0 : 1);
      for (var i = 0; i < 4; i++) {
        final light = i < source.lights.length ? source.lights[i] : null;
        final d = i == 0 && light != null ? sunDirection : light?.direction;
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
      final worldPerPixel = source.camera == null
          ? .01
          : source.camera!.orthographicScale *
                2 /
                (viewport.height > 0 ? viewport.height : 800);
      entry.outline?.parameters
        ?..setColor('tint', tint.withValues(alpha: 1))
        ..setFloat('saturation', mesh.colorSaturation)
        ..setFloat('selection_glow', mesh.selectionGlow)
        ..setColor('selection_color', mesh.selectionColor)
        ..setFloat('coverage', (mesh.material.opacity * tint.a).clamp(0, 1));
      if (entry.edges != null && entry.edges!.width != worldPerPixel) {
        entry.edges!.width = worldPerPixel;
      }
      for (final batch in entry.creases) {
        final style = controller.meshEdges.category(batch.category);
        batch.node.visible = controller.meshEdges.enabled && style.enabled;
        batch.material.parameters
          ..setColor('tint', style.color)
          ..setFloat('saturation', mesh.colorSaturation)
          ..setFloat('selection_glow', mesh.selectionGlow)
          ..setColor('selection_color', mesh.selectionColor)
          ..setFloat('coverage', (mesh.material.opacity * tint.a).clamp(0, 1))
          ..setVec4(
            'line_style',
            vm.Vector4(
              style.pattern.index.toDouble(),
              style.width,
              pixelRatio * scene.renderScale,
              0,
            ),
          );
        final width = worldPerPixel * style.width;
        // Scene recomputes bounds in this setter; avoid it unless width changes.
        if (batch.geometry.width != width) batch.geometry.width = width;
      }
      final image = mesh.planarTexture?.atlas.image;
      if (useRetro) {
        final tile =
            mesh.planarTexture?.source ?? const ui.Rect.fromLTWH(0, 0, 1, 1);
        final width = (image?.width ?? 1).toDouble(),
            height = (image?.height ?? 1).toDouble();
        material.parameters
          ..setVec4(
            'retro_color',
            vm.Vector4(
              retro.reducedColors ? 1 : 0,
              retro.dithering ? retro.ditherStrength : 0,
              (math.pow(2, retro.colorBits) - 1).toDouble(),
              retro.coarseTextures ? retro.texelStep.toDouble() : 0,
            ),
          )
          ..setVec4(
            'retro_motion',
            vm.Vector4(
              retro.vertexSnapping ? retro.snapStrength : 0,
              retro.textureWobble ? retro.wobbleStrength : 0,
              0,
              0,
            ),
          )
          ..setVec4(
            'retro_viewport',
            vm.Vector4(
              virtualSize.width,
              virtualSize.height,
              1 / width,
              1 / height,
            ),
          )
          ..setVec4(
            'retro_tile',
            vm.Vector4(
              tile.left / width,
              tile.top / height,
              tile.right / width,
              tile.bottom / height,
            ),
          )
          ..setMat4('retro_clip', clip)
          ..setMat4('retro_inverse_clip', inverseClip);
      }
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
        material.parameters.setTexture(
          'paper',
          texture.gpuTexture,
          sampler: useRetro && retro.coarseTextures
              ? device.SamplerOptions(
                  minFilter: device.MinMagFilter.nearest,
                  magFilter: device.MinMagFilter.nearest,
                )
              : null,
        );
      }
      if (separateGuides) {
        if (entry.guideNode == null) {
          if (!mesh.gpuGuide) {
            entry.guideMaterial = await gpu.loadFmatMaterial(
              'assets/renderer/guide_occluder.fmat',
            );
            if (_disposed) return;
          }
          entry.guideNode = gpu.Node(
            name: '${mesh.id}/precision',
            mesh: gpu.Mesh(
              entry.node.mesh!.primitives.first.geometry,
              mesh.gpuGuide ? material : entry.guideMaterial!,
            ),
          )..shadowCastingMode = gpu.ShadowCastingMode.off;
          guideScene!.add(entry.guideNode!);
        }
        entry.guideNode!
          ..localTransform = entry.node.localTransform
          ..visible =
              entry.node.visible &&
              (mesh.gpuGuide ||
                  (!mesh.gpuUnlit &&
                      !mesh.material.wireframe &&
                      !mesh.material.strokeEdges));
        if (mesh.gpuGuide) {
          entry.node.visible = false;
        } else {
          entry.guideMaterial!.doubleSided = material.doubleSided;
          entry.guideMaterial!.parameters
            ..setFloat('coverage', mesh.material.opacity * tint.a)
            ..setFloat('pixel_scale', scene.renderScale);
        }
      }
    }
    // Flutter GPU resources are native-finalized. Drop strong references as
    // soon as removed nodes/atlas revisions can no longer be submitted.
    if (changedMeshes == null) {
      _textures.removeWhere((image, _) => !images.contains(image));
    }
    if (_disposed) return;
    controller.publish(
      GpuRenderStats(
        nodes: _entries.length,
        triangles: _entries.values.fold(
          0,
          (n, e) =>
              n +
              e.triangles +
              (e.edges?.segmentCount ?? 0) * 2 +
              e.creases.fold<int>(0, (n, b) => n + b.geometry.segmentCount * 2),
        ),
        geometryUploads: geometryUploads,
        staticGeometryUploads: staticGeometryUploads,
        updatedMeshes: meshes.length,
        textureUploads: textureUploads,
        textures: _textures.length,
        syncMs: watch.elapsedMicroseconds / 1000,
        renderScale: scene.renderScale,
        renderWidth: (viewport.width * pixelRatio * scene.renderScale).ceil(),
        renderHeight: (viewport.height * pixelRatio * scene.renderScale).ceil(),
        guideDraws: guideScene?.renderStats.latest?.counters.draws ?? 0,
        draws: scene.renderStats.latest?.counters.draws ?? 0,
        encodeMs:
            ((scene.renderStats.latest?.cpuMicros ?? 0) +
                (guideScene?.renderStats.latest?.cpuMicros ?? 0)) /
            1000,
      ),
    );
  }

  void dispose() {
    _disposed = true;
    scene.removeAll();
    guideScene?.removeAll();
    guideScene?.dispose();
    guideScene = null;
    _entries.clear();
    warmUpNodes.clear();
    _textures.clear();
    scene.dispose();
  }
}
