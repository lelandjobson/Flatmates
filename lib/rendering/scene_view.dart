import 'gpu/gpu_scene_view.dart';
import 'gpu/renderer_controller.dart';
import 'dart:developer';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;

import '../debug/scene_paint_stats.dart';

import '../gameplay/outlines/outline_edges.dart';
import '../gameplay/outlines/outline_paint.dart';
import '../geometry/geometry.dart';
import 'ground_occlusion.dart';
import 'lights.dart';
import 'mesh.dart';
import 'mesh_edges.dart';
import 'scene/camera.dart';
import 'scene/grid_motif.dart';
import 'scene/planar_texture.dart';
import 'scene/scene.dart';
import 'scene/surface_texture.dart';
import 'surface_edge_shading.dart';

class SceneView extends StatelessWidget {
  const SceneView({
    super.key,
    required this.scene,
    this.renderer,
    this.useFallbackWhileLoading = false,
    this.gridMotif,
    this.groundOutlines,
    this.groundOutlineColor = kWorldOutlineColor,
    this.debugOptions = const SceneDebugOptions(),
  });

  final bool useFallbackWhileLoading;
  final Scene scene;
  final SceneRendererController? renderer;
  final GridMotif? gridMotif;
  final Iterable<OutlineEdge>? groundOutlines;
  final Color groundOutlineColor;
  final SceneDebugOptions debugOptions;

  @override
  Widget build(BuildContext context) {
    Widget canvas() => CustomPaint(
      painter: ScenePainter(
        scene: scene,
        gridMotif: gridMotif,
        groundOutlines: groundOutlines,
        groundOutlineColor: groundOutlineColor,
        debugOptions: debugOptions,
        meshEdgeSettings: renderer?.meshEdges,
      ),
      isComplex: true,
      willChange: true,
    );
    final control = renderer;
    if (control == null) return canvas();
    return ListenableBuilder(
      listenable: control,
      builder: (context, _) {
        if (control.requested == SceneBackend.canvas) return canvas();
        return GpuSceneView(
          key: ValueKey(control.requested),
          scene: scene,
          controller: control,
          fallback: canvas(),
          loading: useFallbackWhileLoading ? canvas() : null,
        );
      },
    );
  }
}

class ScenePainter extends CustomPainter {
  ScenePainter({
    required Scene scene,
    this.gridMotif,
    this.groundOutlines,
    this.groundOutlineColor = kWorldOutlineColor,
    this.debugOptions = const SceneDebugOptions(),
    this.meshEdgeSettings,
  }) : _scene = scene,
       super(repaint: scene);

  final Scene _scene;
  final MeshEdgeSettings? meshEdgeSettings;
  final GridMotif? gridMotif;
  final Iterable<OutlineEdge>? groundOutlines;
  final Color groundOutlineColor;
  final SceneDebugOptions debugOptions;

  final _viewportMeshIds = <String>{};

  @override
  void paint(Canvas canvas, Size size) {
    _viewportMeshIds.clear();
    final sw = Stopwatch()..start();
    Timeline.startSync('ScenePainter');
    var meshes = 0;
    var visibleMeshes = 0;
    var faces = 0;
    var drawCalls = 0;
    try {
      final counts = _paintScene(canvas, size);
      meshes = counts.$1;
      visibleMeshes = counts.$2;
      faces = counts.$3;
      drawCalls = counts.$4;
    } finally {
      Timeline.finishSync();
      _scene.paintStats = PaintStatsProbe.scene = ScenePaintStats(
        viewportMeshes: _viewportMeshIds.length,
        source: 'scene',
        meshes: meshes,
        visibleMeshes: visibleMeshes,
        faces: faces,
        drawCalls: drawCalls,
        paintMs: sw.elapsedMicroseconds / 1000.0,
      );
    }
  }

