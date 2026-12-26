import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3, Matrix4;
import '../geometry/geometry.dart' show Geometry, MaterialModel;
import '../rendering/mesh.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import '../rendering/lights.dart';
import '../rendering/scene_view.dart';
import '../rendering/gpu/renderer_controller.dart';
import '../room_builder/model.dart';
import '../room_builder/presentation.dart';
import 'catalog.dart';

class CraftPreview extends StatefulWidget {
  const CraftPreview({
    super.key,
    required this.kind,
    this.colors = const ['white'],
    this.orbit = false,
  });
  final String kind;
  final List<String> colors;
  final bool orbit;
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
    if (old.kind != widget.kind || old.colors.join() != widget.colors.join()) {
      rebuild();
    }
  }

  void rebuild() {
    final item =
        RoomItem.values.where((i) => i.name == widget.kind).firstOrNull ??
        RoomItem.pillow;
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
        color: paperColors[widget.colors[i % widget.colors.length]]!,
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
      child: SceneView(
        scene: scene,
        renderer: renderer,
        useFallbackWhileLoading: true,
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
  });
  final CraftDefinition definition;
  final String color;
  final VoidCallback onDone;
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
    for (final (i, r) in d.faces.indexed) {
      faces.add(
        _FoldMesh(
          id: '$i',
          name: d.label,
          geometry: Geometry(
            id: '$i',
            name: d.label,
            vertices: [
              Vector3(r.left, r.top, 0),
              Vector3(r.right, r.top, 0),
              Vector3(r.right, r.bottom, 0),
              Vector3(r.left, r.bottom, 0),
            ],
            faces: const [
              [0, 1, 2, 3],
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
    renderer.addListener(startWhenReady);
    WidgetsBinding.instance.addPostFrameCallback((_) => startWhenReady());
  }

  void startWhenReady() {
    if (!mounted ||
        motion.isAnimating ||
        motion.value > 0 ||
        (renderer.active != SceneBackend.gpu && renderer.failure == null)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !motion.isAnimating && motion.value == 0) motion.forward();
    });
  }

  Matrix4 hinge(Vector3 at, double angle, bool x) => Matrix4.identity()
    ..translateByVector3(at)
    ..multiply(x ? Matrix4.rotationX(angle) : Matrix4.rotationY(angle))
    ..translateByVector3(-at);
  void pose() {
    final (w, h, d) = widget.definition.dimensions!;
    final angle =
        Curves.easeOutCubic.transform((motion.value / .75).clamp(0, 1)) *
        math.pi /
        2;
    if (faces.length > 1) {
      faces[1].pose = hinge(Vector3(d, d, 0), angle, false);
      faces[2].pose = hinge(Vector3(d + w, d, 0), -angle, false);
      faces[3].pose = hinge(Vector3(d, d, 0), -angle, true);
      faces[4].pose = hinge(Vector3(d, d + h, 0), angle, true);
      faces[5].pose =
          faces[4].pose * hinge(Vector3(d, h + 2 * d, 0), angle, true);
    }
    scene.notifyListeners();
    setState(() {});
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
    scale: motion.value < .75
        ? 1
        : (1 - (motion.value - .75) * 3.6).clamp(.1, 1),
    child: SceneView(
      scene: scene,
      renderer: renderer,
      useFallbackWhileLoading: true,
    ),
  );
}
