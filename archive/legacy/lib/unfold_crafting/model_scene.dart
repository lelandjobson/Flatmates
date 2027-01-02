import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3, Matrix4;

import '../geometry/geometry.dart';
import '../rendering/gpu/gpu_scene_view.dart';
import '../rendering/gpu/renderer_controller.dart';
import '../rendering/lights.dart';
import '../rendering/mesh.dart';
import '../rendering/scene/scene.dart';
import 'model.dart';
import 'painter.dart';
import 'session.dart';
import 'settings.dart';
import 'breakaway.dart';
import 'peel.dart';

class _PeelMesh extends Mesh {
  _PeelMesh({
    required super.id,
    required super.name,
    required super.geometry,
    required super.material,
    super.creaseEdges,
    super.edgeCategory,
  });
  PeelTransform? peel;
  @override
  Matrix4 get transformMatrix {
    final pose = peel;
    return pose == null
        ? super.transformMatrix
        : super.transformMatrix *
              Matrix4.compose(pose.translation, pose.rotation, Vector3.all(1));
  }
}

typedef UnfoldSceneBuilder =
    Widget Function(Scene scene, SceneRendererController renderer);

/// Persistent GPU geometry. Orbit changes only the camera; selection changes
/// material uniforms and visibility, never re-triangulates the furniture.
class UnfoldModelScene {
  UnfoldModelScene(this.model) {
    source.setLights([
      DirectionalLight(
        color: Colors.white,
        intensity: .65,
        direction: Vector3(-1, -2, -1),
      ),
    ]);
    for (final face in model.faces) {
      faces[face.id] = _PeelMesh(
        id: face.id,
        name: face.id,
        geometry: Geometry(
          id: face.id,
          name: face.id,
          colorSeed: 0,
          vertices: face.vertices,
          faces: [List.generate(face.vertices.length, (i) => i)],
        ),
        material: baseMaterial,
        creaseEdges: true,
        edgeCategory: MeshEdgeCategory.furniture,
      );
      for (final p in face.vertices) {
        final key = _vertexKey(p);
        ghosts.putIfAbsent(
          key,
          () => Mesh(
            id: 'ghost/$key',
            name: 'Ghost vertex',
            geometry: ghostGeometry,
            material: const MaterialModel(
              color: unfoldPaper,
              strokeEdges: false,
            ),
            position: p,
            gpuUnlit: true,
            castsShadow: false,
          ),
        );
      }
      for (var i = 0; i < face.vertices.length; i++) {
        final a = face.vertices[i],
            b = face.vertices[(i + 1) % face.vertices.length];
        final key = _edgeKey(a, b);
        ghostEdges.putIfAbsent(key, () {
          final solid = _edgeGeometry(key, a, b, false);
          _solidEdges[key] = solid;
          _dashedEdges[key] = _edgeGeometry(key, a, b, true);
          return Mesh(
            id: 'ghost-edge/$key',
            name: 'Ghost edge',
            geometry: solid,
            material: const MaterialModel(
              color: unfoldPaper,
              doubleSided: true,
              strokeEdges: false,
            ),
            gpuUnlit: true,
            gpuLineWidth: 1.1,
            castsShadow: false,
          );
        });
      }
    }
    _faceGeometry.addAll({
      for (final entry in faces.entries) entry.key: entry.value.geometry,
    });
    source.setMeshes(faces.values);
  }
  final UnfoldModel model;
  final source = Scene(globalIllumination: .4);
  final faces = <String, _PeelMesh>{};
  final ghosts = <String, Mesh>{},
      ghostEdges = <String, Mesh>{},
      folds = <String, Mesh>{};
  final _solidEdges = <String, Geometry>{}, _dashedEdges = <String, Geometry>{};
  final _faceGeometry = <String, Geometry>{};
  static const baseMaterial = MaterialModel(
    color: Color(0xffd8d0b7),
    doubleSided: true,
    strokeEdges: false,
  );
  static const selectedMaterial = MaterialModel(
    color: Colors.white,
    doubleSided: true,
    strokeEdges: false,
  );
  static String _vertexKey(Vector3 p) =>
      '${p.x.toStringAsFixed(5)}/${p.y.toStringAsFixed(5)}/${p.z.toStringAsFixed(5)}';
  static String _edgeKey(Vector3 a, Vector3 b) {
    final keys = [_vertexKey(a), _vertexKey(b)]..sort();
    return keys.join('|');
  }

  static Geometry _edgeGeometry(String key, Vector3 a, Vector3 b, bool dashed) {
    final vertices = <Vector3>[], segments = <List<int>>[];
    final count = dashed ? ((b - a).length / 2).ceil().clamp(2, 64) : 1;
    for (var i = 0; i < count; i++) {
      segments.add([vertices.length, vertices.length + 1]);
      vertices.addAll([
        a + (b - a) * (i / count),
        a + (b - a) * ((i + (dashed ? .55 : 1)) / count),
      ]);
    }
    return Geometry(
      id: 'ghost-edge/$key/$dashed',
      name: 'Ghost edge',
      colorSeed: 0,
      vertices: vertices,
      faces: segments,
    );
  }