  /// Returns `(meshes, visibleMeshes, faces, drawCalls)`.
  (int, int, int, int) _paintScene(Canvas canvas, Size size) {
    final camera = _scene.camera;
    if (camera == null) {
      _drawPlaceholder(canvas, size);
      return (0, 0, 0, 0);
    }

    canvas.clipRect(Offset.zero & size);

    final aspect = size.width / size.height;
    final projection = camera.projectionMatrix(aspect);
    final view = camera.viewMatrix;
    final viewProjection = projection * view;

    final facesToDraw = <_ProjectedFace>[];
    final normalsToDraw = <_ProjectedNormal>[];
    // Wireframe edges from original (non-tessellated) geometry of grouped
    // meshes. These are drawn separately so the clean object outlines are
    // visible without the tessellation subdivision lines.
    final wireframeEdges = <_ProjectedLine>[];

    final planarBatches = <(PlanarTexture, Matrix4, Color, ColorFilter?)>[];
    final sortedDepths = <PlanarTexture, double>{};
    final markedBatches = <PlanarTexture, Mesh>{};
    final croppedBatchPaths = <PlanarTexture, Path>{};
    var batchedFaces = 0;
    final allMeshes = _scene.meshes;
    var visibleMeshes = 0;
    var drawCalls = 0;

    for (final mesh in allMeshes) {
      if (!mesh.visible) continue;
      visibleMeshes++;
      final isDoubleSided = mesh.material.doubleSided;
      final world = mesh.transformMatrix;
      final batch = mesh.planarTexture;
      if (mesh.material.opacity <= 0) continue;
      if (batch != null &&
          batch.atlas.image != null &&
          !batch.onFaces &&
          mesh.groundPlane &&
          mesh.groundOcclusion == null &&
          !debugOptions.wireframeOnly &&
          !debugOptions.showNormals &&
          !debugOptions.showTessellationWireframe) {
        final transform = _planarTransform(
          batch,
          world,
          view,
          viewProjection,
          camera.near,
          size,
        );
        if (transform != null) {
          if (mesh.cropBox case final crop?) {
            final polygon = crop.clip([
              for (final p in [
                batch.bounds.topLeft,
                batch.bounds.topRight,
                batch.bounds.bottomRight,
                batch.bounds.bottomLeft,
              ])
                world.transformed3(
                  batch.origin + batch.u * p.dx + batch.v * p.dy,
                ),
            ]);
            if (polygon.length < 3) continue;
            final projected = polygon
                .map((p) => _projectToScreen(p, viewProjection, size))
                .toList();
            if (projected.any((p) => p == null)) continue;
            croppedBatchPaths[batch] = Path()
              ..addPolygon(projected.cast<Offset>(), true);
          }
          final origin = world.transformed3(batch.origin);
          final normal =
              world.transformed3(batch.origin + batch.u.cross(batch.v)) -
              origin;
          final facing = normal.dot(_towardCamera(camera, origin)) >= 0;
          if (facing || mesh.material.doubleSided) {
            final shade = _shadeForFace(
              facing ? normal : -normal,
              _scene.lights,
              _scene.globalIllumination,
            );
            if (mesh.pencilShades.isNotEmpty) markedBatches[batch] = mesh;
            final screenPoints = [
              for (final p in [
                batch.bounds.topLeft,
                batch.bounds.topRight,
                batch.bounds.bottomRight,
                batch.bounds.bottomLeft,
              ])
                _projectToScreen(
                  world.transformed3(
                    batch.origin + batch.u * p.dx + batch.v * p.dy,
                  ),
                  viewProjection,
                  size,
                ),
            ];
            if (screenPoints.every((p) => p != null) &&
                (croppedBatchPaths[batch]?.getBounds() ??
                        (Path()..addPolygon(screenPoints.cast<Offset>(), true))
                            .getBounds())
                    .overlaps(Offset.zero & size)) {
              _viewportMeshIds.add(mesh.id);
            }
            planarBatches.add((
              batch,
              transform,
              Color.fromRGBO(
                (255 * shade).round(),
                (255 * shade).round(),
                (255 * shade).round(),
                mesh.material.opacity.clamp(0.0, 1.0),
              ),
              mesh.appearanceFilter,
            ));
            if (batch.depthSorted) {
              final center =
                  batch.origin +
                  batch.u * batch.bounds.center.dx +
                  batch.v * batch.bounds.center.dy;
              sortedDepths[batch] = view
                  .transformed3(world.transformed3(center))
                  .z;
            }
            batchedFaces += 2;
          }
          continue;
        }
        // A plane crossing the near clip needs the existing polygon clipper.
      }

      // Check if this mesh belongs to a render group.
      final group = _scene.renderGroupForMesh(mesh.id);
      final Geometry renderGeometry;
      final bool isTessellated;

      if (group != null) {
        renderGeometry = group.getTessellatedGeometry(mesh, allMeshes);
        isTessellated = !identical(renderGeometry, mesh.geometry);
      } else {
        renderGeometry = mesh.geometry;
        isTessellated = false;
      }

      // --- Fill pass: use (possibly tessellated) geometry ---
      _collectFaces(
        mesh: mesh,
        geometry: renderGeometry,
        world: world,
        view: view,
        viewProjection: viewProjection,
        camera: camera,
        size: size,
        isDoubleSided: isDoubleSided,
        isTessellated: isTessellated,
        facesToDraw: facesToDraw,
        normalsToDraw: normalsToDraw,
        gridMotif: gridMotif,
      );

      // --- Wireframe pass for tessellated meshes: use original geometry ---
      if (isTessellated &&
          debugOptions.showTessellationWireframe &&
          !debugOptions.wireframeOnly) {
        _collectWireframeEdges(
          mesh: mesh,
          world: world,
          view: view,
          viewProjection: viewProjection,
          camera: camera,
          size: size,
          wireframeEdges: wireframeEdges,
        );
      }
    }

    facesToDraw.sort((a, b) => a.depth.compareTo(b.depth));
    final passes = splitGroundPass(facesToDraw, (face) => face.groundPlane);

    if (debugOptions.showWorldXyPlane) {
      _drawGrid(canvas, size, viewProjection);
    }

    // Paint pools: reuse Paint objects by color to reduce allocation.
    final fillPool = <Color, Paint>{};
    final seamlessFillPool = <Color, Paint>{};
    final seamPool = <Color, Paint>{};
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = debugOptions.wireframeOnly ? 1.5 : 1.2
      ..color = debugOptions.wireframeOnly ? Colors.white70 : Colors.white24;

    // Pool for colored edge strokes (wireframe & non-opaque materials).
    final edgePool = <Color, Paint>{};
    final motif = gridMotif;
    final gridPaint =
        motif?.samplingPaint() ??
        (Paint()
          ..isAntiAlias = false
          ..filterQuality = FilterQuality.low);
    final gridPositions = <Offset>[];
    final gridUvs = <Offset>[];

    void flushGrid() {
      if (motif == null || gridPositions.isEmpty) return;
      canvas.drawVertices(
        ui.Vertices(
          VertexMode.triangles,
          gridPositions,
          textureCoordinates: gridUvs,
        ),
        BlendMode.srcOver,
        gridPaint,
      );
      drawCalls++;
      gridPositions.clear();
      gridUvs.clear();
    }

    void paintFaces(List<_ProjectedFace> faces) {
      for (final face in faces) {
        if (face.gridPositions == null) flushGrid();
        final path = Path()..addPolygon(face.points, true);

        if (face.blobShader case final shader?) {
          canvas.drawPath(
            path,
            Paint()
              ..shader = shader
              ..isAntiAlias = false,
          );
          drawCalls++;
          continue;
        }
        if (face.isWireframe) {
          // Wireframe material: faint fill + colored edge stroke.
          final faintColor = face.color.withOpacity(0.05);
          final faintPaint = fillPool.putIfAbsent(
            faintColor,
            () => Paint()
              ..style = PaintingStyle.fill
              ..color = faintColor,
          );
          canvas.drawPath(path, faintPaint);
          final wirePaint = edgePool.putIfAbsent(
            face.color,
            () => Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0
              ..color = face.color.withOpacity(0.7),
          );
          canvas.drawPath(path, wirePaint);
          drawCalls += 2;
          continue;
        }

        // Fill (respects opacity already baked into face.color alpha).
        // Independently antialiasing a tiled color field exposes hairline
        // background gaps. Rasterize its shared edges without partial coverage.
        final fillPaint = (face.seamless ? seamlessFillPool : fillPool)
            .putIfAbsent(
              face.color,
              () => Paint()
                ..isAntiAlias = !face.seamless
                ..style = PaintingStyle.fill
                ..color = face.color,
            );
        if (face.faceAtlas case final atlas?) {
          canvas.save();
          canvas.clipPath(path, doAntiAlias: false);
          if (face.appearanceFilter != null) {
            canvas.saveLayer(
              path.getBounds(),
              Paint()..colorFilter = face.appearanceFilter,
            );
          }
          canvas.transform(face.textureTransform!.storage);
          canvas.drawImageRect(
            atlas.atlas.image!,
            atlas.source,
            atlas.bounds,
            Paint()
              ..filterQuality = FilterQuality.low
              ..isAntiAlias = false
              ..color = Colors.white.withValues(alpha: face.color.a)
              ..colorFilter = ColorFilter.mode(
                face.color.withValues(alpha: 1),
                BlendMode.modulate,
              ),
          );
          if (face.appearanceFilter != null) canvas.restore();
          canvas.restore();
        } else if (face.texture case final texture?) {
          canvas.save();
          canvas.clipPath(path, doAntiAlias: false);
          if (face.appearanceFilter != null) {
            canvas.saveLayer(
              path.getBounds(),
              Paint()..color = Colors.white.withValues(alpha: face.opacity),
            );
            canvas.saveLayer(
              path.getBounds(),
              Paint()..colorFilter = face.appearanceFilter,
            );
          }
          canvas.transform(face.textureTransform!.storage);
          canvas.drawRect(
            face.textureBounds!,
            Paint()
              ..shader = texture.shader
              ..color = Color.fromRGBO(
                255,
                255,
                255,
                face.appearanceFilter == null ? face.opacity : 1,
              )
              ..colorFilter = ColorFilter.mode(
                Color.fromRGBO(
                  face.textureShade,
                  face.textureShade,
                  face.textureShade,
                  1,
                ),
                BlendMode.modulate,
              ),
          );
          if (face.appearanceFilter != null) {
            canvas.restore();
            canvas.restore();
          }
          canvas.restore();
        } else {
          if (face.appearanceFilter != null)
            canvas.saveLayer(
              path.getBounds(),
              Paint()..color = Colors.white.withValues(alpha: face.color.a),
            );
          canvas.drawPath(
            path,
            face.appearanceFilter == null
                ? fillPaint
                : (Paint()
                    ..color = face.color.withValues(alpha: 1)
                    ..isAntiAlias = !face.seamless
                    ..colorFilter = face.appearanceFilter),
          );
          if (face.appearanceFilter != null) canvas.restore();
        }
        drawCalls++;

        if (!debugOptions.wireframeOnly && face.pencilShades.isNotEmpty) {
          for (final (shade, transform) in face.pencilShades) {
            canvas.save();
            canvas.clipPath(Path()..addPolygon(face.points, true));
            canvas.transform(transform.storage);
            shade.paint(canvas, face.opacity * face.pencilOpacity);
            canvas.restore();
          }
        }
        if (!debugOptions.wireframeOnly && face.edgeShade != null) {
          canvas.save();
          // Share the face's depth ordering and near-plane clip, so shading
          // cannot leak onto an unrelated surface, a cutout or foreground mesh.
          canvas.clipPath(path, doAntiAlias: false);
          canvas.transform(face.edgeShadeTransform!.storage);
          face.edgeShade!.paint(canvas, face.opacity);
          canvas.restore();
          drawCalls++;
        }

        if (face.selectionGlow > 0) {
          canvas.drawPath(
            path,
            Paint()
              ..color = face.selectionColor.withValues(
                alpha: face.selectionGlow * face.opacity,
              ),
          );
          drawCalls++;
        }

        if (face.creaseLines.isNotEmpty) {
          for (final (a, b, category) in face.creaseLines) {
            final settings = meshEdgeSettings!.category(category);
            if (!settings.enabled) continue;
            final paint = Paint()
              ..color = Color.lerp(
                settings.color,
                face.selectionColor,
                face.selectionGlow,
              )!.withValues(alpha: face.opacity)
              ..strokeWidth = settings.width
              ..strokeCap = StrokeCap.round
              ..colorFilter = face.appearanceFilter;
            paintPatternedLine(canvas, a, b, paint, settings.pattern);
            drawCalls++;
          }
        }

        // Edge stroke.
        if (face.edgeColor != null) {
          // Non-opaque material: draw edges in the material's base colour.
          final coloredStroke = edgePool.putIfAbsent(
            face.edgeColor!,
            () => Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0
              ..color = face.edgeColor!.withOpacity(0.8),
          );
          canvas.drawPath(
            path,
            face.appearanceFilter == null
                ? coloredStroke
                : (Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 1
                    ..color = face.edgeColor!.withValues(alpha: .8)
                    ..colorFilter = face.appearanceFilter),
          );
          drawCalls++;
        } else if (!face.strokeEdges) {
          // Fill only.
        } else if (face.isTessellated) {
          if (debugOptions.enableGrout) {
            final seamPaint = seamPool.putIfAbsent(
              face.color,
              () => Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 0.75
                ..color = face.color,
            );
            canvas.drawPath(path, seamPaint);
            drawCalls++;
          }
        } else {
          canvas.drawPath(path, strokePaint);
          drawCalls++;
        }

        final gp = face.gridPositions;
        final gu = face.gridUvs;
        if (gp != null && gu != null && gp.isNotEmpty) {
          gridPositions.addAll(gp);
          gridUvs.addAll(gu);
        }
      }
      flushGrid();
    }

    void paintBatch((PlanarTexture, Matrix4, Color, ColorFilter?) value) {
      final (batch, transform, tint, appearance) = value;
      final crop = croppedBatchPaths[batch];
      if (crop != null) {
        canvas.save();
        canvas.clipPath(crop, doAntiAlias: false);
      }
      canvas.save();
      if (appearance != null) {
        canvas.saveLayer(
          null,
          Paint()..color = Colors.white.withValues(alpha: tint.a),
        );
        canvas.saveLayer(null, Paint()..colorFilter = appearance);
      }
      canvas.transform(transform.storage);
      canvas.drawImageRect(
        batch.atlas.image!,
        batch.source,
        batch.bounds,
        Paint()
          ..color = Colors.white.withValues(
            alpha: appearance == null ? tint.a : 1,
          )
          ..colorFilter = ColorFilter.mode(
            tint.withValues(alpha: 1),
            BlendMode.modulate,
          )
          ..filterQuality = FilterQuality.low
          ..isAntiAlias = false,
      );
      if (appearance != null) {
        canvas.restore();
        canvas.restore();
      }
      canvas.restore();
      final marked = markedBatches[batch];
      if (marked != null) {
        final viewport = Matrix4.identity()
          ..setEntry(0, 0, size.width / 2)
          ..setEntry(1, 1, -size.height / 2)
          ..setEntry(0, 3, size.width / 2)
          ..setEntry(1, 3, size.height / 2);
        for (final shade
            in marked.pencilShades.values.expand((s) => s).toSet()) {
          canvas.save();
          canvas.transform(
            (viewport * viewProjection * marked.transformMatrix * shade.basis)
                .storage,
          );
          shade.paint(canvas, tint.a * marked.pencilOpacity);
          canvas.restore();
        }
      }
      if (crop != null) canvas.restore();
      drawCalls++;
    }

    Timeline.startSync('GroundTextureAtlas');
    for (final batch in planarBatches.where(
      (b) => !sortedDepths.containsKey(b.$1),
    )) {
      paintBatch(batch);
    }
    if (sortedDepths.isEmpty) {
      paintFaces(passes.ground);
    } else {
      final ground =
          <
              (
                double,
                _ProjectedFace?,
                (PlanarTexture, Matrix4, Color, ColorFilter?)?,
              )
            >[
              for (final face in passes.ground) (face.depth, face, null),
              for (final batch in planarBatches.where(
                (b) => sortedDepths.containsKey(b.$1),
              ))
                (sortedDepths[batch.$1]!, null, batch),
            ]
            ..sort((a, b) => a.$1.compareTo(b.$1));
      for (final item in ground) {
        if (item.$2 != null) {
          paintFaces([item.$2!]);
        } else {
          paintBatch(item.$3!);
        }
      }
    }
    Timeline.finishSync();
    final groundOutlines = this.groundOutlines;
    if (groundOutlines != null) {
      drawCalls += paintOutlineEdges(
        canvas: canvas,
        edges: groundOutlines,
        camera: camera,
        viewport: size,
        color: groundOutlineColor,
        groundOcclusion: _groundOutlineOcclusion(allMeshes),
      );
    }
    paintFaces(passes.elevated);
    gridPaint.shader = null;

    // Draw wireframe for tessellated meshes from their original edges.
    if (wireframeEdges.isNotEmpty) {
      for (final edge in wireframeEdges) {
        canvas.drawLine(edge.start, edge.end, strokePaint);
        drawCalls++;
      }
    }

    if (debugOptions.showNormals && normalsToDraw.isNotEmpty) {
      final normalPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.amberAccent;

      for (final normal in normalsToDraw) {
        canvas.drawLine(normal.start, normal.end, normalPaint);
        _drawArrowHead(canvas, normal.start, normal.end, normalPaint);
        drawCalls += 2;
      }
    }

    return (
      allMeshes.length,
      visibleMeshes,
      facesToDraw.length + batchedFaces,
      drawCalls,
    );
  }

