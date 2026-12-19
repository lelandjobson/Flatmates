import '../rendering/scene_loading_view.dart';
import '../room_builder/blob_shadows.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import '../room_builder/friends.dart';
import '../room_builder/demos.dart';
import '../room_builder/saved_worlds_tab.dart';
import '../room_builder/friend_simulation.dart';
import '../room_builder/friend_sound.dart';
import '../room_builder/selection.dart';
import '../room_builder/tool_filters.dart';
import '../room_builder/selection_glow.dart';
import '../room_builder/friend_widgets.dart';
import '../room_builder/gpu_ink.dart';
import '../room_builder/pencil_ink.dart';
import '../room_builder/dot_stroke.dart';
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
import '../room_builder/cut_animation.dart';
import '../room_builder/cut_effect.dart';
import '../room_builder/paper_atlas.dart';
import '../room_builder/placement_overlay.dart';
import '../room_builder/graph_display.dart';
import '../gameplay/operation_event.dart';
import 'pipeline_node_editor.dart';
import 'friend_pipeline_view.dart';
import '../room_builder/friend_work_widgets.dart';

enum _Mode { build, edit, properties, work }

enum _Tool { pencil, scissors, move, trash }

class RoomBuilderView extends StatefulWidget {
  const RoomBuilderView({
    super.key,
    this.controller,
    this.store,
    this.animateFriends = true,
    this.demo,
  }) : assert(demo == null || (controller == null && store == null));
  final bool animateFriends;
  final RoomDemo? demo;
  final RoomBuilderController? controller;
  final RoomBuilderStore? store;
  @override
  State<RoomBuilderView> createState() => _RoomBuilderViewState();
}

