import 'paper_swatch.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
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
import 'settings.dart';
import 'area_tabs.dart';
import 'paper_drag_preview.dart';
import 'validity_transition.dart';
import 'craft_icon.dart';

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

enum _CraftTool { select, route }

class _PaperCraftWorkspaceState extends State<PaperCraftWorkspace>
    with TickerProviderStateMixin {
  late String area = widget.initialArea;
  CraftSpace get space =>
      widget.world.paper!.spaces[area] ?? widget.world.paper!.personal;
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
  Offset? dragAt, routeTip, dragOrigin;
  String? lastTap;
  Timer? tapWindow;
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
    widget.world.removeListener(changed);
    widget.world.uiTheme.removeListener(changed);
    camera.removeListener(cameraChanged);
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
      final s = e.spaces[area]!;
      return action(e, s, PaperCraftEngine(e, s));
    });
    setState(() => error = issue);
    if (issue == null) HapticFeedback.selectionClick();
  }

  void fit(Size size) {
    final bounds = space.nodes.isEmpty
        ? const Rect.fromLTWH(0, 0, 200, 200)
        : space.nodes
              .map((n) => n.bounds)
              .reduce((a, b) => a.expandToInclude(b));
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
        .clamp(.2, 2.5);
    final target = Matrix4.identity()
      ..translateByDouble(
        available.center.dx - bounds.center.dx * scale,
        available.center.dy - bounds.center.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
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
    if (n.id != selected || dragAt == null) return n;
    return CraftNode.fromJson(n.toJson())..at = snapped(n, dragAt!);
  }

  bool validNode(CraftNode n) {
    final engine = PaperCraftEngine(economy, space);
    final displayed = displayNode(n);
    if (n.type == CraftNodeKind.sheet) {
      return engine.sheetPlacementIssue(displayed.bounds, excluding: n.id) ==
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
    cameraMotion.stop();
    resetTapWindow();
    poses[area] = camera.value.clone();
    setState(() {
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
      camera.value =
          poses[id] ??
          (Matrix4.identity()
            ..translateByDouble(65, 35, 0, 1)
            ..scaleByDouble(.8, .8, 1, 1));
    });
    syncFlow();
    if (!poses.containsKey(id)) fit(viewport);
    widget.world.rememberCraftArea(id);
  }

  void cycleArea(int direction) {
    final ids = economy.spaces.keys.toList();
    if (ids.length < 2) return;
    selectArea(ids[(ids.indexOf(area) + direction) % ids.length]);
    HapticFeedback.selectionClick();
  }

  Offset snapped(CraftNode node, Offset at) {
    final radius = 16 / camera.value.getMaxScaleOnAxis();
    final vertices = <Offset>[], alignments = <Offset>[];
    if (vertexSnap &&
        [
          CraftNodeKind.pattern,
          CraftNodeKind.cutout,
          CraftNodeKind.sheet,
        ].contains(node.type)) {
      final candidate = CraftNode(
        node.id,
        node.type,
        at,
        definition: node.definition,
        angle: node.angle,
        mirrored: node.mirrored,
      );
      for (final other in space.nodes.where(
        (o) =>
            o.id != node.id &&
            [
              CraftNodeKind.sheet,
              CraftNodeKind.pattern,
              CraftNodeKind.cutout,
            ].contains(o.type),
      )) {
        if (!other.bounds.inflate(radius).overlaps(candidate.bounds)) continue;
        final points = [
          ...other.region.outer,
          for (final cut in other.cuts) ...cut.outer,
        ];
        for (final a in candidate.region.outer) {
          for (final b in points) {
            vertices.add(b - a);
            if ((b.dx - a.dx).abs() > .00001) {
              alignments.add(Offset(b.dx - a.dx, 0));
            }
            if ((b.dy - a.dy).abs() > .00001) {
              alignments.add(Offset(0, b.dy - a.dy));
            }
          }
        }
      }
    }
    Offset? nearest(List<Offset> candidates) {
      var distance = radius;
      Offset? best;
      for (final delta in candidates) {
        if (delta.distance < distance) {
          best = delta;
          distance = delta.distance;
        }
      }
      return best;
    }

    // A complete corner match wins before one-axis alignment, even when its
    // diagonal travel is slightly longer. Grid snapping is the final fallback.
    final delta = nearest(vertices) ?? nearest(alignments);
    if (delta != null) return at + delta;
    return gridSnap
        ? Offset((at.dx / 5).round() * 5, (at.dy / 5).round() * 5)
        : at;
  }

  void resetTapWindow() {
    tapWindow?.cancel();
    tapWindow = null;
    lastTap = null;
  }

  void tap(CraftNode n) {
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
    if (rapid && n.type == CraftNodeKind.cutout) {
      fold(n);
      return;
    }
    final wasRotating = selected == n.id && rotating;
    setState(() {
      selected = n.id;
      selectedRoute = null;
      actions = true;
      rotating =
          n.type == CraftNodeKind.pattern &&
          (rapid ? !wasRotating : wasRotating);
      error = null;
    });
  }

  void fold(CraftNode n) {
    if (MediaQuery.disableAnimationsOf(context) ||
        craftDefinitions[n.definition]!.flat) {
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
    final at = dragAt;
    if (routeTool) {
      final target = space.nodes
          .where(
            (x) =>
                x.id != n.id &&
                x.type == CraftNodeKind.assembly &&
                x.bounds.contains(routeTip ?? Offset.zero),
          )
          .firstOrNull;
      if (target != null) {
        apply((e, s, engine) => engine.connect(n.id, target.id));
      }
    } else if (at != null && n.type == CraftNodeKind.item && overToolbar) {
      storeItem(n);
    } else if (at != null) {
      final target = space.nodes
          .where(
            (x) =>
                x.id != n.id &&
                x.type == CraftNodeKind.assembly &&
                x.bounds.contains(at + const Offset(13, 13)),
          )
          .firstOrNull;
      if (target != null && n.item != null && n.type == CraftNodeKind.item) {
        apply((e, s, engine) {
          final issue = engine.supply(s.node(target.id)!, s.node(n.id)!.item!);
          if (issue == null) s.nodes.removeWhere((x) => x.id == n.id);
          return issue;
        });
      } else {
        final next = snapped(n, at);
        apply((e, s, engine) {
          final node = s.node(n.id)!;
          if (engine.locked(node)) return 'Finish the current batch first';
          final delta = next - node.at;
          if (node.type == CraftNodeKind.sheet) {
            final issue = engine.sheetPlacementIssue(
              node.bounds.shift(delta),
              excluding: node.id,
            );
            if (issue != null) return issue;
            for (var i = 0; i < node.cuts.length; i++) {
              final cut = node.cuts[i];
              node.cuts[i] = Region(
                cut.outer.map((p) => p + delta).toList(),
                cut.holes.map((h) => h.map((p) => p + delta).toList()).toList(),
              );
            }
          }
          node.at = next;
          return engine.within(node.bounds)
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
    selected == n.id && dragAt != null
        ? snapped(n, dragAt!) - n.at
        : Offset.zero,
  );

  Widget nodeName(CraftNode n) {
    final bounds = nodeBounds(n);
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
    final chosen = selected == n.id;
    final bounds = nodeBounds(n);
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
                  child: CraftPreview(
                    key: ValueKey('preview-${n.id}'),
                    kind: n.definition,
                    colors:
                        n.ingredients.expand((i) => i.colors).toList().isEmpty
                        ? const ['white']
                        : n.ingredients.expand((i) => i.colors).toList(),
                    orbit: orbit == n.id,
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
                    value:
                        n.progress /
                        craftDefinitions[n.definition]!.assemblyWork,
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
              child: CraftIcon(kind: n.item!.kind, colors: n.item!.colors),
            ),
          )
        : patternPaint(n, chosen: chosen);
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
                  dragGlobal = d.globalPosition;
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
              : () => setState(() {
                  dragAt = null;
                  dragGlobal = null;
                  routeTip = null;
                  routeFrom = null;
                }),
          child: MouseRegion(
            cursor: canMove
                ? SystemMouseCursors.move
                : SystemMouseCursors.click,
            child: child,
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
          () => setState(() => orbit = orbit == n.id ? null : n.id),
          active: orbit == n.id,
        ),
      if (n.type == CraftNodeKind.item)
        _icon('Store item', Icons.move_to_inbox, () => storeItem(n)),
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

  Widget _settings() => _icon(
    'Craft settings',
    Icons.tune,
    () => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Crafting'),
        content: SizedBox(
          width: 320,
          child: PaperCraftSettings(world: widget.world),
        ),
        actions: [_icon('Close', Icons.close, () => Navigator.pop(ctx))],
      ),
    ),
  );

  Widget _toolbar() => _panel(
    key: toolbarKey,
    RoomPanelKind.toolbar,
    _centeredRow([
      _icon(
        'Select',
        Icons.near_me_outlined,
        () => setTool(_CraftTool.select),
        active: tool == _CraftTool.select && !catalog,
      ),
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
            value: 'routes',
            checked: routeTool,
            child: const Text('Routes'),
          ),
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
    ]),
  );

  @override
  Widget build(BuildContext context) {
    final node = selected == null ? null : space.node(selected!);
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ColoredBox(
        color: canvasColor,
        child: LayoutBuilder(
          builder: (context, size) {
            viewport = size.biggest;
            if (!fitted) {
              fitted = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) fit(viewport);
              });
            }
            final showCatalog = catalog && browserOpen && !actions && !rotating;
            final keyboard = MediaQuery.viewInsetsOf(context).bottom;
            final usableHeight = math.max(100.0, viewport.height - keyboard);
            final showToolbar = keyboard == 0 || usableHeight > 280;
            final toolbarHeight = showToolbar
                ? 44 + widget.world.uiTheme[RoomPanelKind.toolbar].padding * 2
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
                ((showCatalog || inventory)
                    ? (inventory ? inventoryHeight : panelHeight) +
                          8 +
                          2 * widget.world.uiTheme[RoomPanelKind.work].padding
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
                  child: DragTarget<BlueprintDrag>(
                    onWillAcceptWithDetails: (d) =>
                        economy.unlocked.contains(d.data.definition),
                    onMove: (d) => setState(() {
                      cameraMotion.stop();
                      blueprintGhost = blueprintAt(d.data.definition, d.offset);
                    }),
                    onLeave: (_) => setState(() => blueprintGhost = null),
                    onAcceptWithDetails: (d) {
                      placeBlueprint(blueprintAt(d.data.definition, d.offset));
                      setState(() => blueprintGhost = null);
                    },
                    builder: (context, _, _) => DragTarget<StockDrag>(
                      onWillAcceptWithDetails: (d) => d.data.source == area,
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
                          withdraw(d.data.item!, position: local(d.offset));
                          return;
                        }
                        final n = CraftNode(
                          '@paper',
                          CraftNodeKind.sheet,
                          local(d.offset) - const Offset(50, 50),
                        );
                        final at = snapped(n, n.at);
                        apply((e, s, g) => g.addSheet(d.data.paper!, at));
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
                            minScale: .2,
                            maxScale: 5,
                            boundaryMargin: const EdgeInsets.all(180),
                            onInteractionStart: (_) {
                              resetTapWindow();
                              cameraMotion.stop();
                            },
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              child: SizedBox(
                                width: space.extent,
                                height: space.extent,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned.fill(
                                      child: CustomPaint(
                                        painter: _GridPainter(),
                                      ),
                                    ),
                                    for (final n in space.nodes.where(
                                      (n) =>
                                          n.type == CraftNodeKind.sheet &&
                                          !(n.id == selected && dragAt != null),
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
                                      (n) => n.type != CraftNodeKind.sheet,
                                    ))
                                      nodeWidget(n),
                                    if (widget.world.uiTheme.showCraftNames)
                                      for (final n in space.nodes.where(
                                        (n) => n.type != CraftNodeKind.sheet,
                                      ))
                                        nodeName(n),
                                    if (!placing) ...routeHandles(),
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
                                                    kind: preview.definition,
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
                                          key: const Key('paper-drag-preview'),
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
                          (placing ? draftAngle : node!.angle) * 180 / math.pi,
                      objectName: '',
                      screenRefAngle: 0,
                      rotationSign: 1,
                      ringRadius: math.min(76, viewport.shortestSide * .22),
                      snapDegrees: 15,
                      tickCount: 24,
                      onRotationChanged: changeAngle,
                      onDismiss: () => setState(() => rotating = false),
                    ),
                  ),
                if (keyboard == 0)
                  Positioned(
                    key: const ValueKey('craft-header-layer'),
                    top: 8,
                    left: 56,
                    right: 56,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _panel(
                          RoomPanelKind.status,
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (economy.spaces.length > 1)
                                SizedBox(
                                  width: 32,
                                  child: _icon(
                                    'Previous work area',
                                    Icons.chevron_left,
                                    folding == null
                                        ? () => cycleArea(-1)
                                        : null,
                                  ),
                                ),
                              Flexible(
                                child: Text(
                                  space.automated
                                      ? '${space.designator} · ${widget.world.entities[area]?.item.label ?? 'Work area'}'
                                      : 'P',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (economy.spaces.length > 1)
                                SizedBox(
                                  width: 32,
                                  child: _icon(
                                    'Next work area',
                                    Icons.chevron_right,
                                    folding == null ? () => cycleArea(1) : null,
                                  ),
                                ),
                              _settings(),
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Text(
                                  space.automated
                                      ? '${space.inventory.stacks.length}/${space.inventory.capacity}'
                                      : '${economy.work.floor()}',
                                ),
                              ),
                            ],
                          ),
                        ),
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
                    left: (viewport.width - panelWidth) / 2,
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
                          if (inventory)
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
                                                viewport.center(Offset.zero),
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
                          if (showCatalog || inventory)
                            const SizedBox(height: 8),
                          if (showToolbar)
                            SizedBox(
                              width: math.min(
                                viewport.width - 16,
                                3 * 44 +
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
                  ),
                ),
                if (folding != null)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black54,
                      child: Center(
                        child: SizedBox(
                          width: 240,
                          height: 240,
                          child: PatternFoldPreview(
                            definition: craftDefinitions[folding!.definition]!,
                            color: folding!.color,
                            onDone: finishFold,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: _icon(
                    'Close crafting',
                    Icons.close,
                    widget.onClose ?? () => Navigator.maybePop(context),
                  ),
                ),
              ],
            );
          },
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
    final shape = path(node.region.outer);
    if (node.type == CraftNodeKind.sheet) {
      shape.fillType = PathFillType.evenOdd;
      for (final cut in node.cuts) {
        shape.addPath(path(cut.outer), Offset.zero);
      }
    }
    final color = Color.lerp(
      paperColors[node.color]!,
      invalidCraftColor,
      invalidAmount,
    )!;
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
      for (final (a, bp) in craftDefinitions[node.definition]!.hinges) {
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