  /// Collect projected faces from a geometry into [facesToDraw].
  void _collectFaces({
    required Mesh mesh,
    required Geometry geometry,
    required Matrix4 world,
    required Matrix4 view,
    required Matrix4 viewProjection,
    required Camera camera,
    required Size size,
    required bool isDoubleSided,
    required bool isTessellated,
    required List<_ProjectedFace> facesToDraw,
    required List<_ProjectedNormal> normalsToDraw,
    GridMotif? gridMotif,
  }) {
    ui.Shader? blobShader;
    if (mesh.blobShadow case final blob?) {
      final y = geometry.vertices.isEmpty ? 0.0 : geometry.vertices.first.y;
      final basis = Matrix4.identity()
        ..setColumn(0, Vector4(blob.radius.width, 0, 0, 0))
        ..setColumn(1, Vector4(0, 0, -blob.radius.height, 0))
        ..setColumn(3, Vector4(blob.center.dx, y, -blob.center.dy, 1));
      final viewport = Matrix4.identity()
        ..setEntry(0, 0, size.width / 2)
        ..setEntry(1, 1, -size.height / 2)
        ..setEntry(0, 3, size.width / 2)
        ..setEntry(1, 3, size.height / 2);
      final softness = math.max(.001, blob.blur);
      blobShader = ui.Gradient.radial(
        Offset.zero,
        1,
        [
          for (var i = 0; i <= 8; i++)
            Colors.black.withValues(
              alpha:
                  mesh.material.opacity *
                  (1 - (i / 8) * (i / 8) * (3 - 2 * i / 8)),
            ),
        ],
        [for (var i = 0; i <= 8; i++) 1 - softness + softness * i / 8],
        TileMode.clamp,
        (viewport * viewProjection * basis).storage,
      );
    }
    final faces = geometry.faces;
    final creases =
        mesh.creaseEdges &&
            (meshEdgeSettings?.enabled ?? false) &&
            !mesh.material.strokeEdges &&
            !mesh.material.wireframe
        ? (mesh.edgeTopology ?? meshEdges(geometry)).byFace
        : const <int, List<MeshEdge>>{};

    for (var faceIndex = 0; faceIndex < faces.length; faceIndex++) {
      final face = faces[faceIndex];
      if (face.length < 3) continue;

      // Transform all vertices to world space.
      final worldVertices = <Vector3>[];
      for (final index in face) {
        final localVertex = geometry.vertices[index];
        final worldPos = Vector3.copy(localVertex);
        world.transform3(worldPos);
        worldVertices.add(worldPos);
      }

      final occlusion = mesh.groundOcclusion;
      final cropped = mesh.cropBox?.clip(worldVertices) ?? worldVertices;
      final faceParts = occlusion == null
          ? <List<Vector3>>[cropped]
          : clipFaceToVisibleParts(camera, cropped, occlusion);
      if (faceParts.isEmpty) continue;

      // Compute face normal from the original (unclipped) vertices to avoid
      // degenerate normals from heavily clipped geometry.
      final normal = _faceNormal(worldVertices);

      final faceCenter = Vector3.zero();
      for (final vertex in worldVertices) {
        faceCenter.add(vertex);
      }
      faceCenter.scale(1 / worldVertices.length);

      final toCamera = _towardCamera(camera, faceCenter);
      final faceDot = normal.dot(toCamera);
      final facingCamera = faceDot > 0;
      if (faceDot <= -0.15 && !isDoubleSided) continue;

      final shadingNormal = facingCamera ? normal : -normal;
      final shade = mesh.gpuUnlit
          ? 1.0
          : _shadeForFace(
              shadingNormal,
              _scene.lights,
              _scene.globalIllumination,
            );

      if (debugOptions.showNormals) {
        final centerScreen = _projectToScreen(faceCenter, viewProjection, size);
        final tipWorld = faceCenter + shadingNormal * 40;
        final tipScreen = _projectToScreen(tipWorld, viewProjection, size);
        if (centerScreen != null && tipScreen != null) {
          normalsToDraw.add(
            _ProjectedNormal(start: centerScreen, end: tipScreen),
          );
        }
      }

      final highlightColor = mesh.highlightColor;
      final baseColor = mesh.material.colorForFace(
        faceIndex,
        seed: mesh.geometry.colorSeed,
      );
      final litColor = _applyLighting(baseColor, shade);
      final materialOpacity = mesh.material.opacity.clamp(0.0, 1.0);
      final faceColor =
          highlightColor ??
          (debugOptions.wireframeOnly
              ? baseColor.withOpacity(0.12)
              : (materialOpacity < 1.0
                    ? litColor.withOpacity(
                        (litColor.opacity * materialOpacity).clamp(0.0, 1.0),
                      )
                    : litColor));

      List<Offset>? motifPositions;
      List<Offset>? motifUvs;
      final motif = gridMotif;
      if (mesh.material.surfaceGrid &&
          motif != null &&
          worldVertices.isNotEmpty) {
        var minX = worldVertices.first.x;
        var maxX = minX;
        var minZ = worldVertices.first.z;
        var maxZ = minZ;
        for (final v in worldVertices) {
          if (v.x < minX) minX = v.x;
          if (v.x > maxX) maxX = v.x;
          if (v.z < minZ) minZ = v.z;
          if (v.z > maxZ) maxZ = v.z;
        }
        final y = faceCenter.y;
        motifPositions = <Offset>[];
        motifUvs = <Offset>[];
        GridMotif.projectCells(
          minX: minX,
          maxX: maxX,
          minZ: minZ,
          maxZ: maxZ,
          y: y,
          worldSize: motif.worldSize,
          imageWidth: motif.image.width.toDouble(),
          imageHeight: motif.image.height.toDouble(),
          project: (x, py, z) =>
              _projectToScreen(Vector3(x, py, z), viewProjection, size),
          positions: motifPositions,
          texCoords: motifUvs,
        );
        if (motifPositions.isEmpty) {
          motifPositions = null;
          motifUvs = null;
        }
      }

      for (final worldForProject in faceParts) {
        if (worldForProject.length < 3) continue;
        final clipped = _clipFaceToNearPlane(
          worldForProject,
          view,
          camera.near,
        );
        if (clipped.length < 3) continue;

        final points = <Offset>[];
        final depths = <double>[];
        var shouldDiscard = false;
        for (final wp in clipped) {
          final cs = Vector3.copy(wp);
          view.transform3(cs);
          depths.add(cs.z);

          final projected = _projectToScreen(wp, viewProjection, size);
          if (projected == null) {
            shouldDiscard = true;
            break;
          }
          points.add(projected);
        }
        if (shouldDiscard || points.length < 3) continue;

        Matrix4? textureTransform;
        Rect? textureBounds;
        PlanarTexture? faceAtlas;
        final atlas = mesh.planarTexture;
        // Atlas coordinates are local to the source geometry. Compute the
        // slab offset there, then apply `world` once; moving cut pieces must
        // not translate their texture twice or lose it when rotating.
        final atlasNormal = atlas == null
            ? null
            : _faceNormal([for (final index in face) geometry.vertices[index]]);
        if (atlas != null &&
            atlas.onFaces &&
            atlas.atlas.image != null &&
            atlasNormal!.cross(atlas.u.cross(atlas.v).normalized()).length <
                1e-6) {
          // Shift to this side of the thin panel; front and back share UVs.
          final offset = (geometry.vertices[face.first] - atlas.origin).dot(
            atlasNormal,
          );
          final mapped = PlanarTexture(
            origin: atlas.origin + atlasNormal * offset,
            u: atlas.u,
            v: atlas.v,
            bounds: atlas.bounds,
            source: atlas.source,
            atlas: atlas.atlas,
            onFaces: true,
          );
          textureTransform = _planarTransform(
            mapped,
            world,
            view,
            viewProjection,
            camera.near,
            size,
            clippedOrthographicFace:
                camera.projection == ProjectionType.orthographic,
          );
          if (textureTransform != null) faceAtlas = atlas;
        }
        if (faceAtlas == null && mesh.surfaceTexture != null) {
          var u = Vector3.copy(mesh.textureUp ?? Vector3(1, 0, 0));
          u -= normal * normal.dot(u);
          if (u.length2 < 1e-8) {
            u = normal.x.abs() < .9 ? Vector3(1, 0, 0) : Vector3(0, 1, 0);
            u -= normal * normal.dot(u);
          }
          u.normalize();
          final v = normal.cross(u)..normalize();
          final origin = normal * normal.dot(faceCenter);
          final basis = Matrix4.identity()
            ..setColumn(0, Vector4(u.x, u.y, u.z, 0))
            ..setColumn(1, Vector4(v.x, v.y, v.z, 0))
            ..setColumn(3, Vector4(origin.x, origin.y, origin.z, 1));
          final viewport = Matrix4.identity()
            ..setEntry(0, 0, size.width / 2)
            ..setEntry(1, 1, -size.height / 2)
            ..setEntry(0, 3, size.width / 2)
            ..setEntry(1, 3, size.height / 2);
          textureTransform = viewport * viewProjection * basis;
          for (final point in clipped) {
            final uv = Offset(point.dot(u), point.dot(v));
            final r = Rect.fromPoints(uv, uv);
            textureBounds = textureBounds == null
                ? r
                : textureBounds.expandToInclude(r);
          }
        }
        final edgeShade = identical(geometry, mesh.geometry)
            ? mesh.edgeShades[faceIndex]
            : null;
        Matrix4? edgeShadeTransform;
        if (edgeShade != null) {
          final viewport = Matrix4.identity()
            ..setEntry(0, 0, size.width / 2)
            ..setEntry(1, 1, -size.height / 2)
            ..setEntry(0, 3, size.width / 2)
            ..setEntry(1, 3, size.height / 2);
          edgeShadeTransform =
              viewport * viewProjection * world * edgeShade.basis;
        }
        final pencilShades = <(SurfaceEdgeShade, Matrix4)>[];
        if (identical(geometry, mesh.geometry)) {
          final viewport = Matrix4.identity()
            ..setEntry(0, 0, size.width / 2)
            ..setEntry(1, 1, -size.height / 2)
            ..setEntry(0, 3, size.width / 2)
            ..setEntry(1, 3, size.height / 2);
          for (final shade
              in mesh.pencilShades[faceIndex] ?? <SurfaceEdgeShade>[]) {
            pencilShades.add((
              shade,
              viewport * viewProjection * world * shade.basis,
            ));
          }
        }
        if ((Path()..addPolygon(points, true)).getBounds().overlaps(
          Offset.zero & size,
        )) {
          _viewportMeshIds.add(mesh.id);
        }
        facesToDraw.add(
          _ProjectedFace(
            creaseLines: [
              for (final edge in creases[faceIndex] ?? <MeshEdge>[])
                if (_projectToScreen(
                      world.transformed3(edge.a),
                      viewProjection,
                      size,
                    )
                    case final a?)
                  if (_projectToScreen(
                        world.transformed3(edge.b),
                        viewProjection,
                        size,
                      )
                      case final b?)
                    (a, b, edge.category ?? mesh.edgeCategory),
            ],
            blobShader: blobShader,
            pencilShades: pencilShades,
            pencilOpacity: mesh.pencilOpacity,
            selectionGlow: mesh.selectionGlow,
            selectionColor: mesh.selectionColor,
            edgeShade: edgeShade,
            edgeShadeTransform: edgeShadeTransform,
            appearanceFilter: mesh.appearanceFilter,
            texture: mesh.surfaceTexture,
            faceAtlas: faceAtlas,
            textureTransform: textureTransform,
            textureBounds: textureBounds,
            textureShade: (shade * 255).round().clamp(0, 255),
            points: points,
            color: faceColor,
            depth: depths.reduce((a, b) => a + b) / depths.length,
            isTessellated: isTessellated,
            isWireframe: mesh.material.wireframe,
            opacity: materialOpacity,
            strokeEdges: mesh.material.strokeEdges,
            edgeColor: materialOpacity < 1.0 && mesh.material.strokeEdges
                ? baseColor
                : null,
            gridPositions: motifPositions,
            gridUvs: motifUvs,
            groundPlane: mesh.groundPlane,
            seamless:
                mesh.groundPlane &&
                mesh.material.exactPerFaceColors &&
                !mesh.material.strokeEdges,
          ),
        );
      }
    }
  }