class _RoomBuilderViewState extends State<RoomBuilderView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late RoomBuilderController world;
  final friendSimulation = RoomFriendSimulation();
  final friendSound = FriendCollectionSound();
  final friendReveals = <String, AnimationController>{};
  final selection = RoomSelection();
  ({String friend, DayPhase phase})? schedulePick;
  final blobShadows = RoomBlobShadows();
  late final Ticker friendTicker;
  Duration? _friendTime;
  double _saveClock = 0, _hoverClock = 0;
  final visibility = RoomVisibility();
  final panShake = PanShakeDetector();
  final proximity = RoomProximityFade();
  SceneHideTarget? _shakeTarget;
  late final Ticker visibilityTicker;
  Duration? _visibilityTime;
  final selectionGlow = RoomSelectionGlow();
  late final Ticker glowTicker;
  Duration? _glowTime;
  int _selectionRevision = 0;
  bool _syncingSelection = false, _followingCamera = false;
  RoomTarget? _trackedTarget;

  void _syncTracking() {
    final target = mode == _Mode.properties && selection.assigning == null
        ? selection.selected
        : null;
    if (_trackedTarget == target) return;
    navigation.stopLookAt();
    if (target == null) {
      _trackedTarget = null;
      return;
    }
    final center = selection.center(target, world, scene);
    if (center == null) return;
    _trackedTarget = target;
    navigation.animateLookAt(center, preserveHeight: true);
  }

  void _followSelected() {
    final target = _trackedTarget;
    if (target == null) return;
    final center = selection.center(target, world, scene);
    if (center == null) return;
    _followingCamera = true;
    try {
      navigation.followLookAt(center);
    } finally {
      _followingCamera = false;
    }
  }

  void _selectionChanged() {
    if (!_syncingSelection) {
      _syncingSelection = true;
      try {
        _hoverSelection();
      } finally {
        _syncingSelection = false;
      }
    }
    _syncTracking();
    if (_selectionRevision != selection.selectionRevision) {
      _selectionRevision = selection.selectionRevision;
      if (mode == _Mode.properties &&
          !MediaQuery.disableAnimationsOf(context) &&
          selection.selected != null) {
        selectionGlow.flash(selection.selected!);
      }
    }
    scene.markMeshesChanged(selectionGlow.apply(world, scene.meshes));
    if (selectionGlow.fading && !glowTicker.isActive) {
      _glowTime = null;
      glowTicker.start();
    }
  }

  void _glowTick(Duration elapsed) {
    final previous = _glowTime ?? Duration.zero;
    _glowTime = elapsed;
    selectionGlow.advance((elapsed - previous).inMicroseconds / 1000000);
    scene.markMeshesChanged(selectionGlow.apply(world, scene.meshes));
    if (!selectionGlow.fading) {
      glowTicker.stop();
      _glowTime = null;
    }
  }

  void _friendTick(Duration elapsed) {
    final last = _friendTime;
    if (last == null ||
        loading ||
        renderer.preparing ||
        _isolatingArchitecture ||
        overlay ||
        _moving != null ||
        !mounted) {
      _friendTime = elapsed;
      return;
    }
    // Match SceneView's 60 Hz cap on ProMotion displays; keep the accumulated
    // elapsed time so simulation speed is independent of display refresh rate.
    if ((elapsed - last).inMicroseconds < 16000) return;
    _friendTime = elapsed;
    final dt = (elapsed - last).inMicroseconds / 1000000;
    final changed = friendSimulation.tick(
      world,
      dt,
      cameraPosition: camera.position,
      inView: (a) {
        final p = camera.projectToScreen(a.body.position, viewport);
        return p != null && (Offset.zero & viewport).contains(p);
      },
    );
    _followSelected();
    final shadows = blobShadows.updateFriends(
      world,
      friendSimulation,
      renderer.blobShadows,
    );
    changed.addAll(shadows.changed);
    if (shadows.topology) {
      final meshes = [
        ...scene.meshes.where((m) => m.blobShadow == null),
        ...blobShadows.meshes,
      ];
      _applyVisibility(meshes);
      scene.setMeshes(meshes);
    } else {
      scene.markMeshesChanged(changed);
    }
    _saveClock += dt;
    _hoverClock += dt;
    if (_hoverClock > .1 && mode == _Mode.properties) {
      _hoverClock = 0;
      _hoverSelection();
    }
    if (_saveClock > 5) {
      _saveClock = 0;
      _saveFriendPositions();
    }
  }

  void _animateVisibility() {
    if (visibility.animating && !visibilityTicker.isActive) {
      _visibilityTime = null;
      visibilityTicker.start();
    }
  }

  void _visibilityTick(Duration elapsed) {
    final previous = _visibilityTime ?? Duration.zero;
    _visibilityTime = elapsed;
    visibility.advance((elapsed - previous).inMicroseconds / 1000000);
    _refresh();
    setState(() {});
    if (!visibility.animating) {
      visibilityTicker.stop();
      _visibilityTime = null;
    }
  }

  SceneHideTarget? _shakeHit() {
    final hit =
        SceneHitTester(scene: scene, camera: camera, viewportSize: viewport)
            .hitTestAll(
              viewport.center(Offset.zero),
              includeMesh: (mesh) =>
                  mesh.visible &&
                  _acceptsMesh(mesh) &&
                  mesh.material.opacity >= .4 &&
                  world.entities.containsKey(mesh.id.split('/').first),
            )
            .firstOrNull;
    if (hit == null) return null;
    final parts = hit.meshId.split('/');
    final entity = world.entities[parts.first]!;
    if (entity.item.isWallStructure) {
      if (parts.length < 2 || !parts[1].startsWith('wall-')) return null;
      return (owner: entity.id, face: parts[1]);
    }
    return (owner: entity.id, face: null);
  }

  void _hideShakeTarget() {
    final target = _shakeTarget;
    if (mode != _Mode.edit || _architectureEditing || target == null) return;
    visibility.hide(
      target,
      navigation.distance,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
    );
    _animateVisibility();
    _refresh();
    setState(() {});
  }

  void _restoreAtZoomLimit() {
    if (navigation.distance < navigation.maxDistance - .001) return;
    visibility.zoom(
      navigation.distance,
      forceRestore: true,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
    );
    _animateVisibility();
    _refresh();
    setState(() {});
  }

  bool get _architectureEditing =>
      mode == _Mode.edit && (tool == _Tool.pencil || tool == _Tool.scissors);
  bool get _isolatingArchitecture =>
      _architectureEditing && globalFocus && focus != null;
  Offset? _hoverAt;
  final _isolatedMeshes =
      <
        Mesh,
        ({
          bool visible,
          bool castsShadow,
          MaterialModel material,
          ColorFilter? filter,
          double saturation,
        })
      >{};

  void _restoreIsolation() {
    for (final entry in _isolatedMeshes.entries) {
      entry.key
        ..visible = entry.value.visible
        ..castsShadow = entry.value.castsShadow
        ..material = entry.value.material
        ..appearanceFilter = entry.value.filter
        ..colorSaturation = entry.value.saturation;
    }
    _isolatedMeshes.clear();
  }

  void _applyIsolation(Iterable<Mesh> meshes) {
    if (!_isolatingArchitecture) return;
    final opacity = world.focusBackgroundOpacity.value.clamp(0.0, 1.0);
    final saturation = world.focusBackgroundSaturation.value.clamp(0.0, 1.0);
    final inverse = 1 - saturation;
    final r = .2126 * inverse, g = .7152 * inverse, b = .0722 * inverse;
    final filter = ColorFilter.matrix([
      r + saturation,
      g,
      b,
      0,
      0,
      r,
      g + saturation,
      b,
      0,
      0,
      r,
      g,
      b + saturation,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ]);
    for (final mesh in meshes) {
      if (_belongsToFocus(mesh)) continue;
      final material = mesh.material;
      _isolatedMeshes[mesh] = (
        visible: mesh.visible,
        castsShadow: mesh.castsShadow,
        material: material,
        filter: mesh.appearanceFilter,
        saturation: mesh.colorSaturation,
      );
      mesh
        ..visible = mesh.visible && opacity > 0
        ..castsShadow = false
        ..colorSaturation = saturation
        ..appearanceFilter = saturation == 1 ? mesh.appearanceFilter : filter
        ..material = MaterialModel(
          color: material.color,
          opacity: material.opacity * opacity,
          doubleSided: material.doubleSided,
          wireframe: material.wireframe,
          strokeEdges: material.strokeEdges,
          surfaceGrid: material.surfaceGrid,
          perFaceColors: material.perFaceColors,
          exactPerFaceColors: material.exactPerFaceColors,
        );
    }
  }

  RoomSurface? get _gridSurface {
    if (globalFocus) return focus;
    if (_architectureEditing) {
      return _surfaceHit(
        _hoverAt ?? viewport.center(Offset.zero),
        architectureOnly: true,
      )?.surface;
    }
    if (mode != _Mode.edit || navigation.distance >= 3) return null;
    final surface = _surfaceHit(viewport.center(Offset.zero))?.surface;
    return surface != null &&
            world.entities[surface.owner]!.item.isWallStructure
        ? surface
        : null;
  }

  void _hoverArchitecture(Offset? at) {
    final previous = _gridSurface;
    _hoverAt = at;
    final next = _gridSurface;
    if (previous?.owner == next?.owner && previous?.key == next?.key) return;
    _refresh();
    setState(() {});
  }

  bool _belongsToFocus(Mesh mesh) {
    final key = focus;
    if (key == null) return true;
    if (mesh.id.startsWith('${key.owner}/${key.key}/')) return true;
    if (mesh.id.startsWith('@cut/')) {
      final id = mesh.id.split('/')[1];
      return world.marks.any(
        (mark) =>
            mark.id == id && mark.room == key.owner && mark.face == key.key,
      );
    }
    return false;
  }

  // Move and Properties need opaque, pickable furniture at every zoom level.
  // Leave the stored fades intact so other tools recover their current state.
  bool _ignoresFade(String owner, [String? face]) =>
      _architectureEditing ||
      ((mode == _Mode.properties ||
              (mode == _Mode.edit && tool == _Tool.move)) &&
          world.canPickUp(owner)) ||
      (globalFocus &&
          focus?.owner == owner &&
          (!world.entities[owner]!.item.isWallStructure || focus?.key == face));

  double _surfaceOpacity(RoomSurface surface) =>
      // This also gates picking/ink. Background rendering is faded separately,
      // so even a 100% opacity setting cannot make another surface editable.
      _isolatingArchitecture &&
          (surface.owner != focus!.owner || surface.key != focus!.key)
      ? 0
      : _ignoresFade(surface.owner, surface.key)
      ? 1
      : math.min(
          visibility.surfaceOpacity(surface, world.entities),
          proximity.surfaceOpacity(surface, world.entities),
        );

  bool _acceptsMesh(Mesh mesh) {
    if (_isolatingArchitecture && !_belongsToFocus(mesh)) return false;
    if (mesh.id.startsWith('@cut/')) return false;
    final parts = mesh.id.split('/');
    final entity = world.entities[parts.first];
    if (entity == null) return true;
    if (_ignoresFade(entity.id, parts.length > 1 ? parts[1] : null)) {
      return true;
    }
    final fade = entity.item.isWallStructure && parts.length > 1
        ? proximity.opacity((owner: entity.id, face: parts[1]))
        : proximity.entityOpacity(entity, world.entities);
    return fade >= 1 - geometryEpsilon;
  }

  void _applyVisibility(Iterable<Mesh> meshes) {
    for (final mesh in meshes) {
      final parts = mesh.id.split('/');
      final blob = parts.first == '@blob';
      final entity =
          world.entities[blob && parts.length > 1 ? parts[1] : parts.first];
      if (entity == null) continue;
      var opacity = math.min(
        visibility.entityOpacity(entity, world.entities),
        proximity.entityOpacity(entity, world.entities),
      );
      if (entity.item.isWallStructure && !blob && parts.length > 1) {
        opacity = math.min(
          opacity,
          math.min(
            visibility.opacity((owner: entity.id, face: parts[1])),
            proximity.opacity((owner: entity.id, face: parts[1])),
          ),
        );
        opacity *= volumeCreationOpacity(
          creationAnimations[entity.id]?.value ?? 1,
        );
      }
      if (_ignoresFade(
        entity.id,
        !blob && parts.length > 1 ? parts[1] : null,
      )) {
        opacity = 1;
      }
      if (blob) opacity *= .38;
      final material = mesh.material;
      mesh.visible = opacity > .001;
      mesh.castsShadow = !blob && opacity > .001;
      if ((material.opacity - opacity).abs() < .0001) continue;
      mesh.material = MaterialModel(
        color: material.color,
        opacity: opacity,
        doubleSided: material.doubleSided,
        wireframe: material.wireframe,
        strokeEdges: material.strokeEdges,
        surfaceGrid: material.surfaceGrid,
        perFaceColors: material.perFaceColors,
        exactPerFaceColors: material.exactPerFaceColors,
      );
    }
  }

  void _saveFriendPositions() {
    if (world.productionBusy ||
        !friendSimulation.movedSinceSave ||
        store == null) {
      return;
    }
    friendSimulation.movedSinceSave = false;
    store!.save(world).catchError((Object _) {
      if (mounted) setState(() => saveFailed = true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _friendTime = null;
    if (state == AppLifecycleState.resumed && widget.animateFriends) {
      if (!friendTicker.isActive) friendTicker.start();
    } else {
      _cancelMove();
      friendTicker.stop();
      _saveFriendPositions();
    }
  }

  void _hoverSelection() {
    if (mode != _Mode.properties) {
      selection.hover(null);
      return;
    }
    if (viewport.isEmpty) return;
    if (schedulePick != null) {
      selection.hover(null);
      return;
    }
    if (_trackedTarget != null && selection.assigning == null) {
      selection.hover(selection.selected);
      return;
    }
    selection.hover(
      selection.pick(
        viewport.center(Offset.zero),
        world,
        scene,
        camera,
        viewport,
        friendSimulation,
        acceptsMesh: _acceptsMesh,
      ),
    );
  }

  void _visitFriend(RoomFriend friend) {
    _setMode(_Mode.properties);
    if (friend.collected && friend.homeVolume == null) {
      selection.assign((kind: SelectionKind.friend, id: friend.id));
      return;
    }
    selection.select((kind: SelectionKind.friend, id: friend.id));
  }

  Future<void> _friendRoster() async {
    final friend = await showModalBottomSheet<RoomFriend>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final f in world.friends.values)
              ListTile(
                leading: Text(
                  f.displayIcon,
                  style: const TextStyle(fontSize: 26),
                ),
                title: Text(f.displayName),
                subtitle: Text(
                  !f.collected
                      ? 'Undiscovered'
                      : world.friendRoom(f) == null
                      ? 'Unassigned'
                      : '${world.activityLabel(f)}\nLevel ${f.skillLevel} · ${f.happiness} happiness',
                ),
                onTap: () => Navigator.pop(context, f),
              ),
          ],
        ),
      ),
    );
    if (mounted && friend != null) _visitFriend(friend);
  }

  RoomBuilderStore? store;
  RoomBuilderStore? _worldLibrary;
  Future<RoomBuilderStore> _savedWorldStore() async =>
      store ?? (_worldLibrary ??= await RoomBuilderStore.open());
  OverlayEntry? devToolsEntry;
  final devToolsButtonKey = GlobalKey();
  StreamSubscription<OperationEvent>? operationSubscription;
  StreamSubscription<RoomCut>? cutSubscription;
  late final cutAnimations = RoomCutAnimations(
    vsync: this,
    onChanged: _refresh,
  );
  final Map<String, AnimationController> creationAnimations = {};
  final paperAtlas = RoomPaperAtlas();
  final renderCache = RoomRenderCache();
  final pencilInk = RoomPencilInk();
  late final gpuInk = RoomGpuInk(ink: pencilInk);
  late final previewFade = RoomPreviewFade(vsync: this, onChanged: _refresh);
  final renderer = SceneRendererController();
  late final Camera camera;
  late final Scene scene;
  late final MapLookCameraController navigation;
  bool loading = true, saveFailed = false, overlay = false;
  String? loadError, selectedObject;
  RoomItem selected = RoomItem.square;
  final placementTurns = <RoomItem, int>{};
  _Mode? mode = _Mode.build;
  _Tool tool = _Tool.scissors;
  final toolFilters = <SelectionKind>{
    SelectionKind.friend,
    SelectionKind.object,
    SelectionKind.room,
  };
  RoomTarget? _moving;
  Set<String> _movingIds = {};
  Vector3? _moveOrigin, _moveGrabOffset, _moveDelta;
  RoomPlacement? _movePlacement;
  Offset? _friendDrop;
  bool _moveValid = false, _moveGesture = false;
  RoomSurface? focus;
  bool globalFocus = false, exitedFocusGesture = false;
  RoomPlacement? preview;
  Size viewport = Size.zero;
  bool _demoFramed = false;
  final Set<String> visible = {};
  final List<Offset> stroke = [];
  DotStroke? _dotStroke;
  Offset doubleAt = Offset.zero;
  Offset? operationAt;
  Offset? pointerStart;
  final Set<int> pointers = {};
  double lastScale = 1;
  bool multitouch = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    friendTicker = createTicker(_friendTick);
    glowTicker = createTicker(_glowTick);
    visibilityTicker = createTicker(_visibilityTick);
    renderer.addListener(_rendererChanged);
    renderer.startFrameTimings();
    world =
        widget.controller ??
        widget.demo?.createWorld() ??
        RoomBuilderController();
    if (widget.demo?.properties == true) _modeForDemo();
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
      // Zoom the projection, keeping the eye above the one-unit walls even
      // at the closest magnification. Reducing near cannot fix an eye inside
      // the room: geometry behind that eye would still be clipped.
      orthographicEyeDistance: 8,
      ladderZoom: false,
      minDistance: .6,
      maxDistance: 30,
      distance: widget.demo?.distance ?? 4.8,
      lookAt: widget.demo == null
          ? Vector3(world.roomSide / 2, 0, -world.roomSide / 2)
          : Vector3(
              widget.demo!.cameraTarget(world).dx,
              0,
              -widget.demo!.cameraTarget(world).dy,
            ),
      strictZoomBounds: true,
    )..addListener(_cameraChanged);
    selection.addListener(_selectionChanged);
    _load();
    scene.preparation = paperAtlas
        .load()
        .then((_) {
          if (mounted) _refresh();
        })
        .catchError((Object _) {
          // Flat paper remains usable if image decoding is unavailable.
        });
  }

  Future<void> _load() async {
    try {
      if (widget.controller == null && widget.demo == null) {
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
      world.showGraph.addListener(_previewSettingsChanged);
      world.fadeNearbyObjects.addListener(_previewSettingsChanged);
      world.focusBackgroundOpacity.addListener(_previewSettingsChanged);
      world.focusBackgroundSaturation.addListener(_previewSettingsChanged);
      world.showRoomColors.addListener(_previewSettingsChanged);
      operationSubscription = world.operationEvents.listen(_operationEvent);
      cutSubscription = world.cutEvents.listen(_cutCreated);
      if (store != null) await store!.save(world);
    } catch (e) {
      loadError = 'Could not load the room world. Close and retry.';
    }
    if (!mounted) return;
    friendSimulation.preloadGeometry();
    friendSimulation.sync(world);
    setState(() => loading = false);
    _refresh();
    if (widget.animateFriends && !friendTicker.isActive) friendTicker.start();
  }

  void _rendererChanged() {
    if (!mounted) return;
    setState(() {});
    _refresh();
    devToolsEntry?.markNeedsBuild();
  }

  @override
  void didUpdateWidget(RoomBuilderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animateFriends != oldWidget.animateFriends) {
      _friendTime = null;
      if (widget.animateFriends) {
        friendTicker.start();
      } else {
        friendTicker.stop();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveFriendPositions();
    friendTicker.dispose();
    glowTicker.dispose();
    visibilityTicker.dispose();
    selection.removeListener(_selectionChanged);
    friendSimulation.dispose();
    for (final animation in friendReveals.values) {
      animation.dispose();
    }
    friendReveals.clear();
    unawaited(friendSound.dispose());
    selection.dispose();
    renderer.removeListener(_rendererChanged);
    renderer.dispose();
    devToolsEntry?.remove();
    devToolsEntry?.dispose();
    operationSubscription?.cancel();
    cutSubscription?.cancel();
    cutAnimations.dispose();
    for (final animation in creationAnimations.values) {
      animation.dispose();
    }
    creationAnimations.clear();
    previewFade.dispose();
    world.roomSnapTolerance.removeListener(_previewSettingsChanged);
    world.showGraph.removeListener(_previewSettingsChanged);
    world.fadeNearbyObjects.removeListener(_previewSettingsChanged);
    world.focusBackgroundOpacity.removeListener(_previewSettingsChanged);
    world.focusBackgroundSaturation.removeListener(_previewSettingsChanged);
    world.showRoomColors.removeListener(_previewSettingsChanged);
    world.removeListener(_worldChanged);
    if (widget.controller == null) world.dispose();
    navigation.dispose();
    scene.dispose();
    paperAtlas.dispose();
    super.dispose();
  }

  void _cutCreated(RoomCut cut) {
    if (!mounted) return;
    HapticFeedback.lightImpact();
    cutAnimations.play(
      cut,
      settings: world.cutEffects,
      eye: camera.position,
      color: cut.surface.key == 'floor'
          ? (world.showRoomColors.value
                ? roomDisplayColor(world.roomGraph, cut.surface.owner)
                : roomFloorColor)
          : roomWallColor,
      texture: paperAtlas.forSurface(cut.surface),
      reducedMotion: MediaQuery.disableAnimationsOf(context),
    );
  }

  void _operationEvent(OperationEvent event) {
    if (event.opcode == OperationOpcode.friendCollected) {
      // Collection is emitted inside reconciliation; wait for its final home
      // and position and for _worldChanged to sync the actor before revealing.
      scheduleMicrotask(() {
        if (!mounted || world.friends[event.entityId]?.collected != true) {
          return;
        }
        _revealFriend(event.entityId!);
      });
      return;
    }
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

  void _revealFriend(String id) {
    unawaited(friendSound.play());
    HapticFeedback.lightImpact();
    if (MediaQuery.disableAnimationsOf(context)) return;
    friendReveals.remove(id)?.dispose();
    final animation = AnimationController(
      vsync: this,
      duration: friendRevealDuration,
    );
    friendReveals[id] = animation;
    void update() {
      // Focus may start during the jump. Keep its hidden friends hidden while
      // retaining their correct post-reveal visibility for exiting focus.
      if (_isolatingArchitecture) _restoreIsolation();
      final changed = friendSimulation.reveal(world, id, animation.value);
      if (_isolatingArchitecture) _applyIsolation(scene.meshes);
      scene.markMeshesChanged(changed);
    }

    animation.addListener(update);
    animation.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        friendReveals.remove(id);
        animation.dispose();
      }
    });
    update();
    animation.forward();
  }

  void _worldChanged() {
    if (!mounted) return;
    _cancelMove(refresh: false);
    cutAnimations.retain(
      world.marks.where((m) => m.cut).map((m) => m.id).toSet(),
    );
    friendSimulation.sync(world);
    for (final id in friendReveals.keys.toList()) {
      if (world.friends[id]?.collected != true) {
        friendReveals.remove(id)?.dispose();
      }
    }
    selection.reconcile(world);
    for (final id in creationAnimations.keys.toList()) {
      if (!world.entities.containsKey(id)) {
        creationAnimations.remove(id)?.dispose();
      }
    }
    if (focus != null) {
      focus =
          world.surface(focus!.owner, focus!.key) ??
          (world.entities.containsKey(focus!.owner) &&
                  focus!.key.startsWith('@mesh/')
              ? focus
              : null);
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
    if (mounted && !overlay) {
      if (!_architectureEditing) {
        visibility.zoom(
          navigation.distance,
          reducedMotion: MediaQuery.disableAnimationsOf(context),
        );
      }
      _animateVisibility();
      if (_followingCamera && !world.fadeNearbyObjects.value) {
        // Camera-only follow: retain meshes/geometry; refresh projection uniforms.
        scene.notifyListeners();
        _hoverSelection();
      } else {
        _refresh();
      }
      setState(() {});
    }
  }

  Vector3? _onPlane(Offset at, CraftPlane frame, {double normalOffset = 0}) {
    final ray = camera.unprojectRay(at, viewport);
    return ray == null
        ? null
        : Camera.intersectPlane(
            ray: ray,
            point: frame.origin + frame.normal * normalOffset,
            normal: frame.normal,
          );
  }

  ({RoomSurface surface, Offset point})? _surfaceHit(
    Offset at, {
    bool architectureOnly = false,
  }) {
    final hits = <({RoomSurface surface, Offset point, double distance})>[];
    for (final s in world.surfaces) {
      if (architectureOnly &&
          (!world.entities[s.owner]!.item.isWallStructure ||
              (!s.wall && s.key != 'floor'))) {
        continue;
      }
      if (!visible.contains('${s.owner}/${s.key}')) {
        continue;
      }
      final p = _onPlane(
        at,
        s.frame,
        normalOffset: world.entities[s.owner]!.item.isWallStructure
            ? faceSurfaceOffset(camera, s.frame)
            : 0,
      );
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
    final direct = _surfaceHit(at);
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
      if (!compatible ||
          surface.regions.isEmpty ||
          !visible.contains('${surface.owner}/${surface.key}')) {
        continue;
      }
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
    _restoreIsolation();
    var bounds = world.bounds;
    for (final f in world.friends.values.where((f) => !f.collected)) {
      bounds = bounds.expandToInclude(
        Rect.fromCircle(center: f.position, radius: .3),
      );
    }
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
    proximity.update(
      enabled: world.fadeNearbyObjects.value && !_architectureEditing,
      eye: camera.target - camera.forward * navigation.distance,
      volumeWidth: world.roomSide,
      surfaces: world.surfaces,
      objects: world.objectGraph.nodes.values,
    );
    visible.clear();
    final meshes = <Mesh>[];
    renderCache.floorEdges.update(
      world.surfaces,
      world.volumeGraph,
      renderCache.surfaceGeometry,
    );
    visibility.retainOwners(world.entities.keys.toSet());
    for (final s in world.surfaces) {
      if (s.key == 'roof') continue;
      final e = world.entities[s.owner]!;
      if (!e.item.isWallStructure) {
        if (_surfaceOpacity(s) > .4 &&
            (_ignoresFade(s.owner, s.key) ||
                proximity.surfaceOpacity(s, world.entities) >=
                    1 - geometryEpsilon)) {
          visible.add('${s.owner}/${s.key}');
        }
        continue;
      }
      final opacity = _surfaceOpacity(s);
      if (opacity > .4 &&
          (_ignoresFade(s.owner, s.key) ||
              proximity.surfaceOpacity(s, world.entities) >=
                  1 - geometryEpsilon)) {
        visible.add('${s.owner}/${s.key}');
      }
      for (final (index, geometry) in renderCache.surfaceGeometry(s).indexed) {
        final mesh = Mesh(
          id: '${s.owner}/${s.key}/$index',
          name: e.item.label,
          geometry: geometry,
          shadeEdges: true,
          planarTexture: paperAtlas.forSurface(s),
          creaseEdges: true,
          edgeCategory: s.key == 'floor'
              ? MeshEdgeCategory.floors
              : MeshEdgeCategory.walls,
          edgeTopology: renderCache.floorEdges.topology[geometry],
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
                volumeCreationOpacity(creationAnimations[s.owner]?.value ?? 1),
            doubleSided: true,
            strokeEdges: false,
          ),
        );
        meshes.add(mesh);
      }
    }
    for (final e in world.visibleItems) {
      if (_movingIds.contains(e.id)) continue;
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
    scene.gpuOverlays = renderer.active == SceneBackend.gpu
        ? gpuInk.build(
            world,
            camera,
            viewport,
            visible,
            focus: _gridSurface,
            stroke: stroke,
            cutting: tool == _Tool.scissors,
          )
        : const [];
    meshes.addAll(cutAnimations.meshes);
    meshes.addAll(
      friendSimulation.meshes.where(
        (m) =>
            _moving?.kind != SelectionKind.friend ||
            !m.id.startsWith('@friend/${_moving!.id}/'),
      ),
    );
    meshes.addAll(_moveMeshes());
    final delta = _moveDelta;
    blobShadows.rebuild(
      world,
      friendSimulation,
      renderer.blobShadows,
      dragOffsets: {
        if (delta != null) ...{
          for (final id in _movingIds) id: Offset(delta.x, -delta.z),
          if (_moving?.kind == SelectionKind.friend)
            'friend/${_moving!.id}': Offset(delta.x, -delta.z),
        },
      },
    );
    meshes.addAll(blobShadows.meshes);
    selectionGlow.apply(world, meshes);
    _applyVisibility(meshes);
    _applyIsolation(meshes);
    scene.setMeshes(meshes);
    _hoverSelection();
    _syncTracking();
  }

  void _closeDevTools() {
    devToolsEntry?.remove();
    devToolsEntry?.dispose();
    devToolsEntry = null;
    if (mounted) setState(() {});
  }

  void _modeForDemo() {
    mode = _Mode.properties;
    if (widget.demo!.friends != null) world.showGraph.value = false;
    if (widget.demo == RoomDemo.assignment ||
        widget.demo == RoomDemo.wandering) {
      selection.select((kind: SelectionKind.friend, id: 'friend-1'));
    }
  }

  void _loadDemo(RoomDemo demo) {
    _closeDevTools();
    final route = MaterialPageRoute<void>(
      settings: RouteSettings(name: '/room-builder/demo/${demo.name}'),
      builder: (_) =>
          RoomBuilderView(demo: demo, animateFriends: widget.animateFriends),
    );
    if (widget.demo == null) {
      Navigator.of(context).push(route);
    } else {
      Navigator.of(context).pushReplacement(route);
    }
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
            math.max(
              1,
              size.height -
                  top -
                  math.max(
                    padding.bottom,
                    MediaQuery.viewInsetsOf(context).bottom,
                  ) -
                  8,
            ),
          ),
          child: RoomBuilderDevTools(
            world: world,
            renderer: renderer,
            onClose: _closeDevTools,
            onClear: _clearWorld,
            savedWorlds: RoomSavedWorldsTab(
              world: world,
              store: _savedWorldStore,
              onLoad: _loadSavedWorld,
            ),
            demo: widget.demo,
            onLoadDemo: _loadDemo,
            onReturnToWorld: widget.demo == null
                ? null
                : () {
                    _closeDevTools();
                    Navigator.of(context).pop();
                  },
          ),
        );
      },
    );
    Overlay.of(context).insert(devToolsEntry!);
    setState(() {});
  }

  void _loadSavedWorld(RoomBuilderController saved) {
    if (world.productionBusy) throw StateError('Production is still running.');
    _cancelMove(refresh: false);
    _leaveFocus();
    selection.select(null);
    selection.hover(null);
    _trackedTarget = null;
    schedulePick = null;
    _hoverAt = null;
    panShake.reset();
    _shakeTarget = null;
    preview = null;
    _dotStroke = null;
    visibility.clear();
    cutAnimations.retain({});
    for (final animation in [
      ...creationAnimations.values,
      ...friendReveals.values,
    ]) {
      animation.dispose();
    }
    creationAnimations.clear();
    friendReveals.clear();
    previewFade.clear();
    // IDs may be reused by a different world with different friend identities.
    friendSimulation.actors.clear();
    friendSimulation.movedSinceSave = false;
    _friendTime = null;
    world.restoreSavedWorld(saved);
    Rect? bounds;
    for (final room in world.rooms) {
      final rect = room.object.region.bounds;
      bounds = bounds?.expandToInclude(rect) ?? rect;
    }
    final center =
        bounds?.center ?? Offset(world.roomSide / 2, world.roomSide / 2);
    navigation.restorePose(
      lookAt: Vector3(center.dx, 0, -center.dy),
      distance: math.max(4.8, (bounds?.longestSide ?? 0) * 1.4).clamp(.6, 30),
      yaw: MapLookCameraController.defaultYaw,
    );
    devToolsEntry?.markNeedsBuild();
  }

  void _setMode(_Mode? next) {
    if (next == mode) return;
    _cancelMove();
    if (mode == _Mode.edit && next != _Mode.edit) {
      visibility.clear();
      visibilityTicker.stop();
      _visibilityTime = null;
      panShake.reset();
      _shakeTarget = null;
    }
    if (next != _Mode.edit && globalFocus) _leaveFocus();
    selection.select(null);
    setState(() {
      mode = next;
      schedulePick = null;
      _hoverAt = null;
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

  bool _toolAccepts(RoomEntity e) => _architectureEditing
      ? e.item.isWallStructure
      : toolFilters.contains(
          e.item.isWallStructure ? SelectionKind.room : SelectionKind.object,
        );

  void _beginMove(Offset at) {
    if (loading || overlay || loadError != null) return;
    multitouch = false;
    final target = selection.pick(
      at,
      world,
      scene,
      camera,
      viewport,
      friendSimulation,
      acceptsMesh: _acceptsMesh,
      kinds: toolFilters.intersection({
        SelectionKind.friend,
        SelectionKind.object,
      }),
    );
    if (target == null) return;
    if (target.kind == SelectionKind.friend) {
      final friend = world.friends[target.id]!;
      if (!friend.collected) return;
      _moveOrigin = Vector3(friend.position.dx, 0, -friend.position.dy);
    } else {
      if (!world.canPickUp(target.id)) return;
      final e = world.entities[target.id]!;
      _moveOrigin = e.frame.point(e.object.region.bounds.center);
      _movingIds = world.dependents(target.id);
    }
    navigation.pauseForHandoff();
    selection.select(null);
    _moving = target;
    _moveGesture = true;
    final plane = target.kind == SelectionKind.friend
        ? groundFrame('move')
        : world.entities[target.id]!.frame;
    final hit = _onPlane(at, plane);
    _moveGrabOffset = hit == null ? Vector3.zero() : _moveOrigin! - hit;
    HapticFeedback.selectionClick();
    _updateMove(at);
  }

  void _updateMove(Offset at) {
    final target = _moving;
    if (target == null) return;
    operationAt = at;
    RoomSurface? support;
    Vector3? point;
    var distance = double.infinity;
    final item = target.kind == SelectionKind.object
        ? world.entities[target.id]!.item
        : null;
    for (final s in world.surfaces) {
      if (_movingIds.contains(s.owner) ||
          (s.key != 'floor' && !(item == RoomItem.pillow && s.key == 'top'))) {
        continue;
      }
      final hit = _onPlane(at, s.frame);
      if (hit == null) continue;
      final adjusted = hit + _moveGrabOffset!;
      if (!s.frame.region.contains(s.frame.local(adjusted))) continue;
      final next = (hit - camera.position).length;
      if (next < distance) {
        distance = next;
        support = s;
        point = adjusted;
      }
    }
    final ground = camera.intersectGround(at, viewport);
    if (point == null && ground != null) point = ground + _moveGrabOffset!;
    if (point == null) {
      _moveValid = false;
      _movePlacement = const RoomPlacement(null, 'Choose a supporting surface');
      _friendDrop = null;
      _refresh();
      setState(() {});
      return;
    }
    if (target.kind == SelectionKind.friend) {
      _friendDrop = Offset(point.x, -point.z);
      final issue = world.friendDropIssue(target.id, _friendDrop!);
      _moveValid = issue == null;
      final markerFrame = groundFrame('friend-drop');
      _movePlacement = RoomPlacement(
        RoomEntity(
          RoomItem.pillow,
          CraftObject(
            id: '@friend-drop',
            planeId: markerFrame.id,
            kind: CraftKind.solidVolume,
            region: rectangle(
              .24,
              .24,
              origin: _friendDrop! - const Offset(.12, .12),
            ),
            depth: 0,
          ),
          markerFrame,
          support: support?.owner,
          face: 'floor',
        ),
        issue,
      );
      _moveDelta = Vector3(point.x, 0, point.z) - _moveOrigin!;
    } else {
      _movePlacement = world.previewMove(
        target.id,
        support?.frame.local(point) ?? Offset(point.x, -point.z),
        support: support,
      );
      _moveValid = _movePlacement!.valid;
      final e = _movePlacement!.entity;
      _moveDelta = e == null
          ? point - _moveOrigin!
          : e.frame.point(e.object.region.bounds.center) - _moveOrigin!;
    }
    _refresh();
    setState(() {});
  }

  Iterable<Mesh> _moveMeshes() sync* {
    final target = _moving, delta = _moveDelta;
    if (target == null || delta == null) return;
    final sources = target.kind == SelectionKind.friend
        ? friendSimulation.actors[target.id]!.meshes
        : _movingIds.expand(
            (id) => renderCache.itemMeshes(world.entities[id]!),
          );
    for (final source in sources) {
      yield Mesh(
        id: '@move/${source.id}',
        name: source.name,
        geometry: source.geometry,
        position: source.position + delta + Vector3(0, .16, 0),
        rotation: source.rotation.clone(),
        scale: source.scale.clone(),
        material: MaterialModel(
          color: _moveValid ? source.material.color : const Color(0xffed8277),
          opacity: .85,
          doubleSided: true,
          strokeEdges: false,
        ),
        gpuUnlit: source.gpuUnlit,
        textureUp: source.textureUp,
        shadeEdges: source.shadeEdges,
        planarTexture: source.planarTexture,
        castsShadow: false,
      );
    }
    if (_movePlacement case final placement?) {
      final footprint = placementFootprintMesh(placement, camera, viewport);
      if (footprint != null) yield footprint;
    }
  }

  void _dropMove() {
    final target = _moving, placement = _movePlacement, point = _friendDrop;
    _cancelMove(refresh: false);
    if (target == null) return;
    final issue = target.kind == SelectionKind.friend
        ? (point == null
              ? 'Choose clear floor space'
              : world.moveFriend(target.id, point))
        : world.moveFurniture(
            target.id,
            placement ??
                const RoomPlacement(null, 'Choose a supporting surface'),
          );
    if (issue == null) HapticFeedback.lightImpact();
    _refresh();
    setState(() {});
  }

  void _cancelMove({bool refresh = true}) {
    if (_moving == null) return;
    _moving = null;
    _movingIds = {};
    _moveOrigin = _moveGrabOffset = _moveDelta = null;
    _movePlacement = null;
    _friendDrop = null;
    _moveValid = false;
    if (refresh && mounted) {
      _refresh();
      setState(() {});
    }
  }

  void _tap(Offset at) {
    if (overlay || loading || loadError != null) return;
    if (mode == _Mode.edit && tool == _Tool.move) return;
    if (mode == _Mode.properties) {
      if (schedulePick != null) {
        _setActivityLocationAt(at);
        return;
      }
      _hoverSelection();
      final picked = selection.hovered;
      if (selection.assigning != null) {
        if (picked?.kind == SelectionKind.room) {
          if (world.assignFriend(selection.assigning!, picked!.id) == null) {
            selection.cancel();
            HapticFeedback.selectionClick();
          }
        } else {
          world.assignFriend(selection.assigning!, '');
        }
      } else {
        selection.select(picked);
      }
      return;
    }
    if (mode == _Mode.build) {
      if (preview != null) world.place(preview!);
    } else if (globalFocus && tool != _Tool.trash) {
      final next = _focusHit(at, includeFaded: false);
      if (next != null) _chooseFocus(next);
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
                mesh.visible &&
                _acceptsMesh(mesh) &&
                mesh.material.opacity >= .4 &&
                world.entities.containsKey(mesh.id.split('/').first) &&
                _toolAccepts(world.entities[mesh.id.split('/').first]!),
          )
          .firstOrNull
          ?.meshId
          .split('/')
          .first;

  RoomSurface? _focusHit(Offset at, {required bool includeFaded}) {
    if (_architectureEditing) {
      return _surfaceHit(at, architectureOnly: true)?.surface;
    }
    final hit =
        SceneHitTester(scene: scene, camera: camera, viewportSize: viewport)
            .hitTestAll(
              at,
              includeMesh: (mesh) {
                final parts = mesh.id.split('/');
                final entity = world.entities[parts.first];
                if (entity == null ||
                    !_toolAccepts(entity) ||
                    !mesh.visible ||
                    (!includeFaded && !_acceptsMesh(mesh))) {
                  return false;
                }
                final manual = entity.item.isWallStructure && parts.length > 1
                    ? visibility.opacity((owner: entity.id, face: parts[1]))
                    : visibility.entityOpacity(entity, world.entities);
                return manual > .4;
              },
            )
            .firstOrNull;
    if (hit == null) return null;
    final parts = hit.meshId.split('/');
    final entity = world.entities[parts.first]!;
    if (entity.item.isWallStructure) return world.surface(entity.id, parts[1]);
    // Furniture uses the actual picked mesh face, so dots sit on its visible
    // surface (seat, back, top, side), rather than an imaginary bounding top.
    final mesh = scene.meshes.firstWhere((m) => m.id == hit.meshId);
    final points = [
      for (final index in mesh.geometry.faces[hit.faceIndex])
        mesh.transformMatrix.transformed3(mesh.geometry.vertices[index]),
    ];
    final origin = points.first;
    final u = (points[1] - origin).normalized();
    var normal = hit.normal.normalized();
    if (normal.dot(camera.position - origin) < 0) normal = -normal;
    final v = normal.cross(u).normalized();
    final region = Region([
      for (final p in points) Offset((p - origin).dot(u), (p - origin).dot(v)),
    ]);
    final frame = CraftPlane(
      id: '${entity.id}/focus',
      origin: origin,
      u: u,
      v: v,
      region: region,
      grids: [],
      owner: entity.id,
    );
    return RoomSurface(entity.id, '@mesh/${hit.faceIndex}', frame, [region]);
  }

  void _chooseFocus(RoomSurface next, {bool center = false}) {
    focus = next;
    stroke.clear();
    selectedObject = null;
    _refresh();
    setState(() {});
    if (center) {
      final entity = world.entities[next.owner]!;
      final target = entity.item.isWallStructure
          ? next.frame.point(next.frame.region.bounds.center)
          : world.objectGraph.nodes[entity.id]?.position ??
                next.frame.point(next.frame.region.bounds.center);
      navigation.animateLookAt(target, preserveHeight: true);
    }
  }

  void _toggleFocus() {
    if (globalFocus) {
      final next = _focusHit(doubleAt, includeFaded: true);
      if (next != null &&
          (next.owner != focus?.owner || next.key != focus?.key)) {
        _chooseFocus(next, center: true);
      } else {
        _leaveFocus();
      }
      return;
    }
    if (mode != _Mode.edit || overlay || loading || loadError != null) return;
    final target = _architectureEditing
        ? _gridSurface
        : _focusHit(viewport.center(Offset.zero), includeFaded: true);
    if (_architectureEditing && target == null) return;
    navigation.pauseForHandoff();
    globalFocus = true;
    focus = target;
    operationAt = doubleAt;
    setState(() {});
    _refresh();
  }

  void _leaveFocus() {
    navigation.stopLookAt();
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

  void _pointAt(Offset at) {
    if (globalFocus) operationAt = at;
  }

  bool get _canDrawFocus =>
      focus != null && world.entities[focus!.owner]!.item.isWallStructure;

  void _beginStroke() {
    final s = focus!;
    navigation.pauseForHandoff();
    _dotStroke = DotStroke(
      points: stroke,
      cutting: tool == _Tool.scissors,
      dots: [
        for (final point in faceDots(s, faceSpacing(camera, viewport, s.frame)))
          if (camera.projectToScreen(
                s.frame.point(point, faceInkOffset(camera, s.frame)),
                viewport,
              )
              case final screen?)
            (local: point, screen: screen),
      ],
    );
  }

  void _start(ScaleStartDetails d) {
    lastScale = 1;
    panShake.reset(
      time: d.sourceTimeStamp,
      viewportWidth: viewport.width,
      travelFraction: world.shakeTravelFraction.value,
      minimumDuration: Duration(milliseconds: world.shakeDurationMs.value),
    );
    _shakeTarget =
        mode == _Mode.edit &&
            !_architectureEditing &&
            tool != _Tool.move &&
            !globalFocus &&
            d.pointerCount == 1
        ? _shakeHit()
        : null;
    exitedFocusGesture = false;
    multitouch = d.pointerCount > 1;
    if (_moving != null && !multitouch) return;
    if (!globalFocus) navigation.beginZoom();
    stroke.clear();
    if (globalFocus && !multitouch) {
      _pointAt(pointerStart ?? d.localFocalPoint);
      operationAt = d.localFocalPoint;
      if (tool != _Tool.trash && _canDrawFocus) {
        _beginStroke();
        _dotStroke!.add(pointerStart ?? d.localFocalPoint);
        _dotStroke!.add(d.localFocalPoint);
      } else if (tool == _Tool.trash) {
        selectedObject = _trashHit(d.localFocalPoint);
        _refresh();
      }
    }
  }

  void _update(ScaleUpdateDetails d) {
    if (exitedFocusGesture) return;
    if (d.pointerCount > 1) {
      if (_moveGesture) {
        _moveGesture = false;
        navigation.beginZoom();
      }
      _cancelMove();
      panShake.reset();
      _shakeTarget = null;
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
        if (d.scale < lastScale) _restoreAtZoomLimit();
        navigation.zoomByScale(d.scale / lastScale);
      }
    } else if (!multitouch) {
      if (_moving != null) return;
      if (globalFocus) {
        _pointAt(d.localFocalPoint);
        if (tool != _Tool.trash && _canDrawFocus) {
          _dotStroke?.add(d.localFocalPoint);
        } else if (tool == _Tool.trash) {
          selectedObject = _trashHit(d.localFocalPoint);
          _refresh();
        }
        setState(() {});
        if (renderer.active == SceneBackend.gpu) _refresh();
      } else if (mode == null || world.rooms.isNotEmpty) {
        if (d.focalPointDelta != Offset.zero &&
            selection.assigning == null &&
            selection.selected != null) {
          selection.select(null);
        }
        if (d.sourceTimeStamp case final time?) {
          if (panShake.add(d.focalPointDelta, time)) _hideShakeTarget();
        }
        navigation.pan(d.focalPointDelta);
      }
    }
    lastScale = d.scale;
  }

  void _end(ScaleEndDetails d) {
    if (_moveGesture) {
      _moveGesture = false;
      stroke.clear();
      return;
    }
    panShake.reset();
    _shakeTarget = null;
    if (!globalFocus && !exitedFocusGesture) navigation.endZoom();
    if (globalFocus &&
        (tool == _Tool.pencil || tool == _Tool.scissors) &&
        _canDrawFocus &&
        stroke.length > 1 &&
        !multitouch) {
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
      if (e.scrollDelta.dy > 0) _restoreAtZoomLimit();
      navigation.zoomByScroll(e.scrollDelta.dy);
    }
  }

  Future<void> _friendPipeline(RoomFriend friend) async {
    if (overlay) return;
    navigation.pauseForHandoff();
    setState(() => overlay = true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FriendPipelineView(world: world, friendId: friend.id),
      ),
    );
    if (mounted) setState(() => overlay = false);
  }

  void _pickActivityLocation(RoomFriend friend, DayPhase phase) {
    selection.select(null);
    setState(() => schedulePick = (friend: friend.id, phase: phase));
  }

  void _setActivityLocationAt(Offset at) {
    final pending = schedulePick!;
    final hit = _surfaceHit(at);
    final entity = hit == null ? null : world.entities[hit.surface.owner];
    final location =
        entity == null ||
            hit == null ||
            !(entity.item.category == 2 ||
                entity.item.isRoom && hit.surface.key == 'floor')
        ? null
        : ActivityLocation(entity.id, hit.point);
    final issue = location == null
        ? 'Choose furniture or intact floor'
        : world.setActivityLocation(pending.friend, pending.phase, location);
    if (issue != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(issue)));
    } else {
      setState(() => schedulePick = null);
      selection.select((kind: SelectionKind.friend, id: pending.friend));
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
              color: roomPhaseBackground(world.phase).withValues(alpha: .65),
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
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          _moving != null) {
        _cancelMove();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: Scaffold(
      backgroundColor: roomPhaseBackground(world.phase),
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 450),
              curve: Curves.easeInOut,
              color: roomPhaseBackground(world.phase),
            ),
          ),
          SafeArea(
            child: loading
                ? const SceneLoadingView()
                : loadError != null
                ? Center(child: Text(loadError!))
                : Column(
                    children: [
                      Row(
                        children: [
                          _button(
                            Icons.rotate_left,
                            'Rotate left',
                            !globalFocus
                                ? navigation.rotateCounterClockwise
                                : null,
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
                                      style: const TextStyle(
                                        color: Colors.white54,
                                      ),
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
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          DevToolsButton(
                            key: devToolsButtonKey,
                            minimumSize: const Size(80, 48),
                            active: devToolsEntry != null,
                            onPressed: _toggleDevTools,
                          ),
                          RoomDayControls(
                            world: world,
                            onAdvance: () async {
                              stroke.clear();
                              try {
                                await world.advancePhasePersisted((
                                  staged,
                                ) async {
                                  if (store != null) await store!.save(staged);
                                });
                              } catch (error) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Could not save day: $error',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        ],
                      ),
                      if (saveFailed)
                        Row(
                          children: [
                            const Expanded(
                              child: Text('Could not save the world.'),
                            ),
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
                                  if (!_demoFramed &&
                                      widget.demo?.friends != null) {
                                    _demoFramed = true;
                                    // Keep the entire household visible on narrow phones.
                                    navigation.restorePose(
                                      lookAt: camera.target,
                                      distance:
                                          widget.demo!.distance *
                                          math.max(1, size.height / size.width),
                                      yaw: MapLookCameraController.defaultYaw,
                                    );
                                  }
                                  _refresh();
                                  setState(() {});
                                }
                              });
                            }
                            final gridSurface = _gridSurface;
                            return MouseRegion(
                              onExit: (_) {
                                if (_architectureEditing && !globalFocus) {
                                  _hoverArchitecture(null);
                                } else {
                                  _hoverAt = null;
                                }
                              },
                              cursor: _moving != null
                                  ? SystemMouseCursors.grabbing
                                  : mode == _Mode.edit && tool == _Tool.move
                                  ? SystemMouseCursors.grab
                                  : SystemMouseCursors.basic,
                              child: Listener(
                                onPointerSignal: _scroll,
                                onPointerHover: (e) {
                                  if (_architectureEditing &&
                                      !globalFocus &&
                                      pointers.isEmpty) {
                                    _hoverArchitecture(e.localPosition);
                                  }
                                  if (globalFocus && pointers.isEmpty) {
                                    _hoverAt = e.localPosition;
                                    setState(() => _pointAt(e.localPosition));
                                    if (renderer.active == SceneBackend.gpu) {
                                      _refresh();
                                    }
                                  }
                                },
                                onPointerDown: (e) {
                                  if (pointers.isEmpty) {
                                    _moveGesture = false;
                                    pointerStart = e.localPosition;
                                  }
                                  pointers.add(e.pointer);
                                  if (pointers.length == 1 &&
                                      mode == _Mode.edit &&
                                      tool == _Tool.move) {
                                    _beginMove(e.localPosition);
                                  }
                                  if (globalFocus && pointers.length == 1) {
                                    setState(() => _pointAt(e.localPosition));
                                    if (renderer.active == SceneBackend.gpu) {
                                      _refresh();
                                    }
                                  }
                                  if (pointers.length > 1) {
                                    _cancelMove();
                                    multitouch = true;
                                    setState(() => stroke.clear());
                                  }
                                },
                                onPointerMove: (e) {
                                  if (_moving != null &&
                                      pointers.length == 1 &&
                                      !multitouch) {
                                    _updateMove(e.localPosition);
                                  }
                                  if (globalFocus &&
                                      pointers.length == 1 &&
                                      !multitouch) {
                                    setState(
                                      () => operationAt = e.localPosition,
                                    );
                                  }
                                },
                                onPointerUp: (e) {
                                  pointers.remove(e.pointer);
                                  if (_moving != null && !multitouch) {
                                    _dropMove();
                                  }
                                },
                                onPointerCancel: (e) {
                                  pointers.remove(e.pointer);
                                  _cancelMove();
                                  setState(() => stroke.clear());
                                },
                                child: GestureDetector(
                                  key: const Key('room-world'),
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: (d) => _tap(d.localPosition),
                                  // Build taps must not wait for the double-tap timeout.
                                  // Global focus is an Edit-mode gesture only.
                                  onDoubleTapDown:
                                      mode == _Mode.edit && tool != _Tool.move
                                      ? (d) => doubleAt = d.localPosition
                                      : null,
                                  onDoubleTap:
                                      mode == _Mode.edit && tool != _Tool.move
                                      ? _toggleFocus
                                      : null,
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
                                              pencilInk: pencilInk,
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
                                      if (world.showGraph.value &&
                                          !_isolatingArchitecture)
                                        IgnorePointer(
                                          child: CustomPaint(
                                            key: const Key(
                                              'room-graph-overlay',
                                            ),
                                            painter: RoomGraphPainter(
                                              volumes: world.volumeGraph,
                                              rooms: world.roomGraph,
                                              objects: world.objectGraph,
                                              doorways: world.doorwayGraph,
                                              camera: camera,
                                            ),
                                          ),
                                        ),
                                      if (mode == _Mode.build &&
                                          preview != null)
                                        RoomPlacementOverlay(
                                          placement: preview!,
                                          camera: camera,
                                          viewport: viewport,
                                          onAction: _placementAction,
                                        ),
                                      if (!_isolatingArchitecture)
                                        RoomFriendOverlay(
                                          heldFriend:
                                              _moving?.kind ==
                                                  SelectionKind.friend
                                              ? _moving!.id
                                              : null,
                                          world: world,
                                          simulation: friendSimulation,
                                          selection: selection,
                                          scene: scene,
                                          camera: camera,
                                          viewport: viewport,
                                          properties: mode == _Mode.properties,
                                          onFriend: _visitFriend,
                                          onRoster: _friendRoster,
                                        ),
                                      if (mode == _Mode.work)
                                        DailyCraftingOverlay(
                                          world: world,
                                          camera: camera,
                                          onFriend: _visitFriend,
                                        ),
                                      if (mode != null)
                                        RoomFocusReticle(
                                          events: world.operationEvents,
                                          focused: globalFocus,
                                          selectable:
                                              mode != _Mode.build ||
                                              (preview?.valid ?? false),
                                          pointer: globalFocus
                                              ? operationAt
                                              : null,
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
                              ),
                            );
                          },
                        ),
                      ),
                      ControlSetSwitcher(
                        selectedIndex: mode?.index,
                        onChanged: (index) => _setMode(
                          index == null ? null : _Mode.values[index],
                        ),
                        sets: [
                          for (final controlMode in _Mode.values)
                            ControlSet(
                              label: switch (controlMode) {
                                _Mode.build => 'Build controls',
                                _Mode.edit => 'Edit controls',
                                _Mode.properties => 'Properties',
                                _Mode.work => 'Crafting',
                              },
                              icon: switch (controlMode) {
                                _Mode.build => Icons.add_box_outlined,
                                _Mode.edit => Icons.tune,
                                _Mode.properties => Icons.ads_click,
                                _Mode.work => Icons.handyman_outlined,
                              },
                              child: controlMode == _Mode.work
                                  ? DailyCraftingTools(
                                      world: world,
                                      onFriend: _visitFriend,
                                    )
                                  : controlMode == _Mode.properties
                                  ? schedulePick != null
                                        ? Center(
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  '${schedulePick!.phase.label} · Location',
                                                ),
                                                IconButton(
                                                  tooltip: 'Cancel location',
                                                  icon: const Icon(Icons.close),
                                                  onPressed: () {
                                                    final id =
                                                        schedulePick!.friend;
                                                    setState(
                                                      () => schedulePick = null,
                                                    );
                                                    selection.select((
                                                      kind:
                                                          SelectionKind.friend,
                                                      id: id,
                                                    ));
                                                  },
                                                ),
                                              ],
                                            ),
                                          )
                                        : RoomProperties(
                                            world: world,
                                            selection: selection,
                                            onRoster: _friendRoster,
                                            onLocation: _pickActivityLocation,
                                            onPipeline: _friendPipeline,
                                          )
                                  : controlMode == _Mode.build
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
                                          if (!_architectureEditing)
                                            RoomToolFilters(
                                              key: const Key(
                                                'edit-target-filters',
                                              ),
                                              available: tool == _Tool.move
                                                  ? const [
                                                      SelectionKind.friend,
                                                      SelectionKind.object,
                                                    ]
                                                  : const [
                                                      SelectionKind.room,
                                                      SelectionKind.object,
                                                    ],
                                              enabled: toolFilters,
                                              onToggle: (kind) => setState(() {
                                                _cancelMove();
                                                if (!toolFilters.remove(kind)) {
                                                  toolFilters.add(kind);
                                                }
                                                stroke.clear();
                                                selectedObject = null;
                                                if (focus != null &&
                                                    !toolFilters.contains(
                                                      world
                                                                      .entities[focus!
                                                                          .owner]
                                                                      ?.item
                                                                      .isRoom ==
                                                                  true ||
                                                              world
                                                                      .entities[focus!
                                                                          .owner]
                                                                      ?.item ==
                                                                  RoomItem
                                                                      .partition
                                                          ? SelectionKind.room
                                                          : SelectionKind
                                                                .object,
                                                    )) {
                                                  focus = null;
                                                }
                                                _refresh();
                                              }),
                                            ),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              for (final t
                                                  in _Tool.values.where(
                                                    (t) => t != _Tool.pencil,
                                                  ))
                                                _button(
                                                  switch (t) {
                                                    _Tool.pencil => Icons.edit,
                                                    _Tool.scissors =>
                                                      Icons.content_cut,
                                                    _Tool.move =>
                                                      Icons.open_with,
                                                    _Tool.trash =>
                                                      Icons.delete_outline,
                                                  },
                                                  t.name,
                                                  () => setState(() {
                                                    _cancelMove();
                                                    if (t == _Tool.move ||
                                                        ((t == _Tool.pencil ||
                                                                t ==
                                                                    _Tool
                                                                        .scissors) &&
                                                            focus != null &&
                                                            !world
                                                                .entities[focus!
                                                                    .owner]!
                                                                .item
                                                                .isWallStructure)) {
                                                      _leaveFocus();
                                                    }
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
          if (!loading && loadError == null && renderer.preparing)
            const Positioned.fill(
              child: AbsorbPointer(child: SceneLoadingView()),
            ),
        ],
      ),
    ),
  );
}