  static final ghostGeometry = Geometry(
    id: 'unfold-vertex',
    name: 'Ghost vertex',
    colorSeed: 0,
    vertices: [
      Vector3(1, 0, 0),
      Vector3(-1, 0, 0),
      Vector3(0, 1, 0),
      Vector3(0, -1, 0),
      Vector3(0, 0, 1),
      Vector3(0, 0, -1),
    ],
    faces: [
      [0, 2, 4],
      [2, 1, 4],
      [1, 3, 4],
      [3, 0, 4],
      [2, 0, 5],
      [1, 2, 5],
      [3, 1, 5],
      [0, 3, 5],
    ],
  );

  void sync(
    UnfoldSession session,
    ModelCamera camera,
    Size size, {
    Set<String> hidden = const {},
    List<UnfoldPattern> seams = const [],
    bool showComplete = false,
    List<BreakawayPiece> breakaways = const [],
    double breakawayProgress = 0,
    Map<String, double>? faceOpacities,
    PeelFrame peelFrame = const PeelFrame(),
    String? hoveredFace,
    double hoverAmount = 1,
  }) {
    if (size.isEmpty) return;
    final removed = session.unloaded;
    final opacities = showComplete
        ? <String, double>{}
        : faceOpacities ?? session.faceOpacities;
    for (final entry in faces.entries) {
      final color = entry.key == session.cursorFace
          ? selectedMaterial.color
          : session.selectedFaces.contains(entry.key)
          ? unfoldSelected
          : baseMaterial.color;
      entry.value
        ..geometry = _faceGeometry[entry.key]!
        ..peel = showComplete ? null : peelFrame.transforms[entry.key]
        ..position.setZero()
        ..visible =
            !hidden.contains(entry.key) &&
            (opacities[entry.key] ?? 1) > 0 &&
            (showComplete || !removed.contains(entry.key))
        ..material = MaterialModel(
          color: entry.key == hoveredFace
              ? Color.lerp(color, unfoldHover, hoverAmount.clamp(0.0, 1.0))!
              : color,
          doubleSided: true,
          strokeEdges: false,
          opacity: opacities[entry.key] ?? 1,
        );
    }
    for (final piece in breakaways) {
      for (final face in piece.pattern.faces) {
        faces[face.id]!
          ..visible = breakawayProgress < 1
          ..peel = piece.unfold ? null : piece.initialPose.transforms[face.id]
          ..position.setFrom(
            piece.unfold
                ? Vector3.zero()
                : piece.direction * piece.distance(breakawayProgress),
          )
          ..geometry = piece.unfold
              ? Geometry(
                  id: face.id,
                  name: face.id,
                  colorSeed: 0,
                  vertices: piece.vertices(face, breakawayProgress),
                  faces: [List.generate(face.ring.length, (i) => i)],
                )
              : _faceGeometry[face.id]!
          ..material = MaterialModel(
            color: baseMaterial.color,
            opacity:
                piece.opacity(breakawayProgress) *
                (piece.initialOpacities[face.id] ?? 1),
            doubleSided: true,
            strokeEdges: false,
          );
      }
    }
    final ghostDistances = session.currentFace == null
        ? null
        : session.graph.distances(session.currentFace!);
    bool ghostVisible(SourceFace face) =>
        removed.contains(face.id) &&
        (ghostDistances == null ||
            (ghostDistances[face.id] ?? session.settings.focusRange) <
                session.settings.focusRange);
    final ghostAmounts = <String, double>{}, edgeAmounts = <String, double>{};
    if (!showComplete) {
      for (final face in model.faces.where(ghostVisible)) {
        final opacity = opacities[face.id] ?? 1;
        for (var i = 0; i < face.vertices.length; i++) {
          final vertex = _vertexKey(face.vertices[i]);
          final edge = _edgeKey(
            face.vertices[i],
            face.vertices[(i + 1) % face.vertices.length],
          );
          if (opacity > (ghostAmounts[vertex] ?? 0)) {
            ghostAmounts[vertex] = opacity;
          }
          if (opacity > (edgeAmounts[edge] ?? 0)) edgeAmounts[edge] = opacity;
        }
      }
    }
    final settings = session.settings;
    final radius = settings.ghostVertexSize / 2 / camera.scale(model, size);
    for (final entry in ghosts.entries) {
      entry.value
        ..visible =
            ghostAmounts.containsKey(entry.key) &&
            settings.ghostVertices &&
            settings.ghostOpacity > 0
        ..scale.setValues(radius, radius, radius)
        ..material = MaterialModel(
          color: ghostToneColor(settings.ghostVertexTone),
          opacity: settings.ghostOpacity * (ghostAmounts[entry.key] ?? 0),
          strokeEdges: false,
        );
    }
    for (final entry in ghostEdges.entries) {
      entry.value
        ..visible =
            settings.ghostEdges &&
            settings.ghostEdgeOpacity > 0 &&
            edgeAmounts.containsKey(entry.key)
        ..geometry = (settings.ghostEdgeStyle == GhostEdgeStyle.solid
            ? _solidEdges
            : _dashedEdges)[entry.key]!
        ..gpuLineWidth = settings.ghostEdgeWidth / camera.scale(model, size)
        ..material = MaterialModel(
          color: ghostToneColor(settings.ghostEdgeTone),
          opacity: settings.ghostEdgeOpacity * (edgeAmounts[entry.key] ?? 0),
          doubleSided: true,
          strokeEdges: false,
        );
    }
    for (final mesh in folds.values) {
      mesh.visible = false;
    }
    for (final pattern in seams) {
      for (final hinge in pattern.hinges) {
        final id = 'fold/${hinge.a}/${hinge.edgeA}';
        folds.putIfAbsent(id, () {
          final face = model.byId[hinge.a]!;
          final a = face.vertices[hinge.edgeA],
              b = face.vertices[(hinge.edgeA + 1) % face.vertices.length];
          final offset = face.normal * .015;
          final vertices = <Vector3>[], segments = <List<int>>[];
          final count = ((b - a).length / 1.5).ceil().clamp(2, 40);
          for (var i = 0; i < count; i++) {
            segments.add([vertices.length, vertices.length + 1]);
            vertices.addAll([
              a + (b - a) * (i / count) + offset,
              a + (b - a) * ((i + .45) / count) + offset,
            ]);
          }
          return Mesh(
            id: id,
            name: 'Fold',
            geometry: Geometry(
              id: id,
              name: id,
              colorSeed: 0,
              vertices: vertices,
              faces: segments,
            ),
            material: const MaterialModel(
              color: unfoldBackground,
              doubleSided: true,
              strokeEdges: false,
            ),
            gpuUnlit: true,
            gpuLineWidth: 1.4,
            castsShadow: false,
          );
        }).visible = !hidden.contains(hinge.a) && !removed.contains(hinge.a);
      }
    }
    // These share the model's depth buffer. They never bypass an occluding face.
    source.gpuOverlays = [
      ...ghosts.values,
      ...ghostEdges.values,
      ...folds.values,
    ];
    source.camera = camera.sceneCamera(model, size);
  }