  /// Collect wireframe edges from a mesh's **original** geometry.
  /// Used for tessellated meshes so that the clean wireframe of the actual
  /// object shape is drawn rather than the subdivision lines.
  void _collectWireframeEdges({
    required Mesh mesh,
    required Matrix4 world,
    required Matrix4 view,
    required Matrix4 viewProjection,
    required Camera camera,
    required Size size,
    required List<_ProjectedLine> wireframeEdges,
  }) {
    final isDoubleSided = mesh.material.doubleSided;
    final faces = mesh.geometry.faces;
    final vertices = mesh.geometry.vertices;

    for (final face in faces) {
      if (face.length < 3) continue;

      // Back-face cull using original geometry.
      final worldVerts = <Vector3>[];
      for (final idx in face) {
        final wp = Vector3.copy(vertices[idx]);
        world.transform3(wp);
        worldVerts.add(wp);
      }

      final normal = _faceNormal(worldVerts);
      final faceCenter = Vector3.zero();
      for (final v in worldVerts) {
        faceCenter.add(v);
      }
      faceCenter.scale(1 / worldVerts.length);
      final toCamera = _towardCamera(camera, faceCenter);
      if (normal.dot(toCamera) <= -0.15 && !isDoubleSided) continue;

      // Clip against near plane, then project.
      final clipped = _clipFaceToNearPlane(
        mesh.cropBox?.clip(worldVerts) ?? worldVerts,
        view,
        camera.near,
      );
      if (clipped.length < 3) continue;

      final projected = <Offset>[];
      var valid = true;
      for (final wv in clipped) {
        final p = _projectToScreen(wv, viewProjection, size);
        if (p == null) {
          valid = false;
          break;
        }
        projected.add(p);
      }
      if (!valid || projected.length < 3) continue;

      for (var i = 0; i < projected.length; i++) {
        final j = (i + 1) % projected.length;
        wireframeEdges.add(
          _ProjectedLine(
            start: projected[i],
            end: projected[j],
            paint: Paint(), // paint is ignored; shared strokePaint used
          ),
        );
      }
    }
  }

