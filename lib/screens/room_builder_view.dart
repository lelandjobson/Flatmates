import '../room_builder/gpu_ink.dart';
import '../rendering/gpu/renderer_controller.dart';
import '../room_builder/wall_visibility.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import '../geometry/geometry.dart' show MaterialModel;
import '../pipeline/blueprints.dart' show blueprintById;
import '../pipeline/examples.dart';
import '../pipeline/model.dart'
    show PipelineDefinition, PipelineCommand, CommandKind;
import '../rendering/lights.dart';
import '../rendering/mesh.dart';
import '../rendering/scene/camera.dart';
import '../rendering/scene/map_look_camera_controller.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/scene_hit_tester.dart';
import '../rendering/scene_view.dart';
import '../room_builder/catalog.dart';
import '../room_builder/controller.dart';
import '../room_builder/model.dart';
import '../room_builder/presentation.dart';
import '../room_builder/store.dart';
import '../room_builder/focus_reticle.dart';
import '../room_builder/render_cache.dart';
import '../room_builder/preview_fade.dart';
import '../ui/game/control_set_switcher.dart';
import '../ui/game/dev_tools_button.dart';
import '../room_builder/dev_tools.dart';
import '../room_builder/volume_creation.dart';
import '../room_builder/paper_atlas.dart';
import '../room_builder/placement_overlay.dart';
import '../room_builder/graph_display.dart';
import '../gameplay/operation_event.dart';
import 'pipeline_node_editor.dart';

enum _Mode { build, edit }

enum _Tool { pencil, scissors, trash }

class RoomBuilderView extends StatefulWidget {
  const RoomBuilderView({super.key, this.controller, this.store});
  final RoomBuilderController? controller;
  final RoomBuilderStore? store;
  @override
  State<RoomBuilderView> createState() => _RoomBuilderViewState();
}

