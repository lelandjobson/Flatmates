import '../ui/game/side_workspace.dart' show workspaceGradient;
import 'paper_swatch.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show RenderStack, BoxHitTestResult, BoxHitTestEntry;
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart'
    show DragStartBehavior, DeviceGestureSettings;
import '../room_builder/controller.dart';
import '../room_builder/presentation.dart' show roomAccent;
import '../room_builder/ui_theme.dart';
import '../room_builder/focus_reticle.dart';
import '../ui/rotation_gizmo.dart';
import 'blueprint_catalog.dart';
import '../protoplane/geometry.dart' show Region;
import 'catalog.dart';
import 'engine.dart';
import 'preview.dart';
import 'inventory.dart';
import 'area_tabs.dart';
import 'paper_drag_preview.dart';
import 'validity_transition.dart';
import 'craft_icon.dart';
import 'blueprint_engine.dart';
import 'blueprint_tile.dart';
import 'assembly_viewport.dart';
import 'snapping.dart';
import 'fold_graph.dart';
import 'craft_minimap.dart';

part 'workspace_blueprints.dart';

class PaperCraftWorkspace extends StatefulWidget {
  const PaperCraftWorkspace({
    super.key,
    required this.world,
    this.initialArea = 'personal',
    this.initialBlueprint,
    this.onClose,
    this.areaTabInsets,
    this.areaTabScrollState,
  });
  final RoomBuilderController world;
  final String initialArea;
  final String? initialBlueprint;
  final VoidCallback? onClose;
  final EdgeInsets? areaTabInsets;
  final CraftAreaTabScrollState? areaTabScrollState;
  @override
  State<PaperCraftWorkspace> createState() => _PaperCraftWorkspaceState();
}

enum _CraftTool { select, route, marquee, lasso }