  GroundOcclusion? _groundOutlineOcclusion(List<Mesh> meshes) {
    for (final mesh in meshes) {
      final occlusion = mesh.groundOcclusion;
      if (occlusion != null) return occlusion;
    }
    return null;
  }

  @override
  bool shouldRepaint(covariant ScenePainter oldDelegate) =>
      oldDelegate._scene != _scene ||
      oldDelegate.debugOptions != debugOptions ||
      oldDelegate.meshEdgeSettings != meshEdgeSettings ||
      oldDelegate.gridMotif != gridMotif ||
      oldDelegate.groundOutlines != groundOutlines ||
      oldDelegate.groundOutlineColor != groundOutlineColor;

  void _drawPlaceholder(Canvas canvas, Size size) {
    final textPainter = TextPainter(
      text: const TextSpan(
        text: 'Add a camera to the scene to begin rendering.',
        style: TextStyle(color: Colors.white70, fontSize: 14),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width * 0.8);

    final offset = Offset(
      (size.width - textPainter.width) / 2,
      (size.height - textPainter.height) / 2,
    );
    textPainter.paint(canvas, offset);
  }
}

/// Orthographic rays are parallel. Using a point-to-eye vector makes lighting
/// and face visibility flip when panning the eye across a wall's plane, even
/// though the view direction and visible side have not changed.
Vector3 _towardCamera(Camera camera, Vector3 point) =>
    camera.projection == ProjectionType.orthographic
    ? -camera.forward
    : ((camera.position - point)..normalize());

/// Compose the local plane basis, camera projection, and viewport into a
/// Canvas homography. Only four corners are checked, not every field polygon.
Matrix4? _planarTransform(
  PlanarTexture batch,
  Matrix4 world,
  Matrix4 view,
  Matrix4 viewProjection,
  double near,
  Size size, {
  bool clippedOrthographicFace = false,
}) {
  final basis = Matrix4.identity()
    ..setColumn(0, Vector4(batch.u.x, batch.u.y, batch.u.z, 0))
    ..setColumn(1, Vector4(batch.v.x, batch.v.y, batch.v.z, 0))
    ..setColumn(3, Vector4(batch.origin.x, batch.origin.y, batch.origin.z, 1));
  final localWorld = world * basis;
  final localView = view * localWorld;
  for (final p in [
    batch.bounds.topLeft,
    batch.bounds.topRight,
    batch.bounds.bottomRight,
    batch.bounds.bottomLeft,
  ]) {
    final cameraPoint = localView.transformed3(Vector3(p.dx, p.dy, 0));
    // Face polygons were already clipped in _collectFaces. An orthographic
    // mapping stays affine across the near plane, so retain its paper texture
    // and let the clipped path mask the invisible portion. Perspective and
    // unclipped ground batches still require every corner in front of near.
    if (!cameraPoint.z.isFinite ||
        (!clippedOrthographicFace && cameraPoint.z > -near)) {
      return null;
    }
  }
  final viewport = Matrix4.identity()
    ..setEntry(0, 0, size.width / 2)
    ..setEntry(1, 1, -size.height / 2)
    ..setEntry(0, 3, size.width / 2)
    ..setEntry(1, 3, size.height / 2);
  return viewport * viewProjection * localWorld;
}

class _ProjectedFace {
  _ProjectedFace({
    this.creaseLines = const [],
    this.blobShader,
    this.pencilShades = const [],
    this.pencilOpacity = .35,
    this.selectionGlow = 0,
    this.selectionColor = Colors.white,
    this.edgeShade,
    this.edgeShadeTransform,
    this.appearanceFilter,
    this.texture,
    this.faceAtlas,
    this.textureTransform,
    this.textureBounds,
    this.textureShade = 255,
    required this.points,
    required this.color,
    required this.depth,
    this.isTessellated = false,
    this.isWireframe = false,
    this.opacity = 1.0,
    this.strokeEdges = true,
    this.edgeColor,
    this.gridPositions,
    this.gridUvs,
    this.groundPlane = false,
    this.seamless = false,
  });