  void dispose() => source.dispose();
}

class UnfoldModelView extends StatefulWidget {
  const UnfoldModelView({
    super.key,
    required this.session,
    required this.camera,
    this.hidden = const {},
    this.seams = const [],
    this.showComplete = false,
    this.breakaways = const [],
    this.breakawayProgress = 0,
    this.sceneBuilder,
    this.faceOpacities,
    this.peelFrame = const PeelFrame(),
    this.hoveredFace,
    this.hoverAmount = 1,
  });
  final UnfoldSession session;
  final ModelCamera camera;
  final Set<String> hidden;
  final List<UnfoldPattern> seams;
  final bool showComplete;
  final List<BreakawayPiece> breakaways;
  final double breakawayProgress;
  final Map<String, double>? faceOpacities;
  final PeelFrame peelFrame;
  Map<String, List<Vector3>> get faceVertices =>
      peelFrame.vertices(session.model);
  final String? hoveredFace;
  final double hoverAmount;

  /// Headless tests can inspect the source scene without starting a GPU device.
  final UnfoldSceneBuilder? sceneBuilder;
  @override
  State<UnfoldModelView> createState() => _UnfoldModelViewState();
}

class _UnfoldModelViewState extends State<UnfoldModelView> {
  late UnfoldModelScene model;
  late final SceneRendererController renderer;
  int retry = 0;
  @override
  void initState() {
    super.initState();
    model = UnfoldModelScene(widget.session.model);
    renderer = SceneRendererController(backend: SceneBackend.gpu)
      ..updateMeshEdges(
        const MeshEdgeSettings(width: .8, color: Color(0xff726c5f)),
      );
  }

  @override
  void didUpdateWidget(UnfoldModelView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.model != widget.session.model) {
      final old = model;
      model = UnfoldModelScene(widget.session.model);
      // GpuSceneView detaches from the old source during its own update.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      model.sync(
        widget.session,
        widget.camera,
        constraints.biggest,
        hidden: widget.hidden,
        seams: widget.seams,
        showComplete: widget.showComplete,
        breakaways: widget.breakaways,
        breakawayProgress: widget.breakawayProgress,
        faceOpacities: widget.faceOpacities,
        peelFrame: widget.peelFrame,
        hoveredFace: widget.hoveredFace,
        hoverAmount: widget.hoverAmount,
      );
      if (widget.sceneBuilder case final builder?) {
        return builder(model.source, renderer);
      }
      return GpuSceneView(
        key: ValueKey(retry),
        scene: model.source,
        controller: renderer,
        // Never silently resume the painter responsible for incorrect draw order.
        fallback: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '3D renderer unavailable',
                style: TextStyle(color: unfoldAccent),
              ),
              IconButton(
                tooltip: 'Retry 3D renderer',
                onPressed: () => setState(() => retry++),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
      );
    },
  );
  @override
  void dispose() {
    model.dispose();
    renderer.dispose();
    super.dispose();
  }
}
