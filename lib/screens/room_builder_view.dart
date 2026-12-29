import '../room_builder/map_transform_gesture.dart';
import '../ui/game/workspace_tab_icon.dart';
import '../room_builder/friend_desires.dart';
import '../room_builder/thought_space.dart';
import '../ui/rotation_gizmo.dart';
import '../room_builder/assignment_links.dart';
import '../room_builder/assignment_links_overlay.dart';
import '../room_builder/assignment_outline.dart';
import '../ui/game/world_picker.dart';
import '../ui/game/vertical_split_view.dart';
import '../room_builder/friend_carousel.dart';
import '../rendering/scene_loading_view.dart';
import '../room_builder/blob_shadows.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import '../room_builder/friends.dart';
import '../room_builder/demos.dart';
import '../room_builder/saved_worlds_tab.dart';
import '../paper_crafting/workspace.dart';
import '../paper_crafting/area_tabs.dart';
import '../ui/game/floating_game_content.dart';
import '../paper_crafting/inventory.dart';
import '../room_builder/statistics.dart';
import '../room_builder/statistics_widgets.dart';
import '../paper_crafting/shop.dart';
import '../paper_crafting/library_area.dart';
import '../paper_crafting/store_exchange.dart';
import '../ui/game/side_workspace.dart';
import '../paper_crafting/settings.dart';
import '../room_builder/friend_simulation.dart';
import '../room_builder/friend_sound.dart';
import '../room_builder/selection.dart';
import '../room_builder/trash_highlight.dart';
import '../room_builder/ui_theme.dart';
import '../room_builder/selection_glow.dart';
import '../room_builder/friend_hover_outline.dart';
import '../room_builder/mesh_edits.dart';
import '../room_builder/selection_actions.dart';
import '../room_builder/friend_widgets.dart';
import '../room_builder/alerts_widget.dart';
import '../room_builder/assignment_theme.dart';
import '../room_builder/assignment_map.dart';
import '../room_builder/assignment_appearance.dart';
import '../room_builder/assignment_widgets.dart';
import '../room_builder/friend_work_widgets.dart';
import '../room_builder/friend_plan_zones.dart';
import '../room_builder/gpu_ink.dart';
import '../room_builder/grid_dots.dart';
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
import '../ui/game/view_crosshair.dart';
import '../room_builder/dev_tools.dart';
import '../room_builder/volume_creation.dart';
import '../room_builder/cut_animation.dart';
import '../room_builder/cut_effect.dart';
import '../room_builder/paper_atlas.dart';
import '../room_builder/placement_overlay.dart';
import '../room_builder/friend_navigation.dart' show friendWallClearance;
import '../room_builder/dev_settings.dart';
import '../room_builder/occupancy_overlay.dart';
import '../room_builder/dev_settings_store.dart';
import '../room_builder/graph_display.dart';
import '../gameplay/operation_event.dart';
import 'pipeline_node_editor.dart';
import 'friend_pipeline_view.dart';

enum _Mode { build, edit, properties, work, inventory, statistics }

enum _RoomSidePage { store, library }

// Edit remains an internal interaction mode; scissors live in the Build catalog.
const _toolbarModes = [
  _Mode.properties,
  _Mode.build,
  _Mode.inventory,
  _Mode.statistics,
];

enum RoomEditTool { pencil, scissors, move, trash }

class RoomBuilderView extends StatefulWidget {
  const RoomBuilderView({
    super.key,
    this.controller,
    this.store,
    this.devSettingsStore,
    this.animateFriends = true,
    this.demo,
  }) : assert(demo == null || (controller == null && store == null));
  final bool animateFriends;
  final RoomDemo? demo;
  final RoomBuilderController? controller;
  final RoomBuilderStore? store;
  final RoomDevSettingsStore? devSettingsStore;
  @override
  State<RoomBuilderView> createState() => _RoomBuilderViewState();
}