  final ui.Shader? blobShader;
  final List<(Offset, Offset, MeshEdgeCategory)> creaseLines;
  final ColorFilter? appearanceFilter;
  final List<(SurfaceEdgeShade, Matrix4)> pencilShades;
  final double pencilOpacity;
  final double selectionGlow;
  final Color selectionColor;
  final SurfaceEdgeShade? edgeShade;
  final Matrix4? edgeShadeTransform;
  final SurfaceTexture? texture;
  final PlanarTexture? faceAtlas;
  final Matrix4? textureTransform;
  final Rect? textureBounds;
  final int textureShade;
  final bool seamless;
  final List<Offset> points;
  final Color color;
  final double depth;
  final bool groundPlane;

  /// True if this face comes from tessellated (subdivided) geometry.
  /// Tessellated faces skip wireframe stroke to avoid visual clutter.
  final bool isTessellated;

  /// True if the source mesh uses a wireframe material.
  final bool isWireframe;

  /// Fill opacity from the material (1.0 = fully opaque).
  final double opacity;

  /// When false, skip per-face edge strokes (silhouette overlays can replace them).
  final bool strokeEdges;

  /// When non-null, edges are drawn in this colour instead of the default
  /// white stroke.  Used for non-opaque and wireframe faces.
  final Color? edgeColor;

