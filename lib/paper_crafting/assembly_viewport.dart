import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../geometry/geometry.dart' show MaterialModel;
import '../rendering/lights.dart';
import '../rendering/mesh.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import '../rendering/scene/scene_hit_tester.dart';
import '../rendering/gpu/gpu_scene_view.dart';
import '../rendering/gpu/renderer_controller.dart';
import '../room_builder/model.dart';
import '../room_builder/presentation.dart';
import '../room_builder/ui_theme.dart';
import 'model.dart';
import 'catalog.dart';
import 'craft_icon.dart';
import 'assembly_slots.dart';
import 'engine.dart';

enum AssemblyViewTool { select, orbit, pan, move }

class AssemblyViewport extends StatefulWidget {
  const AssemblyViewport({
    super.key,
    required this.node,
    required this.layout,
    this.hoverSlot,
    this.hoverItem,
    this.selectedSlot,
    this.tool,
    this.onSlot,
    this.onMove,
    this.onRemove,
  });
  final CraftNode node;
  final CraftSpace layout;
  final String? hoverSlot, selectedSlot;
  final CraftItem? hoverItem;
  final AssemblyViewTool? tool;
  final ValueChanged<String?>? onSlot;
  final void Function(String from, String to)? onMove;
  final ValueChanged<String>? onRemove;
  @override
  State<AssemblyViewport> createState() => AssemblyViewportState();
}

class AssemblyViewportState extends State<AssemblyViewport> {
  final scene = Scene(globalIllumination: .65);
  final renderer = SceneRendererController(backend: SceneBackend.gpu);
  int rendererAttempt = 0;
  List<Mesh> meshes = [];
  Size viewport = Size.zero;
  double yaw = -.75, pitch = .6, radius = .5;
  Vector3 target = Vector3.zero();
  double startRadius = .5;
  String _appearance = '';
  String? dragging;
  Offset? dragPosition;
  @override
  void initState() {
    super.initState();
    rebuild(resetCamera: true);
  }

  @override
  void didUpdateWidget(AssemblyViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = appearance();
    if (next != _appearance) {
      rebuild(resetCamera: oldWidget.node.definition != widget.node.definition);
    }
  }

  String appearance() =>
      '${widget.node.definition}/${widget.node.attachments}/${widget.selectedSlot}/${widget.hoverSlot}/${widget.hoverItem?.key}/'
      '${widget.node.attachments.values.map((id) => widget.layout.node(id)?.item?.key).join(';')}';

  String path(Mesh mesh) => assemblyComponentPath(
    widget.node.definition,
    mesh.id.substring('assembly/'.length),
    widget.node.contentRevision,
  );
  String slot(Mesh mesh) => path(mesh).split('/').first;
  void rebuild({bool resetCamera = false}) {
    _appearance = appearance();
    final item = RoomItem.craft(
      widget.node.definition,
      widget.node.contentRevision,
    );
    final entity = RoomEntity(
      item,
      CraftObject(
        id: 'assembly',
        planeId: 'assembly',
        kind: CraftKind.solidVolume,
        region: rectangle(item.size.width, item.size.height),
      ),
      groundFrame('assembly'),
    );
    meshes = itemMeshes(entity);
    for (final mesh in meshes) {
      final slotId = slot(mesh);
      final child = widget.layout.node(widget.node.attachments[slotId] ?? '');
      final hovered = widget.hoverSlot == slotId && widget.hoverItem != null;
      final value = hovered ? widget.hoverItem : child?.item;
      final childPath = path(mesh).contains('/')
          ? path(mesh).substring(slotId.length + 1)
          : 'body';
      final color = value == null
          ? const Color(0xff85939a)
          : paperColors[assemblyPartColor(
              value.kind,
              childPath,
              value.colors,
              value.contentRevision,
            )]!;
      mesh.material = MaterialModel(
        color: widget.selectedSlot == slotId
            ? Color.lerp(color, Colors.white, .4)!
            : color,
        opacity: value == null
            ? .18
            : hovered
            ? .8
            : 1,
        doubleSided: true,
        strokeEdges: true,
      );
    }
    scene.setMeshes(meshes);
    scene.setLights([
      DirectionalLight(
        color: Colors.white,
        intensity: .65,
        direction: Vector3(-1, -2, -1),
      ),
    ]);
    if (resetCamera) {
      radius = math.max(item.size.longestSide, item.height) * .85;
      target = Vector3(
        item.size.width / 2,
        item.height / 2,
        -item.size.height / 2,
      );
    }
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

  String? nearestSlot(Offset global, String kind, {String? excluding}) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final local = box.globalToLocal(global);
    if (!(Offset.zero & box.size).contains(local)) return null;
    final candidates =
        assemblySlots(
          widget.node.definition,
          widget.node.contentRevision,
        ).where(
          (s) =>
              s.kind == kind &&
              (!widget.node.attachments.containsKey(s.id) || s.id == excluding),
        );
    final validIds = candidates.map((s) => s.id).toSet();
    final direct = SceneHitTester(
      scene: scene,
      camera: scene.camera!,
      viewportSize: viewport,
    ).hitTestAll(local, includeMesh: (mesh) => validIds.contains(slot(mesh)));
    if (direct.isNotEmpty) {
      return slot(meshes.firstWhere((m) => m.id == direct.first.meshId));
    }
    String? best;
    var bestDistance = double.infinity, bestDepth = double.infinity;
    for (final candidate in candidates) {
      for (final mesh in meshes.where((m) => slot(m) == candidate.id)) {
        final vertices = mesh.geometry.vertices
            .map((p) => mesh.transformMatrix.transformed3(p))
            .toList();
        final center =
            vertices.fold<Vector3>(Vector3.zero(), (a, b) => a + b) /
            vertices.length.toDouble();
        final projected = scene.camera!.projectToScreen(center, viewport);
        if (projected == null) continue;
        final distance = (projected - local).distanceSquared;
        final depth = (center - scene.camera!.position).length2;
        if (distance < bestDistance - 1e-8 ||
            ((distance - bestDistance).abs() < 1e-8 && depth < bestDepth)) {
          bestDepth = depth;
          best = candidate.id;
          bestDistance = distance;
        }
      }
    }
    return best;
  }

