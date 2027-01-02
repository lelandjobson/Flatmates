part of 'workspace.dart';

extension _BlueprintWorkspace on _PaperCraftWorkspaceState {
  List<Widget> blueprintTools() => [
    PopupMenuButton<_CraftTool>(
      tooltip: 'Marquee',
      icon: Icon(
        Icons.select_all,
        color: selecting ? roomAccent : Colors.white70,
      ),
      onSelected: (value) {
        setTool(value);
        refresh(() {
          multiSelection.clear();
          lasso.clear();
        });
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _CraftTool.marquee,
          child: Row(
            children: [
              Icon(Icons.crop_square),
              SizedBox(width: 8),
              Text('Rectangle'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: _CraftTool.lasso,
          child: Row(
            children: [
              Icon(Icons.polyline_outlined),
              SizedBox(width: 8),
              Text('Polygonal lasso'),
            ],
          ),
        ),
      ],
    ),
    _icon(
      'Crafting blueprints',
      Icons.grid_on,
      () => refresh(() {
        savedCatalog = !savedCatalog;
        catalog = false;
        inventory = false;
        paperPalette = false;
      }),
      active: savedCatalog,
    ),
    if (authoring)
      _icon(
        'Paper',
        Icons.note_add_outlined,
        () => refresh(() {
          paperPalette = !paperPalette;
          savedCatalog = false;
          catalog = false;
          inventory = false;
        }),
        active: paperPalette,
      ),
  ];
  Widget savedBlueprintBrowser(double width) => SizedBox(
    width: width,
    height: 100,
    child: _panel(
      RoomPanelKind.work,
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final definition in economy.blueprints.values)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: CraftingBlueprintTile(
                  blueprint: definition,
                  onTap: () => dropSavedBlueprint(
                    definition.id,
                    camera.toScene(viewport.center(Offset.zero)),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  Widget paperBrowser(double width) => SizedBox(
    width: width,
    height: 64,
    child: _panel(
      RoomPanelKind.work,
      ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final entry in paperColors.entries)
            Tooltip(
              message: entry.key,
              child: Draggable<PaperSampleDrag>(
                data: PaperSampleDrag(entry.key),
                dragAnchorStrategy: pointerDragAnchorStrategy,
                feedback: Material(
                  color: Colors.transparent,
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: PaperSwatch(paper: entry.key),
                  ),
                ),
                onDragEnd: (_) {
                  if (mounted) {
                    refresh(() {
                      sheetColor = null;
                      sheetGhost = null;
                    });
                  }
                },
                child: InkWell(
                  onTap: () => addPaper(
                    entry.key,
                    camera.toScene(viewport.center(Offset.zero)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: PaperSwatch(paper: entry.key),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
  void addPaper(String color, Offset center) {
    final n = CraftNode(
      '@paper',
      CraftNodeKind.sheet,
      center - const Offset(50, 50),
    );
    apply((e, s, g) => g.addSheet(color, snapped(n, n.at)));
  }

  void dropSavedBlueprint(String id, Offset at) {
    final issue = widget.world.editPaper(
      (e) => e.placeBlueprint(e.spaces[area]!, id, at),
    );
    refresh(() {
      error = issue;
      if (issue == null) {
        savedCatalog = false;
        multiSelection.clear();
        selected = null;
      }
    });
    if (issue == null) fit(viewport);
  }

  Widget blueprintActions() => _panel(
    RoomPanelKind.actions,
    _centeredRow([
      if (economy.blueprintDrafts.containsKey(area)) ...[
        _icon('Save', Icons.save_outlined, () => saveSelection()),
        _icon(
          'Save as',
          Icons.save_as_outlined,
          () => saveSelection(asNew: true),
        ),
        _icon('Cancel', Icons.close, () => closeBlueprintDraft()),
      ] else if (multiSelection.isNotEmpty) ...[
        _icon('Save blueprint', Icons.save_outlined, () => saveSelection()),
        _icon('Move selection', Icons.open_with, () => moveSelection()),
        _icon(
          'Clear selection',
          Icons.deselect,
          () => refresh(() => multiSelection.clear()),
        ),
      ],
      if (tool == _CraftTool.lasso && lasso.length >= 3)
        _icon('Finish lasso', Icons.check, finishSelection),
      if (selectedInstance != null) ...[
        _icon(
          'Edit blueprint',
          Icons.edit_outlined,
          () => editInstance(selectedInstance!),
        ),
        _icon('Delete placement', Icons.delete_outline, () => removeInstance()),
      ],
    ]),
  );
  void moveSelection() => refresh(() {
    tool = _CraftTool.select;
    movingSelection = true;
    selectionMoveDelta = Offset.zero;
  });

  Future<void> saveSelection({bool asNew = false}) async {
    final draft = economy.blueprintDrafts[area];
    final updating = asNew ? null : draft?.blueprintId;
    final controller = TextEditingController(
      text: updating == null
          ? ''
          : economy.blueprints[updating]?.designation ?? '',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 5,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[a-zA-Z]')),
          ],
          decoration: const InputDecoration(
            labelText: 'Designation',
            counterText: '',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          IconButton(
            tooltip: 'Cancel',
            onPressed: () => Navigator.pop(ctx),
            icon: const Icon(Icons.close),
          ),
          IconButton(
            tooltip: 'Save',
            onPressed: () => Navigator.pop(ctx, controller.text),
            icon: const Icon(Icons.check),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), controller.dispose);
    // The dialog's exit animation still owns its TextField for one frame.
    if (!mounted || name == null) return;
    final issue = widget.world.editPaper((e) {
      var source = e.blueprintDrafts[area]?.layout ?? e.spaces[area]!;
      var ids = draft == null
          ? multiSelection
          : source.nodes.map((n) => n.id).toSet();
      if (source.automated) {
        final merged = CraftSpace('personal', 3);
        for (final instance in source.blueprints.where(
          (b) => multiSelection.contains('@blueprint/${b.id}'),
        )) {
          appendBlueprintLayout(
            merged,
            e.blueprints[instance.blueprintId]!
                .revision(instance.revision)
                .layout,
            instance.at,
          );
        }
        source = merged;
        ids = merged.nodes.map((n) => n.id).toSet();
      }
      final result = e.saveBlueprint(source, ids, name, updating: updating);
      if (result == null && draft != null) e.blueprintDrafts.remove(area);
      return result;
    });
    refresh(() {
      error = issue;
      if (issue == null) {
        multiSelection.clear();
        selected = null;
        tool = _CraftTool.select;
        savedCatalog = true;
      }
    });
  }

  void closeBlueprintDraft() {
    widget.world.editPaper((e) {
      e.blueprintDrafts.remove(area);
      return null;
    });
    refresh(() {
      selected = null;
      multiSelection.clear();
    });
    fit(viewport);
  }

  void editInstance(String id) {
    final issue = widget.world.editPaper((e) {
      final instance = e.spaces[area]!.blueprints
          .where((b) => b.id == id)
          .firstOrNull;
      if (instance == null) return 'Blueprint no longer exists';
      final definition = e.blueprints[instance.blueprintId]!;
      final draftLayout = CraftSpace.fromJson({
        ...definition.latest.layout.toJson(),
        'id': 'personal',
      });
      for (final n in draftLayout.nodes) {
        n.active = false;
        n.progress = n.item != null ? 1 : 0;
      }

      e.blueprintDrafts[area] = CraftingBlueprintDraft(
        draftLayout,
        blueprintId: definition.id,
      );
      return null;
    });
    refresh(() {
      error = issue;
      selected = null;
      selectedInstance = null;
      multiSelection.clear();
    });
    fit(viewport);
  }

  void removeInstance() {
    final issue = widget.world.editPaper((e) {
      final instance = e.spaces[area]!.blueprints
          .where((b) => b.id == selectedInstance)
          .firstOrNull;
      if (instance == null) return null;
      if (instance.active) return 'Finish the current batch first';
      e.spaces[area]!.blueprints.remove(instance);
      return null;
    });
    refresh(() {
      error = issue;
      if (issue == null) selectedInstance = null;
    });
  }

  Widget savedBlueprintPreview() {
    final definition = economy.blueprints[savedGhost];
    if (definition == null) return const SizedBox();
    final revision = definition.latest;
    final bounds = revision.bounds.shift(savedGhostAt!);
    final valid =
        economy.placementIssue(workArea, revision, savedGhostAt!) == null;
    return Positioned.fromRect(
      rect: bounds,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: (valid ? roomAccent : Colors.redAccent).withValues(
              alpha: .12,
            ),
            border: Border.all(
              color: valid ? roomAccent : Colors.redAccent,
              width: 2,
            ),
          ),
          child: Stack(
            children: [
              for (final n in revision.layout.nodes.where((n) => n.visible))
                Positioned.fromRect(
                  rect: n.bounds.shift(-revision.bounds.topLeft),
                  child: n.type == CraftNodeKind.sheet
                      ? CustomPaint(
                          painter: _PatternPainter(
                            n,
                            selected: false,
                            valid: valid,
                            ghost: true,
                          ),
                        )
                      : CraftIcon(
                          kind: n.item?.kind ?? n.definition,
                          contentRevision:
                              n.item?.contentRevision ?? n.contentRevision,
                          colors: n.item?.colors ?? [n.color],
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget placedBlueprint(CraftingBlueprintInstance instance) {
    final definition = economy.blueprints[instance.blueprintId];
    if (definition == null) return const SizedBox();
    final revision = definition.revision(instance.revision),
        layout =
            instance.legacy ?? definition.revision(instance.revision).layout;
    final bounds = revision.bounds.shift(instance.at);
    return Positioned.fromRect(
      rect: bounds,
      child: GestureDetector(
        onTap: () => refresh(() => selectedInstance = instance.id),
        onDoubleTap: () => editInstance(instance.id),
        onPanCancel: () => refresh(() {
          dragAt = null;
          instanceDragOrigin = null;
        }),
        onPanStart: (d) {
          instanceDragOrigin = local(d.globalPosition);
          refresh(() => selectedInstance = instance.id);
        },
        onPanUpdate: (d) => refresh(
          () => dragAt =
              instance.at + local(d.globalPosition) - instanceDragOrigin!,
        ),
        onPanEnd: (_) {
          final next = dragAt ?? instance.at;
          final issue = widget.world.editPaper((e) {
            final s = e.spaces[area]!,
                b = e.spaces[area]!.blueprints.firstWhere(
                  (b) => b.id == instance.id,
                );
            final problem = e.placementIssue(
              s,
              e.blueprints[b.blueprintId]!.latest,
              next,
              excluding: b.id,
            );
            if (problem != null) return problem;
            b.at = next;
            return null;
          });
          refresh(() {
            error = issue;
            dragAt = null;
            instanceDragOrigin = null;
          });
        },
        child: Transform.translate(
          offset:
              movingSelection &&
                  multiSelection.contains('@blueprint/${instance.id}')
              ? selectionMoveDelta
              : selectedInstance == instance.id && dragAt != null
              ? dragAt! - instance.at
              : Offset.zero,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color:
                    selectedInstance == instance.id ||
                        multiSelection.contains('@blueprint/${instance.id}')
                    ? Colors.white
                    : Colors.white24,
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final n in layout.nodes.where((n) => n.visible))
                  Positioned.fromRect(
                    rect: n.bounds.shift(-revision.bounds.topLeft),
                    child: IgnorePointer(
                      child:
                          [
                            CraftNodeKind.sheet,
                            CraftNodeKind.pattern,
                            CraftNodeKind.cutout,
                          ].contains(n.type)
                          ? CustomPaint(
                              painter: _PatternPainter(
                                n,
                                selected: false,
                                valid: true,
                              ),
                            )
                          : n.type == CraftNodeKind.assembly
                          ? AssemblyViewport(node: n, layout: layout)
                          : CraftIcon(
                              kind: n.item?.kind ?? n.definition,
                              contentRevision:
                                  n.item?.contentRevision ?? n.contentRevision,
                              colors: n.item?.colors ?? [n.color],
                            ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  top: 0,
                  child: Text(
                    definition.designation,
                    style: const TextStyle(
                      fontSize: 10,
                      backgroundColor: Color(0xee25282c),
                    ),
                  ),
                ),
                if (instance.issue != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 4,
                    child: Text(
                      instance.issue!,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Colors.redAccent,
                        backgroundColor: Color(0xee25282c),
                      ),
                    ),
                  ),
                if (instance.active)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: productionProgress(instance, revision),
                      minHeight: 2,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  double productionProgress(
    CraftingBlueprintInstance b,
    CraftingBlueprintRevision revision,
  ) {
    final program = BlueprintProgram(revision.layout);
    program.validate();
    final total = program.operations.fold<double>(0, (n, o) => n + o.work);
    final spent =
        program.operations
            .take(b.operation)
            .fold<double>(0, (n, o) => n + o.work) +
        b.progress;
    return total == 0 ? 0 : (spent / total).clamp(0, 1);
  }

  Widget selectionOverlay() => Positioned.fill(
    child: GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      behavior: HitTestBehavior.opaque,
      onPanStart: movingSelection || tool == _CraftTool.marquee
          ? (d) => refresh(() {
              marqueeStart = d.localPosition;
              marqueeEnd = d.localPosition;
            })
          : null,
      onPanUpdate: movingSelection || tool == _CraftTool.marquee
          ? (d) => refresh(() {
              if (movingSelection) {
                selectionMoveDelta = d.localPosition - marqueeStart!;
              } else {
                marqueeEnd = d.localPosition;
              }
            })
          : null,
      onPanEnd: movingSelection || tool == _CraftTool.marquee
          ? (_) {
              if (movingSelection) {
                apply((e, s, g) {
                  if (!s.automated) {
                    return moveAuthoringNodes(
                      g,
                      multiSelection,
                      selectionMoveDelta,
                    );
                  }
                  final moved = s.blueprints
                      .where(
                        (b) => multiSelection.contains('@blueprint/${b.id}'),
                      )
                      .toList();
                  for (final b in moved) {
                    b.at += selectionMoveDelta;
                  }
                  for (final b in moved) {
                    final issue = e.placementIssue(
                      s,
                      e.blueprints[b.blueprintId]!.latest,
                      b.at,
                      excluding: b.id,
                    );
                    if (issue != null) return issue;
                  }
                  return null;
                });
                refresh(() {
                  movingSelection = false;
                  selectionMoveDelta = Offset.zero;
                  marqueeStart = null;
                  marqueeEnd = null;
                });
              } else {
                finishSelection();
              }
            }
          : null,
      onPanCancel: () => refresh(() {
        movingSelection = false;
        selectionMoveDelta = Offset.zero;
        marqueeStart = null;
        marqueeEnd = null;
      }),
      onTapUp: tool == _CraftTool.lasso
          ? (d) {
              if (lasso.length >= 3 &&
                  (d.localPosition - lasso.first).distance <
                      16 / camera.value.getMaxScaleOnAxis()) {
                finishSelection();
              } else {
                refresh(() => lasso.add(d.localPosition));
              }
            }
          : null,
      onDoubleTap: tool == _CraftTool.lasso ? finishSelection : null,
      child: CustomPaint(
        painter: _SelectionPainter(
          movingSelection ? const [] : selectionPolygon(),
          multiSelection,
          space,
          delta: selectionMoveDelta,
        ),
      ),
    ),
  );
  List<Offset> selectionPolygon() {
    if (tool == _CraftTool.lasso) return lasso;
    if (marqueeStart == null || marqueeEnd == null) return [];
    final r = Rect.fromPoints(marqueeStart!, marqueeEnd!);
    return [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
  }

  void finishSelection() {
    final polygon = selectionPolygon();
    refresh(() {
      multiSelection.clear();
      for (final n in space.nodes.where((n) => n.visible)) {
        if (selectionIntersects(
          polygon,
          n.bounds,
          outline:
              [
                CraftNodeKind.sheet,
                CraftNodeKind.pattern,
                CraftNodeKind.cutout,
              ].contains(n.type)
              ? n.region.outer
              : null,
        )) {
          multiSelection.add(n.id);
        }
      }
      // A marquee on a work area opens its selected placement for capture/edit.
      if (!authoring) {
        for (final b in space.blueprints) {
          final r = economy.blueprints[b.blueprintId]!
              .revision(b.revision)
              .bounds
              .shift(b.at);
          if (selectionIntersects(polygon, r)) {
            multiSelection.add('@blueprint/${b.id}');
            selectedInstance = b.id;
          }
        }
      }
      marqueeStart = null;
      marqueeEnd = null;
      lasso.clear();
    });
  }

  void updateAssemblyHover(CraftNode source, Offset global) {
    hoveredAssembly = null;
    hoveredSlot = null;
    if (source.item == null) return;
    for (final n in space.nodes.where(
      (n) => n.visible && n.type == CraftNodeKind.assembly && n.id != source.id,
    )) {
      final slot = assemblyKeys[n.id]?.currentState?.nearestSlot(
        global,
        source.item!.kind,
      );
      if (slot != null) {
        hoveredAssembly = n.id;
        hoveredSlot = slot;
        break;
      }
    }
  }

  void openAssembly(CraftNode node) {
    final box =
        assemblyKeys[node.id]?.currentContext?.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context);
    final center = box == null
        ? screen.center(Offset.zero)
        : box.localToGlobal(box.size.center(Offset.zero));
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close assembly',
      barrierColor: Colors.black54,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 320),
      transitionBuilder: (context, animation, secondary, child) =>
          FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              alignment: Alignment(
                2 * center.dx / screen.width - 1,
                2 * center.dy / screen.height - 1,
              ),
              scale: Tween<double>(begin: .12, end: 1).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
              child: child,
            ),
          ),
      pageBuilder: (context, _, _) => Padding(
        padding: EdgeInsets.all(screen.shortestSide * .035),
        child: AssemblyEditor(
          nodeId: node.id,
          layout: () => space,
          listenable: widget.world,
          theme: widget.world.uiTheme,
          edit: (action) => widget.world.editPaper(
            (e) => action(
              PaperCraftEngine(
                e,
                e.blueprintDrafts[area]?.layout ?? e.spaces[area]!,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void foldPointerDown(PointerDownEvent event) {
    pointerPositions[event.pointer] = event.position;
    if (pointerPositions.length != 2 || pinchFinishing || folding != null) {
      return;
    }
    final node = space.node(selected ?? '');
    if (node?.type != CraftNodeKind.cutout) return;
    final points = pointerPositions.values.toList();
    final midpoint = (points[0] + points[1]) / 2;
    if (!node!.bounds
        .inflate(20 / camera.value.getMaxScaleOnAxis())
        .contains(local(midpoint))) {
      return;
    }
    refresh(() {
      pinchDistance = (points[0] - points[1]).distance;
      pinchProgress = 0;
      folding = CraftNode.fromJson(node.toJson());
      dragAt = null;
      actions = false;
      cameraMotion.stop();
    });
  }

  void foldPointerMove(PointerMoveEvent event) {
    pointerPositions[event.pointer] = event.position;
    if (pinchDistance == null ||
        pointerPositions.length != 2 ||
        pinchFinishing) {
      return;
    }
    final points = pointerPositions.values.toList();
    refresh(
      () => pinchProgress = FoldGraph.pinchProgress(
        pinchDistance!,
        (points[0] - points[1]).distance,
      ),
    );
  }

  void foldPointerUp(PointerUpEvent event) {
    pointerPositions.remove(event.pointer);
    if (pinchDistance != null && !pinchFinishing) {
      settlePinch((pinchProgress ?? 0) > .5 + 1e-9);
    }
  }

  void foldPointerCancel(PointerCancelEvent event) {
    pointerPositions.remove(event.pointer);
    if (pinchDistance != null && !pinchFinishing) settlePinch(false);
  }

  Future<void> settlePinch(bool commit) async {
    final from = pinchProgress ?? 0;
    refresh(() {
      pinchFinishing = true;
      pinchDistance = null;
    });
    final motion = AnimationController(
      vsync: this,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
    );
    motion.addListener(() {
      if (mounted) {
        refresh(
          () => pinchProgress =
              from +
              ((commit ? 1 : 0) - from) *
                  Curves.easeOutCubic.transform(motion.value),
        );
      }
    });
    await motion.forward();
    motion.dispose();
    if (!mounted) return;
    if (commit) finishFold();
    refresh(() {
      pinchProgress = null;
      pinchFinishing = false;
      folding = null;
    });
  }
}

class _SelectionPainter extends CustomPainter {
  const _SelectionPainter(
    this.polygon,
    this.selected,
    this.space, {
    this.contacts = const [],
    this.delta = Offset.zero,
  });
  final List<Offset> polygon;
  final Set<String> selected;
  final CraftSpace space;
  final List<(Offset, Offset)> contacts;
  final Offset delta;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (polygon.length > 1) {
      final path = Path()..addPolygon(polygon, polygon.length > 2);
      canvas.drawPath(path, Paint()..color = Colors.white10);
      canvas.drawPath(path, ink);
    }
    for (final n in space.nodes.where((n) => selected.contains(n.id))) {
      canvas.drawRect(n.bounds.shift(delta).inflate(2), ink);
    }
    for (final (a, b) in contacts) {
      canvas.drawLine(a, b, ink..color = roomAccent);
      canvas.drawCircle(b, 2, Paint()..color = roomAccent);
    }
  }

  @override
  bool shouldRepaint(_SelectionPainter oldDelegate) => true;
}