class _PaperCraftWorkspaceState extends State<PaperCraftWorkspace>
    with TickerProviderStateMixin {
  late String area = widget.initialArea;
  CraftSpace get space =>
      economy.blueprintDrafts[area]?.layout ??
      economy.spaces[area] ??
      economy.personal;
  CraftSpace get workArea => economy.spaces[area] ?? economy.personal;
  bool get authoring => !space.automated;
  bool get showInventory => inventory && !authoring;
  bool get selecting => tool == _CraftTool.marquee || tool == _CraftTool.lasso;
  final Set<String> multiSelection = {};
  bool movingSelection = false;
  Offset selectionMoveDelta = Offset.zero;
  final List<Offset> lasso = [];
  Offset? marqueeStart, marqueeEnd;
  bool savedCatalog = false, paperPalette = false;
  String? savedGhost;
  Offset? savedGhostAt;
  String? selectedInstance, hoveredAssembly, hoveredSlot;
  Offset? instanceDragOrigin;
  final assemblyKeys = <String, GlobalKey<AssemblyViewportState>>{};
  List<(Offset, Offset)> snapContacts = [];
  final pointerPositions = <int, Offset>{};
  double? pinchDistance, pinchProgress;
  bool pinchFinishing = false;
  void refresh(VoidCallback action) => setState(action);
  PaperEconomy get economy => widget.world.paper!;
  Color get canvasColor => craftAreaColor(space.designator);
  final camera = TransformationController();
  final canvasKey = GlobalKey();
  final toolbarKey = GlobalKey();
  Offset? dragGlobal;
  CraftNode? blueprintGhost;
  final poses = <String, Matrix4>{};
  late final AnimationController flow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  String? selected, sheetColor, routeFrom, orbit, error;
  CraftNode? folding;
  _CraftTool tool = _CraftTool.select;
  bool get routeTool => tool == _CraftTool.route;
  bool gridSnap = true, vertexSnap = true, inventory = false, catalog = false;
  bool actions = false, rotating = false, browserOpen = false;
  String? blueprint;
  double draftAngle = 0;
  bool draftMirror = false;
  Size viewport = Size.zero;
  bool get placing => catalog && blueprint != null;
  bool get canMove =>
      !placing && ((tool == _CraftTool.select && !rotating) || routeTool);
  bool get transformable =>
      selected != null &&
      [
        CraftNodeKind.pattern,
        CraftNodeKind.cutout,
      ].contains(space.node(selected!)?.type);
  int? selectedRoute;
  Offset? sheetGhost;
  late final AnimationController cameraMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  Animation<Matrix4>? cameraTween;
  late final AnimationController quarterTurnMotion =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 240),
      )..addListener(() {
        if (mounted) setState(() {});
      });
  String? quarterTurnNode, quarterTurnArea;
  double quarterTurnFrom = 0, quarterTurnTo = 0;

  CraftNode displayedRotation(CraftNode node) {
    if (!quarterTurnMotion.isAnimating ||
        quarterTurnArea != area ||
        quarterTurnNode != node.id ||
        node.angle != quarterTurnTo) {
      return node;
    }
    final center = node.bounds.center;
    final displayed = CraftNode.fromJson(node.toJson());
    displayed.angle =
        quarterTurnFrom +
        (quarterTurnTo - quarterTurnFrom) *
            Curves.easeInOutCubic.transform(quarterTurnMotion.value);
    displayed.at += center - displayed.bounds.center;
    return displayed;
  }

  void rotateQuarterTurn(CraftNode node) {
    final from = displayedRotation(node).angle;
    final to = node.angle + math.pi / 2;
    quarterTurnMotion.stop();
    apply((e, s, engine) => engine.transform(s.node(node.id)!, angle: to));
    if (error != null || MediaQuery.disableAnimationsOf(context)) return;
    quarterTurnNode = node.id;
    quarterTurnArea = area;
    quarterTurnFrom = from;
    quarterTurnTo = to;
    quarterTurnMotion.forward(from: 0);
  }

  Offset? dragAt, routeTip, dragOrigin;
  String? lastTap;
  Timer? tapWindow, minimapHideTimer;
  bool minimapVisible = false;
  bool fitted = false;
  @override
  void initState() {
    super.initState();
    economy.ensureAreaDesignators();
    if (widget.initialBlueprint != null &&
        economy.unlocked.contains(widget.initialBlueprint)) {
      blueprint = widget.initialBlueprint;
      catalog = true;
      browserOpen = false;
    }
    if (!economy.spaces.containsKey(area)) area = 'personal';
    widget.world.addListener(changed);
    widget.world.uiTheme.addListener(changed);
    camera.addListener(cameraChanged);
    cameraMotion.addListener(() {
      if (cameraTween != null) camera.value = cameraTween!.value;
    });
    camera.value = Matrix4.identity()
      ..translateByDouble(65, 35, 0, 1)
      ..scaleByDouble(.8, .8, 1, 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncFlow();
  }

  void syncFlow() {
    final running =
        !MediaQuery.disableAnimationsOf(context) &&
        (space.routes.isNotEmpty || routeTool);
    if (running && !flow.isAnimating) flow.repeat();
    if (!running && flow.isAnimating) flow.stop();
  }

  void cameraChanged() {
    if (mounted) setState(() {});
  }

  void revealMinimap() {
    if (selecting || movingSelection || pinchDistance != null) return;
    minimapHideTimer?.cancel();
    if (!minimapVisible) setState(() => minimapVisible = true);
  }

  void scheduleMinimapHide() {
    minimapHideTimer?.cancel();
    minimapHideTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => minimapVisible = false);
    });
  }

  void changed() {
    if (mounted) {
      if (!economy.spaces.containsKey(area)) selectArea('personal');
      syncFlow();
      setState(() {});
    }
  }

  @override
  void dispose() {
    tapWindow?.cancel();
    minimapHideTimer?.cancel();
    widget.world.removeListener(changed);
    widget.world.uiTheme.removeListener(changed);
    camera.removeListener(cameraChanged);
    quarterTurnMotion.dispose();
    cameraMotion.dispose();
    camera.dispose();
    flow.dispose();
    super.dispose();
  }

  Offset local(Offset global) => camera.toScene(
    (canvasKey.currentContext!.findRenderObject() as RenderBox).globalToLocal(
      global,
    ),
  );
  void apply(
    String? Function(PaperEconomy e, CraftSpace s, PaperCraftEngine engine)
    action,
  ) {
    final issue = widget.world.editPaper((e) {
      final s = e.blueprintDrafts[area]?.layout ?? e.spaces[area]!;
      return action(e, s, PaperCraftEngine(e, s));
    });
    setState(() => error = issue);
    if (issue == null) HapticFeedback.selectionClick();
  }

  Matrix4 fittedCamera(Size size) {
    final extents = <Rect>[
      for (final n in space.nodes.where((n) => n.visible)) n.bounds,
      for (final b in space.blueprints)
        if (economy.blueprints.containsKey(b.blueprintId))
          economy.blueprints[b.blueprintId]!
              .revision(b.revision)
              .bounds
              .shift(b.at),
    ];
    if (extents.isEmpty) return centeredCamera(size);
    final bounds = extents.reduce((a, b) => a.expandToInclude(b));
    final available = Rect.fromLTRB(
      64,
      104,
      math.max(80, size.width - 72),
      math.max(160, size.height - 84),
    );
    final scale = math
        .min(
          available.width / (bounds.width + 40),
          available.height / (bounds.height + 40),
        )
        .clamp(0.000001, 2.5);
    return Matrix4.identity()
      ..translateByDouble(
        available.center.dx - bounds.center.dx * scale,
        available.center.dy - bounds.center.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void fit(Size size) {
    final target = fittedCamera(size);
    if (MediaQuery.disableAnimationsOf(context)) {
      camera.value = target;
    } else {
      cameraTween = Matrix4Tween(begin: camera.value.clone(), end: target)
          .animate(
            CurvedAnimation(parent: cameraMotion, curve: Curves.easeOutCubic),
          );
      cameraMotion.forward(from: 0);
    }
  }

  Matrix4 centeredCamera(Size size) {
    const scale = .8;
    return Matrix4.identity()
      ..translateByDouble(
        size.width / 2 - space.extent * scale / 2,
        size.height / 2 - space.extent * scale / 2,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
  }

  CraftNode draft() {
    final d = craftDefinitions[blueprint]!;
    final node = CraftNode(
      '@preview',
      d.pattern ? CraftNodeKind.pattern : CraftNodeKind.assembly,
      Offset.zero,
      definition: d.id,
      angle: draftAngle,
      mirrored: draftMirror,
    );
    node.at = camera.toScene(viewport.center(Offset.zero)) - node.bounds.center;
    node.at = snapped(node, node.at);
    return node;
  }

  void selectBlueprint(String id) => setState(() {
    blueprint = id;
    browserOpen = false;
    selected = null;
    actions = false;
    rotating = false;
    draftAngle = 0;
    draftMirror = false;
    error = null;
    tool = _CraftTool.select;
  });

  void placeBlueprint([CraftNode? dropped]) {
    if (!authoring) {
      refresh(() => error = 'Place a crafting blueprint');
      return;
    }
    final preview = dropped ?? draft();
    apply((e, s, g) {
      final issue = preview.type == CraftNodeKind.pattern
          ? g.addPattern(preview.definition, preview.at)
          : g.addAssembly(preview.definition, preview.at);
      if (issue != null) return issue;
      final added = s.nodes.last;
      added.angle = preview.angle;
      added.mirrored = preview.mirrored;
      return g.within(added.bounds) ? null : 'Move inside the crafting area';
    });
  }

  CraftNode blueprintAt(String id, Offset global) {
    final d = craftDefinitions[id]!;
    final n = CraftNode(
      '@preview',
      d.pattern ? CraftNodeKind.pattern : CraftNodeKind.assembly,
      Offset.zero,
      definition: id,
    );
    n.at = local(global) - n.bounds.center;
    n.at = snapped(n, n.at);
    return n;
  }

  bool get overToolbar {
    final box = toolbarKey.currentContext?.findRenderObject() as RenderBox?;
    return box != null &&
        dragGlobal != null &&
        (Offset.zero & box.size).contains(box.globalToLocal(dragGlobal!));
  }

  void storeItem(CraftNode n) {
    if (authoring) return;
    apply((e, s, g) {
      final current = s.node(n.id)!;
      if (!s.inventory.add(current.item!)) return 'Inventory is full';
      return g.remove(current);
    });
    if (error == null) {
      setState(() {
        selected = null;
        actions = false;
      });
    }
  }

  CraftNode displayNode(CraftNode n) {
    final delta = movingSelection && multiSelection.contains(n.id)
        ? selectionMoveDelta
        : n.id == selected && dragAt != null
        ? snapped(n, dragAt!) - n.at
        : Offset.zero;
    if (delta == Offset.zero) return n;
    return CraftNode.fromJson(n.toJson())..at = n.at + delta;
  }

  Iterable<CraftNode> get displayedSheets => [
    ...space.nodes.where((n) => n.type == CraftNodeKind.sheet).map(displayNode),
    if (sheetGhost != null)
      CraftNode('@paper-preview', CraftNodeKind.sheet, sheetGhost!),
  ];

  bool validNode(CraftNode n) {
    final engine = PaperCraftEngine(economy, space);
    final displayed = displayNode(n);
    if (n.type == CraftNodeKind.sheet) {
      return engine.sheetPlacementIssue(
            displayed.bounds,
            excluding: n.id,
            sheets: displayedSheets,
          ) ==
          null;
    }
    if (n.type == CraftNodeKind.pattern) {
      final preview = blueprintGhost ?? (placing ? draft() : null);
      return engine.placementIssue(
            displayed,
            cuts: space.automated ? [] : null,
            patterns: [...space.nodes.map(displayNode), ?preview],
          ) ==
          null;
    }
    return engine.within(displayed.bounds);
  }

  Widget patternPaint(
    CraftNode n, {
    required bool chosen,
    bool ghost = false,
    Key? key,
  }) {
    final valid = validNode(n);
    return ValidityTransition(
      valid: valid,
      builder: (amount) => CustomPaint(
        key: key,
        painter: _PatternPainter(
          n,
          selected: chosen,
          valid: valid,
          ghost: ghost,
          invalidAmount: amount,
        ),
      ),
    );
  }

  void canvasTap(Offset global) {
    resetTapWindow();
    if (placing) {
      final screen = (canvasKey.currentContext!.findRenderObject() as RenderBox)
          .globalToLocal(global);
      if ((screen - viewport.center(Offset.zero)).distance < 32) {
        setState(() {
          actions = !actions;
          rotating = false;
        });
      } else if (actions || rotating) {
        setState(() {
          actions = false;
          rotating = false;
        });
      } else {
        placeBlueprint();
      }
      return;
    }
    setState(() {
      selected = null;
      orbit = null;
      actions = false;
      rotating = false;
      selectedRoute = null;
    });
  }

  void setTool(_CraftTool value) => setState(() {
    resetTapWindow();
    tool = value;
    movingSelection = false;
    selectionMoveDelta = Offset.zero;
    orbit = null;
    catalog = false;
    routeFrom = null;
    selectedRoute = null;
    rotating = false;
    actions = selected != null && value != _CraftTool.route;
    syncFlow();
  });

  void selectArea(String id) {
    if (area == id || !economy.spaces.containsKey(id) || folding != null) {
      return;
    }
    minimapHideTimer?.cancel();
    minimapVisible = false;
    cameraMotion.stop();
    resetTapWindow();
    poses[area] = camera.value.clone();
    setState(() {
      multiSelection.clear();
      movingSelection = false;
      selectionMoveDelta = Offset.zero;
      selectedInstance = null;
      savedCatalog = false;
      paperPalette = false;
      area = id;
      selected = null;
      orbit = null;
      error = null;
      inventory = false;
      blueprint = null;
      catalog = false;
      actions = false;
      rotating = false;
      sheetColor = null;
      selectedRoute = null;
      routeFrom = null;
      routeTip = null;
      dragAt = null;
      dragOrigin = null;
      sheetGhost = null;
      lastTap = null;
      browserOpen = false;
      tool = _CraftTool.select;
      camera.value = poses[id] ?? fittedCamera(viewport);
    });
    syncFlow();
    widget.world.rememberCraftArea(id);
  }

  Offset snapped(CraftNode node, Offset at) {
    final result = snapCraftNode(
      node,
      at,
      space.nodes,
      scale: camera.value.getMaxScaleOnAxis(),
      vertices: vertexSnap,
      grid: gridSnap,
      valid: (position) {
        final candidate = CraftNode.fromJson(node.toJson())..at = position;
        final engine = PaperCraftEngine(economy, space);
        if (node.type == CraftNodeKind.sheet) return true;
        if (!engine.within(candidate.bounds)) return false;
        if (node.type == CraftNodeKind.pattern &&
            engine.sheetFor(candidate) != null) {
          return engine.placementIssue(candidate) == null;
        }
        return !space.nodes.any(
          (other) =>
              other.id != node.id &&
              other.visible &&
              [
                CraftNodeKind.pattern,
                CraftNodeKind.cutout,
              ].contains(other.type) &&
              other.region.overlaps(candidate.region),
        );
      },
    );
    snapContacts = result.contacts;
    return result.at;
  }

  void resetTapWindow() {
    tapWindow?.cancel();
    tapWindow = null;
    lastTap = null;
  }

  void tap(CraftNode n) {
    if (selecting) return;
    final rapid = lastTap == n.id && (tapWindow?.isActive ?? false);
    resetTapWindow();
    if (!rapid) {
      lastTap = n.id;
      tapWindow = Timer(const Duration(milliseconds: 220), resetTapWindow);
    }
    if (routeTool) {
      if (routeFrom == null) {
        setState(() => routeFrom = n.id);
      } else {
        apply((e, s, engine) => engine.connect(routeFrom!, n.id));
        setState(() => routeFrom = null);
      }
      return;
    }
    if (rapid && n.type == CraftNodeKind.assembly) {
      openAssembly(n);
      return;
    }
    if (rapid && n.type == CraftNodeKind.cutout) {
      fold(n);
      return;
    }
    final wasRotating = selected == n.id && rotating;
    setState(() {
      selected = n.id;
      selectedRoute = null;
      actions = true;
      rotating = n.type == CraftNodeKind.pattern && !rapid && wasRotating;
      error = null;
    });
    if (rapid && n.type == CraftNodeKind.pattern) rotateQuarterTurn(n);
  }

  void fold(CraftNode n) {
    if (MediaQuery.disableAnimationsOf(context) || n.craft.flat) {
      apply((e, s, engine) => engine.fold(s.node(n.id)!));
      return;
    }
    setState(() => folding = CraftNode.fromJson(n.toJson()));
  }

  void finishFold() {
    if (!mounted || folding == null) return;
    final id = folding!.id;
    setState(() => folding = null);
    apply(
      (e, s, engine) => s.node(id) == null
          ? 'Piece no longer exists'
          : engine.fold(s.node(id)!),
    );
  }

  void endDrag(CraftNode n) {
    if (pinchDistance != null || pinchFinishing) return;
    final at = dragAt;
    final dropAssembly = hoveredAssembly, dropSlot = hoveredSlot;
    hoveredAssembly = null;
    hoveredSlot = null;
    if (routeTool) {
      final target = space.nodes
          .where(
            (x) =>
                x.id != n.id &&
                x.visible &&
                x.type == CraftNodeKind.assembly &&
                x.bounds.contains(routeTip ?? Offset.zero),
          )
          .firstOrNull;
      if (target != null) {
        apply((e, s, engine) => engine.connect(n.id, target.id));
      }
    } else if (at != null &&
        n.type == CraftNodeKind.item &&
        overToolbar &&
        !authoring) {
      storeItem(n);
    } else if (at != null) {
      final target = space.node(dropAssembly ?? '');
      if (target != null && n.item != null) {
        final slot = dropSlot;
        if (slot != null) {
          apply(
            (e, s, engine) =>
                engine.attach(s.node(target.id)!, s.node(n.id)!, slot),
          );
        }
      } else {
        final next = snapped(n, at);
        apply((e, s, engine) {
          final node = s.node(n.id)!;
          if (engine.locked(node)) return 'Finish the current batch first';
          final delta = next - node.at;
          if (node.type == CraftNodeKind.sheet) {
            for (var i = 0; i < node.cuts.length; i++) {
              final cut = node.cuts[i];
              node.cuts[i] = Region(
                cut.outer.map((p) => p + delta).toList(),
                cut.holes.map((h) => h.map((p) => p + delta).toList()).toList(),
              );
            }
          }
          if (node.type == CraftNodeKind.sheet) {
            for (final child in s.nodes.where(
              (p) => p.sheet == node.id && p.cutShape != null,
            )) {
              final cut = child.cutShape!;
              child.cutShape = Region(
                cut.outer.map((p) => p + delta).toList(),
                cut.holes.map((h) => h.map((p) => p + delta).toList()).toList(),
              );
            }
          }
          node.at = next;
          return node.type == CraftNodeKind.sheet || engine.within(node.bounds)
              ? null
              : 'Move inside the crafting area';
        });
      }
    }
    setState(() {
      dragAt = null;
      dragGlobal = null;
      routeTip = null;
      routeFrom = null;
      actions = selected != null;
      rotating = false;
    });
  }

  Rect nodeBounds(CraftNode n) => n.bounds.shift(
    movingSelection && multiSelection.contains(n.id)
        ? selectionMoveDelta
        : selected == n.id && dragAt != null
        ? snapped(n, dragAt!) - n.at
        : Offset.zero,
  );

  Widget nodeName(CraftNode n) {
    final bounds = nodeBounds(displayedRotation(n));
    return Positioned(
      left: bounds.left,
      top: bounds.top - 14,
      width: bounds.width,
      height: 12,
      child: IgnorePointer(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.bottomLeft,
          child: ColoredBox(
            color: canvasColor,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              child: Text(
                n.shortName,
                key: ValueKey('part-name-${n.id}'),
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: ['Menlo', 'Consolas', 'Roboto'],
                  fontSize: 8,
                  letterSpacing: .5,
                  color: Colors.white70,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget nodeWidget(CraftNode n) {
    final chosen = selected == n.id || multiSelection.contains(n.id);
    final displayed = displayedRotation(n);
    final bounds = nodeBounds(displayed);
    final child = n.type == CraftNodeKind.assembly
        ? Container(
            decoration: BoxDecoration(
              color: const Color(0xef25282c),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: chosen ? Colors.white : roomAccent.withValues(alpha: .6),
              ),
            ),
            child: Column(
              children: [
                Expanded(
                  child: AssemblyViewport(
                    key: assemblyKeys.putIfAbsent(
                      n.id,
                      () => GlobalKey<AssemblyViewportState>(),
                    ),
                    node: n,
                    layout: space,
                    hoverSlot: hoveredAssembly == n.id ? hoveredSlot : null,
                    hoverItem: hoveredAssembly == n.id
                        ? space.node(selected ?? '')?.item
                        : null,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final r in n.remaining.entries)
                      SizedBox(
                        width: 20,
                        height: 22,
                        child: Stack(
                          children: [
                            Center(
                              child: Opacity(
                                opacity: r.value == 0 ? .3 : 1,
                                child: CraftIcon(kind: r.key),
                              ),
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Text(
                                '${r.value}',
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (n.progress > 0)
                  LinearProgressIndicator(
                    value: n.item != null
                        ? 1
                        : n.progress / n.craft.assemblyWork,
                    minHeight: 2,
                  ),
              ],
            ),
          )
        : n.type == CraftNodeKind.item
        ? TweenAnimationBuilder<double>(
            key: ValueKey('item-${n.id}'),
            tween: Tween(begin: .3, end: 1),
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutBack,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Container(
              decoration: BoxDecoration(
                color: paperColors[n.item!.colors.first]!.withValues(alpha: .3),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: chosen ? Colors.white : roomAccent),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CraftIcon(
                      kind: n.item!.kind,
                      contentRevision: n.item!.contentRevision,
                      colors: n.item!.colors,
                    ),
                  ),
                  if (authoring)
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(value: 1, minHeight: 2),
                    ),
                ],
              ),
            ),
          )
        : patternPaint(displayed, chosen: chosen);
    return Positioned(
      key: ValueKey('craft-node-${n.id}'),
      left: bounds.left,
      top: bounds.top,
      width: bounds.width,
      height: bounds.height,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          gestureSettings: canMove
              ? const DeviceGestureSettings(touchSlop: 8)
              : MediaQuery.gestureSettingsOf(context),
        ),
        child: GestureDetector(
          dragStartBehavior: DragStartBehavior.down,
          onPanDown: canMove
              ? (d) => dragOrigin = local(d.globalPosition)
              : null,
          behavior: HitTestBehavior.translucent,
          onTap: placing ? null : () => tap(n),
          onPanStart: !canMove || orbit == n.id
              ? null
              : (d) {
                  resetTapWindow();
                  quarterTurnMotion.stop();
                  if (pinchDistance != null ||
                      pinchFinishing ||
                      folding != null) {
                    return;
                  }
                  dragGlobal = d.globalPosition;
                  setState(() {
                    cameraMotion.stop();
                    selected = n.id;
                    actions = false;
                    rotating = false;
                    if (routeTool) {
                      routeFrom = n.id;
                      routeTip = local(d.globalPosition);
                    } else {
                      dragAt = n.at;
                    }
                  });
                },
          onPanUpdate: !canMove || orbit == n.id
              ? null
              : (d) {
                  if (pinchDistance != null ||
                      pinchFinishing ||
                      folding != null) {
                    return;
                  }
                  dragGlobal = d.globalPosition;
                  updateAssemblyHover(n, d.globalPosition);
                  setState(() {
                    if (routeTool) {
                      routeTip = local(d.globalPosition);
                    } else {
                      dragAt =
                          n.at +
                          local(d.globalPosition) -
                          (dragOrigin ?? local(d.globalPosition));
                    }
                  });
                },
          onPanEnd: !canMove || orbit == n.id ? null : (_) => endDrag(n),
          onPanCancel: !canMove
              ? null
              : () {
                  if (folding != null) return;
                  setState(() {
                    dragAt = null;
                    dragGlobal = null;
                    routeTip = null;
                    routeFrom = null;
                  });
                },
          child: MouseRegion(
            cursor: canMove
                ? SystemMouseCursors.move
                : SystemMouseCursors.click,
            child: Opacity(
              opacity: hoveredAssembly != null && selected == n.id ? 0 : 1,
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  void clearPaperPreview() {
    if (sheetGhost != null) setState(() => sheetGhost = null);
  }

  List<Widget> routeHandles() {
    final widgets = <Widget>[];
    for (final (index, route) in space.routes.indexed) {
      final from = space.node(route.from), to = space.node(route.to);
      if (from == null || to == null) continue;
      final midpoint = (from.bounds.center + to.bounds.center) / 2;
      widgets.add(
        Positioned(
          left: midpoint.dx - 10,
          top: midpoint.dy - 10,
          width: 20,
          height: 20,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              selectedRoute = index;
              selected = null;
            }),
            child: selectedRoute == index
                ? const Icon(Icons.more_horiz, size: 18, color: roomAccent)
                : const SizedBox(),
          ),
        ),
      );
      if (selectedRoute != index) continue;
      for (final head in [false, true]) {
        final at = (head ? to : from).bounds.center;
        widgets.add(
          Positioned(
            left: at.dx - 11,
            top: at.dy - 11,
            width: 22,
            height: 22,
            child: GestureDetector(
              onPanUpdate: (d) => setState(() {
                routeFrom = route.from;
                routeTip = local(d.globalPosition);
              }),
              onPanEnd: (_) {
                final target = space.nodes
                    .where(
                      (n) =>
                          n.bounds.contains(routeTip ?? Offset.zero) &&
                          n.type != CraftNodeKind.sheet,
                    )
                    .lastOrNull;
                if (target != null) {
                  apply((e, s, g) {
                    final old = s.routes.removeAt(index);
                    return g.connect(
                      head ? old.from : target.id,
                      head ? target.id : old.to,
                    );
                  });
                }
                setState(() {
                  routeFrom = null;
                  routeTip = null;
                });
              },
              child: Container(
                decoration: BoxDecoration(
                  color: roomAccent,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
          ),
        );
      }
    }
    return widgets;
  }

  Widget _panel(RoomPanelKind kind, Widget child, {Key? key}) => RoomUiPanel(
    key: key,
    theme: widget.world.uiTheme,
    kind: kind,
    child: child,
  );

  Widget _icon(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool active = false,
  }) => IconButton(
    tooltip: label,
    isSelected: active,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.all(10),
    ),
    color: active ? roomAccent : Colors.white70,
    onPressed: action,
    icon: Icon(icon, size: 22),
  );

  Widget _centeredRow(List<Widget> children) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: c.maxWidth),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    ),
  );

  void changeAngle(double degrees) {
    quarterTurnMotion.stop();
    if (placing) {
      setState(() => draftAngle = degrees * math.pi / 180);
      return;
    }
    if (selected != null) {
      apply(
        (e, s, g) =>
            g.transform(s.node(selected!)!, angle: degrees * math.pi / 180),
      );
    }
  }

  void mirror() {
    if (placing) {
      setState(() => draftMirror = !draftMirror);
      return;
    }
    if (selected != null) {
      apply(
        (e, s, g) => g.transform(
          s.node(selected!)!,
          mirrored: !s.node(selected!)!.mirrored,
        ),
      );
    }
  }

  void duplicate(CraftNode node) {
    String? copyId;
    apply((e, s, g) {
      final at = node.at + Offset(node.bounds.width + 10, 0);
      final issue = g.duplicate(s.node(node.id)!, at);
      if (issue == null) copyId = s.nodes.last.id;
      return issue;
    });
    if (copyId != null) {
      setState(() {
        selected = copyId;
        rotating = false;
      });
    }
  }

  List<Widget> selectionActions(CraftNode? n) => [
    _icon(
      'Move',
      Icons.open_with,
      () => setState(() => rotating = false),
      active: !rotating,
    ),
    if (placing || transformable) ...[
      _icon(
        'Rotate',
        Icons.rotate_right,
        () => setState(() => rotating = true),
        active: rotating,
      ),
      _icon('Mirror', Icons.flip, mirror),
    ],
    if (n != null && !placing) ...[
      if (n.type == CraftNodeKind.pattern && !space.automated)
        _icon(
          'Punch',
          Icons.content_cut,
          () => apply((e, s, g) => g.punch(s.node(n.id)!)),
        ),
      if (n.type == CraftNodeKind.cutout)
        _icon('Fold', Icons.layers_outlined, () => fold(n)),
      if (n.type == CraftNodeKind.assembly)
        _icon(
          'Orbit assembly',
          Icons.threed_rotation,
          () => openAssembly(n),
          active: orbit == n.id,
        ),
      if (n.type == CraftNodeKind.item && !authoring)
        _icon('Store item', Icons.move_to_inbox, () => storeItem(n)),
      if (n.item == null)
        _icon('Duplicate', Icons.copy_outlined, () => duplicate(n)),
      _icon('Delete', Icons.delete_outline, () {
        apply((e, s, g) => g.remove(s.node(n.id)!));
        if (error == null) {
          setState(() {
            selected = null;
            actions = false;
            rotating = false;
            orbit = null;
          });
        }
      }),
    ],
  ];

  void withdraw(CraftItem item, {Offset? position}) {
    if (authoring || workArea.automated) return;
    final center = position ?? camera.toScene(viewport.center(Offset.zero));
    String? id;
    apply((e, s, g) {
      if (!s.inventory.take(item)) return 'Item is no longer available';
      id = s.nextId();
      s.nodes.add(
        CraftNode(
          id!,
          CraftNodeKind.item,
          Offset(
            (center.dx - 13).clamp(0, s.extent - 26),
            (center.dy - 13).clamp(0, s.extent - 26),
          ),
          item: item,
        ),
      );
      return null;
    });
    if (error == null) {
      setState(() {
        selected = id;
        actions = true;
        inventory = false;
      });
    }
  }

  Widget _toolbar() => _panel(
    key: toolbarKey,
    RoomPanelKind.toolbar,
    Wrap(
      alignment: WrapAlignment.center,
      children: [
        ...blueprintTools(),
        _icon(
          'Select',
          Icons.near_me_outlined,
          () => setTool(_CraftTool.select),
          active: tool == _CraftTool.select && !catalog,
        ),
        if (authoring)
          _icon(
            'Blueprints',
            Icons.dashboard_outlined,
            () => setState(() {
              if (catalog && blueprint != null) {
                browserOpen = !browserOpen;
              } else {
                catalog = !catalog;
                browserOpen = catalog;
              }
              inventory = false;
              actions = false;
              rotating = false;
              selected = null;
              tool = _CraftTool.select;
              orbit = null;
              routeFrom = null;
              syncFlow();
            }),
            active: catalog,
          ),
        if (!authoring)
          _icon(
            'Inventory',
            Icons.inventory_2_outlined,
            () => setState(() {
              inventory = !inventory;
              catalog = false;
              actions = false;
              rotating = false;
            }),
            active: inventory,
          ),
        PopupMenuButton<String>(
          tooltip: 'Canvas tools',
          icon: Icon(
            Icons.more_horiz,
            color: routeTool ? roomAccent : Colors.white70,
          ),
          onSelected: (value) {
            switch (value) {
              case 'routes':
                setTool(routeTool ? _CraftTool.select : _CraftTool.route);
              case 'vertex':
                setState(() => vertexSnap = !vertexSnap);
              case 'grid':
                setState(() => gridSnap = !gridSnap);
              case 'names':
                widget.world.uiTheme.showCraftNames =
                    !widget.world.uiTheme.showCraftNames;
              case 'fit':
                fit(viewport);
              case 'unlink':
                apply((e, s, g) {
                  s.routes.removeAt(selectedRoute!);
                  return null;
                });
                setState(() => selectedRoute = null);
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: 'vertex',
              checked: vertexSnap,
              child: const Text('Vertex snap'),
            ),
            CheckedPopupMenuItem(
              value: 'grid',
              checked: gridSnap,
              child: const Text('Grid snap'),
            ),
            CheckedPopupMenuItem(
              value: 'names',
              checked: widget.world.uiTheme.showCraftNames,
              child: const Text('Piece names'),
            ),
            const PopupMenuItem(
              value: 'fit',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.fit_screen, size: 20),
                  SizedBox(width: 8),
                  Text('Zoom to fit'),
                ],
              ),
            ),
            if (selectedRoute != null && selectedRoute! < space.routes.length)
              const PopupMenuItem(
                value: 'unlink',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.link_off, size: 20),
                    SizedBox(width: 8),
                    Text('Delete route'),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final node = selected == null ? null : space.node(selected!);
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            (selecting || multiSelection.isNotEmpty)) {
          refresh(() {
            lasso.clear();
            multiSelection.clear();
            marqueeStart = null;
            marqueeEnd = null;
            tool = _CraftTool.select;
          });
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Listener(
        onPointerDown: foldPointerDown,
        onPointerMove: foldPointerMove,
        onPointerUp: foldPointerUp,
        onPointerCancel: foldPointerCancel,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: workspaceGradient(canvasColor)),
            child: LayoutBuilder(
              builder: (context, size) {
                viewport = size.biggest;
                if (!fitted) {
                  fitted = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) camera.value = fittedCamera(viewport);
                  });
                }
                final showCatalog =
                    catalog && browserOpen && !actions && !rotating;
                final keyboard = MediaQuery.viewInsetsOf(context).bottom;
                final usableHeight = math.max(
                  100.0,
                  viewport.height - keyboard,
                );
                final showToolbar = keyboard == 0 || usableHeight > 280;
                final toolbarHeight = showToolbar
                    ? 48 *
                              ((authoring ? 6 : 5) /
                                      math.max(
                                        1,
                                        ((math.min(520.0, viewport.width - 16) -
                                                    widget
                                                            .world
                                                            .uiTheme[RoomPanelKind
                                                                .toolbar]
                                                            .padding *
                                                        2) /
                                                48)
                                            .floor(),
                                      ))
                                  .ceil() +
                          widget.world.uiTheme[RoomPanelKind.toolbar].padding *
                              2
                    : 0.0;
                // Keep the work-area rail clear; inventory owns all stock controls.
                final panelWidth = math.min(
                  520.0,
                  math.max(100.0, viewport.width - 112),
                );
                final panelHeight = math.min(
                  math.min(126.0, math.max(110.0, usableHeight * .32)),
                  math.max(
                    56.0,
                    usableHeight -
                        toolbarHeight -
                        2 * widget.world.uiTheme[RoomPanelKind.work].padding -
                        16,
                  ),
                );
                final inventoryColumns = math.min(
                  8,
                  math.max(
                    1,
                    ((panelWidth -
                                2 *
                                    widget
                                        .world
                                        .uiTheme[RoomPanelKind.inventory]
                                        .padding -
                                10) /
                            48)
                        .floor(),
                  ),
                );
                final inventoryHeight = math.min(
                  panelHeight,
                  10.0 +
                      math.min(
                            4,
                            math.max(
                              1,
                              (CraftInventoryGrid.occupiedSlots(space) /
                                      inventoryColumns)
                                  .ceil(),
                            ),
                          ) *
                          48,
                );
                final lowerHeight =
                    toolbarHeight +
                    ((showCatalog ||
                            showInventory ||
                            savedCatalog ||
                            paperPalette)
                        ? (showInventory ? inventoryHeight : panelHeight) +
                              8 +
                              2 *
                                  widget
                                      .world
                                      .uiTheme[RoomPanelKind.work]
                                      .padding
                        : 0) +
                    16;
                final preview = blueprintGhost ?? (placing ? draft() : null);
                final position = preview?.bounds.center ?? node?.bounds.center;
                final screen = position == null
                    ? null
                    : MatrixUtils.transformPoint(camera.value, position);
                final chosenName = preview == null
                    ? (node == null
                          ? null
                          : craftDefinitions[node.definition]?.shortName ??
                                craftDefinitions[node.item?.kind]?.shortName)
                    : craftDefinitions[preview.definition]!.shortName;
                return Stack(
                  children: [
                    Positioned.fill(
                      key: const ValueKey('craft-canvas-layer'),
                      child: DragTarget<PaperSampleDrag>(
                        onWillAcceptWithDetails: (_) => authoring,
                        onMove: (d) => refresh(() {
                          sheetColor = d.data.color;
                          final node = CraftNode(
                            '@paper',
                            CraftNodeKind.sheet,
                            local(d.offset) - const Offset(50, 50),
                          );
                          sheetGhost = snapped(node, node.at);
                        }),
                        onLeave: (_) => refresh(() {
                          sheetGhost = null;
                          sheetColor = null;
                        }),
                        onAcceptWithDetails: (d) {
                          addPaper(d.data.color, local(d.offset));
                          refresh(() {
                            sheetGhost = null;
                            sheetColor = null;
                          });
                        },
                        builder: (context, _, _) => DragTarget<SavedBlueprintDrag>(
                          onWillAcceptWithDetails: (d) =>
                              economy.blueprints.containsKey(d.data.id),
                          onMove: (d) => refresh(() {
                            savedGhost = d.data.id;
                            savedGhostAt = local(d.offset);
                          }),
                          onLeave: (_) => refresh(() {
                            savedGhost = null;
                            savedGhostAt = null;
                          }),
                          onAcceptWithDetails: (d) {
                            dropSavedBlueprint(d.data.id, local(d.offset));
                            refresh(() {
                              savedGhost = null;
                              savedGhostAt = null;
                            });
                          },
                          builder: (context, _, _) => DragTarget<BlueprintDrag>(
                            onWillAcceptWithDetails: (d) =>
                                authoring &&
                                economy.unlocked.contains(d.data.definition),
                            onMove: (d) => setState(() {
                              cameraMotion.stop();
                              blueprintGhost = blueprintAt(
                                d.data.definition,
                                d.offset,
                              );
                            }),
                            onLeave: (_) =>
                                setState(() => blueprintGhost = null),
                            onAcceptWithDetails: (d) {
                              placeBlueprint(
                                blueprintAt(d.data.definition, d.offset),
                              );
                              setState(() => blueprintGhost = null);
                            },
                            builder: (context, _, _) => DragTarget<StockDrag>(
                              onWillAcceptWithDetails: (d) =>
                                  authoring &&
                                  d.data.paper != null &&
                                  d.data.source == area,
                              onMove: (d) => setState(() {
                                sheetColor = d.data.paper;
                                if (sheetColor == null) {
                                  sheetGhost = null;
                                  return;
                                }
                                final n = CraftNode(
                                  '@paper',
                                  CraftNodeKind.sheet,
                                  local(d.offset) - const Offset(50, 50),
                                );
                                sheetGhost = snapped(n, n.at);
                              }),
                              onLeave: (_) => clearPaperPreview(),
                              onAcceptWithDetails: (d) {
                                if (d.data.item != null) {
                                  withdraw(
                                    d.data.item!,
                                    position: local(d.offset),
                                  );
                                  return;
                                }
                                final n = CraftNode(
                                  '@paper',
                                  CraftNodeKind.sheet,
                                  local(d.offset) - const Offset(50, 50),
                                );
                                final at = snapped(n, n.at);
                                apply(
                                  (e, s, g) => g.addSheet(d.data.paper!, at),
                                );
                                setState(() {
                                  sheetColor = null;
                                  sheetGhost = null;
                                });
                              },
                              builder: (context, incoming, rejected) => MouseRegion(
                                cursor: SystemMouseCursors.grab,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: (d) => canvasTap(d.globalPosition),
                                  child: InteractiveViewer(
                                    key: canvasKey,
                                    transformationController: camera,
                                    constrained: false,
                                    panEnabled:
                                        !selecting &&
                                        !movingSelection &&
                                        pinchDistance == null,
                                    scaleEnabled:
                                        !selecting && pinchDistance == null,
                                    minScale: math.min(
                                      .2,
                                      camera.value.getMaxScaleOnAxis(),
                                    ),
                                    maxScale: 5,
                                    boundaryMargin: const EdgeInsets.all(
                                      double.infinity,
                                    ),
                                    onInteractionStart: (_) {
                                      resetTapWindow();
                                      cameraMotion.stop();
                                      minimapHideTimer?.cancel();
                                    },
                                    onInteractionUpdate: (_) => revealMinimap(),
                                    onInteractionEnd: (_) =>
                                        scheduleMinimapHide(),
                                    child: _CraftSurface(
                                      children: [
                                        SizedBox(
                                          width: space.extent,
                                          height: space.extent,
                                        ),
                                        Positioned.fill(
                                          child: CustomPaint(
                                            painter: _GridPainter(),
                                          ),
                                        ),
                                        for (final instance in space.blueprints)
                                          placedBlueprint(instance),
                                        if (savedGhost != null &&
                                            savedGhostAt != null)
                                          savedBlueprintPreview(),
                                        for (final n in space.nodes.where(
                                          (n) =>
                                              n.visible &&
                                              n.type == CraftNodeKind.sheet &&
                                              !(n.id == selected &&
                                                  dragAt != null),
                                        ))
                                          nodeWidget(n),
                                        if (dragAt != null &&
                                            selected != null &&
                                            space.node(selected!)?.type ==
                                                CraftNodeKind.sheet)
                                          nodeWidget(space.node(selected!)!),
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: RepaintBoundary(
                                              child: CustomPaint(
                                                painter: _RoutesPainter(
                                                  space,
                                                  flow,
                                                  economy.balance.chevrons,
                                                  routeFrom,
                                                  routeTip,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        for (final n in space.nodes.where(
                                          (n) =>
                                              n.visible &&
                                              n.type != CraftNodeKind.sheet,
                                        ))
                                          nodeWidget(n),
                                        if (widget.world.uiTheme.showCraftNames)
                                          for (final n in space.nodes.where(
                                            (n) =>
                                                n.visible &&
                                                n.type != CraftNodeKind.sheet,
                                          ))
                                            nodeName(n),

                                        if (selecting || movingSelection)
                                          selectionOverlay(),
                                        if (snapContacts.isNotEmpty &&
                                            dragAt != null)
                                          Positioned.fill(
                                            child: IgnorePointer(
                                              child: CustomPaint(
                                                painter: _SelectionPainter(
                                                  const [],
                                                  const {},
                                                  space,
                                                  contacts: snapContacts,
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (preview != null)
                                          Positioned.fromRect(
                                            rect: preview.bounds,
                                            child: IgnorePointer(
                                              child:
                                                  preview.type ==
                                                      CraftNodeKind.pattern
                                                  ? patternPaint(
                                                      preview,
                                                      chosen: true,
                                                      ghost: true,
                                                      key: const Key(
                                                        'blueprint-preview',
                                                      ),
                                                    )
                                                  : Container(
                                                      key: const Key(
                                                        'blueprint-preview',
                                                      ),
                                                      decoration: BoxDecoration(
                                                        border: Border.all(
                                                          color: Colors.white,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              6,
                                                            ),
                                                      ),
                                                      child: CraftIcon(
                                                        kind:
                                                            preview.definition,
                                                      ),
                                                    ),
                                            ),
                                          ),
                                        if (preview != null &&
                                            widget.world.uiTheme.showCraftNames)
                                          nodeName(preview),
                                        if (sheetColor != null &&
                                            sheetGhost != null)
                                          Positioned(
                                            left: sheetGhost!.dx,
                                            top: sheetGhost!.dy,
                                            width: 100,
                                            height: 100,
                                            child: PaperDragPreview(
                                              key: const Key(
                                                'paper-drag-preview',
                                              ),
                                              color: paperColors[sheetColor]!,
                                              valid:
                                                  PaperCraftEngine(
                                                    economy,
                                                    space,
                                                  ).sheetPlacementIssue(
                                                    Rect.fromLTWH(
                                                      sheetGhost!.dx,
                                                      sheetGhost!.dy,
                                                      100,
                                                      100,
                                                    ),
                                                  ) ==
                                                  null,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (placing && blueprintGhost == null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            key: const Key('craft-reticle'),
                            painter: RoomFocusReticlePainter(
                              progress: 0,
                              color: Colors.white,
                              selectable: true,
                            ),
                          ),
                        ),
                      ),
                    if (rotating &&
                        screen != null &&
                        (placing
                            ? craftDefinitions[blueprint]!.pattern
                            : transformable))
                      Positioned.fill(
                        child: RotationGizmo(
                          center: screen,
                          rotationDeg:
                              (placing ? draftAngle : node!.angle) *
                              180 /
                              math.pi,
                          objectName: '',
                          screenRefAngle: 0,
                          rotationSign: 1,
                          ringRadius: math.min(76, viewport.shortestSide * .22),
                          snapDegrees: 5,
                          tickCount: 24,
                          onRotationChanged: changeAngle,
                          onDismiss: () => setState(() => rotating = false),
                        ),
                      ),
                    if (keyboard == 0 && (chosenName != null || error != null))
                      Positioned(
                        key: const ValueKey('craft-header-layer'),
                        top: 8,
                        left: 56,
                        right: 56,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (chosenName != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: _panel(
                                  RoomPanelKind.status,
                                  Text(
                                    chosenName.toUpperCase(),
                                    key: const Key('selected-blueprint-name'),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontFamilyFallback: [
                                        'Menlo',
                                        'Consolas',
                                        'Roboto',
                                      ],
                                      fontSize: 11,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            if (error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: _panel(
                                  RoomPanelKind.status,
                                  Text(
                                    error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Color(0xffef9c97),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (actions &&
                        screen != null &&
                        keyboard == 0 &&
                        (node != null || placing))
                      Positioned(
                        left: math.max(144, (viewport.width - panelWidth) / 2),
                        right: (viewport.width - panelWidth) / 2,
                        top: (screen.dy + 54).clamp(
                          error == null ? 106.0 : 156.0,
                          math.max(
                            error == null ? 106 : 156,
                            viewport.height - lowerHeight - 62,
                          ),
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: math.min(
                                panelWidth,
                                selectionActions(node).length * 44 +
                                    2 *
                                        widget
                                            .world
                                            .uiTheme[RoomPanelKind.card]
                                            .padding,
                              ),
                            ),
                            child: _panel(
                              RoomPanelKind.card,
                              _centeredRow(selectionActions(node)),
                              key: const Key('craft-selection-actions'),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      key: const ValueKey('craft-controls-layer'),
                      left: 8,
                      right: 8,
                      bottom: keyboard + 8,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (savedCatalog)
                                savedBlueprintBrowser(panelWidth),
                              if (paperPalette && authoring)
                                paperBrowser(panelWidth),
                              if (selecting ||
                                  multiSelection.isNotEmpty ||
                                  economy.blueprintDrafts.containsKey(area) ||
                                  selectedInstance != null)
                                blueprintActions(),
                              if (catalog)
                                Offstage(
                                  offstage: !showCatalog,
                                  child: SizedBox(
                                    width: panelWidth,
                                    child: _panel(
                                      RoomPanelKind.work,
                                      BlueprintCatalog(
                                        unlocked: economy.unlocked,
                                        selected: blueprint,
                                        height: panelHeight,
                                        onSelected: selectBlueprint,
                                      ),
                                    ),
                                  ),
                                ),
                              if (showInventory)
                                SizedBox(
                                  width: panelWidth,
                                  child: _panel(
                                    RoomPanelKind.inventory,
                                    SizedBox(
                                      height: inventoryHeight,
                                      child: SingleChildScrollView(
                                        child: CraftInventoryGrid(
                                          world: widget.world,
                                          area: area,
                                          columns: 8,
                                          onWithdraw: withdraw,
                                          onPaperWithdraw: (color) {
                                            final n = CraftNode(
                                              '@paper',
                                              CraftNodeKind.sheet,
                                              camera.toScene(
                                                    viewport.center(
                                                      Offset.zero,
                                                    ),
                                                  ) -
                                                  const Offset(50, 50),
                                            );
                                            apply(
                                              (e, s, g) => g.addSheet(
                                                color,
                                                snapped(n, n.at),
                                              ),
                                            );
                                          },
                                          onStockDragStarted: (stock) {
                                            cameraMotion.stop();
                                            setState(() {
                                              sheetColor = stock.paper;
                                              actions = false;
                                              rotating = false;
                                            });
                                          },
                                          onStockDragEnd: () {
                                            if (!mounted) return;
                                            setState(() {
                                              sheetColor = null;
                                              sheetGhost = null;
                                            });
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (showCatalog || showInventory)
                                const SizedBox(height: 8),
                              if (showToolbar)
                                SizedBox(
                                  width: math.min(
                                    viewport.width - 16,
                                    7 * 44 +
                                        48 +
                                        2 *
                                            widget
                                                .world
                                                .uiTheme[RoomPanelKind.toolbar]
                                                .padding,
                                  ),
                                  child: _toolbar(),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: widget.areaTabInsets?.top ?? 80,
                      bottom: widget.areaTabInsets?.bottom ?? lowerHeight,
                      width: 48,
                      child: CraftAreaTabs(
                        scrollState: widget.areaTabScrollState,
                        spaces: economy.spaces.values.toList(),
                        selected: area,
                        label: (s) => s.automated
                            ? '${s.designator} · ${widget.world.entities[s.id]?.item.label ?? 'Work area'}'
                            : 'Personal crafting',
                        onSelected: selectArea,
                        onDismiss:
                            widget.onClose ?? () => Navigator.maybePop(context),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 12,
                      child: IgnorePointer(
                        child: Center(
                          child: AnimatedOpacity(
                            key: const ValueKey('craft-minimap-visibility'),
                            opacity: minimapVisible ? 1 : 0,
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : Duration(
                                    milliseconds: minimapVisible ? 50 : 150,
                                  ),
                            child: CraftMinimap(
                              camera: camera,
                              viewport: viewport,
                              extent: space.extent,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (folding != null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: Colors.black54,
                            child: Center(
                              child: SizedBox(
                                width: 240,
                                height: 240,
                                child: PatternFoldPreview(
                                  definition: folding!.craft,
                                  color: folding!.color,
                                  onDone: finishFold,
                                  progress: pinchProgress,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final paint = Paint()..color = Colors.white.withValues(alpha: .08);
    for (double x = 0; x <= s.width; x += 20) {
      for (double y = 0; y <= s.height; y += 20) {
        c.drawCircle(Offset(x, y), .7, paint);
      }
    }
    c.drawRect(
      Offset.zero & s,
      Paint()
        ..color = Colors.white12
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(
    this.node, {
    required this.selected,
    required this.valid,
    this.ghost = false,
    this.invalidAmount = 0,
  });
  final double invalidAmount;
  final CraftNode node;
  final bool selected, valid, ghost;
  @override
  void paint(Canvas c, Size s) {
    final b = node.bounds;
    Path path(List<Offset> points) =>
        Path()..addPolygon(points.map((p) => p - b.topLeft).toList(), true);
    final shape = path(node.region.outer)..fillType = PathFillType.evenOdd;
    for (final hole in node.region.holes) {
      shape.addPath(path(hole), Offset.zero);
    }
    if (node.type == CraftNodeKind.sheet) {
      shape.fillType = PathFillType.evenOdd;
      for (final cut in node.cuts) {
        for (final ring in cut.rings) {
          shape.addPath(path(ring), Offset.zero);
        }
      }
    }
    final color = Color.lerp(
      paperColors[node.color]!,
      invalidCraftColor,
      invalidAmount,
    )!;
    if (node.type == CraftNodeKind.sheet && invalidAmount > 0) {
      c.drawPath(
        shape,
        Paint()
          ..color = invalidCraftColor.withValues(alpha: .5 * invalidAmount)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    c.drawPath(
      shape,
      Paint()
        ..color = color.withValues(
          alpha: node.type == CraftNodeKind.sheet
              ? .32
              : ghost
              ? .08
              : .42,
        ),
    );
    c.save();
    c.clipPath(shape);
    paintPaperPattern(
      c,
      Offset.zero & s,
      node.color,
      opacity: ghost ? .1 : .5,
      spacing: 6,
    );
    c.restore();
    c.drawPath(
      shape,
      Paint()
        ..color = Color.lerp(
          selected
              ? Colors.white
              : paperColors[node.color]!.withValues(alpha: .8),
          invalidCraftColor,
          invalidAmount,
        )!
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 1.5 : .6,
    );
    if (node.type != CraftNodeKind.sheet) {
      for (final (a, bp) in node.craft.hinges) {
        final start = node.transform(a) - b.topLeft,
            end = node.transform(bp) - b.topLeft,
            v = end - start;
        for (double d = 0; d < v.distance; d += 4) {
          c.drawLine(
            start + v * (d / v.distance),
            start + v * (math.min(d + 2, v.distance) / v.distance),
            Paint()
              ..color = color
              ..strokeWidth = .5,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PatternPainter old) => true;
}

class _RoutesPainter extends CustomPainter {
  _RoutesPainter(this.space, this.flow, this.chevrons, this.from, this.tip)
    : super(repaint: flow);
  final CraftSpace space;
  final Animation<double> flow;
  final int chevrons;
  final String? from;
  final Offset? tip;
  @override
  void paint(Canvas c, Size size) {
    void line(Offset a, Offset b) {
      final v = b - a, length = v.distance;
      if (length < 1) return;
      final u = v / length, normal = Offset(-u.dy, u.dx);
      final paint = Paint()
        ..color = roomAccent.withValues(alpha: .6)
        ..strokeWidth = 1;
      for (double d = flow.value * 8; d < length; d += 8) {
        c.drawCircle(a + u * d, .8, paint);
      }
      for (var i = 0; i < chevrons; i++) {
        final p = a + v * (chevrons == 1 ? 1 : i / (chevrons - 1));
        c.drawLine(p - u * 3 + normal * 2, p, paint);
        c.drawLine(p - u * 3 - normal * 2, p, paint);
      }
    }

    for (final r in space.routes) {
      final a = space.node(r.from), b = space.node(r.to);
      if (a != null && b != null) line(a.bounds.center, b.bounds.center);
    }
    if (from != null && tip != null && space.node(from!) != null) {
      line(space.node(from!)!.bounds.center, tip!);
    }
  }

  @override
  bool shouldRepaint(_RoutesPainter old) => true;
}

/// The paper area is a validity boundary, not a hit-test boundary. The viewer
/// still clips to its viewport; visible sheets outside the grid remain draggable.
class _CraftSurface extends Stack {
  const _CraftSurface({required super.children})
    : super(clipBehavior: Clip.none);

  @override
  RenderStack createRenderObject(BuildContext context) =>
      _CraftSurfaceRenderStack(textDirection: Directionality.maybeOf(context));
}

class _CraftSurfaceRenderStack extends RenderStack {
  _CraftSurfaceRenderStack({super.textDirection})
    : super(clipBehavior: Clip.none);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!hitTestChildren(result, position: position)) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}