class _RoomBuilderViewState extends State<RoomBuilderView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late RoomBuilderController world;
  RoomDevSettingsStore? _devSettingsStore;
  final friendSimulation = RoomFriendSimulation();
  final friendSound = FriendCollectionSound();
  final friendReveals = <String, AnimationController>{};
  final selection = RoomSelection();
  final _statisticsCache = RoomStatisticsCache();
  RoomStatistic statistic = RoomStatistic.comfort;
  ({String friend, DayPhase phase})? schedulePick;
  String? _isolatedFriendId;
  DayPhase? _planPhase;
  String? residencyPick;
  late final AssignmentAppearance _assignmentAppearance;
  final _assignmentBaseFilters = <Mesh, ColorFilter?>{};
  void _restoreAssignmentAppearance() {
    for (final entry in _assignmentBaseFilters.entries) {
      entry.key.appearanceFilter = entry.value;
    }
    _assignmentBaseFilters.clear();
  }

  void _assignmentAppearanceTick() {
    if (!mounted || loading || (!_assigningLocations && _cardFriend == null)) {
      return;
    }
    _applyVisibility(scene.meshes);
    _applyAssignmentAppearance(scene.meshes);
    scene.markMeshesChanged(scene.meshes.toSet());
    setState(() {});
  }

  void _applyAssignmentAppearance(Iterable<Mesh> meshes) {
    if (!_assigningLocations && _cardFriend == null) return;
    for (final mesh in meshes) {
      final owner = meshOwner(mesh), entity = world.entities[owner];
      final floorOrContents =
          entity != null &&
          (!entity.item.isRoom ||
              mesh.id.split('/').elementAtOrNull(1) == 'floor');
      final color = floorOrContents ? _assignmentAppearance.color(owner) : null;
      if (!_assigningLocations) {
        // Preserve architecture/material opacity and only tint assigned contents.
        if (color != null) {
          mesh.selectionGlow = .6 * color.a;
          mesh.selectionColor = color.withValues(alpha: 1);
        }
        continue;
      }
      _assignmentBaseFilters.putIfAbsent(mesh, () => mesh.appearanceFilter);
      final strength = color?.a ?? 0;
      mesh.appearanceFilter = strength >= .999
          ? _assignmentBaseFilters[mesh]
          : ColorFilter.matrix(statisticsTint(.18 * (1 - strength)));
      mesh.selectionGlow = color == null ? 0 : .6 * color.a;
      mesh.selectionColor = color == null
          ? statisticsBackground
          : Color.lerp(
              statisticsBackground,
              color.withValues(alpha: 1),
              color.a,
            )!;
    }
  }

  FriendAssignmentMap? _assignmentMap;
  String? _assignmentMapFriend;
  FriendAssignmentMap _mapForAssignments(RoomFriend friend) {
    if (_assignmentMap == null || _assignmentMapFriend != friend.id) {
      _assignmentMap = FriendAssignmentMap.build(
        world,
        friend,
        overrides: _assignmentOverrides,
      );
      _assignmentMapFriend = friend.id;
    }
    return _assignmentMap!;
  }

  // Picker taps update only this preview; accept makes one world/history change.
  ActivityLocation? _assignmentDraft;
  Map<AssignmentSlot, ActivityLocation> get _assignmentOverrides =>
      _assigningLocations && _assignmentDraft != null
      ? {_assignmentSlot: _assignmentDraft!}
      : const {};
  ActivityLocation? get _assignmentChoice =>
      _assigningLocations ? (_assignmentDraft ?? _assignmentAtReticle()) : null;

  bool get _assigningLocations => residencyPick != null || schedulePick != null;
  RoomFriend? get _assignmentFriend =>
      world.friends[residencyPick ?? schedulePick?.friend];
  AssignmentSlot get _assignmentSlot => residencyPick != null
      ? AssignmentSlot.residency
      : AssignmentSlot.forPhase(schedulePick!.phase);
  final _alertsMenu = MenuController();
  bool _editingFriendGeometry = false;
  RoomFriend? get _isolatedFriend => world.friends[_isolatedFriendId];
  bool get _friendPlanning =>
      globalFocus && _isolatedFriend != null && !_editingFriendGeometry;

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
  late final friendHoverOutline = RoomFriendHoverOutlinePainter(
    scene: scene,
    glow: selectionGlow,
    selectionChanges: selection,
  );
  final meshEdits = RoomMeshEdits();
  bool _drawingGesture = false;
  late final Ticker glowTicker;
  Duration? _glowTime;
  int _selectionRevision = 0;
  bool _syncingSelection = false, _followingCamera = false;
  RoomTarget? _trackedTarget;
  RoomTarget? _moveActionTarget;
  Rect? _moveActionBounds;
  bool _moveWithCamera = false;
  double _moveAimHeight = 0;
  final _worldSurfaceKey = GlobalKey();
  final _selectionActionsKey = GlobalKey();
  final _topControlsKey = GlobalKey();

  final _friendSignalSessions = FriendSignalSessions();
  final _friendDesireCache = FriendDesireCache();
  final _thoughtSpaceKey = GlobalKey<ThoughtSpaceState>();
  String? _thoughtFriendId;
  Rect _thoughtOrigin = Rect.zero;
  void _openThoughtSpace(RoomFriend friend, Rect origin) {
    if (overlay || _thoughtFriendId != null) return;
    navigation.pauseForHandoff();
    setState(() {
      _thoughtFriendId = friend.id;
      _thoughtOrigin = origin;
      overlay = true;
    });
  }

  void _closeThoughtSpace() {
    if (!mounted) return;
    setState(() {
      _thoughtFriendId = null;
      overlay = false;
    });
  }

  String? _friendCardId;
  String? _assignmentReturnFriend;
  ({_Mode? mode, RoomTarget? target, Vector3 at, double distance})?
  _pickerReturnWorld;
  ({Vector3 at, double distance})? _beforeFriendCard;
  RoomFriend? get _cardFriend => world.friends[_friendCardId];

  void _openFriendCard(RoomFriend friend) {
    if (!friend.collected || !mounted) return;
    _resetSelectTap();
    _cancelMove();
    if (globalFocus) _leaveFocus();
    _beforeFriendCard ??= (
      at: camera.target.clone(),
      distance: navigation.distance,
    );
    _setMode(_Mode.properties);
    setState(() {
      _friendCardId = friend.id;
      residencyPick = null;
      schedulePick = null;
    });
    selection.cancel();
    selection.select((kind: SelectionKind.friend, id: friend.id));
    _syncTracking();
    navigation.animateDistance(1.25);
    _refresh();
  }

  void _closeFriendCard({bool restoreCamera = true}) {
    if (_friendCardId == null) return;
    setState(() => _friendCardId = null);
    selection.select(null);
    if (restoreCamera) {
      final pose = _beforeFriendCard;
      _beforeFriendCard = null;
      if (pose != null) {
        navigation.animateLookAt(pose.at, preserveHeight: true);
        navigation.animateDistance(pose.distance);
      }
    }
    _refresh();
  }

  void _syncTracking() {
    final target =
        mode == _Mode.properties && !globalFocus && selection.assigning == null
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
    if (_moving == null && selection.selected != _moveActionTarget) {
      _moveActionTarget = null;
    }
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
    selectionGlow.hovered = mode == _Mode.properties && !globalFocus
        ? selection.hovered
        : null;
    scene.markMeshesChanged(selectionGlow.apply(world, scene.meshes));
    if (_assigningLocations || _cardFriend != null) {
      _applyAssignmentAppearance(scene.meshes);
      scene.markMeshesChanged(scene.meshes.toSet());
    }
    if (selectionGlow.fading && !glowTicker.isActive) {
      _glowTime = null;
      glowTicker.start();
    }
  }

  void _glowTick(Duration elapsed) {
    final previous = _glowTime ?? Duration.zero;
    _glowTime = elapsed;
    selectionGlow.advance((elapsed - previous).inMicroseconds / 1000000);
    selectionGlow.hovered = mode == _Mode.properties && !globalFocus
        ? selection.hovered
        : null;
    scene.markMeshesChanged(selectionGlow.apply(world, scene.meshes));
    if (_assigningLocations || _cardFriend != null) {
      _applyAssignmentAppearance(scene.meshes);
      scene.markMeshesChanged(scene.meshes.toSet());
    }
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
        globalFocus ||
        _assigningLocations ||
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
      !_friendPlanning &&
      (mode == _Mode.edit || (mode == _Mode.properties && globalFocus)) &&
      (tool == RoomEditTool.pencil || tool == RoomEditTool.scissors);
  bool get _isolatingArchitecture =>
      _architectureEditing && globalFocus && focus != null;
  Offset? _hoverAt;
  bool get _trashing => mode == _Mode.edit && tool == RoomEditTool.trash;
  bool _trashUsesPointer = false;
  Offset? _trashPointer;
  Offset? get _trashAim =>
      _trashUsesPointer ? _trashPointer : viewport.center(Offset.zero);
  final _trashMaterials = <Mesh, MaterialModel>{};

  Set<Mesh> _restoreTrashMaterials() {
    final changed = _trashMaterials.keys.toSet();
    for (final entry in _trashMaterials.entries) {
      entry.key.material = entry.value;
    }
    _trashMaterials.clear();
    return changed;
  }

  bool _updateTrashTarget({bool force = false}) {
    final at = _trashAim;
    final target = _trashing && at != null && !viewport.isEmpty
        ? _trashHit(at)
        : null;
    final changedTarget = selectedObject != target;
    if (!changedTarget && !force) return false;
    final changed = _restoreTrashMaterials();
    selectedObject = target;
    if (target != null) {
      for (final mesh in scene.meshes.where(
        (m) => m.id.startsWith('$target/'),
      )) {
        final material = mesh.material;
        _trashMaterials[mesh] = material;
        mesh.material = MaterialModel(
          color: roomTrashColor,
          opacity: material.opacity,
          doubleSided: material.doubleSided,
          wireframe: material.wireframe,
          strokeEdges: material.strokeEdges,
          surfaceGrid: material.surfaceGrid,
        );
        changed.add(mesh);
      }
    }
    scene.markMeshesChanged(changed);
    return changedTarget;
  }

  void _trashPointerEvent(PointerEvent event) {
    _trashUsesPointer = event.kind == PointerDeviceKind.mouse;
    _trashPointer = _trashUsesPointer ? event.localPosition : null;
    if (_trashing && _updateTrashTarget()) setState(() {});
  }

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
    if (!globalFocus || focus == null) return;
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
    if (_trashing ||
        _friendPlanning ||
        _assigningLocations ||
        _cardFriend != null ||
        _moving != null ||
        _moveActionTarget != null) {
      return null;
    }
    if (globalFocus) return focus;
    if (_architectureEditing) {
      return _surfaceHit(
        tool == RoomEditTool.scissors
            ? viewport.center(Offset.zero)
            : _hoverAt ?? viewport.center(Offset.zero),
        architectureOnly: true,
      )?.surface;
    }
    if ((mode != _Mode.properties && mode != _Mode.edit) ||
        navigation.distance >= RoomGridDots.previewDistance) {
      return null;
    }
    // Select replaced the old Edit toolbar. Preview the same actual face that
    // entering isolation will edit, including furniture's rendered mesh faces.
    // This respects fading/occlusion instead of seeing walls through furniture.
    final surface = _focusHit(
      viewport.center(Offset.zero),
      includeFaded: false,
    );
    return surface != null && world.entities.containsKey(surface.owner)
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
    if (_friendPlanning) {
      if (mesh.id.startsWith('@friend/$_isolatedFriendId/')) return true;
      final owner = meshOwner(mesh);
      for (final phase in _isolatedFriend!.daytimeSlots) {
        final location = world.scheduledLocation(_isolatedFriend!, phase);
        if (location?.entityId == owner) return true;
        final room = world.roomGraph.rooms[world.locationRoom(location)];
        if (room?.volumes.contains(owner) == true ||
            (world.objectGraph.nodes[owner]?.rooms.any(
                  (id) => id == room?.id,
                ) ??
                false)) {
          return true;
        }
      }
      return false;
    }
    if (key.key.startsWith('@mesh/') && mesh.id.startsWith('${key.owner}/')) {
      return true;
    }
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

  // In Select, zoom opens up architecture while interior objects remain solid.
  // Leave the stored fades intact so other tools recover their current state.
  bool _ignoresFade(String owner, [String? face]) =>
      _architectureEditing ||
      _moving?.id == owner ||
      (mode == _Mode.properties &&
          world.entities[owner]?.item.isWallStructure != true) ||
      ((mode == _Mode.edit && tool == RoomEditTool.move) &&
          world.canPickUp(owner)) ||
      (globalFocus &&
          focus?.owner == owner &&
          (world.entities[owner]?.item.isWallStructure != true ||
              focus?.key == face));

  // Trash keeps nearby crafts solid, but still honors deliberate shake hiding.
  bool _trashKeepsOpaque(String owner) => _trashing && world.canPickUp(owner);

  double _surfaceOpacity(RoomSurface surface) => _assigningLocations
      ? (surface.key == 'floor' ? 1 : FriendAssignmentTheme.wallOpacity)
      :
        // This also gates picking/ink. Background rendering is faded separately,
        // so even a 100% opacity setting cannot make another surface editable.
        _isolatingArchitecture &&
            (surface.owner != focus!.owner || surface.key != focus!.key)
      ? 0
      : _ignoresFade(surface.owner, surface.key)
      ? 1
      : _trashKeepsOpaque(surface.owner)
      ? visibility.surfaceOpacity(surface, world.entities)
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
    if (_trashKeepsOpaque(entity.id) ||
        _ignoresFade(entity.id, parts.length > 1 ? parts[1] : null)) {
      return true;
    }
    final fade = entity.item.isWallStructure && parts.length > 1
        ? proximity.opacity((owner: entity.id, face: parts[1]))
        : proximity.entityOpacity(entity, world.entities);
    // Keep walls selectable through the first part of the fade; closer in,
    // their ray hits yield to furniture/friends inside the space.
    return fade >= (mode == _Mode.properties ? .6 : 1 - geometryEpsilon);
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
      if (_trashKeepsOpaque(entity.id)) {
        opacity = visibility.entityOpacity(entity, world.entities);
      }
      if (entity.item.isWallStructure && !blob && parts.length > 1) {
        opacity = math.min(
          opacity,
          math.min(
            visibility.opacity((owner: entity.id, face: parts[1])),
            proximity.opacity((owner: entity.id, face: parts[1])),
          ),
        );
      }
      if (_ignoresFade(
        entity.id,
        !blob && parts.length > 1 ? parts[1] : null,
      )) {
        opacity = 1;
      }
      if (_assigningLocations) {
        opacity =
            entity.item.isWallStructure &&
                !blob &&
                parts.length > 1 &&
                parts[1] != 'floor'
            ? FriendAssignmentTheme.wallOpacity
            : 1;
      }
      if (_assigningLocations && entity.item == RoomItem.partition && !blob) {
        opacity = .5 + .5 * (_assignmentAppearance.color(entity.id)?.a ?? 0);
      }
      if (blob) {
        opacity *= .38;
      } else {
        opacity *= volumeCreationOpacity(
          creationAnimations[entity.id]?.value ?? 1,
        );
      }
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
      _clearInventoryPlacement();
      friendTicker.stop();
      _saveFriendPositions();
    }
  }

  void _hoverSelection() {
    if (mode != _Mode.properties ||
        globalFocus ||
        _moving != null ||
        (schedulePick != null || residencyPick != null)) {
      selection.hover(null);
      return;
    }
    if (viewport.isEmpty) return;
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
    if (friend.collected) {
      _openFriendCard(friend);
      return;
    }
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
  final gridDots = RoomGridDots();
  late final Ticker gridTicker;
  Duration? _gridTime;

  void _gridTick(Duration elapsed) {
    final previous = _gridTime ?? Duration.zero;
    _gridTime = elapsed;
    gridDots.advance(elapsed - previous);
    if (renderer.active == SceneBackend.gpu) {
      scene.markMeshesChanged(gpuInk.updateGridOpacity(gridDots));
    }
    if (!gridDots.animating) {
      gridTicker.stop();
      _gridTime = null;
    }
  }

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
  RoomEditTool tool = RoomEditTool.scissors;
  double? _moveRotation, _placementRotation;
  bool get _rotating => _moveRotation != null || _placementRotation != null;
  RoomTarget? _moving;
  Set<String> _movingIds = {};
  Vector3? _moveOrigin, _moveGrabOffset, _moveDelta;
  RoomPlacement? _movePlacement;
  Offset? _friendDrop;
  SurfaceLocation? _friendSurfaceDrop;
  bool _moveValid = false, _moveGesture = false;
  RoomSurface? focus;
  bool globalFocus = false, exitedFocusGesture = false;
  RoomPlacement? preview;
  StockDrag? _inventoryDrag;
  Offset? _inventoryDragAt;
  final _inventoryHologram = ValueNotifier(false);
  late final _inventoryPop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..addListener(_refresh);
  bool get _inventoryReticle =>
      mode == _Mode.inventory &&
      world.placementItem != null &&
      _inventoryDrag == null;
  bool get _reticlePlacement => mode == _Mode.build || _inventoryReticle;
  Size viewport = Size.zero;
  bool _demoFramed = false;
  final Set<String> visible = {};
  final List<Offset> stroke = [];
  DotStroke? _dotStroke;
  Offset? operationAt;
  Offset? _focusPointer;
  Offset? pointerStart;
  final Set<int> pointers = {};
  final _mapTransform = MapTransformGesture();
  final _touchPositions = <int, Offset>{};
  bool _touchTransformPending = false;
  bool _touchTransformScheduled = false;
  bool _extraTouch = false;

  void _touchDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return;
    if (_touchPositions.isEmpty) _extraTouch = false;
    _touchTransformPending = false;
    _touchPositions[event.pointer] = event.localPosition;
    if (_touchPositions.length > 2) _extraTouch = true;
    if (_touchPositions.length == 2 && !_extraTouch) {
      _mapTransform.startTouches(
        _touchPositions.values.first,
        _touchPositions.values.last,
      );
    }
  }

  bool get _rawMapTransform =>
      !globalFocus &&
      !_extraTouch &&
      _touchPositions.length == 2 &&
      _mapTransform.hasTouchPair;

  void _touchMove(PointerMoveEvent event) {
    if (!_touchPositions.containsKey(event.pointer)) return;
    _touchPositions[event.pointer] = event.localPosition;
    if (!_rawMapTransform) return;
    _touchTransformPending = true;
    if (_touchTransformScheduled) return;
    _touchTransformScheduled = true;
    // Pointer events arrive separately. Judge both contacts together rather
    // than locking a pinch from the first half of a finger/thumb movement.
    WidgetsBinding.instance.scheduleFrameCallback((_) {
      _touchTransformScheduled = false;
      if (mounted) _flushTouchTransform();
    });
  }

  void _flushTouchTransform() {
    if (!_touchTransformPending) return;
    _touchTransformPending = false;
    if (!_rawMapTransform) return;
    _applyMapTransform(
      _mapTransform.updateTouches(
        _touchPositions.values.first,
        _touchPositions.values.last,
      ),
    );
  }

  void _applyMapTransform(({double zoom, int turn}) change) {
    if (change.turn != 0) {
      // Match the projected map: clockwise moves its right-hand side down.
      if (change.turn > 0) {
        navigation.rotateClockwise();
      } else {
        navigation.rotateCounterClockwise();
      }
    } else if (change.zoom != 1) {
      if (_friendCardId == null && change.zoom < 1) _restoreAtZoomLimit();
      navigation.zoomByScale(change.zoom);
    }
  }

  void _mapScaleUpdate(ScaleUpdateDetails details) {
    if (_rawMapTransform) return;
    if (_touchPositions.isNotEmpty) {
      // Three-finger input keeps the existing zoom behavior, without turning.
      navigation.zoomByScale(details.scale / lastScale);
    } else {
      _applyMapTransform(
        _mapTransform.update(
          scale: details.scale,
          rotation: details.rotation,
          allowRotation: details.pointerCount == 2,
        ),
      );
    }
  }

  double lastScale = 1;
  bool multitouch = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _assignmentAppearance = AssignmentAppearance(
      this,
      _assignmentAppearanceTick,
    );
    friendTicker = createTicker(_friendTick);
    glowTicker = createTicker(_glowTick);
    visibilityTicker = createTicker(_visibilityTick);
    gridTicker = createTicker(_gridTick);
    renderer.addListener(_rendererChanged);
    renderer.startFrameTimings();
    world =
        widget.controller ??
        widget.demo?.createWorld() ??
        RoomBuilderController();
    if (world.paper != null && world.entities.isNotEmpty) {
      selected = RoomItem.floor;
    }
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
        selected = world.paper != null && world.entities.isNotEmpty
            ? RoomItem.floor
            : RoomItem.square;
      } else {
        store = widget.store;
      }
      if (widget.devSettingsStore != null || widget.controller == null) {
        try {
          _devSettingsStore =
              widget.devSettingsStore ?? await RoomDevSettingsStore.open();
          final settings = await _devSettingsStore!.load();
          if (!mounted) return;
          if (settings != null) {
            RoomDevSettings.apply(settings, world, renderer);
          }
        } catch (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _showActionAlert(
                'Could not load Devtools settings. Save settings to replace them.',
              );
            }
          });
        }
      }
      world.addListener(_worldChanged);
      world.uiTheme.addListener(_uiThemeChanged);
      world.roomSnapTolerance.addListener(_previewSettingsChanged);
      world.showGraph.addListener(_previewSettingsChanged);
      world.showAssignmentIcons.addListener(_previewSettingsChanged);
      world.assignmentIconSize.addListener(_previewSettingsChanged);
      world.wallAlignment.addListener(_wallAlignmentChanged);
      for (final setting in [
        world.showTraversal,
        world.hopRise,
        world.hopDrop,
        world.hopGap,
        world.happyHopThreshold,
      ]) {
        setting.addListener(_previewSettingsChanged);
      }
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

  Timer? _uiThemeSave;
  void _uiThemeChanged() {
    if (!mounted) return;
    scene.markMeshesChanged(selectionGlow.apply(world, scene.meshes));
    if (_assigningLocations || _cardFriend != null) {
      _applyAssignmentAppearance(scene.meshes);
      scene.markMeshesChanged(scene.meshes.toSet());
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) devToolsEntry?.markNeedsBuild();
    });
    _uiThemeSave?.cancel();
    if (store != null) {
      _uiThemeSave = Timer(const Duration(milliseconds: 250), () {
        store!.save(world).catchError((Object _) {
          if (mounted) setState(() => saveFailed = true);
        });
      });
    }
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
    _resetSelectTap();
    _friendPickup.dispose();
    _actionAlertAnimation.dispose();
    _actionAlertTimer?.cancel();
    _inventoryPop.dispose();
    _inventoryHologram.dispose();
    _paperEntrance.dispose();
    _sideEntrance.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _saveFriendPositions();
    friendTicker.dispose();
    glowTicker.dispose();
    visibilityTicker.dispose();
    gridTicker.dispose();
    _assignmentAppearance.dispose();
    gridDots.dispose();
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
    world.showAssignmentIcons.removeListener(_previewSettingsChanged);
    world.assignmentIconSize.removeListener(_previewSettingsChanged);
    world.wallAlignment.removeListener(_wallAlignmentChanged);
    for (final setting in [
      world.showTraversal,
      world.hopRise,
      world.hopDrop,
      world.hopGap,
      world.happyHopThreshold,
    ]) {
      setting.removeListener(_previewSettingsChanged);
    }
    world.fadeNearbyObjects.removeListener(_previewSettingsChanged);
    world.focusBackgroundOpacity.removeListener(_previewSettingsChanged);
    world.focusBackgroundSaturation.removeListener(_previewSettingsChanged);
    world.showRoomColors.removeListener(_previewSettingsChanged);
    world.uiTheme.removeListener(_uiThemeChanged);
    if (_uiThemeSave?.isActive == true) {
      _uiThemeSave?.cancel();
      store?.save(world).catchError((Object _) {});
    }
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
      color: cut.surface.key.startsWith('@mesh/')
          ? (_focusMesh?.material.color ?? roomWallColor)
          : cut.surface.key == 'floor'
          ? (world.showRoomColors.value
                ? roomDisplayColor(world.roomGraph, cut.surface.owner)
                : roomFloorColor)
          : roomWallColor,
      texture: paperAtlas.forSurface(cut.surface),
      reducedMotion: MediaQuery.disableAnimationsOf(context),
    );
  }

  String? _actionAlert;
  Timer? _actionAlertTimer;
  late final _actionAlertAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  void _showActionAlert(String message) {
    if (!mounted) return;
    _actionAlertTimer?.cancel();
    setState(() => _actionAlert = message);
    if (MediaQuery.disableAnimationsOf(context)) {
      _actionAlertAnimation.value = 1;
    } else {
      _actionAlertAnimation.forward(from: 0);
    }
    _actionAlertTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _actionAlert = null);
    });
  }

  Widget _actionAlertText() => IgnorePointer(
    child: Semantics(
      liveRegion: true,
      child: AnimatedBuilder(
        animation: _actionAlertAnimation,
        builder: (context, child) {
          final t = _actionAlertAnimation.value;
          final reduced = MediaQuery.disableAnimationsOf(context);
          final opacity = reduced
              ? 1.0
              : .6 + .4 * math.cos(t * math.pi * 2).abs();
          return Opacity(opacity: opacity.clamp(0, 1), child: child);
        },
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            _actionAlert!,
            key: const Key('room-action-alert'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xffff6862),
              fontWeight: FontWeight.w600,
              shadows: floatingGameShadows,
            ),
          ),
        ),
      ),
    ),
  );

  void _operationEvent(OperationEvent event) {
    if (event.reason.isNotEmpty && mounted) _showActionAlert(event.reason);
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
    if (event.opcode != OperationOpcode.entityPlaced || !mounted) return;
    final id = event.entityId;
    if (id == null || !world.entities.containsKey(id)) return;
    HapticFeedback.lightImpact();
    if (MediaQuery.disableAnimationsOf(context)) return;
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
    final friend = world.friends[id];
    if (friend != null) _openFriendCard(friend);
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
      _followSelected();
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
    _friendDesireCache.invalidate();
    if (!mounted) return;
    _statisticsCache.invalidate();
    _assignmentMap = null;
    _cancelMove(refresh: false);
    cutAnimations.retain(
      world.marks.where((m) => m.cut).map((m) => m.id).toSet(),
    );
    friendSimulation.sync(world);
    if (_assigningLocations && _assignmentFriend?.collected != true) {
      residencyPick = null;
      schedulePick = null;
    }
    if (schedulePick case final pick?) {
      final friend = world.friends[pick.friend]!;
      if (!friend.daytimeSlots.contains(pick.phase)) {
        schedulePick = (friend: friend.id, phase: friend.daytimeSlots.last);
      }
    }
    if (_isolatedFriend case final friend?) {
      if (_planPhase != null && !friend.daytimeSlots.contains(_planPhase)) {
        _planPhase = friend.daytimeSlots.last;
      }
    }
    for (final id in friendReveals.keys.toList()) {
      if (world.friends[id]?.collected != true) {
        friendReveals.remove(id)?.dispose();
      }
    }
    if (_thoughtFriendId != null &&
        world.friends[_thoughtFriendId]?.collected != true) {
      _closeThoughtSpace();
    }
    if (_friendCardId != null && _cardFriend?.collected != true) {
      _closeFriendCard();
    }
    selection.reconcile(world);
    for (final id in creationAnimations.keys.toList()) {
      if (!world.entities.containsKey(id)) {
        creationAnimations.remove(id)?.dispose();
      }
    }
    if (_isolatedFriendId != null && _isolatedFriend?.collected != true) {
      _leaveFocus();
    }
    if (focus != null) {
      focus =
          world.surface(focus!.owner, focus!.key) ??
          ((world.entities.containsKey(focus!.owner) ||
                      (focus!.owner.startsWith('@friend/') &&
                          world.friends.containsKey(
                            focus!.owner.substring(8),
                          ))) &&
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

  Future<void> _saveDevSettings() async {
    final snapshot = RoomDevSettings.capture(world, renderer);
    _devSettingsStore ??=
        widget.devSettingsStore ?? await RoomDevSettingsStore.open();
    await _devSettingsStore!.save(snapshot);
  }

  void _wallAlignmentChanged() {
    if (!mounted) return;
    if (_moving != null) {
      _updateMove(
        _moveWithCamera
            ? viewport.center(Offset.zero)
            : operationAt ?? viewport.center(Offset.zero),
      );
    } else {
      _previewSettingsChanged();
    }
  }

  void _cameraChanged() {
    if (mounted && !overlay) {
      if (_moving != null && _moveWithCamera) {
        _updateMove(viewport.center(Offset.zero));
        return;
      }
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
    Set<String> ignoredOwners = const {},
  }) {
    final hits = <({RoomSurface surface, Offset point, double distance})>[];
    for (final s in world.surfaces) {
      if (ignoredOwners.contains(s.owner)) continue;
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
    var direct = _surfaceHit(at);
    if (!selected.isOpening &&
        (_placementRotation != null || !world.wallAlignment.value) &&
        direct?.surface.wall == true) {
      direct = null;
    }
    if (direct?.surface.wall == true) return direct;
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
    _restoreAssignmentAppearance();
    _restoreIsolation();
    _restoreTrashMaterials();
    _assignmentAppearance.update(
      world,
      _assignmentFriend ?? _cardFriend,
      _assigningLocations ? _assignmentSlot : null,
      overrides: _assignmentOverrides,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
    );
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
    renderCache.wallEdges.update(world.surfaces, renderCache.surfaceGeometry);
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
          // Canvas uses painter ordering: flat floors belong beneath actors,
          // regardless of a large floor triangle's average camera depth.
          groundPlane: s.key == 'floor',
          shadeEdges: true,
          planarTexture: paperAtlas.forSurface(s),
          creaseEdges: true,
          edgeCategory: s.key == 'floor'
              ? MeshEdgeCategory.floors
              : MeshEdgeCategory.walls,
          edgeTopology:
              renderCache.floorEdges.topology[geometry] ??
              renderCache.wallEdges.topology[geometry],
          textureUp: s.frame.u,
          material: MaterialModel(
            color: volumeCreationColor(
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
          colors: world.paper?.placed[e.id]?.colors,
          creationProgress: creationAnimations[e.id]?.value ?? 1,
        ),
      );
    }
    if (_reticlePlacement || _inventoryDragAt != null) {
      preview = _placementAt(_inventoryDragAt ?? viewport.center(Offset.zero));
      final footprint = placementFootprintMesh(preview!, camera, viewport);
      if (footprint != null) meshes.add(footprint);
      final entity = preview?.entity;
      if (entity != null && !entity.item.isRoom) {
        if (_inventoryDragAt != null) {
          final scale =
              .18 + .82 * Curves.easeOutBack.transform(_inventoryPop.value);
          final pivot = entity.frame.point(entity.object.region.bounds.center);
          for (final source in renderCache.previewMeshes(entity)) {
            meshes.add(
              Mesh(
                id: '@inventory-preview/${source.id}',
                name: source.name,
                geometry: source.geometry,
                material: MaterialModel(
                  color: preview!.valid
                      ? const Color(0xffb8d8b8)
                      : const Color(0xffed8277),
                  opacity: .45,
                  doubleSided: true,
                  strokeEdges: true,
                ),
                scale: Vector3.all(scale),
                position: source.position + pivot * (1 - scale),
                gpuUnlit: true,
                castsShadow: false,
              ),
            );
          }
        } else if (preview!.valid) {
          meshes.addAll(renderCache.previewMeshes(entity));
        }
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
    meshes.addAll(cutAnimations.meshes);
    meshes.addAll(
      friendSimulation.meshes.where(
        (m) =>
            (_moving?.kind != SelectionKind.friend ||
                !m.id.startsWith('@friend/${_moving!.id}/')) &&
            !_movingRiders.any((id) => m.id.startsWith('@friend/$id/')),
      ),
    );
    meshes.addAll(_moveMeshes());
    final delta = _moveDelta;
    blobShadows.rebuild(
      world,
      friendSimulation,
      renderer.blobShadows,
      dragAngle: _moveRotationDelta,
      dragPivot: _moveOrigin == null
          ? Offset.zero
          : Offset(_moveOrigin!.x, -_moveOrigin!.z),
      dragOffsets: {
        if (delta != null) ...{
          for (final id in _movingIds) id: Offset(delta.x, -delta.z),
          for (final id in _movingRiders)
            'friend/$id': Offset(delta.x, -delta.z),
          if (_moving?.kind == SelectionKind.friend)
            'friend/${_moving!.id}': Offset(delta.x, -delta.z),
        },
      },
    );
    meshes.addAll(blobShadows.meshes);
    meshEdits.apply(world, meshes);
    if (focus != null && focus!.key.startsWith('@mesh/')) {
      final mesh = meshes
          .where((m) => focus!.key.startsWith('@mesh/${m.id}/'))
          .firstOrNull;
      if (mesh != null) focus = meshEdits.refreshSurface(world, focus!, mesh);
    }
    final gridSurface = _gridSurface;
    gridDots.update(
      gridSurface,
      gridSurface == null
          ? .125
          : faceSpacing(camera, viewport, gridSurface.frame),
      reducedMotion: MediaQuery.disableAnimationsOf(context),
    );
    if (gridDots.animating && !gridTicker.isActive) {
      _gridTime = null;
      gridTicker.start();
    }
    scene.gpuOverlays =
        renderer.active == SceneBackend.gpu && !_assigningLocations
        ? gpuInk.build(
            world,
            camera,
            viewport,
            visible,
            focus: gridSurface,
            gridDots: gridDots,
            stroke: stroke,
            cutting: tool == RoomEditTool.scissors,
          )
        : const [];

    selectionGlow.hovered = mode == _Mode.properties && !globalFocus
        ? selection.hovered
        : null;
    selectionGlow.apply(world, meshes);
    _applyVisibility(meshes);
    _applyIsolation(meshes);
    _applyAssignmentAppearance(meshes);
    scene.setMeshes(meshes);
    _updateTrashTarget(force: true);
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
    _friendSignalSessions.clear();
    _clearInventoryPlacement(refresh: false);
    _closeDevTools();
    _leaveFocus();
    world.clear();
    selected = RoomItem.square;
    _setMode(_Mode.build);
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
            onSaveSettings: _saveDevSettings,
            onClose: _closeDevTools,
            onClear: _clearWorld,
            craftSettings: world.paper == null
                ? null
                : PaperCraftSettings(world: world),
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

  String? _paperArea;
  _RoomSidePage? _sidePage;
  bool _libraryReading = false;
  final _libraryAreaKey = GlobalKey<LibraryAreaState>();
  static const _sidePageTabGap = 18.0;
  late final _sideEntrance = AnimationController(
    vsync: this,
    duration: SideWorkspace.entranceDuration,
    reverseDuration: SideWorkspace.exitDuration,
  );

  void _openSidePage(_RoomSidePage page) {
    if (_sidePage != null || _paperArea != null) return;
    _clearInventoryPlacement();
    _closeDevTools();
    navigation.pauseForHandoff();
    _cancelMove();
    if (world.paper == null) {
      world.activatePaperEconomy();
      _select(RoomItem.floor);
    }
    setState(() {
      _sidePage = page;
      overlay = true;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _sideEntrance.value = 1;
    } else {
      _sideEntrance.forward(from: 0);
    }
  }

  Future<void> _closeSidePage() async {
    if (_libraryReading) {
      await _libraryAreaKey.currentState?.closeBook();
      return;
    }
    if (_sidePage == null || _sideEntrance.status == AnimationStatus.reverse) {
      return;
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      try {
        await _sideEntrance.reverse().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (mounted) {
      setState(() {
        _sidePage = null;
        overlay = false;
      });
    }
  }

  Widget _sidePageTab(_RoomSidePage page, {bool dismiss = false}) {
    final radius = BorderRadius.horizontal(
      left: dismiss ? const Radius.circular(10) : Radius.zero,
      right: dismiss ? Radius.zero : const Radius.circular(10),
    );
    final label = page == _RoomSidePage.store ? 'Store' : 'Library';
    final accent = page == _RoomSidePage.store
        ? const Color(0xff4b3b57)
        : const Color(0xff3b5045);
    final tab = Semantics(
      label: dismiss ? 'Close ${label.toLowerCase()}' : label,
      button: true,
      child: Material(
        color: accent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: dismiss
              ? const BorderSide(color: Colors.white54)
              : BorderSide.none,
        ),
        child: InkWell(
          key: ValueKey('room-side-tab-${page.name}${dismiss ? '-close' : ''}'),
          borderRadius: radius,
          onTap: dismiss
              ? _closeSidePage
              : () async {
                  if (_paperArea != null) await _closePaperSpace();
                  if (mounted) _openSidePage(page);
                },
          child: SizedBox(
            width: 48,
            height: 64,
            child: Center(
              child: WorkspaceTabIcon(
                symbol: page == _RoomSidePage.store
                    ? WorkspaceTabSymbol.shop
                    : WorkspaceTabSymbol.library,
                color: Colors.white,
                size: 28,
              ),
            ),
          ),
        ),
      ),
    );
    return page == _RoomSidePage.store
        ? StoreDropTarget(world: world, child: tab)
        : tab;
  }

  Widget _sidePageTabs() => Positioned(
    key: const Key('room-side-page-tabs'),
    left: MediaQuery.paddingOf(context).left,
    top: _workAreaTabInsets.top,
    width: 48,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: _sidePageTabGap,
      children: [for (final page in _RoomSidePage.values) _sidePageTab(page)],
    ),
  );

  Widget _sidePageOverlay() => Positioned.fill(
    key: const Key('room-side-workspace'),
    child: SideWorkspace(
      animation: _sideEntrance,
      insets: _paperInsets,
      onDismiss: _closeSidePage,
      trailingTab: _sidePageTab(_sidePage!, dismiss: true),
      showTrailingTab: !_libraryReading,
      backgroundColor: _sidePage == _RoomSidePage.store
          ? const Color(0xff30263e)
          : const Color(0xff20362f),
      tabTop:
          _workAreaTabInsets.top -
          _paperInsets.top +
          _sidePage!.index * (64 + _sidePageTabGap),
      child: switch (_sidePage!) {
        _RoomSidePage.store => PaperShop(
          world: world,
          onClose: _closeSidePage,
          transparentBackground: true,
        ),
        _RoomSidePage.library => LibraryArea(
          key: _libraryAreaKey,
          onReaderChanged: (reading) {
            if (mounted) setState(() => _libraryReading = reading);
          },
          transparentBackground: true,
          world: world,
          onClose: _closeSidePage,
        ),
      },
    ),
  );
  final _craftAreaTabScroll = CraftAreaTabScrollState();

  EdgeInsets get _paperInsets {
    final margin =
        (MediaQuery.sizeOf(context).shortestSide * world.uiTheme.craftingInset)
            .clamp(8.0, 64.0);
    final safe = MediaQuery.paddingOf(context);
    return EdgeInsets.fromLTRB(
      math.max(margin, safe.left),
      math.max(margin, safe.top),
      math.max(margin, safe.right),
      math.max(margin, safe.bottom),
    );
  }

  EdgeInsets get _workAreaTabInsets {
    final safe = MediaQuery.paddingOf(context);
    final inset = _paperInsets;
    final bottom = math.max(
      80 + safe.bottom,
      inset.bottom + 60 + 2 * world.uiTheme[RoomPanelKind.toolbar].padding,
    );
    final top = math
        .max(_floatingBounds.top, inset.top + 80)
        .clamp(
          0.0,
          math.max(
            0.0,
            viewport.height -
                bottom -
                64 * _RoomSidePage.values.length -
                _sidePageTabGap * (_RoomSidePage.values.length - 1),
          ),
        );
    return EdgeInsets.only(top: top.toDouble(), bottom: bottom);
  }

  late final AnimationController _paperEntrance = AnimationController(
    vsync: this,
    duration: SideWorkspace.entranceDuration,
    reverseDuration: SideWorkspace.exitDuration,
  );

  void _openPaperSpace([String? id]) {
    if (_paperArea != null || _sidePage != null) return;
    _clearInventoryPlacement();
    _closeDevTools();
    navigation.pauseForHandoff();
    _cancelMove();
    if (world.paper == null) {
      world.activatePaperEconomy();
      _select(RoomItem.floor);
    }
    id ??= world.lastCraftArea;
    if (!world.paper!.spaces.containsKey(id)) id = 'personal';
    world.rememberCraftArea(id);
    setState(() {
      _paperArea = id;
      overlay = true;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _paperEntrance.value = 1;
    } else {
      _paperEntrance.forward(from: 0);
    }
  }

  Future<void> _closePaperSpace() async {
    if (_paperArea == null ||
        _paperEntrance.status == AnimationStatus.reverse) {
      return;
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      try {
        await _paperEntrance.reverse().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (mounted) {
      setState(() {
        _paperArea = null;
        overlay = false;
      });
    }
  }

  Widget _paperOverlay() => Positioned.fill(
    child: SideWorkspace(
      key: const Key('room-crafting-overlay'),
      animation: _paperEntrance,
      insets: _paperInsets,
      fromLeft: false,
      onDismiss: _closePaperSpace,
      child: PaperCraftWorkspace(
        key: ValueKey('paper-workspace-$_paperArea'),
        world: world,
        initialArea: _paperArea!,
        onClose: _closePaperSpace,
        areaTabScrollState: _craftAreaTabScroll,
        areaTabInsets: EdgeInsets.only(
          top: _workAreaTabInsets.top - _paperInsets.top,
          bottom: _workAreaTabInsets.bottom - _paperInsets.bottom,
        ),
      ),
    ),
  );

  Map<String, Offset> _workAnchors() => {
    for (final id in world.paper!.spaces.keys.where((id) => id != 'personal'))
      if (world.entities[id] case final e?)
        id: ?camera.projectToScreen(
          e.frame.point(e.object.region.bounds.center, e.item.height),
          viewport,
        ),
  };
  // These bounds constrain world-attached UI only; the camera always uses the
  // entire viewport. Compact layouts fall back to inventory badges.
  Rect get _floatingBounds {
    if (_friendCardId != null || _assigningLocations) {
      return (Offset.zero & viewport).deflate(12);
    }
    final safe = MediaQuery.paddingOf(context);
    final hud = _topControlsKey.currentContext?.findRenderObject();
    final top =
        math.max(8.0, safe.top) +
        (hud is RenderBox && hud.hasSize
            ? hud.size.height
            : 2 * (48 + 2 * world.uiTheme[RoomPanelKind.status].padding) + 8) +
        8;
    final bottom =
        math.max(8.0, safe.bottom) +
        48 +
        2 * world.uiTheme[RoomPanelKind.toolbar].padding +
        8 +
        (mode == null ? 0 : _menuHeight(viewport.height - safe.vertical));
    return Rect.fromLTRB(
      12,
      top,
      math.max(12, viewport.width - 60 - MediaQuery.paddingOf(context).right),
      math.max(top, viewport.height - bottom),
    );
  }

  double _menuHeight(double height) {
    final maximum = math.min(280.0, math.max(64.0, height / 2 - 80));
    if (mode == _Mode.properties &&
        !globalFocus &&
        selection.assigning == null &&
        schedulePick == null &&
        residencyPick == null) {
      // Keep clearance near the usual hover area without moving the actions.
      // Short screens scroll properties instead of shifting or shrinking actions.
      final safe = MediaQuery.paddingOf(context);
      final actionBottom =
          viewport.height / 2 +
          RoomSelectionActions.radialDistance +
          RoomSelectionActions.buttonSize / 2;
      final toolbarHeight =
          48 + 2 * world.uiTheme[RoomPanelKind.toolbar].padding;
      final room =
          viewport.height -
          math.max(8.0, safe.bottom) -
          toolbarHeight -
          8 -
          actionBottom -
          8;
      return math.min(maximum, math.max(1.0, room));
    }
    if (mode != _Mode.inventory || world.paper == null) return maximum;
    final padding = world.uiTheme[RoomPanelKind.inventory].padding;
    final width = math.min(
      400.0,
      viewport.width -
          MediaQuery.paddingOf(context).horizontal -
          16 -
          padding * 2,
    );
    final columns = math.min(8, math.max(1, ((width - 10) / 48).floor()));
    final rows = math.min(
      4,
      math.max(
        1,
        (CraftInventoryGrid.occupiedSlots(world.paper!.personal) / columns)
            .ceil(),
      ),
    );
    final nameHeight =
        world.placementInventory == 'personal' && world.placementItem != null
        ? 26
        : 0;
    return math.min(maximum, rows * 48 + 10 + nameHeight + padding * 2);
  }

  final _personalCraftTab = CraftSpace('personal', 3)..designator = 'P';

  Widget _workAreaTabs() => Positioned(
    key: const Key('room-work-area-tabs'),
    right: MediaQuery.paddingOf(context).right,
    top: _workAreaTabInsets.top,
    bottom: _workAreaTabInsets.bottom,
    width: 48,
    child: CraftAreaTabs(
      scrollState: _craftAreaTabScroll,
      spaces: world.paper?.spaces.values.toList() ?? [_personalCraftTab],
      selected: world.lastCraftArea,
      showSelection: false,
      rightSide: true,
      colorFill: true,
      label: (s) => s.automated
          ? '${s.designator} · ${world.entities[s.id]?.item.label ?? 'Work area'}'
          : 'Personal crafting',
      onSelected: _openPaperSpace,
    ),
  );

  RoomPlacement _placementAt(Offset at) {
    final ground = camera.intersectGround(at, viewport);
    if (selected.isRoom || selected == RoomItem.partition) {
      return world.preview(
        selected,
        ground == null ? const Offset(.5, .5) : Offset(ground.x, -ground.z),
      );
    }
    final hit = _placementHit(at);
    return hit != null && hit.surface.wall && !selected.isOpening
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
                (ground == null ? Offset.zero : Offset(ground.x, -ground.z)),
            support: hit?.surface,
            quarterTurns: _placementRotation == null
                ? placementTurns[selected] ?? 0
                : 0,
            alignment: _placementRotation ?? 0,
          );
  }

  void _inventorySelect(StockDrag stock) {
    final item = RoomItem.values
        .where((i) => i.name == stock.item?.kind)
        .firstOrNull;
    if (item == null) return;
    _clearInventoryPlacement(refresh: false);
    world.placementItem = stock.item;
    world.placementInventory = stock.source;
    selected = item;
    _refresh();
    setState(() {});
  }

  void _inventoryDragStarted(StockDrag stock) {
    _clearInventoryPlacement(refresh: false);
    _inventoryDrag = stock;
    final item = RoomItem.values
        .where((i) => i.name == stock.item?.kind)
        .firstOrNull;
    if (item != null) {
      selected = item;
      world.placementItem = stock.item;
      world.placementInventory = stock.source;
    }
    _refresh();
    setState(() {});
  }

  void _inventoryPreview(StockDrag stock, Offset at) {
    if (mode != _Mode.inventory ||
        !identical(_inventoryDrag, stock) ||
        world.placementItem == null) {
      return;
    }
    final entering = _inventoryDragAt == null;
    _inventoryDragAt = at;
    _inventoryHologram.value = true;
    if (entering) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _inventoryPop.value = 1;
      } else {
        _inventoryPop.forward(from: 0);
      }
    }
    _refresh();
  }

  void _inventoryPreviewEnd() {
    if (_inventoryDragAt == null) return;
    _inventoryDragAt = null;
    _inventoryHologram.value = false;
    _inventoryPop.stop();
    _refresh();
  }

  void _clearInventoryPlacement({bool refresh = true}) {
    if (!mounted) return;
    _placementRotation = null;
    _inventoryDrag = null;
    _inventoryDragAt = null;
    _inventoryHologram.value = false;
    _inventoryPop.stop();
    if (world.placementItem != null) selected = RoomItem.floor;
    world.placementItem = null;
    world.placementInventory = 'personal';
    if (refresh && mounted) {
      _refresh();
      setState(() {});
    }
  }

  void _inventoryPlace(StockDrag stock, Offset at) {
    if (!identical(_inventoryDrag, stock) || mode != _Mode.inventory) return;
    _inventoryPreview(stock, at);
    final proposal = preview;
    if (proposal != null) {
      operationAt = at;
      final issue = world.place(proposal);
      if (issue != null) {
        _showActionAlert(issue);
      }
    }
    _clearInventoryPlacement();
  }

  void _loadSavedWorld(RoomBuilderController saved) {
    if (world.productionBusy) throw StateError('Production is still running.');
    _friendSignalSessions.clear();
    _clearInventoryPlacement(refresh: false);
    _cancelMove(refresh: false);
    _leaveFocus();
    selection.select(null);
    selection.hover(null);
    _trackedTarget = null;
    schedulePick = null;
    residencyPick = null;
    world.placementItem = null;
    world.placementInventory = 'personal';
    selected = saved.paper != null && saved.entities.isNotEmpty
        ? RoomItem.floor
        : RoomItem.square;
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
    if (next == _Mode.work) {
      _openPaperSpace();
      return;
    }
    if (next == mode) return;
    _resetSelectTap();
    if (next == _Mode.inventory) {
      if (world.paper == null) {
        world.activatePaperEconomy();
        _select(RoomItem.floor);
      }
    }
    _cancelMove();
    _clearInventoryPlacement(refresh: false);
    if (mode == _Mode.edit && next != _Mode.edit) {
      visibility.clear();
      visibilityTicker.stop();
      _visibilityTime = null;
      panShake.reset();
      _shakeTarget = null;
    }
    if (next != mode && (globalFocus || _isolatedFriendId != null)) {
      _leaveFocus();
    }
    selection.select(null);
    setState(() {
      mode = next;
      schedulePick = null;
      residencyPick = null;
      _hoverAt = null;
      selectedObject = null;
      stroke.clear();
    });
    _refresh();
  }

  void _placementAction(PlacementAction action) {
    if (!_reticlePlacement || !selected.placementActions.contains(action)) {
      return;
    }
    switch (action) {
      case PlacementAction.rotate:
        final entity = preview?.entity;
        _placementRotation = entity == null
            ? 0
            : entity.quarterTurns * math.pi / 2 + entity.alignment;
    }
    HapticFeedback.selectionClick();
    _refresh();
    setState(() {});
  }

  // Keep the editing interactions available independently of their UI entry.
  // Legacy entry points remain available to existing editor integrations.
  @visibleForTesting
  void selectEditTool(RoomEditTool next) {
    if (mode == _Mode.edit && tool == next) return;
    _cancelMove();
    if (globalFocus &&
        (next == RoomEditTool.move ||
            next == RoomEditTool.trash ||
            (focus != null &&
                !world.entities[focus!.owner]!.item.isWallStructure))) {
      _leaveFocus();
    }
    world.placementItem = null;
    setState(() {
      tool = next;
      stroke.clear();
      selectedObject = null;
    });
    _setMode(_Mode.edit);
    _refresh();
    HapticFeedback.selectionClick();
  }

  void _select(RoomItem item) {
    _placementRotation = null;
    setState(() => selected = item);
    if (mode == _Mode.edit) _setMode(_Mode.build);
    _refresh();
  }

  Widget _selectionActions() => ListenableBuilder(
    listenable: Listenable.merge([
      selection,
      scene,
      world.uiTheme,
      friendSimulation,
    ]),
    builder: (context, _) {
      final target =
          _moveActionTarget ?? selection.selected ?? selection.hovered;
      if (mode != _Mode.properties ||
          _friendCardId != null ||
          globalFocus ||
          target == null ||
          selection.assigning != null ||
          schedulePick != null ||
          residencyPick != null ||
          _moveRotation != null ||
          (_moving != null && _moveActionTarget == null) ||
          overlay ||
          loading) {
        return const SizedBox.shrink();
      }
      final entity =
          target.kind == SelectionKind.object ||
              target.kind == SelectionKind.volume
          ? world.entities[target.id]
          : null;
      final friend = target.kind == SelectionKind.friend
          ? world.friends[target.id]
          : null;
      if (entity == null && friend?.collected != true) {
        return const SizedBox.shrink();
      }
      final bounds = _moving != null
          ? _moveActionBounds
          : projectedBounds(target, world, scene, camera, viewport);
      if (bounds == null) return const SizedBox.shrink();
      final worldCenter = selection.center(target, world, scene);
      final actionCenter = worldCenter == null
          ? bounds.center
          : camera.projectToScreen(worldCenter, viewport);
      if (actionCenter == null) return const SizedBox.shrink();
      final canMove = entity != null ? world.canPickUp(entity.id) : true;
      return RoomSelectionActions(
        key: ValueKey(target),
        thought:
            friend == null ||
                (!world.needsResidency(friend) &&
                    _friendDesireCache.read(world, friend).isEmpty)
            ? null
            : RoomFriendThought(
                caretAlignment: Alignment.bottomLeft,
                friend: friend,
                desire:
                    _friendDesireCache.read(world, friend).firstOrNull?.kind ??
                    'bed',
                urgent: world.needsResidency(friend),
                onResidency: () => _pickResidency(friend),
              ),
        menuKey: _selectionActionsKey,
        style: world.uiTheme[RoomPanelKind.actions],
        bounds: bounds,
        center: actionCenter,
        availableBounds: _floatingBounds,
        moveActive: _moveActionTarget == target,
        onMove: !canMove || _moving != null
            ? null
            : () {
                _startActionMove(
                  target,
                  bounds,
                  viewport.center(Offset.zero),
                  carry: true,
                );
              },
        onMoveStart: !canMove
            ? null
            : (at) => _startActionMove(target, bounds, _worldLocal(at)),
        onMoveUpdate: (at) => _updateMove(_worldLocal(at)),
        onMoveEnd: _dropMove,
        onMoveCancel: () => _cancelMove(restoreSelection: true),
        onRotate:
            entity?.item.placementActions.contains(PlacementAction.rotate) ==
                true
            ? () => _rotateSelection(target)
            : null,
        onDelete: entity == null ? null : () => _deleteSelection(target),
      );
    },
  );

  void _rotateSelection(RoomTarget target) {
    if (overlay ||
        loading ||
        _moving != null ||
        (selection.selected != target && selection.hovered != target)) {
      return;
    }
    final entity = world.entities[target.id];
    if (entity == null || !world.canPickUp(target.id)) return;
    if (world.productionBusy) {
      _showActionAlert('Wait for crafting to finish');
      return;
    }
    _moveRotation = entity.quarterTurns * math.pi / 2 + entity.alignment;
    _moveActionTarget = target;
    _pickupMove(
      target,
      viewport.center(Offset.zero),
      centered: true,
      carry: true,
    );
  }

  Widget _rotationGizmo() => RotationGizmo(
    key: const Key('room-rotation-gizmo'),
    center: viewport.center(Offset.zero),
    rotationDeg: (_moveRotation ?? _placementRotation!) * 180 / math.pi,
    objectName: _moving == null
        ? selected.label
        : world.entities[_moving!.id]!.item.label,
    screenRefAngle: 0,
    rotationSign: 1,
    ringRadius: math.min(76, viewport.shortestSide * .18),
    snapDegrees: 0,
    onRotationChanged: (degrees) {
      if (_moving != null) {
        _moveRotation = degrees * math.pi / 180;
        _updateMove(viewport.center(Offset.zero));
      } else {
        _placementRotation = degrees * math.pi / 180;
        _refresh();
        setState(() {});
      }
    },
    onDismiss: () {
      if (_moving != null) {
        _cancelMove(restoreSelection: true);
      } else {
        _placementRotation = null;
        _refresh();
        setState(() {});
      }
    },
  );

  void _deleteSelection(RoomTarget target) {
    if (overlay ||
        loading ||
        (selection.selected != target && selection.hovered != target)) {
      return;
    }
    final issue = world.delete(target.id);
    if (issue == null) {
      selection.select(null);
      HapticFeedback.lightImpact();
    } else {
      _showActionAlert(issue);
    }
    setState(() {});
  }

  bool _toolAccepts(RoomEntity e) =>
      !_architectureEditing || e.item.isWallStructure;

  Offset _worldLocal(Offset global) =>
      (_worldSurfaceKey.currentContext!.findRenderObject() as RenderBox)
          .globalToLocal(global);

  void _startActionMove(
    RoomTarget target,
    Rect bounds,
    Offset at, {
    bool carry = false,
  }) {
    if (overlay || loading) return;
    if (_moving != null) {
      if (!carry && _moving == target) {
        _moveWithCamera = false;
        if (target.kind != SelectionKind.friend) _moveAimHeight = 0;
        _updateMove(at);
      }
      return;
    }
    _moveActionBounds = bounds;
    _moveActionTarget = target;
    _pickupMove(target, at, centered: true, carry: carry);
  }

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
      kinds: const {SelectionKind.friend, SelectionKind.object},
    );
    if (target == null) return;
    _pickupMove(target, at);
  }

  late final AnimationController _friendPickup =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 160),
        value: 1,
      )..addListener(() {
        if (_moving?.kind == SelectionKind.friend &&
            !_moveWithCamera &&
            mounted) {
          _refresh();
          setState(() {});
        }
      });

  void _pickupMove(
    RoomTarget target,
    Offset at, {
    bool centered = false,
    bool carry = false,
  }) {
    if (target.kind == SelectionKind.friend) {
      final friend = world.friends[target.id]!;
      if (!friend.collected) return;
      _moveOrigin = world.friendSupportPoint(friend);
    } else {
      if (!world.canPickUp(target.id)) return;
      final e = world.entities[target.id]!;
      _moveOrigin = e.frame.point(e.object.region.bounds.center);
      _movingIds = world.dependents(target.id);
    }
    navigation.pauseForHandoff();
    _moveAimHeight =
        (target.kind == SelectionKind.friend && (carry || centered))
        ? math.max(
            0,
            (selection.center(target, world, scene)?.y ?? _moveOrigin!.y) -
                _moveOrigin!.y +
                .16,
          )
        : 0;
    _moveWithCamera = carry;
    _moving = target;
    selection.select(null);
    _moveGesture = !carry;
    final plane = target.kind == SelectionKind.friend
        ? (world
                  .occupancy
                  .surfaces[world.friends[target.id]!.supportLocation?.key]
                  ?.frame ??
              groundFrame('move'))
        : world.entities[target.id]!.frame;
    final hit = _onPlane(at, plane);
    _moveGrabOffset =
        (centered &&
                (target.kind == SelectionKind.friend ||
                    _moveRotation != null)) ||
            hit == null
        ? Vector3.zero()
        : _moveOrigin! - hit;
    if (centered &&
        !carry &&
        target.kind == SelectionKind.friend &&
        !MediaQuery.disableAnimationsOf(context)) {
      _friendPickup.forward(from: 0);
    } else {
      _friendPickup.value = 1;
    }
    HapticFeedback.selectionClick();
    _updateMove(at);
  }

  OccupancySurface? _friendOccupancyHit(Offset at) {
    OccupancySurface? result;
    final wall = _surfaceHit(at, architectureOnly: true);
    var distance = wall?.surface.wall == true
        ? (wall!.surface.frame.point(wall.point) - camera.position).length
        : double.infinity;
    for (final surface in world.occupancy.surfaces.values) {
      if (!visible.contains('${surface.owner}/top')) continue;
      final p = _onPlane(at, surface.frame, normalOffset: .015);
      if (p == null ||
          !surface.regions.any((r) => r.contains(surface.frame.local(p)))) {
        continue;
      }
      final next = (p - camera.position).length;
      if (next < distance) {
        result = surface;
        distance = next;
      }
    }
    return result;
  }

  void _updateMove(Offset at) {
    final target = _moving;
    if (target == null) return;
    operationAt = at;
    RoomSurface? support;
    Vector3? point;
    var distance = double.infinity;
    final aimHeight = _moveAimHeight;
    // Preserve the preview's grab offset through panning and placement.
    final grabOffset = _moveGrabOffset!;
    final item = target.kind == SelectionKind.object
        ? world.entities[target.id]!.item
        : null;
    for (final s in world.surfaces) {
      if (_movingIds.contains(s.owner) ||
          (s.key != 'floor' && !(item == RoomItem.pillow && s.key == 'top'))) {
        continue;
      }
      final hit = _onPlane(at, s.frame, normalOffset: aimHeight);
      if (hit == null) continue;
      final adjusted = hit + grabOffset - s.frame.normal * aimHeight;
      if (!s.frame.region.contains(s.frame.local(adjusted))) continue;
      final next = (hit - camera.position).length;
      if (next < distance) {
        distance = next;
        support = s;
        point = adjusted;
      }
    }
    final groundHit = _onPlane(
      at,
      groundFrame('move'),
      normalOffset: aimHeight,
    );
    final ground = groundHit == null
        ? null
        : groundHit - Vector3(0, aimHeight, 0);
    if (point == null && ground != null) point = ground + grabOffset;
    final wallHit = world.wallAlignment.value && _moveRotation == null
        ? _surfaceHit(at, ignoredOwners: _movingIds)
        : null;
    final wall = wallHit?.surface.wall == true ? wallHit : null;
    RoomPlacement? wallPlacement;
    if (wall != null) {
      if (target.kind == SelectionKind.friend) {
        final anchor = world.wallFloorTarget(
          wall.surface,
          wall.point.dx,
          camera.position,
          halfAlong: friendWallClearance,
          halfDepth: friendWallClearance,
        );
        support = anchor?.floor;
        point = anchor?.floor.frame.point(anchor.point);
      } else {
        wallPlacement = world.previewMoveAgainstWall(
          target.id,
          wall.surface,
          wall.point.dx,
          camera.position,
        );
        final entity = wallPlacement.entity;
        point = entity?.frame.point(entity.object.region.bounds.center);
      }
    }
    _friendSurfaceDrop = null;
    if (target.kind == SelectionKind.friend) {
      final occupied = _friendOccupancyHit(at);
      if (occupied != null) {
        _friendSurfaceDrop = world.placementOnFurniture(
          occupied.owner,
          target.id,
        );
        point = _friendSurfaceDrop == null
            ? null
            : world.occupancy.point(_friendSurfaceDrop!);
      }
    }
    if (point == null) {
      _moveValid = false;
      _movePlacement = const RoomPlacement(null, 'Choose a supporting surface');
      _friendDrop = null;
      _friendSurfaceDrop = null;
      _refresh();
      setState(() {});
      return;
    }
    if (target.kind == SelectionKind.friend) {
      _friendDrop = Offset(point.x, -point.z);
      final issue = _friendSurfaceDrop == null
          ? world.friendDropIssue(target.id, _friendDrop!)
          : (world.occupancyFree(_friendSurfaceDrop!, target.id)
                ? null
                : 'Choose a free supported spot');
      _moveValid = issue == null;
      final markerFrame = _friendSurfaceDrop == null
          ? groundFrame('friend-drop')
          : world.occupancy.surfaces[_friendSurfaceDrop!.key]!.frame;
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
              origin:
                  (_friendSurfaceDrop?.local ?? _friendDrop!) -
                  const Offset(.12, .12),
            ),
            depth: 0,
          ),
          markerFrame,
          support: support?.owner,
          face: 'floor',
        ),
        issue,
      );
      _moveDelta =
          Vector3(point.x, _friendSurfaceDrop == null ? 0 : point.y, point.z) -
          _moveOrigin!;
    } else {
      _movePlacement =
          wallPlacement ??
          world.previewMove(
            target.id,
            support?.frame.local(point) ?? Offset(point.x, -point.z),
            support: support,
            snap: false,
            quarterTurns: _moveRotation == null ? null : 0,
            alignment: _moveRotation,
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

  double get _moveRotationDelta {
    final original = world.entities[_moving?.id];
    final placed = _movePlacement?.entity;
    return placed == null || original == null
        ? 0
        : placed.quarterTurns * math.pi / 2 +
              placed.alignment -
              original.quarterTurns * math.pi / 2 -
              original.alignment;
  }

  Iterable<String> get _movingRiders => world.friends.values
      .where(
        (f) =>
            f.supportLocation != null &&
            _movingIds.contains(f.supportLocation!.owner),
      )
      .map((f) => f.id);

  Iterable<Mesh> _moveMeshes() sync* {
    final target = _moving, delta = _moveDelta;
    if (target == null || delta == null) return;
    final sources = target.kind == SelectionKind.friend
        ? friendSimulation.actors[target.id]!.meshes
        : _movingIds.expand(
            (id) => renderCache.itemMeshes(
              world.entities[id]!,
              colors: world.paper?.placed[id]?.colors,
            ),
          );
    final lift = target.kind == SelectionKind.friend && !_moveWithCamera
        ? Curves.easeOutCubic.transform(_friendPickup.value)
        : 1.0;
    final visualDelta = target.kind == SelectionKind.friend
        ? (delta + Vector3(0, .16, 0)) * lift
        : delta;
    final angle = _moveRotationDelta;
    final turn = Matrix3.rotationY(angle);
    for (final source in [
      ...sources,
      for (final id in _movingRiders) ...?friendSimulation.actors[id]?.meshes,
    ]) {
      yield Mesh(
        id: '@move/${source.id}',
        name: source.name,
        geometry: source.geometry,
        position: angle == 0
            ? source.position + visualDelta
            : turn * (source.position - _moveOrigin!) +
                  _moveOrigin! +
                  visualDelta,
        rotation: source.rotation + Vector3(0, angle, 0),
        yawThenPitch: source.yawThenPitch,
        travelYaw: source.travelYaw + angle,
        scale: source.scale.clone(),
        material: MaterialModel(
          color: _moveValid ? source.material.color : const Color(0xffed8277),
          opacity: .85,
          doubleSided: true,
          strokeEdges: false,
        ),
        gpuUnlit: source.gpuUnlit,
        textureUp: source.textureUp == null ? null : turn * source.textureUp!,
        shadeEdges: source.shadeEdges,
        creaseEdges: source.creaseEdges,
        edgeCategory: source.edgeCategory,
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
    final friendSurface = _friendSurfaceDrop;
    final fromSelection = target != null && _moveActionTarget == target;
    if (_moveRotation != null && placement?.valid != true) {
      _showActionAlert(placement?.issue ?? 'Choose a supporting surface');
      return;
    }
    _cancelMove(refresh: false);
    if (target == null) return;
    final issue = target.kind == SelectionKind.friend
        ? (point == null
              ? 'Choose clear floor space'
              : friendSurface == null
              ? world.moveFriend(target.id, point)
              : world.moveFriendToSupport(target.id, friendSurface))
        : world.moveFurniture(
            target.id,
            placement ??
                const RoomPlacement(null, 'Choose a supporting surface'),
          );
    if (issue == null) HapticFeedback.lightImpact();
    if (issue != null) _showActionAlert(issue);
    if (fromSelection && mode == _Mode.properties) selection.select(target);
    _refresh();
    setState(() {});
  }

  void _cancelMove({bool refresh = true, bool restoreSelection = false}) {
    _friendPickup.stop();
    final actionTarget = _moveActionTarget;
    _moveActionTarget = null;
    _moveActionBounds = null;
    _moveRotation = null;
    _placementRotation = null;
    _moveWithCamera = false;
    _moveAimHeight = 0;
    if (_moving == null) {
      if (actionTarget != null && refresh && mounted) setState(() {});
      return;
    }
    _moving = null;
    _movingIds = {};
    _moveOrigin = _moveGrabOffset = _moveDelta = null;
    _movePlacement = null;
    _friendDrop = null;
    _friendSurfaceDrop = null;
    _moveValid = false;
    if (restoreSelection && actionTarget != null && mode == _Mode.properties) {
      selection.select(actionTarget);
    }
    if (refresh && mounted) {
      _refresh();
      setState(() {});
    }
  }

  ActivityLocation? _pickerAcceptChoice;
  Timer? _selectTapWindow;
  Offset? _lastSelectTap;
  bool get _immediateSelectTap =>
      mode == _Mode.properties &&
      !globalFocus &&
      _moving == null &&
      _moveActionTarget == null &&
      selection.assigning == null &&
      schedulePick == null &&
      residencyPick == null;

  void _resetSelectTap() {
    _selectTapWindow?.cancel();
    _selectTapWindow = null;
    _lastSelectTap = null;
    _pickerAcceptChoice = null;
  }

  void _worldTap(Offset at) {
    if (multitouch || _friendCardId != null) return;
    if (_assigningLocations) {
      _pickAssignmentTap(at);
      return;
    }
    if (!_immediateSelectTap) {
      _tap(at);
      return;
    }
    final doubleTap =
        (_selectTapWindow?.isActive ?? false) &&
        _lastSelectTap != null &&
        (at - _lastSelectTap!).distance <= kDoubleTapSlop;
    _resetSelectTap();
    if (doubleTap) {
      _toggleFocus();
    } else {
      // Empty-space navigation must start on pointer-up. Defer only pinning
      // an entity, so its recentering cannot displace a double-tap focus target.
      final target = selection.pick(
        viewport.center(Offset.zero),
        world,
        scene,
        camera,
        viewport,
        friendSimulation,
        acceptsMesh: _acceptsMesh,
      );
      if (target?.kind == SelectionKind.friend &&
          world.friends[target!.id]?.collected == true) {
        _openFriendCard(world.friends[target.id]!);
        return;
      }
      if (target == null) _tap(at);
      _lastSelectTap = at;
      _selectTapWindow = Timer(kDoubleTapTimeout, () {
        _resetSelectTap();
        if (mounted && _immediateSelectTap && target != null) _tap(at);
      });
    }
  }

  void _tap(Offset at) {
    if (overlay || loading || loadError != null) return;
    if (_moving != null && _moveWithCamera) {
      _updateMove(viewport.center(Offset.zero));
      _dropMove();
      return;
    }
    if (_moveGesture) return;
    if (mode == _Mode.edit && tool == RoomEditTool.move) return;
    if (_trashing) {
      _updateTrashTarget();
      final target = selectedObject;
      if (target != null) {
        operationAt = _trashAim;
        final issue = world.delete(target);
        if (issue == null) {
          HapticFeedback.lightImpact();
        } else {
          _showActionAlert(issue);
        }
      }
      return;
    }
    if (mode == _Mode.statistics) return;
    if (globalFocus) {
      if (_friendPlanning) return;
      final next = _focusHit(at, includeFaded: false);
      if (next != null) _chooseFocus(next);
      return;
    }
    if (mode == _Mode.properties) {
      if (residencyPick != null) {
        _setResidencyAt(at);
        return;
      }
      if (schedulePick != null) {
        _setActivityLocationAt(at);
        return;
      }
      if (selection.assigning != null) {
        _hoverSelection();
        final picked = selection.hovered;
        if (picked?.kind == SelectionKind.room) {
          if (world.assignFriend(selection.assigning!, picked!.id) == null) {
            selection.cancel();
            HapticFeedback.selectionClick();
          }
        } else {
          world.assignFriend(selection.assigning!, '');
        }
      } else {
        final picked = selection.pick(
          viewport.center(Offset.zero),
          world,
          scene,
          camera,
          viewport,
          friendSimulation,
          acceptsMesh: _acceptsMesh,
        );
        if (picked != null) {
          if (picked.kind == SelectionKind.friend &&
              world.friends[picked.id]?.collected == true) {
            _openFriendCard(world.friends[picked.id]!);
          } else {
            selection.select(picked);
          }
          HapticFeedback.selectionClick();
          return;
        }
        final destination = _onPlane(
          at,
          groundFrame('selection-pan'),
          normalOffset: camera.target.y,
        );
        selection.select(null);
        if (destination != null) {
          navigation.animateLookAt(destination, preserveHeight: true);
        }
      }
      return;
    }
    if (_reticlePlacement) {
      if (preview != null) {
        final issue = world.place(preview!);
        if (issue == null && world.placementItem != null) {
          _clearInventoryPlacement();
        }
      }
    } else if (globalFocus && tool != RoomEditTool.trash) {
      final next = _focusHit(at, includeFaded: false);
      if (next != null) _chooseFocus(next);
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
    if (mode == _Mode.edit && !globalFocus && _architectureEditing) {
      return _surfaceHit(at, architectureOnly: true)?.surface;
    }
    final hit =
        SceneHitTester(scene: scene, camera: camera, viewportSize: viewport)
            .hitTestAll(
              at,
              includeMesh: (mesh) {
                final owner = meshOwner(mesh);
                if (!mesh.visible ||
                    !_acceptsMesh(mesh) ||
                    mesh.material.opacity < .4) {
                  return false;
                }
                if (owner.startsWith('@friend/')) {
                  return mesh.id.endsWith('/body');
                }
                return world.entities.containsKey(owner);
              },
            )
            .firstOrNull;
    if (hit == null) return null;
    final mesh = scene.meshes.firstWhere((m) => m.id == hit.meshId);
    final owner = meshOwner(mesh);
    if (world.entities[owner]?.item.isWallStructure == true) {
      return world.surface(owner, hit.meshId.split('/')[1]);
    }
    final surface = meshEdits.surface(mesh, hit.faceIndex);
    return surface == null
        ? null
        : meshEdits.refreshSurface(world, surface, mesh);
  }

  Mesh? get _focusMesh {
    final key = focus?.key;
    if (key == null || !key.startsWith('@mesh/')) return null;
    final id = key.substring(6, key.lastIndexOf('/'));
    return scene.meshes.where((mesh) => mesh.id == id).firstOrNull;
  }

  bool _onFocusedMaterial(Offset at) {
    final surface = focus;
    if (surface == null) return false;
    final point = _onPlane(
      at,
      surface.frame,
      normalOffset: surface.key.startsWith('@mesh/')
          ? 0
          : faceSurfaceOffset(camera, surface.frame),
    );
    if (point != null &&
        surface.regions.any((r) => r.contains(surface.frame.local(point)))) {
      return true;
    }
    // Boundary dots need the same capture tolerance as the cutting gesture.
    return faceDots(surface, faceSpacing(camera, viewport, surface.frame)).any((
      p,
    ) {
      final dot = camera.projectToScreen(
        surface.frame.point(p, faceInkOffset(camera, surface.frame)),
        viewport,
      );
      return dot != null && (dot - at).distance <= 10;
    });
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

  Offset? _doubleTapAt;
  bool get _canDoubleTapFocus =>
      (mode == _Mode.properties &&
          globalFocus &&
          _moving == null &&
          _moveActionTarget == null &&
          selection.assigning == null &&
          schedulePick == null &&
          residencyPick == null) ||
      (mode == _Mode.edit &&
          tool != RoomEditTool.move &&
          tool != RoomEditTool.trash);

  void _toggleFocus({Offset? at}) {
    if (globalFocus) {
      // Enter through the reticle, but dismiss against the actual double tap.
      final next = _focusHit(
        at ?? viewport.center(Offset.zero),
        includeFaded: false,
      );
      if (next == null ||
          (_friendPlanning && next.owner != '@friend/$_isolatedFriendId')) {
        _leaveFocus();
        return;
      }
      if (!_friendPlanning) _chooseFocus(next);
      return;
    }
    if ((mode != _Mode.edit && mode != _Mode.properties) ||
        _trashing ||
        overlay ||
        loading ||
        loadError != null ||
        selection.assigning != null ||
        (schedulePick != null || residencyPick != null)) {
      return;
    }
    final target = _focusHit(viewport.center(Offset.zero), includeFaded: false);
    if (target == null) return;
    navigation.pauseForHandoff();
    selection.select(null);
    globalFocus = true;
    focus = target;
    _isolatedFriendId =
        target.owner.startsWith('@friend/') &&
            world.friends[target.owner.substring(8)]?.collected == true
        ? target.owner.substring(8)
        : null;
    _editingFriendGeometry = false;
    _planPhase = null;
    tool = RoomEditTool.scissors;
    operationAt = viewport.center(Offset.zero);
    _focusPointer = _hoverAt;
    HapticFeedback.selectionClick();
    setState(() {});
    _refresh();
  }

  void _leaveFocus() {
    _resetSelectTap();
    _doubleTapAt = null;
    navigation.stopLookAt();
    globalFocus = false;
    _isolatedFriendId = null;
    _planPhase = null;
    _editingFriendGeometry = false;
    schedulePick = null;
    residencyPick = null;
    selectedObject = null;
    focus = null;
    operationAt = null;
    _focusPointer = null;
    stroke.clear();
    if (mounted) {
      setState(() {});
      _refresh();
    }
  }

  void _pointAt(Offset at) {
    if (globalFocus) {
      operationAt = at;
      _focusPointer = at;
    }
  }

  bool get _canDrawFocus => focus != null && !_friendPlanning;

  void _beginStroke() {
    final s = focus!;
    navigation.pauseForHandoff();
    _dotStroke = DotStroke(
      points: stroke,
      cutting: tool == RoomEditTool.scissors,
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
    _resetSelectTap();
    lastScale = 1;
    if (_touchPositions.isEmpty) _mapTransform.reset();
    panShake.reset(
      time: d.sourceTimeStamp,
      viewportWidth: viewport.width,
      travelFraction: world.shakeTravelFraction.value,
      minimumDuration: Duration(milliseconds: world.shakeDurationMs.value),
    );
    _shakeTarget =
        mode == _Mode.edit &&
            !_architectureEditing &&
            tool != RoomEditTool.move &&
            !globalFocus &&
            d.pointerCount == 1
        ? _shakeHit()
        : null;
    exitedFocusGesture = false;
    multitouch = multitouch || d.pointerCount > 1;
    if (_moving != null && !_moveWithCamera && !multitouch) return;
    _drawingGesture = false;
    stroke.clear();
    if (globalFocus && !_friendPlanning && !multitouch) {
      _pointAt(pointerStart ?? d.localFocalPoint);
      operationAt = d.localFocalPoint;
      final at = pointerStart ?? d.localFocalPoint;
      final hit = _focusHit(at, includeFaded: false);
      if (hit != null) focus = hit;
      _drawingGesture = hit != null || _onFocusedMaterial(at);
      if (_drawingGesture && tool != RoomEditTool.trash && _canDrawFocus) {
        _beginStroke();
        _dotStroke!.add(pointerStart ?? d.localFocalPoint);
        _dotStroke!.add(d.localFocalPoint);
      }
    }
  }

  void _update(ScaleUpdateDetails d) {
    if (_friendCardId != null) {
      // Keep the selected friend centered while pinching or turning the map.
      if (d.pointerCount > 1) _mapScaleUpdate(d);
      lastScale = d.scale;
      return;
    }
    if (exitedFocusGesture) return;
    if (d.pointerCount > 1) {
      if (_moveGesture) {
        _moveGesture = false;
        navigation.beginZoom();
      }
      if (!_moveWithCamera) _cancelMove();
      panShake.reset();
      _shakeTarget = null;
      multitouch = true;
      stroke.clear();
      _drawingGesture = false;
      if (globalFocus) {
        navigation.zoomByScale(d.scale / lastScale);
        navigation.pan(d.focalPointDelta);
      } else {
        _mapScaleUpdate(d);
      }
    } else if (!multitouch) {
      if (_moving != null && !_moveWithCamera) return;
      if (globalFocus && !_drawingGesture) {
        navigation.pan(d.focalPointDelta);
      } else if (globalFocus) {
        _pointAt(d.localFocalPoint);
        if (tool != RoomEditTool.trash && _canDrawFocus) {
          _dotStroke?.add(d.localFocalPoint);
        }
        setState(() {});
        if (renderer.active == SceneBackend.gpu) _refresh();
      } else if (mode == null || world.rooms.isNotEmpty) {
        if (d.focalPointDelta != Offset.zero &&
            selection.assigning == null &&
            selection.selected != null &&
            !_moveWithCamera) {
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
    if (!exitedFocusGesture && !_drawingGesture) navigation.endZoom();
    if (globalFocus &&
        _drawingGesture &&
        (tool == RoomEditTool.pencil || tool == RoomEditTool.scissors) &&
        _canDrawFocus &&
        stroke.length > 1 &&
        !multitouch) {
      final s = focus!;
      final mesh = _focusMesh;
      world.draw(
        s.owner,
        s.key,
        List.of(stroke),
        cut: tool == RoomEditTool.scissors,
        spacing: faceSpacing(camera, viewport, s.frame),
        meshSurface: mesh == null ? null : s,
        meshFrame: mesh == null
            ? null
            : transformEditFrame(
                s.frame,
                Matrix4.inverted(editAnchor(world, s.owner, mesh)),
              ),
      );
    }
    _drawingGesture = false;
    setState(() => stroke.clear());
    if (renderer.active == SceneBackend.gpu) _refresh();
  }

  void _scroll(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    if (_friendCardId == null && !globalFocus && e.scrollDelta.dy > 0) {
      _restoreAtZoomLimit();
    }
    navigation.zoomByScroll(e.scrollDelta.dy);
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

  void _pickResidency(RoomFriend friend) =>
      _openAssignments(friend, AssignmentSlot.residency);

  void _pickAssignmentTap(Offset at) {
    final doubleTap =
        (_selectTapWindow?.isActive ?? false) &&
        _lastSelectTap != null &&
        (at - _lastSelectTap!).distance <= kDoubleTapSlop;
    final accept = _pickerAcceptChoice;
    _resetSelectTap();
    if (doubleTap) {
      // Accept the choice from before the first tap, even if that tap previewed
      // a different location. A double tap remains accept-and-dismiss.
      if (accept != null) _commitAssignment(choice: accept);
      return;
    }
    _pickerAcceptChoice = _assignmentChoice;
    _lastSelectTap = at;
    _selectTapWindow = Timer(kDoubleTapTimeout, _resetSelectTap);
    _previewAssignment();
  }

  void _previewAssignment() {
    final location = _assignmentAtReticle();
    if (!_assignmentValid(location)) return;
    setState(() {
      _assignmentDraft = location;
      _assignmentMap = null;
    });
    _refresh();
    HapticFeedback.selectionClick();
  }

  void _openAssignments(RoomFriend friend, AssignmentSlot slot) {
    if (!friend.collected || overlay || loading) return;
    _pickerReturnWorld = _friendCardId == null
        ? (
            mode: mode,
            target: selection.selected,
            at: camera.target.clone(),
            distance: navigation.distance,
          )
        : null;
    _assignmentReturnFriend = _friendCardId;
    _closeFriendCard(restoreCamera: false);
    _alertsMenu.close();
    _cancelMove();
    if (globalFocus || _isolatedFriendId != null) _leaveFocus();
    _setMode(_Mode.properties);
    _resetSelectTap();
    selection.cancel();
    selection.select(null);
    navigation.pauseForHandoff();
    _chooseAssignment(friend.id, slot);
    if (_beforeFriendCard case final pose?) {
      navigation.animateDistance(pose.distance);
    }
    if (explicitAssignment(world, friend, slot) == null) {
      navigation.animateLookAt(
        Vector3(friend.position.dx, 0, -friend.position.dy),
        preserveHeight: true,
      );
    }
  }

  void _chooseAssignment(String friend, AssignmentSlot slot) {
    setState(() {
      _assignmentDraft = null;
      _assignmentMap = null;
      residencyPick = slot == AssignmentSlot.residency ? friend : null;
      schedulePick = slot.phase == null
          ? null
          : (friend: friend, phase: slot.phase!);
    });
    _refresh();
    final target = world.activityLocationPoint(
      explicitAssignment(world, world.friends[friend]!, slot),
    );
    if (target != null) {
      navigation.pauseForHandoff();
      navigation.animateLookAt(target, preserveHeight: true);
    }
  }

  void _removeAssignment(AssignmentSlot slot) {
    final friend = _assignmentFriend ?? _cardFriend;
    if (friend == null || explicitAssignment(world, friend, slot) == null) {
      return;
    }
    final issue = slot.phase == null
        ? world.clearResidency(friend.id)
        : world.setActivityLocation(friend.id, slot.phase!, null);
    if (issue != null) {
      _showActionAlert(issue);
    } else {
      HapticFeedback.selectionClick();
    }
  }

  void _closeAssignments() {
    _resetSelectTap();
    final id = _assignmentFriend?.id;
    setState(() {
      _assignmentDraft = null;
      _assignmentMap = null;
      residencyPick = null;
      schedulePick = null;
    });
    if (id != null &&
        world.friends[id]?.collected == true &&
        _assignmentReturnFriend == id) {
      _openFriendCard(world.friends[id]!);
    } else if (_pickerReturnWorld case final previous?) {
      _setMode(previous.mode);
      selection.select(previous.target);
      navigation.animateLookAt(previous.at, preserveHeight: true);
      navigation.animateDistance(previous.distance);
    }
    _pickerReturnWorld = null;
    _assignmentReturnFriend = null;
    _refresh();
  }

  void _cancelResidency() => _closeAssignments();

  ActivityLocation? _assignmentAtReticle() {
    if (viewport.isEmpty || !_assigningLocations) return null;
    final hit =
        SceneHitTester(scene: scene, camera: camera, viewportSize: viewport)
            .hitTestAll(
              viewport.center(Offset.zero),
              includeMesh: (mesh) {
                final entity = world.entities[meshOwner(mesh)];
                if (!mesh.visible || entity == null) return false;
                return _assignmentSlot == AssignmentSlot.residency
                    ? entity.item == RoomItem.bed ||
                          entity.item == RoomItem.twinBed
                    : entity.item.category == 2;
              },
            )
            .firstOrNull;
    if (hit != null) {
      return ActivityLocation(
        meshOwner(scene.meshes.firstWhere((m) => m.id == hit.meshId)),
        Offset.zero,
      );
    }
    final point = camera.intersectGround(
      viewport.center(Offset.zero),
      viewport,
    );
    return point == null
        ? null
        : world.locationAtGround(Offset(point.x, -point.z));
  }

  bool _assignmentValid(ActivityLocation? location) {
    if (location == null || world.activityLocationPoint(location) == null) {
      return false;
    }
    if (_assignmentSlot != AssignmentSlot.residency) return true;
    if (location.isGround) return false;
    final entity = world.entities[location.entityId];
    if (entity?.item.isRoom == true) return true;
    return entity != null &&
        !world.friends.values.any(
          (f) =>
              f.id != _assignmentFriend?.id &&
              f.collected &&
              f.residency?.bedId == entity.id,
        );
  }

  void _commitAssignment({ActivityLocation? choice}) {
    final friend = _assignmentFriend;
    if (friend == null) return;
    final location = choice ?? _assignmentChoice;
    if (!_assignmentValid(location)) return;
    String? issue;
    if (_assignmentSlot == AssignmentSlot.residency) {
      final entity = world.entities[location?.entityId];
      final bed =
          entity?.item == RoomItem.bed || entity?.item == RoomItem.twinBed
          ? entity
          : null;
      final point = world.activityLocationPoint(location);
      final floorLocation = point == null
          ? null
          : world.locationAtGround(Offset(point.x, -point.z));
      issue = floorLocation == null || floorLocation.isGround || point == null
          ? 'Choose an intact floor tile'
          : world.assignResidency(
              friend.id,
              floorLocation.entityId,
              Offset(point.x, -point.z),
              bedId: bed?.id,
              floorOnly: bed == null,
            );
    } else {
      issue = location == null
          ? 'Choose furniture or a floor location'
          : world.setActivityLocation(
              friend.id,
              _assignmentSlot.phase!,
              location,
            );
    }
    if (issue != null) {
      _showActionAlert(issue);
    } else {
      HapticFeedback.selectionClick();
      _closeAssignments();
    }
  }

  void _setResidencyAt(Offset at) => _previewAssignment();

  void _selectPlanPhase(DayPhase phase) {
    final friend = _isolatedFriend;
    if (friend == null) return;
    setState(() => _planPhase = phase);
    final target = world.activityLocationPoint(
      world.scheduledLocation(friend, phase),
    );
    _refresh();
    if (target != null) navigation.animateLookAt(target, preserveHeight: true);
  }

  void _pickActivityLocation(RoomFriend friend, DayPhase phase) =>
      _openAssignments(friend, AssignmentSlot.forPhase(phase));
  void _finishActivityLocation() => _closeAssignments();
  void _setActivityLocationAt(Offset at) => _previewAssignment();

  Widget _friendPlanTools() {
    final friend = _isolatedFriend!;
    final phase = _planPhase ?? world.activeDaytimeSlot(friend);
    final cards = FriendScheduleCards(
      world: world,
      friend: friend,
      selected: phase,
      onSelected: _selectPlanPhase,
      onLocation: (p) => _pickActivityLocation(friend, p),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _button(
          Icons.home_outlined,
          'Residency',
          () => _pickResidency(friend),
          key: const Key('plan-residency'),
        ),
        _button(Icons.content_cut, 'Cut', () {
          final mesh = friendSimulation.actors[friend.id]?.body;
          if (mesh == null || mesh.geometry.faces.isEmpty) return;
          setState(() {
            _editingFriendGeometry = true;
            focus = meshEdits.surface(mesh, 0);
          });
          _refresh();
          navigation.animateLookAt(mesh.position, preserveHeight: true);
        }, key: const Key('isolation-cut')),
        if (world.scheduledActivity(friend, phase) == ScheduledActivity.work)
          IconButton(
            key: ValueKey('pipeline-${phase.name}'),
            tooltip: 'Work area',
            icon: const Icon(Icons.handyman_outlined),
            onPressed: () => world.paper == null
                ? _friendPipeline(friend)
                : _openPaperSpace(
                    world.scheduledLocation(friend, phase)?.entityId ??
                        'personal',
                  ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (viewport.height < 500 && constraints.maxWidth >= 460) {
          return Row(
            children: [
              Expanded(child: cards),
              actions,
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [cards, actions],
        );
      },
    );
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
    Color activeColor = roomAccent,
    Key? key,
  }) => IconButton(
    key: key,
    tooltip: label,
    onPressed: action,
    icon: Icon(icon),
    color: active ? activeColor : Colors.white70,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
  );
  Widget _statusPanel(Widget child, {bool decorated = true}) => RoomUiPanel(
    theme: world.uiTheme,
    kind: RoomPanelKind.status,
    decorated: decorated,
    child: child,
  );

  Widget _buildTopControls({required bool compact}) => Column(
    key: _topControlsKey,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (compact) const SizedBox(height: 52),
      _statusPanel(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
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
              RoomAlertsButton(
                world: world,
                controller: _alertsMenu,
                onAlert: _pickResidency,
              ),
              RoomDayControls(
                world: world,
                onAdvance: () async {
                  if (!world.canAdvancePhase) {
                    if (world.alerts.isNotEmpty) _alertsMenu.open();
                    return;
                  }
                  stroke.clear();
                  try {
                    await world.advancePhasePersisted((staged) async {
                      if (store != null) await store!.save(staged);
                    });
                  } catch (error) {
                    if (mounted) {
                      _showActionAlert('Could not save day: $error');
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
      if (saveFailed)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _statusPanel(
            Row(
              children: [
                const Expanded(child: Text('Could not save the world.')),
                _button(Icons.refresh, 'Retry save', _worldChanged),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _buildWorld() => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      if (viewport != size) {
        viewport = size;
        navigation.setViewportSize(size);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            if (!_demoFramed && widget.demo?.friends != null) {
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
      final assignmentCandidate = _assignmentAtReticle();
      return MouseRegion(
        key: _worldSurfaceKey,
        onExit: (_) {
          if (_focusPointer != null) setState(() => _focusPointer = null);
          _trashPointer = null;
          if (_trashing && _updateTrashTarget()) {
            setState(() {});
          }
          if (mode == _Mode.properties) {
            _hoverAt = null;
            _hoverSelection();
          } else if (_architectureEditing && !globalFocus) {
            _hoverArchitecture(null);
          } else {
            _hoverAt = null;
          }
        },
        cursor: _canDrawFocus
            ? SystemMouseCursors.none
            : _moving != null || _inventoryDrag != null
            ? SystemMouseCursors.grabbing
            : mode == _Mode.properties ||
                  (mode == _Mode.edit && tool == RoomEditTool.move) ||
                  _moveActionTarget != null
            ? SystemMouseCursors.grab
            : SystemMouseCursors.basic,
        child: Listener(
          onPointerSignal: _scroll,
          onPointerHover: (e) {
            _trashPointerEvent(e);
            if (_architectureEditing && !globalFocus && pointers.isEmpty) {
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
            if (_inventoryDrag != null) _clearInventoryPlacement();
            _trashPointerEvent(e);
            _hoverAt = e.kind == PointerDeviceKind.mouse
                ? e.localPosition
                : null;
            if (pointers.isEmpty) {
              multitouch = false;
              _moveGesture = false;
              pointerStart = e.localPosition;
            }
            pointers.add(e.pointer);
            _touchDown(e);
            if (pointers.length == 1 &&
                mode == _Mode.edit &&
                tool == RoomEditTool.move) {
              _beginMove(e.localPosition);
            }
            if (globalFocus && pointers.length == 1) {
              setState(() => _pointAt(e.localPosition));
              if (renderer.active == SceneBackend.gpu) {
                _refresh();
              }
            }
            if (pointers.length > 1) {
              _resetSelectTap();
              if (!_moveWithCamera) _cancelMove(restoreSelection: true);
              multitouch = true;
              setState(() {
                stroke.clear();
                _focusPointer = null;
              });
            }
          },
          onPointerMove: (e) {
            _touchMove(e);
            if (_trashing) _trashPointerEvent(e);
            if (_moving != null &&
                !_moveWithCamera &&
                pointers.length == 1 &&
                !multitouch) {
              _updateMove(e.localPosition);
            }
            if (globalFocus && pointers.length == 1 && !multitouch) {
              setState(() => _pointAt(e.localPosition));
            }
          },
          onPointerUp: (e) {
            _flushTouchTransform();
            pointers.remove(e.pointer);
            if (_rawMapTransform) navigation.endZoom();
            _touchPositions.remove(e.pointer);
            if (e.kind != PointerDeviceKind.mouse && _focusPointer != null) {
              setState(() => _focusPointer = null);
            }
            if (_moving != null && !_moveWithCamera && !multitouch) {
              _dropMove();
            }
          },
          onPointerCancel: (e) {
            _touchTransformPending = false;
            pointers.remove(e.pointer);
            if (_rawMapTransform) navigation.endZoom();
            _touchPositions.remove(e.pointer);
            _focusPointer = null;
            _cancelMove(restoreSelection: true);
            setState(() => stroke.clear());
          },
          child: GestureDetector(
            key: const Key('room-world'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _worldTap(d.localPosition),
            // Build taps must not wait for the double-tap timeout.
            // Double taps close the friend card or isolate editable geometry.
            onDoubleTapDown: _canDoubleTapFocus
                ? (d) => _doubleTapAt = d.localPosition
                : null,
            onDoubleTapCancel: _canDoubleTapFocus
                ? () => _doubleTapAt = null
                : null,
            onDoubleTap: _friendCardId != null
                ? () {
                    if (!multitouch) _closeFriendCard();
                  }
                : _canDoubleTapFocus
                ? () {
                    if (multitouch) return;
                    final at = _doubleTapAt;
                    _doubleTapAt = null;
                    _toggleFocus(at: at);
                  }
                : null,
            onScaleStart: _start,
            onScaleUpdate: _update,
            onScaleEnd: _end,
            child: Stack(
              fit: StackFit.expand,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: mode == _Mode.statistics ? 1.0 : 0.0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  builder: (context, value, child) => ColorFiltered(
                    key: const Key('room-statistics-tone'),
                    colorFilter: ColorFilter.matrix(statisticsTint(value)),
                    child: child,
                  ),
                  child: RepaintBoundary(
                    child: SceneView(
                      scene: scene,
                      renderer: renderer,
                      debugOptions: const SceneDebugOptions(
                        showWorldXyPlane: false,
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const Key('friend-hover-outline'),
                      painter: friendHoverOutline,
                    ),
                  ),
                ),
                if (_trashing && selectedObject != null)
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const Key('trash-highlight'),
                        painter: RoomTrashHighlightPainter(
                          scene: scene,
                          camera: camera,
                          owner: selectedObject!,
                        ),
                      ),
                    ),
                  ),
                if (renderer.active != SceneBackend.gpu &&
                    mode != _Mode.statistics &&
                    !_assigningLocations)
                  IgnorePointer(
                    child: CustomPaint(
                      painter: FaceInkPainter(
                        world,
                        camera,
                        Set.of(visible),
                        pencilInk: pencilInk,
                        gridDots: gridDots,
                        focus: gridSurface,
                        stroke: List.of(stroke),
                        cutting: tool == RoomEditTool.scissors,
                        spacing: gridSurface == null
                            ? .125
                            : faceSpacing(camera, viewport, gridSurface.frame),
                      ),
                    ),
                  ),
                if (world.showGraph.value &&
                    !_isolatingArchitecture &&
                    mode != _Mode.statistics &&
                    !_assigningLocations)
                  IgnorePointer(
                    child: CustomPaint(
                      key: const Key('room-graph-overlay'),
                      painter: RoomGraphPainter(
                        volumes: world.volumeGraph,
                        rooms: world.roomGraph,
                        objects: world.objectGraph,
                        doorways: world.doorwayGraph,
                        camera: camera,
                      ),
                    ),
                  ),
                if (_reticlePlacement && preview != null && !_rotating)
                  RoomPlacementOverlay(
                    style: world.uiTheme[RoomPanelKind.actions],
                    placement: preview!,
                    camera: camera,
                    viewport: viewport,
                    onAction: _placementAction,
                  ),
                if (!globalFocus &&
                    mode != _Mode.statistics &&
                    schedulePick == null &&
                    residencyPick == null)
                  RoomFriendOverlay(
                    signalSessions: _friendSignalSessions,
                    desireCache: _friendDesireCache,
                    cardFriendId: _friendCardId,
                    onThought: _openThoughtSpace,
                    availableBounds: _floatingBounds,
                    heldFriend: _moving?.kind == SelectionKind.friend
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
                    onResidency: _pickResidency,
                    onRoster: _friendRoster,
                  ),
                if ((_assignmentFriend ?? _cardFriend) case final friend?)
                  IgnorePointer(
                    child: CustomPaint(
                      key: ValueKey(
                        _assigningLocations
                            ? 'friend-assignment-map'
                            : 'friend-selection-map',
                      ),
                      painter: FriendAssignmentPainter(
                        camera: camera,
                        patches: _assignmentAppearance.patches,
                        previousPatches: _assignmentAppearance.previousPatches,
                        previousMap: _assignmentAppearance.previousMap,
                        transition: _assignmentAppearance.progress,
                        map: _mapForAssignments(friend),
                        overview: !_assigningLocations,
                        showConnections: false,
                        selected: _assigningLocations ? _assignmentSlot : null,
                        candidate: assignmentCandidate == null
                            ? null
                            : assignmentPatch(
                                world,
                                assignmentCandidate,
                                _assignmentSlot,
                              ),
                        valid: _assignmentValid(assignmentCandidate),
                      ),
                    ),
                  ),
                if (_assignmentFriend != null || _cardFriend != null)
                  IgnorePointer(
                    child: CustomPaint(
                      key: const Key('assignment-object-outlines'),
                      painter: AssignmentOutlinePainter(
                        scene: scene,
                        appearance: _assignmentAppearance,
                      ),
                    ),
                  ),
                if (world.showTraversal.value)
                  IgnorePointer(
                    child: CustomPaint(
                      key: const Key('occupancy-debug'),
                      painter: OccupancyDebugPainter(world, scene),
                    ),
                  ),
                AssignmentLinksOverlay(
                  key: const Key('friend-assignment-links'),
                  scene: scene,
                  showIcons: world.showAssignmentIcons.value,
                  badgeSize: world.assignmentIconSize.value,
                  // The selected friend's slot colors own these fills. Avoid
                  // stacking a second occupation fill over the same area.
                  hiddenAreas: {
                    if (_assignmentFriend != null || _cardFriend != null) ...{
                      for (final patch in [
                        ..._assignmentAppearance.patches,
                        if (_assignmentAppearance.progress < 1)
                          ..._assignmentAppearance.previousPatches,
                      ])
                        if (patch.zoneCenter != null) patch.key,
                      if (assignmentCandidate != null)
                        occupationZoneKey(assignmentCandidate),
                    },
                  },
                  links: FriendAssignmentLinks.build(
                    world,
                    _assignmentFriend ?? _cardFriend,
                    includeAll: true,
                    overrides: _assignmentOverrides,
                    candidate: assignmentCandidate,
                  ),
                ),
                if (_friendPlanning)
                  FriendPlanZones(
                    world: world,
                    friend: _isolatedFriend!,
                    camera: camera,
                    selected:
                        _planPhase ?? world.activeDaytimeSlot(_isolatedFriend!),
                    onSelected: _selectPlanPhase,
                  ),
                if (mode == _Mode.work && world.paper == null)
                  DailyCraftingOverlay(
                    world: world,
                    camera: camera,
                    onFriend: _visitFriend,
                  ),
                IgnorePointer(
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: mode == _Mode.statistics
                        ? RepaintBoundary(
                            key: ValueKey(statistic),
                            child: CustomPaint(
                              key: const Key('room-heatmap'),
                              size: viewport,
                              painter: RoomHeatmapPainter(
                                world: world,
                                camera: camera,
                                values: _statisticsCache.read(world),
                                metric: statistic,
                              ),
                            ),
                          )
                        : const SizedBox.expand(),
                  ),
                ),
                if (mode == _Mode.inventory && world.paper != null)
                  WorldInventoryOverlay(
                    world: world,
                    anchors: _workAnchors(),
                    availableBounds: _floatingBounds,
                    onPlace: _inventoryPlace,
                    onPreview: _inventoryPreview,
                    onPreviewEnd: _inventoryPreviewEnd,
                    onSelect: _inventorySelect,
                    onStockDragStarted: _inventoryDragStarted,
                    onStockDragEnd: _clearInventoryPlacement,
                    worldDragActive: _inventoryHologram,
                  ),
                if (mode != null &&
                    (mode != _Mode.inventory || _inventoryReticle) &&
                    mode != _Mode.statistics &&
                    !(_trashing && _trashUsesPointer))
                  RoomFocusReticle(
                    key: const Key('room-focus-reticle'),
                    hidden: _moving != null && _moveRotation == null,
                    events: world.operationEvents,
                    focused: globalFocus,
                    selectable: _assigningLocations
                        ? _assignmentValid(assignmentCandidate)
                        : _trashing
                        ? selectedObject != null
                        : !_reticlePlacement || (preview?.valid ?? false),
                  ),
                if (_canDrawFocus && _focusPointer != null)
                  ViewCrosshair(
                    key: const Key('focus-operation-cursor'),
                    position: _focusPointer,
                    duration: Duration.zero,
                  ),
                if (gridSurface != null && _floatingBounds.height >= 36)
                  Positioned(
                    left: 12,
                    bottom: viewport.height - _floatingBounds.bottom + 8,
                    child: _statusPanel(
                      FaceScaleIndicator(
                        camera: camera,
                        viewport: viewport,
                        frame: gridSurface.frame,
                      ),
                      decorated: false,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _menuPanel(Widget child, double height, RoomPanelKind kind) =>
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: math.max(0, height)),
        child: RoomUiPanel(
          key: const Key('room-menu-panel'),
          theme: world.uiTheme,
          kind: kind,
          child: SingleChildScrollView(child: child),
        ),
      );

  Widget _buildToolControls(
    double menuHeight,
    double toolbarWidth,
  ) => ControlSetSwitcher(
    height: menuHeight + (_actionAlert == null ? 0 : 64),
    panelSpacing: 8,
    panelBuilder: (context, index, child) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_actionAlert != null &&
            _toolbarModes[index] ==
                (mode == _Mode.edit ? _Mode.properties : mode))
          _actionAlertText(),
        _menuPanel(child, menuHeight, switch (_toolbarModes[index]) {
          _Mode.build => RoomPanelKind.build,
          _Mode.edit => RoomPanelKind.edit,
          _Mode.properties => RoomPanelKind.properties,
          _Mode.work => RoomPanelKind.work,
          _Mode.inventory => RoomPanelKind.inventory,
          _Mode.statistics => RoomPanelKind.finances,
        }),
      ],
    ),
    toolbarBuilder: (context, child) => LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: math.min(
            math.min(constraints.maxWidth, toolbarWidth),
            _toolbarModes.length * 48 +
                world.uiTheme[RoomPanelKind.toolbar].padding * 2,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (mode == null && _actionAlert != null) _actionAlertText(),
              RoomUiPanel(
                theme: world.uiTheme,
                kind: RoomPanelKind.toolbar,
                child: child,
              ),
            ],
          ),
        ),
      ),
    ),
    selectedIndex: mode == null
        ? null
        : _toolbarModes.indexOf(mode == _Mode.edit ? _Mode.properties : mode!),
    onChanged: (index) => _setMode(index == null ? null : _toolbarModes[index]),
    sets: [
      for (final controlMode in _toolbarModes)
        ControlSet(
          label: switch (controlMode) {
            _Mode.build => 'Build controls',
            _Mode.edit => 'Edit controls',
            _Mode.properties => 'Properties',
            _Mode.work => 'Crafting',
            _Mode.inventory => 'Inventory',
            _Mode.statistics => 'Statistics',
          },
          icon: switch (controlMode) {
            _Mode.build => Icons.handyman_outlined,
            _Mode.edit => Icons.tune,
            _Mode.properties => Icons.ads_click,
            _Mode.work => Icons.add_box_outlined,
            _Mode.inventory => Icons.inventory_2_outlined,
            _Mode.statistics => Icons.query_stats,
          },
          child: controlMode == _Mode.inventory
              ? world.paper == null
                    ? const SizedBox.shrink()
                    : Center(
                        child: SizedBox(
                          width: 400,
                          height: math.max(
                            48,
                            menuHeight -
                                world.uiTheme[RoomPanelKind.inventory].padding *
                                    2,
                          ),
                          child: SingleChildScrollView(
                            child: CraftInventoryGrid(
                              world: world,
                              area: 'personal',
                              columns: 8,
                              onWithdraw: (item) => _inventorySelect(
                                StockDrag('personal', item: item),
                              ),
                              selectedItem:
                                  world.placementInventory == 'personal'
                                  ? world.placementItem
                                  : null,
                              showSelectedName: true,
                              onStockDragStarted: _inventoryDragStarted,
                              onStockDragEnd: _clearInventoryPlacement,
                              worldDragActive: _inventoryHologram,
                            ),
                          ),
                        ),
                      )
              : controlMode == _Mode.statistics
              ? RoomStatisticsTools(
                  selected: statistic,
                  onSelected: (metric) {
                    HapticFeedback.selectionClick();
                    setState(() => statistic = metric);
                  },
                )
              : controlMode == _Mode.work
              ? const SizedBox.shrink()
              : controlMode == _Mode.properties
              ? _friendPlanning
                    ? _friendPlanTools()
                    : globalFocus
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_isolatedFriend != null)
                            _button(Icons.calendar_view_day, 'Plans', () {
                              setState(() => _editingFriendGeometry = false);
                              _selectPlanPhase(
                                _planPhase ??
                                    world.activeDaytimeSlot(_isolatedFriend!),
                              );
                            }, key: const Key('friend-plans')),
                          _button(
                            Icons.content_cut,
                            'Cut',
                            () => setState(() => tool = RoomEditTool.scissors),
                            active: true,
                            activeColor: roomCutColor,
                            key: const Key('isolation-cut'),
                          ),
                        ],
                      )
                    : RoomProperties(
                        world: world,
                        selection: selection,
                        onResidency: _pickResidency,
                        onAssignments: (friend) => _openAssignments(
                          friend,
                          world.isNight
                              ? AssignmentSlot.residency
                              : AssignmentSlot.forPhase(
                                  world.activeDaytimeSlot(friend),
                                ),
                        ),
                      )
              : controlMode == _Mode.build
              ? world.placementItem != null
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(selected.icon),
                          const SizedBox(width: 8),
                          Text(selected.label),
                          IconButton(
                            tooltip: 'Cancel placement',
                            onPressed: () {
                              world.placementItem = null;
                              _select(RoomItem.floor);
                            },
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      )
                    : RoomCatalog(
                        key: ValueKey(world.paper != null),
                        singleRow: true,
                        architectureOnly: world.paper != null,
                        selected: selected,
                        stock: world.availableStock,
                        onSelected: _select,
                        onBlueprint: _blueprint,
                      )
              : const SizedBox.shrink(),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          _thoughtFriendId != null) {
        _thoughtSpaceKey.currentState?.close();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          _placementRotation != null) {
        _placementRotation = null;
        _refresh();
        setState(() {});
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          _friendCardId != null &&
          !overlay) {
        _closeFriendCard();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          residencyPick != null) {
        _cancelResidency();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          (_inventoryDrag != null || _inventoryReticle)) {
        _clearInventoryPlacement();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          schedulePick != null) {
        _finishActivityLocation();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          _sidePage != null) {
        _closeSidePage();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          _paperArea != null) {
        _closePaperSpace();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          (_moving != null || _moveActionTarget != null)) {
        _cancelMove(restoreSelection: true);
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          globalFocus) {
        _leaveFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: PopScope(
      canPop:
          _thoughtFriendId == null &&
          _friendCardId == null &&
          _sidePage == null &&
          _paperArea == null &&
          !globalFocus &&
          residencyPick == null &&
          schedulePick == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_thoughtFriendId != null) {
            _thoughtSpaceKey.currentState?.close();
          } else if (_friendCardId != null &&
              _paperArea == null &&
              _sidePage == null) {
            _closeFriendCard();
          } else if (residencyPick != null) {
            _cancelResidency();
          } else if (schedulePick != null) {
            _finishActivityLocation();
          } else if (_sidePage != null) {
            _closeSidePage();
          } else if (_paperArea != null) {
            _closePaperSpace();
          } else if (globalFocus) {
            _leaveFocus();
          }
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: mode == _Mode.statistics || _assigningLocations
            ? statisticsBackground
            : roomPhaseBackground(world.phase),
        body: Stack(
          children: [
            Positioned.fill(
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 450),
                curve: Curves.easeInOut,
                color: mode == _Mode.statistics || _assigningLocations
                    ? statisticsBackground
                    : roomPhaseBackground(world.phase),
              ),
            ),
            if (loading)
              const Positioned.fill(child: SceneLoadingView())
            else if (loadError != null)
              Positioned.fill(child: Center(child: Text(loadError!)))
            else
              Positioned.fill(
                child: VerticalSplitView(
                  onDismiss: _closeFriendCard,
                  dismissKey: const Key('close-friend-card'),
                  expanded: _cardFriend != null,
                  panel: _cardFriend == null
                      ? const SizedBox.shrink()
                      : RoomFriendCarousel(
                          world: world,
                          selectedId: _cardFriend!.id,
                          onSelected: _openFriendCard,
                          onAssignment: (slot) =>
                              _openAssignments(_cardFriend!, slot),
                          onClearAssignment: _removeAssignment,
                        ),
                  world: WorldPicker<ActivityLocation>(
                    recognizeWorldDoubleTap: false,
                    active: _assigningLocations,
                    label: !_assigningLocations
                        ? ''
                        : _assignmentSlot == AssignmentSlot.residency
                        ? 'Assigning residence'
                        : 'Assigning ${_assignmentSlot.labelFor(_assignmentFriend?.daytimeCount ?? 1).toLowerCase()}',
                    candidate: _assignmentValid(_assignmentChoice)
                        ? _assignmentChoice
                        : null,
                    onConfirm: (_) => _commitAssignment(),
                    onCancel: _closeAssignments,
                    child: Stack(
                      children: [
                        Positioned.fill(child: _buildWorld()),
                        Positioned.fill(child: _selectionActions()),
                        if (_rotating) Positioned.fill(child: _rotationGizmo()),
                        if (_friendCardId == null && !_assigningLocations)
                          Positioned.fill(
                            key: const Key('room-toolbars'),
                            child: SafeArea(
                              minimum: const EdgeInsets.all(8),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final menuHeight = _menuHeight(
                                    constraints.maxHeight,
                                  );
                                  final toolbarWidth = constraints.maxWidth;
                                  return Stack(
                                    children: [
                                      Align(
                                        alignment: Alignment.topCenter,
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 720,
                                          ),
                                          child: _buildTopControls(
                                            compact: constraints.maxWidth < 560,
                                          ),
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.topLeft,
                                        child: FloatingGameContent(
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_assigningLocations)
                                                _button(
                                                  Icons.close,
                                                  'Close assignments',
                                                  _closeAssignments,
                                                  key: const Key(
                                                    'close-assignments',
                                                  ),
                                                ),
                                              if (globalFocus)
                                                _button(
                                                  Icons.close,
                                                  'Exit isolation',
                                                  _leaveFocus,
                                                  key: const Key(
                                                    'exit-isolation',
                                                  ),
                                                ),
                                              DevToolsButton(
                                                key: devToolsButtonKey,
                                                minimumSize: const Size(80, 48),
                                                active: devToolsEntry != null,
                                                onPressed: _toggleDevTools,
                                                textStyle: const TextStyle(
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Align(
                                        alignment: Alignment.bottomCenter,
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 560,
                                          ),
                                          child: _buildToolControls(
                                            menuHeight,
                                            toolbarWidth,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!loading &&
                _friendCardId == null &&
                !_assigningLocations &&
                loadError == null) ...[
              // Opposite-side tabs remain in the world layer, beneath the
              // panel and its blur/dismiss barrier, never above its controls.
              if (_paperArea == null) _workAreaTabs(),
              if (_sidePage == null) _sidePageTabs(),
            ],
            if (_paperArea != null) _paperOverlay(),
            if (_sidePage != null) _sidePageOverlay(),
            if (_actionAlert != null &&
                (_friendCardId != null ||
                    _assigningLocations ||
                    _paperArea != null ||
                    _sidePage != null))
              Positioned(
                left: 16,
                right: 16,
                bottom: MediaQuery.paddingOf(context).bottom + 72,
                child: _actionAlertText(),
              ),
            if (_thoughtFriendId != null &&
                world.friends[_thoughtFriendId] != null)
              Positioned.fill(
                child: ThoughtSpace(
                  key: _thoughtSpaceKey,
                  origin: _thoughtOrigin,
                  desires: _friendDesireCache.read(
                    world,
                    world.friends[_thoughtFriendId]!,
                  ),
                  name: world.friends[_thoughtFriendId]!.displayName,
                  onClose: _closeThoughtSpace,
                ),
              ),
            if (!loading && loadError == null && renderer.preparing)
              const Positioned.fill(
                child: AbsorbPointer(child: SceneLoadingView()),
              ),
          ],
        ),
      ),
    ),
  );
}
