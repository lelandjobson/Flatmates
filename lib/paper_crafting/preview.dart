import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3, Matrix4;
import '../geometry/geometry.dart' show Geometry, MaterialModel;
import '../rendering/mesh.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import '../rendering/lights.dart';
import '../rendering/gpu/gpu_scene_view.dart';
import '../rendering/gpu/renderer_controller.dart';
import '../room_builder/model.dart';
import '../room_builder/presentation.dart';
import 'catalog.dart';
import 'fold_graph.dart';
import 'assembly_slots.dart';

class CraftPreview extends StatefulWidget {
  const CraftPreview({
    super.key,
    required this.kind,
    this.colors = const ['white'],
    this.orbit = false,
    this.contentRevision,
  });
  final String kind;
  final List<String> colors;
  final bool orbit;
  final int? contentRevision;
  @override
  State<CraftPreview> createState() => _CraftPreviewState();
}

class _CraftPreviewState extends State<CraftPreview> {
  final scene = Scene(globalIllumination: .6);
  final renderer = SceneRendererController();
  double yaw = -.75, pitch = .6, radius = .5;
  Vector3 target = Vector3.zero();
  @override
  void initState() {
    super.initState();
    rebuild();
  }

  @override
  void didUpdateWidget(CraftPreview old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind ||
        old.contentRevision != widget.contentRevision ||
        old.colors.join() != widget.colors.join()) {
      rebuild();
    }
  }

  void rebuild() {
    final item = RoomItem.craft(widget.kind, widget.contentRevision);
    final region = rectangle(item.size.width, item.size.height);
    final entity = RoomEntity(
      item,
      CraftObject(
        id: 'preview',
        planeId: 'preview',
        kind: CraftKind.solidVolume,
        region: region,
      ),
      groundFrame('preview'),
    );
    final meshes = itemMeshes(entity);
    for (var i = 0; i < meshes.length; i++) {
      meshes[i].material = MaterialModel(
        color:
            paperColors[assemblyPartColor(
              widget.kind,
              meshes[i].id.substring(entity.id.length + 1),
              widget.colors,
              widget.contentRevision,
            )]!,
        doubleSided: true,
        strokeEdges: false,
      );
    }
    scene.setMeshes(meshes);
    scene.setLights([
      DirectionalLight(
        color: Colors.white,
        intensity: .6,
        direction: Vector3(-1, -2, -1),
      ),
    ]);
    radius = math.max(item.size.longestSide, item.height) * .85;
    target = Vector3(
      item.size.width / 2,
      item.height / 2,
      -item.size.height / 2,
    );
    pose();
  }

  void pose() {
    scene.camera = Camera(
      name: 'assembly',
      position:
          target +
          Vector3(
                math.sin(yaw) * math.cos(pitch),
                math.sin(pitch),
                math.cos(yaw) * math.cos(pitch),
              ) *
              4,
      target: target,
      projection: ProjectionType.orthographic,
      orthographicScale: radius,
      near: .01,
    );
  }

  @override
  void dispose() {
    renderer.dispose();
    scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: widget.orbit
          ? (d) {
              yaw -= d.delta.dx * .02;
              pitch = (pitch + d.delta.dy * .015).clamp(-1.2, 1.2);
              pose();
            }
          : null,
      child: GpuSceneView(
        fallback: const Center(child: Icon(Icons.error_outline)),
        scene: scene,
        controller: renderer,
      ),
    ),
  );
}

class _FoldMesh extends Mesh {
  _FoldMesh({
    required super.id,
    required super.name,
    required super.geometry,
    required super.material,
  });
  Matrix4 pose = Matrix4.identity();
  @override
  Matrix4 get transformMatrix => pose;
}

class PatternFoldPreview extends StatefulWidget {
  const PatternFoldPreview({
    super.key,
    required this.definition,
    required this.color,
    required this.onDone,
    this.progress,
  });
  final CraftDefinition definition;
  final String color;
  final VoidCallback onDone;
  final double? progress;
  @override
  State<PatternFoldPreview> createState() => _PatternFoldPreviewState();
}

class _PatternFoldPreviewState extends State<PatternFoldPreview>
    with SingleTickerProviderStateMixin {
  final scene = Scene(globalIllumination: .7);
  final renderer = SceneRendererController();
  late final AnimationController motion;
  final faces = <_FoldMesh>[];
  @override
  void initState() {
    super.initState();
    final d = widget.definition;
    for (final (i, r) in d.faceRegions.indexed) {
      faces.add(
        _FoldMesh(
          id: '$i',
          name: d.label,
          geometry: Geometry(
            id: '$i',
            name: d.label,
            vertices: [
              for (final t in r.triangles)
                for (final p in t) Vector3(p.dx, p.dy, 0),
            ],
            faces: [
              for (var j = 0; j < r.triangles.length; j++)
                [j * 3, j * 3 + 1, j * 3 + 2],
            ],
            colorSeed: 0,
          ),
          material: MaterialModel(
            color: paperColors[widget.color]!,
            doubleSided: true,
            strokeEdges: true,
          ),
        ),
      );
    }
    scene.setMeshes(faces);
    final b = d.outline.bounds;
    final center = Vector3(b.center.dx, b.center.dy, 0);
    scene.camera = Camera(
      name: 'fold',
      position: center + Vector3(30, -45, 160),
      target: center,
      up: Vector3(0, -1, 0),
      projection: ProjectionType.orthographic,
      orthographicScale: b.longestSide * .7,
    );
    scene.setLights([
      DirectionalLight(
        color: Colors.white,
        intensity: .5,
        direction: Vector3(-1, 1, -2),
      ),
    ]);
    motion =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 520),
          )
          ..addListener(pose)
          ..addStatusListener((s) {
            if (s == AnimationStatus.completed) widget.onDone();
          });
    pose();
    renderer.addListener(startWhenReady);
    WidgetsBinding.instance.addPostFrameCallback((_) => startWhenReady());
  }

  void startWhenReady() {
    if (widget.progress != null ||
        !mounted ||
        motion.isAnimating ||
        motion.value > 0 ||
        (renderer.active != SceneBackend.gpu && renderer.failure == null)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !motion.isAnimating && motion.value == 0) motion.forward();
    });
  }

  @override
  void didUpdateWidget(PatternFoldPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress != widget.progress) pose();
  }

  void pose() {
    final poses = FoldGraph(
      widget.definition,
    ).pose(widget.progress ?? motion.value);
    for (var i = 0; i < faces.length; i++) {
      faces[i].pose = poses[i] ?? Matrix4.identity();
    }
    scene.notifyListeners();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    renderer.removeListener(startWhenReady);
    motion.dispose();
    renderer.dispose();
    scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Transform.scale(
    scale: 1,
    child: GpuSceneView(
      fallback: const Center(child: Icon(Icons.error_outline)),
      scene: scene,
      controller: renderer,
    ),
  );
}