class _RoomBuilderViewState extends State<RoomBuilderView>
    with TickerProviderStateMixin {
  late RoomBuilderController world;
  RoomBuilderStore? store;
  OverlayEntry? devToolsEntry;
  final devToolsButtonKey = GlobalKey();
  StreamSubscription<OperationEvent>? operationSubscription;
  final Map<String, AnimationController> creationAnimations = {};
  final paperAtlas = RoomPaperAtlas();
  final renderCache = RoomRenderCache();
  final gpuInk = RoomGpuInk();
  late final previewFade = RoomPreviewFade(vsync: this, onChanged: _refresh);
  final renderer = SceneRendererController();
  late final Camera camera;
  late final Scene scene;
  late final MapLookCameraController navigation;
  bool loading = true, saveFailed = false, overlay = false;
  String? loadError, selectedObject;
  RoomItem selected = RoomItem.square;
  final placementTurns = <RoomItem, int>{};
  _Mode mode = _Mode.build;
  _Tool tool = _Tool.pencil;
  RoomSurface? focus;
  bool globalFocus = false, exitedFocusGesture = false;
  RoomPlacement? preview;
  Size viewport = Size.zero;
  final Set<String> visible = {};
  final List<Offset> stroke = [];
  Offset doubleAt = Offset.zero;
  Offset? operationAt;
  Offset? pointerStart;
  final Set<int> pointers = {};
  double lastScale = 1;
  bool multitouch = false;
  @override
  void initState() {
    super.initState();
    renderer.addListener(_rendererChanged);
    renderer.startFrameTimings();
    world = widget.controller ?? RoomBuilderController();
    camera = Camera(
      name: 'Room builder',
      position: Vector3(3, 4, 3),
      near: .0001,
    );
    scene = Scene(globalIllumination: .7)
      ..camera = camera
      ..addLight(
        DirectionalLight(
          color: const Color(0xfffff0d4),
          intensity: .65,
          direction: Vector3(-1, -2, -1),
        ),
      );
    navigation = MapLookCameraController(
      camera: camera,
      vsync: this,
      orthographic: true,
      ladderZoom: false,
      minDistance: .6,
      maxDistance: 30,
      distance: 4.8,
      lookAt: Vector3(world.roomSide / 2, 0, -world.roomSide / 2),
      strictZoomBounds: true,
    )..addListener(_cameraChanged);
    _load();
    unawaited(
      paperAtlas
          .load()
          .then((_) {
            if (mounted) _refresh();
          })
          .catchError((Object _) {
            // Flat material remains usable if texture decoding is unavailable.
          }),
    );
  }

  Future<void> _load() async {
    try {
      if (widget.controller == null) {
        store = widget.store ?? await RoomBuilderStore.open();
        final loaded = await store!.load();
        if (!mounted) {
          loaded.dispose();
          return;
        }
        world.dispose();
        world = loaded;
      } else {
        store = widget.store;
      }
      world.addListener(_worldChanged);
      world.roomSnapTolerance.addListener(_previewSettingsChanged);
      world.wallFadeDistance.addListener(_previewSettingsChanged);
      world.showGraph.addListener(_previewSettingsChanged);
      world.showRoomColors.addListener(_previewSettingsChanged);
      operationSubscription = world.operationEvents.listen(_operationEvent);
      if (store != null) await store!.save(world);
    } catch (e) {
      loadError = 'Could not load the room world. Close and retry.';
    }
    if (!mounted) return;
    setState(() => loading = false);
    _refresh();
  }

  void _rendererChanged() {
    if (!mounted) return;
    setState(() {});
    _refresh();
    devToolsEntry?.markNeedsBuild();
  }

  @override
  void dispose() {
    renderer.removeListener(_rendererChanged);
    renderer.dispose();
    devToolsEntry?.remove();
    devToolsEntry?.dispose();
    operationSubscription?.cancel();
    for (final animation in creationAnimations.values) {
      animation.dispose();
    }
    creationAnimations.clear();
    previewFade.dispose();
    world.roomSnapTolerance.removeListener(_previewSettingsChanged);
    world.wallFadeDistance.removeListener(_previewSettingsChanged);
    world.showGraph.removeListener(_previewSettingsChanged);
    world.showRoomColors.removeListener(_previewSettingsChanged);
    world.removeListener(_worldChanged);
    if (widget.controller == null) world.dispose();
    navigation.dispose();
    scene.dispose();
    paperAtlas.dispose();
    super.dispose();
  }

  void _operationEvent(OperationEvent event) {
    if (event.opcode != OperationOpcode.volumeCreated ||
        !mounted ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final id = event.entityId;
    if (id == null || !world.entities.containsKey(id)) return;
    creationAnimations.remove(id)?.dispose();
    final animation = AnimationController(
      vsync: this,
      duration: volumeCreationDuration,
    );
    creationAnimations[id] = animation;
    animation.addListener(_refresh);
    animation.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        creationAnimations.remove(id);
        animation.dispose();
        _refresh();
      }
    });
    animation.forward();
    _refresh();
  }

  void _worldChanged() {
    if (!mounted) return;
    for (final id in creationAnimations.keys.toList()) {
      if (!world.entities.containsKey(id)) {
        creationAnimations.remove(id)?.dispose();
      }
    }
    if (focus != null) {
      focus = world.surface(focus!.owner, focus!.key);
      if (focus == null) stroke.clear();
    }
    if (selectedObject != null && !world.entities.containsKey(selectedObject)) {
      selectedObject = null;
    }
    _refresh();
    setState(() {});
    store
        ?.save(world)
        .then((_) {
          if (mounted && saveFailed) setState(() => saveFailed = false);
        })
        .catchError((Object e) {
          if (mounted) setState(() => saveFailed = true);
        });
  }

  void _previewSettingsChanged() {
    if (!mounted) return;
    _refresh();
    setState(() {});
  }

  void _cameraChanged() {
    if (mounted && !globalFocus && !overlay) {
      _refresh();
      setState(() {});
    }
  }

  Vector3? _onPlane(Offset at, CraftPlane frame) {
    final ray = camera.unprojectRay(at, viewport);
    return ray == null
        ? null
        : Camera.intersectPlane(
            ray: ray,
            point: frame.origin,
            normal: frame.normal,
          );
  }

  ({RoomSurface surface, Offset point})? _surfaceHit(
    Offset at, {
    bool includeCutawayWalls = false,
  }) {
    final hits = <({RoomSurface surface, Offset point, double distance})>[];
    for (final s in world.surfaces) {
      // Cutaways are presentation only. Architecture can still attach to a
      // faded exterior wall; normal interior/focus picking skips those walls.
      if (!visible.contains('${s.owner}/${s.key}') &&
          !(includeCutawayWalls && s.wall)) {
        continue;
      }
      final p = _onPlane(at, s.frame);
      if (p == null) continue;
      final local = s.frame.local(p);
      if (!s.regions.any((r) => r.contains(local))) continue;
      hits.add((
        surface: s,
        point: local,
        distance: (p - camera.position).length,
      ));
    }
    hits.sort((a, b) => a.distance.compareTo(b.distance));
    final h = hits.firstOrNull;
    return h == null ? null : (surface: h.surface, point: h.point);
  }

  ({RoomSurface surface, Offset point})? _placementHit(Offset at) {
    final direct = _surfaceHit(at, includeCutawayWalls: selected.isOpening);
    var result = direct;
    var distance = direct == null
        ? double.infinity
        : (direct.surface.frame.point(direct.point) - camera.position).length;
    // Keep the intended support plane visible across holes and just beyond an
    // edge, so an unsupported footprint remains anchored where it would go.
    for (final surface in world.surfaces) {
      final compatible = selected.isOpening
          ? surface.wall
          : surface.key == 'floor' ||
                (selected == RoomItem.pillow && surface.key == 'top');
      if (!compatible || surface.regions.isEmpty) continue;
      final p = _onPlane(at, surface.frame);
      if (p == null) continue;
      final local = surface.frame.local(p);
      final margin = math.max(selected.size.width, selected.size.height) / 2;
      if (!surface.frame.region.bounds.inflate(margin).contains(local)) {
        continue;
      }
      final next = (p - camera.position).length;
      if (next < distance - geometryEpsilon) {
        distance = next;
        result = (surface: surface, point: local);
      }
    }
    return result;
  }

  void _refresh() {
    if (loading || viewport.isEmpty) return;
    final bounds = world.bounds;
    final radius =
        math.max(
          world.level.toDouble(),
          math.max(bounds.width, bounds.height) / 2,
        ) +
        1;
    final center = bounds.center;
    navigation.setPanBounds(
      Vector3(center.dx - radius, 0, -center.dy - radius),
      Vector3(center.dx + radius, 0, -center.dy + radius),
      applyPose: false,
    );
    visible.clear();
    final meshes = <Mesh>[];
    final preserveWalls = mode == _Mode.build && selected.isOpening;
    final revealTargets = preserveWalls
        ? <String, List<Vector3>>{}
        : wallRevealTargets(world, camera);
    for (final s in world.surfaces) {
      if (s.key == 'roof') continue;
      final e = world.entities[s.owner]!;
      if (!e.item.isWallStructure) {
        visible.add('${s.owner}/${s.key}');
        continue;
      }
      final opacity = surfaceOpacity(
        s,
        e,
        camera,
        navigation.distance,
        preserveWalls: preserveWalls,
        fadeDistance: world.wallFadeDistance.value,
        revealTargets: revealTargets[e.id] ?? const [],
      );
      if (opacity > .4) visible.add('${s.owner}/${s.key}');
      // GPU visibility retains buffers across wall reveals. Canvas still
      // omits fully hidden panels from its projection/sorting work.
      if (opacity < .04 && renderer.active != SceneBackend.gpu) continue;
      for (final (index, geometry) in renderCache.surfaceGeometry(s).indexed) {
        meshes.add(
          Mesh(
            id: '${s.owner}/${s.key}/$index',
            name: e.item.label,
            geometry: geometry,
            shadeEdges: true,
            planarTexture: paperAtlas.forSurface(s),
            textureUp: s.frame.u,
            material: MaterialModel(
              color: selectedObject == s.owner
                  ? const Color(0xffe07b70)
                  : volumeCreationColor(
                      s.key == 'floor'
                          ? (world.showRoomColors.value
                                ? roomDisplayColor(world.roomGraph, e.id)
                                : roomFloorColor)
                          : roomWallColor,
                      creationAnimations[s.owner]?.value ?? 1,
                    ),
              opacity:
                  (opacity < .04 ? 0 : opacity) *
                  volumeCreationOpacity(
                    creationAnimations[s.owner]?.value ?? 1,
                  ),
              doubleSided: true,
              strokeEdges: false,
            ),
          ),
        );
      }
    }
    for (final e in world.visibleItems) {
      meshes.addAll(
        renderCache.itemMeshes(
          e,
          tint: selectedObject == e.id ? const Color(0xffe07b70) : null,
        ),
      );
    }
    if (mode == _Mode.build) {
      final center = viewport.center(Offset.zero);
      if (selected.isRoom || selected == RoomItem.partition) {
        final at = camera.intersectGround(center, viewport);
        preview = world.preview(
          selected,
          at == null ? const Offset(.5, .5) : Offset(at.x, -at.z),
        );
      } else {
        final hit = _placementHit(center);
        final ground = camera.intersectGround(center, viewport);
        preview = hit != null && hit.surface.wall && !selected.isOpening
            ? world.previewAgainstWall(
                selected,
                hit.surface,
                hit.point.dx,
                camera.position,
                quarterTurns: placementTurns[selected] ?? 0,
              )
            : world.preview(
                selected,
                hit?.point ??
                    (ground == null
                        ? Offset.zero
                        : Offset(ground.x, -ground.z)),
                support: hit?.surface,
                quarterTurns: placementTurns[selected] ?? 0,
              );
      }
      if (preview != null) {
        final footprint = placementFootprintMesh(preview!, camera, viewport);
        if (footprint != null) meshes.add(footprint);
      }
      final e = preview?.entity;
      if (e != null && preview!.valid && !e.item.isRoom) {
        meshes.addAll(renderCache.previewMeshes(e));
      }
    } else {
      preview = null;
    }
    final ghost = preview?.valid == true && preview!.entity!.item.isRoom
        ? preview!.entity
        : null;
    meshes.addAll(
      previewFade.update(
        ghost,
        build: renderCache.previewMeshes,
        placedIds: world.entities.keys.toSet(),
        reducedMotion: MediaQuery.disableAnimationsOf(context),
      ),
    );
    final nearby =
        (globalFocus ? focus : null) ??
        (mode == _Mode.edit && navigation.distance < 3
            ? _surfaceHit(viewport.center(Offset.zero))?.surface
            : null);
    scene.gpuOverlays = renderer.active == SceneBackend.gpu
        ? gpuInk.build(
            world,
            camera,
            viewport,
            visible,
            focus:
                nearby != null &&
                    world.entities[nearby.owner]!.item.isWallStructure
                ? nearby
                : null,
            stroke: stroke,
            cutting: tool == _Tool.scissors,
          )
        : const [];
    scene.setMeshes(meshes);
  }

  void _closeDevTools() {
    devToolsEntry?.remove();
    devToolsEntry?.dispose();
    devToolsEntry = null;
    if (mounted) setState(() {});
  }

  void _clearWorld() {
    _closeDevTools();
    _leaveFocus();
    world.clear();
    navigation.restorePose(
      lookAt: Vector3(world.roomSide / 2, 0, -world.roomSide / 2),
      distance: 4.8,
      yaw: MapLookCameraController.defaultYaw,
    );
  }

  void _toggleDevTools() {
    if (devToolsEntry != null) {
      _closeDevTools();
      return;
    }
    navigation.pauseForHandoff();
    stroke.clear();
    devToolsEntry = OverlayEntry(
      builder: (context) {
        final size = MediaQuery.sizeOf(context),
            padding = MediaQuery.paddingOf(context);
        final button =
            devToolsButtonKey.currentContext?.findRenderObject() as RenderBox?;
        final top = button == null
            ? padding.top + 104
            : button.localToGlobal(Offset(0, button.size.height)).dy + 8;
        // Like Protoplane, only the panel intercepts input. A full-window
        // dismissal barrier silently consumes pinches over the visible world.
        return Positioned(
          left: padding.left + 8,
          top: top,
          width: math.min(
            420,
            math.max(1, size.width - padding.horizontal - 16),
          ),
          height: math.min(
            460,
            math.max(1, size.height - top - padding.bottom - 8),
          ),
          child: RoomBuilderDevTools(
            world: world,
            renderer: renderer,
            onClose: _closeDevTools,
            onClear: _clearWorld,
          ),
        );
      },
    );
    Overlay.of(context).insert(devToolsEntry!);
    setState(() {});
  }

  void _setMode(_Mode next) {
    if (next == _Mode.build && globalFocus) _leaveFocus();
    setState(() {
      mode = next;
      selectedObject = null;
      stroke.clear();
    });
    _refresh();
  }

  void _placementAction(PlacementAction action) {
    if (mode != _Mode.build || !selected.placementActions.contains(action)) {
      return;
    }
    switch (action) {
      case PlacementAction.rotate:
        placementTurns[selected] = ((placementTurns[selected] ?? 0) + 1) % 4;
    }
    HapticFeedback.selectionClick();
    _refresh();
    setState(() {});
  }

  void _select(RoomItem item) {
    setState(() => selected = item);
    _refresh();
  }

  void _tap(Offset at) {
    if (overlay || loading || loadError != null) return;
    if (mode == _Mode.build) {
      if (preview != null) world.place(preview!);
    } else if (globalFocus && tool == _Tool.trash) {
      operationAt = at;
      final hit = _trashHit(at);
      if (hit != null && selectedObject == hit) {
        setState(() => operationAt = at);
        world.delete(hit);
      } else {
        setState(() => selectedObject = hit);
        _refresh();
      }
    }
  }

  String? _trashHit(Offset at) =>
      SceneHitTester(scene: scene, camera: camera, viewportSize: viewport)
          .hitTestAll(
            at,
            includeMesh: (mesh) =>
                mesh.material.opacity >= .4 &&
                world.entities.containsKey(mesh.id.split('/').first),
          )
          .firstOrNull
          ?.meshId
          .split('/')
          .first;

  void _toggleFocus() {
    if (globalFocus) {
      _leaveFocus();
      return;
    }
    if (mode != _Mode.edit || overlay || loading || loadError != null) return;
    navigation.pauseForHandoff();
    globalFocus = true;
    _pointAt(doubleAt);
    setState(() {});
    _refresh();
  }

  void _leaveFocus() {
    globalFocus = false;
    selectedObject = null;
    focus = null;
    operationAt = null;
    stroke.clear();
    if (mounted) {
      setState(() {});
      _refresh();
    }
  }

  void _pointAt(Offset at, {bool pickSurface = true}) {
    if (!globalFocus) return;
    operationAt = at;
    if (pickSurface) {
      final hit = _surfaceHit(at);
      focus =
          hit != null && world.entities[hit.surface.owner]!.item.isWallStructure
          ? hit.surface
          : null;
    }
  }

  Offset? _snap(Offset at) {
    final s = focus;
    if (s == null) return null;
    final p = _onPlane(at, s.frame);
    if (p == null) return null;
    final local = s.frame.local(p),
        spacing = faceSpacing(camera, viewport, s.frame);
    final grid = Offset(
      (local.dx / spacing).round() * spacing,
      (local.dy / spacing).round() * spacing,
    );
    final candidates = [grid, ...s.frame.region.outer];
    for (final (a, b) in edges(s.frame.region.outer)) {
      final d = b - a,
          t =
              ((local - a).dx * d.dx + (local - a).dy * d.dy) /
              d.distanceSquared;
      candidates.add(a + d * t.clamp(0, 1));
    }
    candidates.sort(
      (a, b) => (a - local).distance.compareTo((b - local).distance),
    );
    return candidates.first;
  }

  void _start(ScaleStartDetails d) {
    lastScale = 1;
    exitedFocusGesture = false;
    multitouch = d.pointerCount > 1;
    if (!globalFocus) navigation.beginZoom();
    stroke.clear();
    if (globalFocus && !multitouch) {
      _pointAt(pointerStart ?? d.localFocalPoint);
      operationAt = d.localFocalPoint;
      if (tool != _Tool.trash) {
        final p = _snap(pointerStart ?? d.localFocalPoint);
        if (p != null) stroke.add(p);
        final current = _snap(d.localFocalPoint);
        if (current != null &&
            (stroke.isEmpty || !near(current, stroke.last))) {
          stroke.add(current);
        }
      } else {
        selectedObject = _trashHit(d.localFocalPoint);
        _refresh();
      }
    }
  }

  void _update(ScaleUpdateDetails d) {
    if (exitedFocusGesture) return;
    if (d.pointerCount > 1) {
      multitouch = true;
      stroke.clear();
      if (globalFocus) {
        // This gesture only unlocks; it must not also jump the camera or draw.
        if (d.scale < .85) {
          exitedFocusGesture = true;
          _leaveFocus();
          return;
        }
      } else {
        navigation.zoomByScale(d.scale / lastScale);
      }
    } else if (!multitouch) {
      if (globalFocus) {
        _pointAt(d.localFocalPoint, pickSurface: false);
        if (tool != _Tool.trash) {
          final p = _snap(d.localFocalPoint);
          if (p != null && (stroke.isEmpty || !near(p, stroke.last))) {
            stroke.add(p);
          }
        } else {
          selectedObject = _trashHit(d.localFocalPoint);
          _refresh();
        }
        setState(() {});
        if (renderer.active == SceneBackend.gpu) _refresh();
      } else if (world.rooms.isNotEmpty) {
        navigation.pan(d.focalPointDelta);
      }
    }
    lastScale = d.scale;
  }

  void _end(ScaleEndDetails d) {
    if (!globalFocus && !exitedFocusGesture) navigation.endZoom();
    if (globalFocus && focus != null && stroke.length > 1 && !multitouch) {
      final s = focus!;
      world.draw(
        s.owner,
        s.key,
        List.of(stroke),
        cut: tool == _Tool.scissors,
        spacing: faceSpacing(camera, viewport, s.frame),
      );
    }
    setState(() => stroke.clear());
    if (renderer.active == SceneBackend.gpu) _refresh();
  }

  void _scroll(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    if (globalFocus) {
      if (e.scrollDelta.dy > 0) _leaveFocus();
    } else {
      navigation.zoomByScroll(e.scrollDelta.dy);
    }
  }

  Future<void> _blueprint(RoomItem item) async {
    if (overlay) return;
    navigation.pauseForHandoff();
    setState(() => overlay = true);
    final draft =
        world.drafts[item.name]?.clone() ??
        blueprintExample(blueprintById(item.blueprint)!);
    if (!world.drafts.containsKey(item.name)) {
      final craft = draft.node('craft')!;
      // The upstream recipe supplies prepared pieces; assembly starts on the tray.
      craft.assembly.clear();
      for (var i = 0; i < craft.commands.length; i++) {
        final command = craft.commands[i];
        if (command.kind == CommandKind.move) {
          craft.commands[i] = PipelineCommand(
            id: command.id,
            kind: command.kind,
            targets: command.targets,
            points: [command.points.first + const Offset(9, 0)],
          );
        }
      }
    }
    final reduced = MediaQuery.disableAnimationsOf(context);
    await showGeneralDialog<PipelineDefinition>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Blueprint',
      barrierColor: Colors.transparent,
      transitionDuration: reduced
          ? Duration.zero
          : const Duration(milliseconds: 220),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
        },
        child: Actions(
          actions: {
            DismissIntent: CallbackAction<DismissIntent>(
              onInvoke: (_) {
                Navigator.pop(context);
                return null;
              },
            ),
          },
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: ColoredBox(
              color: roomBackground.withValues(alpha: .65),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: PipelineNodeEditor(
                    definition: draft,
                    nodeId: 'craft',
                    embedded: true,
                    onChanged: (d) => world.saveDraft(item, d),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted) {
      setState(() => overlay = false);
      _refresh();
    }
  }

  Widget _button(
    IconData icon,
    String label,
    VoidCallback? action, {
    bool active = false,
    Key? key,
  }) => IconButton(
    key: key,
    tooltip: label,
    onPressed: action,
    icon: Icon(icon),
    color: active ? roomAccent : Colors.white70,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: roomBackground,
    body: SafeArea(
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : loadError != null
          ? Center(child: Text(loadError!))
          : Column(
              children: [
                Row(
                  children: [
                    _button(
                      Icons.rotate_left,
                      'Rotate left',
                      !globalFocus ? navigation.rotateCounterClockwise : null,
                    ),
                    Expanded(
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          child: Row(
                            key: ValueKey(world.level),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.layers_outlined,
                                size: 18,
                                color: roomAccent,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${world.level}',
                                style: const TextStyle(color: roomAccent),
                              ),
                              const SizedBox(width: 14),
                              const Icon(
                                Icons.crop_square,
                                size: 18,
                                color: Colors.white54,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${world.level * 2 - 1}×${world.level * 2 - 1}',
                                style: const TextStyle(color: Colors.white54),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    _button(
                      Icons.rotate_right,
                      'Rotate right',
                      !globalFocus ? navigation.rotateClockwise : null,
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: DevToolsButton(
                    key: devToolsButtonKey,
                    minimumSize: const Size(80, 48),
                    active: devToolsEntry != null,
                    onPressed: _toggleDevTools,
                  ),
                ),
                if (saveFailed)
                  Row(
                    children: [
                      const Expanded(child: Text('Could not save the world.')),
                      _button(Icons.refresh, 'Retry save', _worldChanged),
                    ],
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = constraints.biggest;
                      if (viewport != size) {
                        viewport = size;
                        navigation.setViewportSize(size);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) {
                            _refresh();
                            setState(() {});
                          }
                        });
                      }
                      final nearby =
                          (globalFocus ? focus : null) ??
                          (mode == _Mode.edit && navigation.distance < 3
                              ? _surfaceHit(
                                  viewport.center(Offset.zero),
                                )?.surface
                              : null);
                      final gridSurface =
                          nearby != null &&
                              world.entities[nearby.owner]!.item.isWallStructure
                          ? nearby
                          : null;
                      return Listener(
                        onPointerSignal: _scroll,
                        onPointerHover: (e) {
                          if (globalFocus && pointers.isEmpty) {
                            setState(() => _pointAt(e.localPosition));
                            if (renderer.active == SceneBackend.gpu) _refresh();
                          }
                        },
                        onPointerDown: (e) {
                          if (pointers.isEmpty) pointerStart = e.localPosition;
                          pointers.add(e.pointer);
                          if (globalFocus && pointers.length == 1) {
                            setState(() => _pointAt(e.localPosition));
                            if (renderer.active == SceneBackend.gpu) _refresh();
                          }
                          if (pointers.length > 1) {
                            multitouch = true;
                            setState(() => stroke.clear());
                          }
                        },
                        onPointerMove: (e) {
                          if (globalFocus &&
                              pointers.length == 1 &&
                              !multitouch) {
                            setState(() => operationAt = e.localPosition);
                          }
                        },
                        onPointerUp: (e) => pointers.remove(e.pointer),
                        onPointerCancel: (e) {
                          pointers.remove(e.pointer);
                          setState(() => stroke.clear());
                        },
                        child: GestureDetector(
                          key: const Key('room-world'),
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) => _tap(d.localPosition),
                          // Build taps must not wait for the double-tap timeout.
                          // Global focus is an Edit-mode gesture only.
                          onDoubleTapDown: mode == _Mode.edit
                              ? (d) => doubleAt = d.localPosition
                              : null,
                          onDoubleTap: mode == _Mode.edit ? _toggleFocus : null,
                          onScaleStart: _start,
                          onScaleUpdate: _update,
                          onScaleEnd: _end,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: SceneView(
                                  scene: scene,
                                  renderer: renderer,
                                  debugOptions: const SceneDebugOptions(
                                    showWorldXyPlane: false,
                                  ),
                                ),
                              ),
                              if (renderer.active != SceneBackend.gpu)
                                IgnorePointer(
                                  child: CustomPaint(
                                    painter: FaceInkPainter(
                                      world,
                                      camera,
                                      Set.of(visible),
                                      focus: gridSurface,
                                      stroke: List.of(stroke),
                                      cutting: tool == _Tool.scissors,
                                      spacing: gridSurface == null
                                          ? .125
                                          : faceSpacing(
                                              camera,
                                              viewport,
                                              gridSurface.frame,
                                            ),
                                    ),
                                  ),
                                ),
                              if (world.showGraph.value)
                                IgnorePointer(
                                  child: CustomPaint(
                                    key: const Key('room-graph-overlay'),
                                    painter: RoomGraphPainter(
                                      volumes: world.volumeGraph,
                                      rooms: world.roomGraph,
                                      objects: world.objectGraph,
                                      camera: camera,
                                    ),
                                  ),
                                ),
                              if (mode == _Mode.build && preview != null)
                                RoomPlacementOverlay(
                                  placement: preview!,
                                  camera: camera,
                                  viewport: viewport,
                                  onAction: _placementAction,
                                ),
                              RoomFocusReticle(
                                events: world.operationEvents,
                                focused: globalFocus,
                                selectable:
                                    mode == _Mode.edit ||
                                    (preview?.valid ?? false),
                                pointer: globalFocus ? operationAt : null,
                              ),
                              if (gridSurface != null)
                                Positioned(
                                  left: 12,
                                  bottom: 12,
                                  child: FaceScaleIndicator(
                                    camera: camera,
                                    viewport: viewport,
                                    frame: gridSurface.frame,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                ControlSetSwitcher(
                  initialIndex: mode.index,
                  onChanged: (index) => _setMode(_Mode.values[index]),
                  sets: [
                    for (final controlMode in _Mode.values)
                      ControlSet(
                        label: controlMode == _Mode.build
                            ? 'Build controls'
                            : 'Edit controls',
                        icon: controlMode == _Mode.build
                            ? Icons.add_box_outlined
                            : Icons.tune,
                        child: controlMode == _Mode.build
                            ? RoomCatalog(
                                selected: selected,
                                stock: world.stock,
                                onSelected: _select,
                                onBlueprint: _blueprint,
                              )
                            : Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        for (final t in _Tool.values)
                                          _button(
                                            switch (t) {
                                              _Tool.pencil => Icons.edit,
                                              _Tool.scissors =>
                                                Icons.content_cut,
                                              _Tool.trash =>
                                                Icons.delete_outline,
                                            },
                                            t.name,
                                            () => setState(() {
                                              tool = t;
                                              stroke.clear();
                                              selectedObject = null;
                                              _refresh();
                                            }),
                                            active: tool == t,
                                          ),
                                      ],
                                    ),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        _button(
                                          Icons.undo,
                                          'Undo',
                                          world.canUndo
                                              ? () => world.history(false)
                                              : null,
                                        ),
                                        _button(
                                          Icons.redo,
                                          'Redo',
                                          world.canRedo
                                              ? () => world.history(true)
                                              : null,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                      ),
                  ],
                ),
              ],
            ),
    ),
  );
}