  String? hit(Offset at) {
    final hits =
        SceneHitTester(
          scene: scene,
          camera: scene.camera!,
          viewportSize: viewport,
        ).hitTestAll(
          at,
          includeMesh: (mesh) =>
              widget.tool != AssemblyViewTool.select ||
              widget.node.attachments.containsKey(slot(mesh)),
        );
    return hits.isEmpty
        ? null
        : hits.first.meshId.substring('assembly/'.length).split('/').first;
  }

  @override
  void dispose() {
    renderer.dispose();
    scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: LayoutBuilder(
      builder: (context, c) {
        viewport = c.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: widget.tool == null
              ? null
              : (d) {
                  final target = hit(d.localPosition);
                  if (widget.tool == AssemblyViewTool.move &&
                      widget.selectedSlot != null &&
                      target != null) {
                    widget.onMove?.call(widget.selectedSlot!, target);
                  } else {
                    widget.onSlot?.call(target);
                  }
                },
          onDoubleTap: null,
          onScaleStart: widget.tool == null
              ? null
              : (d) {
                  startRadius = radius;
                  dragging = widget.tool == AssemblyViewTool.move
                      ? widget.selectedSlot
                      : null;
                  dragPosition = d.focalPoint;
                },
          onScaleUpdate: widget.tool == null
              ? null
              : (d) {
                  if (dragging != null) {
                    dragPosition = d.focalPoint;
                    return;
                  }
                  if (widget.tool == AssemblyViewTool.orbit &&
                      d.pointerCount == 1) {
                    yaw -= d.focalPointDelta.dx * .012;
                    pitch = (pitch + d.focalPointDelta.dy * .012).clamp(
                      -1.3,
                      1.3,
                    );
                  } else {
                    final delta = d.focalPointDelta;
                    target +=
                        Vector3(
                          -delta.dx * math.cos(yaw),
                          delta.dy,
                          delta.dx * math.sin(yaw),
                        ) *
                        radius /
                        math.max(1, viewport.height) *
                        2;
                  }
                  if (d.pointerCount > 1) {
                    radius = (startRadius / d.scale).clamp(.03, 5);
                  }
                  pose();
                },
          onScaleEnd: widget.tool == null
              ? null
              : (_) {
                  if (dragging != null && dragPosition != null) {
                    final box = context.findRenderObject() as RenderBox;
                    if (!(Offset.zero & box.size).contains(
                      box.globalToLocal(dragPosition!),
                    )) {
                      widget.onRemove?.call(dragging!);
                    } else {
                      final child = widget.layout.node(
                        widget.node.attachments[dragging!] ?? '',
                      );
                      final next = child?.item == null
                          ? null
                          : nearestSlot(dragPosition!, child!.item!.kind);
                      if (next != null) widget.onMove?.call(dragging!, next);
                    }
                  }
                  dragging = null;
                },
          child: SizedBox.expand(
            child: GpuSceneView(
              key: ValueKey(rendererAttempt),
              scene: scene,
              controller: renderer,
              // Whole-face Canvas sorting cannot resolve component occlusion.
              // Match the isolated unfolding view: keep this a depth-buffered
              // viewport, including while loading and after renderer failures.
              loading: const Center(child: CircularProgressIndicator()),
              fallback: Center(
                child: IconButton(
                  tooltip: 'Retry 3D renderer',
                  onPressed: () => setState(() => rendererAttempt++),
                  icon: const Icon(Icons.refresh),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class AssemblyEditor extends StatefulWidget {
  const AssemblyEditor({
    super.key,
    required this.nodeId,
    required this.layout,
    required this.listenable,
    required this.edit,
    required this.theme,
  });
  final String nodeId;
  final CraftSpace Function() layout;
  final Listenable listenable;
  final String? Function(String? Function(PaperCraftEngine)) edit;
  final RoomUiTheme theme;
  @override
  State<AssemblyEditor> createState() => _AssemblyEditorState();
}

class _AssemblyEditorState extends State<AssemblyEditor> {
  final viewportKey = GlobalKey<AssemblyViewportState>();
  AssemblyViewTool tool = AssemblyViewTool.orbit;
  String? selected, hover, dragging, error;
  void mutate(String? Function(PaperCraftEngine) change) =>
      setState(() => error = widget.edit(change));
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff25282c),
    borderRadius: BorderRadius.circular(24),
    clipBehavior: Clip.antiAlias,
    child: SafeArea(
      child: ListenableBuilder(
        listenable: widget.listenable,
        builder: (context, _) {
          final layout = widget.layout(),
              node = widget.layout().node(widget.nodeId);
          if (node == null) return const SizedBox();
          Widget action(
            String label,
            IconData icon,
            VoidCallback onPressed, {
            bool active = false,
          }) => IconButton(
            tooltip: label,
            isSelected: active,
            onPressed: onPressed,
            color: active
                ? const Color(0xff30657a)
                : widget.theme[RoomPanelKind.actions].foreground,
            icon: Icon(icon),
          );
          return Column(
            children: [
              Row(
                children: [
                  action(
                    'Back',
                    Icons.arrow_back,
                    () => Navigator.pop(context),
                  ),
                  Expanded(child: Text(node.shortName)),
                  if (error != null)
                    Expanded(
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: DragTarget<String>(
                  onWillAcceptWithDetails: (d) =>
                      layout.node(d.data)?.item != null,
                  onMove: (d) => setState(() {
                    dragging = d.data;
                    hover = viewportKey.currentState?.nearestSlot(
                      d.offset,
                      layout.node(d.data)!.item!.kind,
                    );
                  }),
                  onLeave: (_) => setState(() {
                    dragging = null;
                    hover = null;
                  }),
                  onAcceptWithDetails: (d) {
                    final slot = viewportKey.currentState?.nearestSlot(
                      d.offset,
                      layout.node(d.data)!.item!.kind,
                    );
                    if (slot != null) {
                      mutate(
                        (e) => e.attach(
                          e.space.node(node.id)!,
                          e.space.node(d.data)!,
                          slot,
                        ),
                      );
                    }
                    setState(() {
                      dragging = null;
                      hover = null;
                    });
                  },
                  builder: (context, _, _) => AssemblyViewport(
                    key: viewportKey,
                    node: node,
                    layout: layout,
                    tool: tool,
                    selectedSlot: selected,
                    hoverSlot: hover,
                    hoverItem: layout.node(dragging ?? '')?.item,
                    onSlot: (slot) => setState(() => selected = slot),
                    onMove: (from, to) => mutate(
                      (e) => e.moveAttachment(e.space.node(node.id)!, from, to),
                    ),
                    onRemove: (slot) =>
                        mutate((e) => e.detach(e.space.node(node.id)!, slot)),
                  ),
                ),
              ),
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final part in layout.nodes.where(
                      (n) => n.visible && n.id != node.id && n.item != null,
                    ))
                      Draggable<String>(
                        data: part.id,
                        feedback: SizedBox(
                          width: 48,
                          height: 48,
                          child: CraftIcon(
                            kind: part.item!.kind,
                            contentRevision: part.item!.contentRevision,
                            colors: part.item!.colors,
                          ),
                        ),
                        child: SizedBox(
                          width: 56,
                          height: 48,
                          child: CraftIcon(
                            kind: part.item!.kind,
                            contentRevision: part.item!.contentRevision,
                            colors: part.item!.colors,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              RoomUiPanel(
                theme: widget.theme,
                kind: RoomPanelKind.actions,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final (value, icon) in [
                      (AssemblyViewTool.select, Icons.near_me_outlined),
                      (AssemblyViewTool.orbit, Icons.threed_rotation),
                      (AssemblyViewTool.pan, Icons.pan_tool_outlined),
                      (AssemblyViewTool.move, Icons.open_with),
                    ])
                      action(
                        value.name,
                        icon,
                        () => setState(() => tool = value),
                        active: tool == value,
                      ),
                    if (selected != null &&
                        node.attachments.containsKey(selected)) ...[
                      action(
                        'Remove',
                        Icons.delete_outline,
                        () => mutate(
                          (e) => e.detach(e.space.node(node.id)!, selected!),
                        ),
                      ),
                      if (layout.node(node.attachments[selected]!)?.type ==
                          CraftNodeKind.assembly)
                        action(
                          'Open assembly',
                          Icons.open_in_full,
                          () => showDialog<void>(
                            context: context,
                            builder: (_) => Dialog.fullscreen(
                              child: AssemblyEditor(
                                nodeId: node.attachments[selected]!,
                                layout: widget.layout,
                                listenable: widget.listenable,
                                edit: widget.edit,
                                theme: widget.theme,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