  /// World-locked [GridMotif] triangles, drawn after this face's fill.
  final List<Offset>? gridPositions;
  final List<Offset>? gridUvs;
}

class _ProjectedNormal {
  const _ProjectedNormal({required this.start, required this.end});

  final Offset start;
  final Offset end;
}

class SceneDebugOptions {
  const SceneDebugOptions({
    this.showNormals = false,
    this.wireframeOnly = false,
    this.showTessellationWireframe = false,
    this.enableGrout = false,
    this.showWorldXyPlane = true,
  });

  final bool showNormals;
  final bool wireframeOnly;

  /// When true, the original-geometry wireframe edges of tessellated meshes
  /// are drawn on top of the filled faces. Off by default so tessellated
  /// objects appear clean unless explicitly requested.
  final bool showTessellationWireframe;

  /// When true, tessellated faces are drawn with a hairline same-color stroke
  /// to seal sub-pixel gaps between adjacent triangles. Off by default.
  final bool enableGrout;

  /// When true, draws the world XY plane grid behind the scene.
  final bool showWorldXyPlane;
}

Vector4 _transformPosition(Matrix4 matrix, Vector3 position) {
  final storage = matrix.storage;
  final x = position.x;
  final y = position.y;
  final z = position.z;
  return Vector4(
    storage[0] * x + storage[4] * y + storage[8] * z + storage[12],
    storage[1] * x + storage[5] * y + storage[9] * z + storage[13],
    storage[2] * x + storage[6] * y + storage[10] * z + storage[14],
    storage[3] * x + storage[7] * y + storage[11] * z + storage[15],
  );
}

Vector3 _faceNormal(List<Vector3> vertices) {
  final a = vertices[0];
  final b = vertices[1];
  final c = vertices[2];
  final edge1 = b - a;
  final edge2 = c - a;
  final normal = edge1.cross(edge2);
  if (normal.length2 == 0) {
    return Vector3.zero();
  }
  return normal.normalized();
}

/// Sutherland-Hodgman clip of a world-space polygon against the camera near
/// plane.  Returns the clipped vertices in world space (empty if the entire
/// face is behind the near plane).
///
/// Camera convention: looks along -Z, so objects in front have
/// cameraSpace.z < 0 and the near plane sits at z = -[nearDist].
List<Vector3> _clipFaceToNearPlane(
  List<Vector3> worldVertices,
  Matrix4 view,
  double nearDist,
) {
  final cameraZs = <double>[];
  for (final v in worldVertices) {
    final cs = Vector3.copy(v);
    view.transform3(cs);
    cameraZs.add(cs.z);
  }

  final output = <Vector3>[];
  final n = worldVertices.length;
  final planeZ = -nearDist;

  for (var i = 0; i < n; i++) {
    final j = (i + 1) % n;
    final zA = cameraZs[i];
    final zB = cameraZs[j];
    final a = worldVertices[i];
    final b = worldVertices[j];

    final aInside = zA <= planeZ;
    final bInside = zB <= planeZ;

    if (aInside && bInside) {
      output.add(b);
    } else if (aInside) {
      final t = (planeZ - zA) / (zB - zA);
      output.add(a + (b - a) * t);
    } else if (bInside) {
      final t = (planeZ - zA) / (zB - zA);
      output.add(a + (b - a) * t);
      output.add(b);
    }
  }

  return output;
}

double _shadeForFace(
  Vector3 normal,
  List<DirectionalLight> lights,
  double globalIllumination,
) {
  if (normal.length2 == 0) {
    return globalIllumination.clamp(0.0, 1.0);
  }

  final normalizedNormal = normal.normalized();
  var lightContribution = 0.0;

  for (final light in lights) {
    final dir = (-light.direction).normalized();
    final intensity = math.max(0, normalizedNormal.dot(dir)) * light.intensity;
    lightContribution += intensity;
  }

  return (globalIllumination + lightContribution).clamp(0.0, 1.0);
}

Color _applyLighting(Color base, double factor) {
  final r = (base.red * factor).clamp(0, 255).toInt();
  final g = (base.green * factor).clamp(0, 255).toInt();
  final b = (base.blue * factor).clamp(0, 255).toInt();
  return Color.fromARGB(base.alpha, r, g, b);
}

Offset? _projectToScreen(Vector3 worldPos, Matrix4 mvp, Size size) {
  final clip = _transformPosition(mvp, worldPos);
  // Reject vertices behind the camera (clip.w < 0) or on the camera plane.
  // The perspective matrix maps w = -cameraZ, so objects behind the camera
  // produce negative w, which would invert NDC and create twisted faces.
  if (!_vector4IsFinite(clip) || clip.w < 1e-3) {
    return null;
  }
  final ndcX = clip.x / clip.w;
  final ndcY = clip.y / clip.w;
  if (!ndcX.isFinite || !ndcY.isFinite) {
    return null;
  }
  final screenX = (ndcX * 0.5 + 0.5) * size.width;
  final screenY = (1 - (ndcY * 0.5 + 0.5)) * size.height;
  if (!screenX.isFinite || !screenY.isFinite) {
    return null;
  }
  return Offset(screenX, screenY);
}

void _drawArrowHead(Canvas canvas, Offset start, Offset end, Paint paint) {
  const double arrowSize = 6;
  final direction = (end - start);
  if (direction.distanceSquared == 0) return;
  final angle = math.atan2(direction.dy, direction.dx);
  final path = Path()
    ..moveTo(end.dx, end.dy)
    ..lineTo(
      end.dx - arrowSize * math.cos(angle - math.pi / 6),
      end.dy - arrowSize * math.sin(angle - math.pi / 6),
    )
    ..moveTo(end.dx, end.dy)
    ..lineTo(
      end.dx - arrowSize * math.cos(angle + math.pi / 6),
      end.dy - arrowSize * math.sin(angle + math.pi / 6),
    );
  canvas.drawPath(path, paint);
}

void _drawGrid(Canvas canvas, Size size, Matrix4 viewProjection) {
  const extent = 500.0;
  const spacing = 100.0;
  final lines = <_ProjectedLine>[];
  final basePaint = Paint()
    ..style = PaintingStyle.stroke
    ..color = Colors.white12
    ..strokeWidth = 0.8;
  final axisPaintX = Paint()
    ..style = PaintingStyle.stroke
    ..color = Colors.lightBlueAccent.withOpacity(0.4)
    ..strokeWidth = 1.2;
  final axisPaintY = Paint()
    ..style = PaintingStyle.stroke
    ..color = Colors.pinkAccent.withOpacity(0.5)
    ..strokeWidth = 1.8;

  for (double x = -extent; x <= extent; x += spacing) {
    final start = _projectToScreen(
      Vector3(x, -extent, 0),
      viewProjection,
      size,
    );
    final end = _projectToScreen(Vector3(x, extent, 0), viewProjection, size);
    if (start != null && end != null) {
      final paint = x.abs() < 1e-3 ? axisPaintX : basePaint;
      lines.add(_ProjectedLine(start: start, end: end, paint: paint));
    }
  }

  for (double y = -extent; y <= extent; y += spacing) {
    final start = _projectToScreen(
      Vector3(-extent, y, 0),
      viewProjection,
      size,
    );
    final end = _projectToScreen(Vector3(extent, y, 0), viewProjection, size);
    if (start != null && end != null) {
      final paint = y.abs() < 1e-3 ? axisPaintY : basePaint;
      lines.add(_ProjectedLine(start: start, end: end, paint: paint));
    }
  }

  for (final line in lines) {
    canvas.drawLine(line.start, line.end, line.paint);
  }
}

bool _vector4IsFinite(Vector4 value) {
  return value.x.isFinite &&
      value.y.isFinite &&
      value.z.isFinite &&
      value.w.isFinite;
}

class _ProjectedLine {
  _ProjectedLine({required this.start, required this.end, required this.paint});

  final Offset start;
  final Offset end;
  final Paint paint;
}
