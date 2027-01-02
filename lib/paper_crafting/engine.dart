import 'dart:math' as math;
import 'dart:ui';
import '../protoplane/geometry.dart';
import 'catalog.dart';
import 'model.dart';
import 'assembly_slots.dart';
import 'blueprint_engine.dart';

/// Invalid sheets remain editable; only crafting and publishing require a
/// valid layout. Passing displayed sheets also supports live drag feedback.
extension PaperSheetLayout on CraftSpace {
  String? sheetPlacementIssue(
    Rect bounds, {
    String? excluding,
    Iterable<CraftNode>? sheets,
  }) {
    if (bounds.left < 0 ||
        bounds.top < 0 ||
        bounds.right > extent ||
        bounds.bottom > extent) {
      return 'Move inside the crafting area';
    }
    if ((sheets ?? nodes).any(
      (n) =>
          n.id != excluding &&
          n.type == CraftNodeKind.sheet &&
          n.bounds.overlaps(bounds),
    )) {
      return 'Separate overlapping sheets';
    }
    return null;
  }
}

/// Shared deterministic engine: gestures never own material or reward state.
class PaperCraftEngine {
  PaperCraftEngine(
    this.economy,
    this.space, {
    this.day = 1,
    this.finishBatchesOnly = false,
  });
  final bool finishBatchesOnly;
  final int day;
  final PaperEconomy economy;
  final CraftSpace space;
  bool within(Rect r) =>
      r.left >= 0 &&
      r.top >= 0 &&
      r.right <= space.extent &&
      r.bottom <= space.extent;
  CraftNode? sheetFor(CraftNode pattern) => space.nodes
      .where(
        (s) =>
            s.type == CraftNodeKind.sheet &&
            s.region.containsRegion(pattern.region),
      )
      .firstOrNull;
  String? placementIssue(
    CraftNode pattern, {
    List<Region>? cuts,
    Iterable<CraftNode>? patterns,
  }) {
    final sheet = sheetFor(pattern);
    if (sheet == null) return 'Place the pattern on one sheet';
    final sheetIssue = sheetPlacementIssue(sheet.bounds, excluding: sheet.id);
    if (sheetIssue != null) return sheetIssue;
    if ((patterns ?? space.nodes).any(
      (other) =>
          other.id != pattern.id &&
          other.type == CraftNodeKind.pattern &&
          other.region.overlaps(pattern.region),
    )) {
      return 'Patterns cannot overlap';
    }
    final previous = cuts ?? sheet.cuts;
    if (previous.any((r) => r.overlaps(pattern.region))) {
      return 'The pattern overlaps cut paper';
    }
    return null;
  }

  double cutCost(CraftNode pattern, [List<Region>? cuts]) {
    final sheet = sheetFor(pattern);
    if (sheet == null) return double.infinity;
    final existing = [sheet.region, ...cuts ?? sheet.cuts];
    var length = 0.0;
    for (final (a, b) in pattern.region.rings.expand(edges)) {
      final v = b - a, vv = v.distanceSquared;
      final covered = <(double, double)>[];
      for (final r in existing) {
        for (final ring in r.rings) {
          for (final (p, q) in edges(ring)) {
            if (cross(v, p - a).abs() > geometryEpsilon * v.distance ||
                cross(v, q - a).abs() > geometryEpsilon * v.distance) {
              continue;
            }
            double t(Offset p) => ((p - a).dx * v.dx + (p - a).dy * v.dy) / vv;
            final start = math.max(0.0, math.min(t(p), t(q)));
            final end = math.min(1.0, math.max(t(p), t(q)));
            if (end > start) covered.add((start, end));
          }
        }
      }
      covered.sort((a, b) => a.$1.compareTo(b.$1));
      var cursor = 0.0, free = 0.0;
      for (final (start, end) in covered) {
        free += math.max(0, end - math.max(cursor, start));
        cursor = math.max(cursor, end);
      }
      length += v.distance * (1 - free).clamp(0, 1);
    }
    return length;
  }

  String? sheetPlacementIssue(
    Rect bounds, {
    String? excluding,
    Iterable<CraftNode>? sheets,
  }) => space.sheetPlacementIssue(bounds, excluding: excluding, sheets: sheets);

  String? addSheet(String color, Offset at) {
    if (!paperColors.containsKey(color)) return 'Choose paper';
    final node = CraftNode(
      space.nextId(),
      CraftNodeKind.sheet,
      at,
      color: color,
    );
    space.nodes.add(node);
    return null;
  }

  String? addPattern(String id, Offset at) {
    if (!economy.unlocked.contains(id) ||
        craftDefinitions[id]?.pattern != true) {
      return 'Unlock this pattern';
    }
    final node = CraftNode(
      space.nextId(),
      CraftNodeKind.pattern,
      at,
      definition: id,
    );
    if (!within(node.bounds)) return 'Move inside the crafting area';
    space.nodes.add(node);
    return null;
  }

  String? addAssembly(String id, Offset at) {
    if (!economy.unlocked.contains(id) ||
        craftDefinitions[id]?.inputs.isEmpty != false) {
      return 'Unlock this blueprint';
    }
    final node = CraftNode(
      space.nextId(),
      CraftNodeKind.assembly,
      at,
      definition: id,
    );
    if (!within(node.bounds)) return 'Move inside the crafting area';
    space.nodes.add(node);
    return null;
  }

  /// Copy a blueprint without cloning spent work, ingredients, or paper cuts.
  /// Loose finished items require another matching item from inventory.
  String? duplicate(CraftNode source, Offset at) {
    if (locked(source)) return 'Finish the current batch first';
    if (source.type == CraftNodeKind.sheet) return addSheet(source.color, at);
    final kind = source.type == CraftNodeKind.cutout
        ? CraftNodeKind.pattern
        : source.type;
    final copy = CraftNode(
      space.nextId(),
      kind,
      at,
      definition: source.definition,
      color: source.color,
      angle: source.angle,
      mirrored: source.mirrored,
      item: source.item,
    );
    if (!within(copy.bounds)) return 'Move inside the crafting area';
    if (!space.automated && source.item != null) {
      return 'Duplicate the source pattern';
    }
    space.nodes.add(copy);
    return null;
  }

  String? transform(CraftNode node, {double? angle, bool? mirrored}) {
    if (locked(node)) return 'Finish the current batch first';
    if (node.type != CraftNodeKind.pattern &&
        node.type != CraftNodeKind.cutout) {
      return 'Choose a pattern or cutout';
    }
    // Keep rotation and reflection centered, including asymmetric nets.
    final center = node.bounds.center;
    final before = (node.at, node.angle, node.mirrored);
    node.angle = angle ?? node.angle;
    node.mirrored = mirrored ?? node.mirrored;
    node.at += center - node.bounds.center;
    if (!within(node.bounds)) {
      node.at = before.$1;
      node.angle = before.$2;
      node.mirrored = before.$3;
      return 'Move inside the crafting area';
    }
    return null;
  }

  String? punch(CraftNode pattern) {
    if (space.automated || pattern.type != CraftNodeKind.pattern) {
      return 'Choose a personal pattern';
    }
    final issue = placementIssue(pattern);
    if (issue != null) return issue;

    final sheet = sheetFor(pattern)!;
    pattern.sheet = sheet.id;
    pattern.cutShape = pattern.region;
    sheet.cuts.add(pattern.region);
    pattern.color = sheet.color;
    pattern.type = CraftNodeKind.cutout;
    pattern.progress = 1;
    return null;
  }

  String? fold(CraftNode node) {
    if (node.type != CraftNodeKind.cutout) return 'Choose a punched piece';
    node.item = CraftItem(
      node.definition,
      [node.color],
      '',
      node.contentRevision,
    );
    node.type = CraftNodeKind.item;
    node.progress = 1;
    completePersonalAssemblies();
    return null;
  }

  String? supply(CraftNode target, CraftItem item) {
    if (target.type != CraftNodeKind.assembly ||
        (target.remaining[item.kind] ?? 0) <= 0 ||
        target.item != null) {
      return 'This ingredient is not needed';
    }
    final slots = assemblySlots(target.definition, target.contentRevision)
        .where((s) => s.kind == item.kind && s.revision == item.contentRevision)
        .length;
    if (target.ingredients
            .where(
              (i) =>
                  i.kind == item.kind &&
                  i.contentRevision == item.contentRevision,
            )
            .length >=
        slots) {
      return 'Choose the matching content revision';
    }
    target.ingredients.add(item);
    completePersonalAssemblies();
    return null;
  }

  void completePersonalAssemblies() {
    if (space.automated) return;
    // Repeated passes propagate nested completion, while preserving every node.
    for (var pass = 0; pass <= space.nodes.length; pass++) {
      var changed = false;
      for (final n in space.nodes.where(
        (n) => n.type == CraftNodeKind.assembly,
      )) {
        if (n.attachments.isNotEmpty) {
          n.ingredients.clear();
          for (final slot in assemblySlots(n.definition, n.contentRevision)) {
            final child = space.node(n.attachments[slot.id] ?? '');
            if (child?.item != null) n.ingredients.add(child!.item!);
          }
        }
        final ready = n.remaining.values.every((c) => c == 0);
        final next = ready ? _assembled(n) : null;
        if (next?.key != n.item?.key) changed = true;
        n.item = next;
        n.progress = ready ? 1 : 0;
      }
      if (!changed) break;
    }
  }

  String? attach(CraftNode target, CraftNode source, String slotId) {
    final slot = assemblySlots(
      target.definition,
      target.contentRevision,
    ).where((s) => s.id == slotId).firstOrNull;
    if (source.item == null ||
        slot == null ||
        source.item!.kind != slot.kind ||
        source.item!.contentRevision != slot.revision ||
        target.attachments.containsKey(slotId) ||
        source.parentAssembly != null) {
      return 'Choose an empty matching slot';
    }
    for (
      CraftNode? parent = target;
      parent != null;
      parent = space.node(parent.parentAssembly ?? '')
    ) {
      if (parent.id == source.id) return 'Assemblies cannot contain themselves';
    }
    target.attachments[slotId] = source.id;
    source.parentAssembly = target.id;
    completePersonalAssemblies();
    return null;
  }

  String? detach(CraftNode target, String slotId) {
    final source = space.node(target.attachments[slotId] ?? '');
    if (source == null) return 'Choose an attached component';
    Offset? spot;
    for (var radius = 1; radius < space.extent / 30 && spot == null; radius++) {
      for (var y = -radius; y <= radius && spot == null; y++) {
        for (var x = -radius; x <= radius; x++) {
          if (math.max(x.abs(), y.abs()) != radius) continue;
          final at = target.at + Offset(x * 30, y * 30);
          final bounds = source.bounds.shift(at - source.at);
          if (within(bounds) &&
              !space.nodes.any(
                (n) =>
                    n.visible &&
                    n.id != source.id &&
                    n.type != CraftNodeKind.sheet &&
                    n.bounds.overlaps(bounds),
              )) {
            spot = at;
            break;
          }
        }
      }
    }
    if (spot == null) return 'Make space beside the assembly';
    source.at = spot;
    source.parentAssembly = null;
    target.attachments.remove(slotId);
    target.ingredients.clear();
    target.item = null;
    completePersonalAssemblies();
    return null;
  }

  String? moveAttachment(CraftNode target, String from, String to) {
    final source = space.node(target.attachments[from] ?? '');
    final slot = assemblySlots(
      target.definition,
      target.contentRevision,
    ).where((s) => s.id == to).firstOrNull;
    if (source == null ||
        slot?.kind != source.item?.kind ||
        slot?.revision != source.item?.contentRevision ||
        target.attachments.containsKey(to)) {
      return 'Choose an empty matching slot';
    }
    target.attachments.remove(from);
    target.attachments[to] = source.id;
    completePersonalAssemblies();
    return null;
  }

  CraftItem _assembled(CraftNode n) {
    final colors = <String>[];
    final remaining = [...n.ingredients];
    for (final slot in assemblySlots(n.definition, n.contentRevision)) {
      final i = remaining.indexWhere(
        (i) => i.kind == slot.kind && i.contentRevision == slot.revision,
      );
      if (i >= 0) colors.addAll(remaining.removeAt(i).colors);
    }
    return CraftItem(n.definition, colors, '', n.contentRevision);
  }

  String? connect(String from, String to) {
    if (from == to ||
        space.node(from) == null ||
        space.node(to)?.type != CraftNodeKind.assembly) {
      return 'Connect to an assembly';
    }
    final source = space.node(from)!;
    final output = source.item?.kind ?? source.definition;
    if (!(craftDefinitions[space.node(to)!.definition]?.inputs.containsKey(
          output,
        ) ??
        false)) {
      return 'Incompatible ingredient';
    }
    final seen = <String>{}, pending = [to];
    while (pending.isNotEmpty) {
      final next = pending.removeLast();
      if (next == from) return 'Routes cannot form a cycle';
      if (seen.add(next)) {
        pending.addAll(
          space.routes.where((r) => r.from == next).map((r) => r.to),
        );
      }
    }
    if (!space.routes.any((r) => r.from == from && r.to == to)) {
      space.routes.add(CraftRoute(from, to));
    }
    return null;
  }

  bool _route(CraftNode source, CraftItem item) {
    final routes = space.routes.where((r) => r.from == source.id).toList();
    if (routes.isEmpty) return false;
    final cursor = space.cursors[source.id] ?? 0;
    for (var i = 0; i < routes.length; i++) {
      final index = (cursor + i) % routes.length;
      final target = space.node(routes[index].to);
      if (target != null &&
          target.item == null &&
          (target.remaining[item.kind] ?? 0) > 0) {
        final slots = assemblySlots(target.definition, target.contentRevision)
            .where(
              (s) => s.kind == item.kind && s.revision == item.contentRevision,
            )
            .length;
        if (target.ingredients
                .where(
                  (i) =>
                      i.kind == item.kind &&
                      i.contentRevision == item.contentRevision,
                )
                .length >=
            slots) {
          continue;
        }
        target.ingredients.add(item);
        space.cursors[source.id] = index + 1;
        return true;
      }
    }
    return false;
  }

  bool _deliver(CraftNode node) {
    final item = node.item!;
    if (_route(node, item) ||
        (!space.routes.any((r) => r.from == node.id) &&
            space.inventory.add(item))) {
      node.item = null;
      return true;
    }
    space.issue = 'Output blocked';
    return false;
  }

  /// Returns actual work consumed; no frame time or animation affects production.
  double produce(double budget) {
    if (!space.automated || budget <= 0) return 0;
    if (space.blueprints.isNotEmpty) return produceBlueprints(budget);
    final original = budget;
    space.issue = null;
    for (var turn = 0; turn < 10000; turn++) {
      var changed = false;
      for (final node in space.nodes.where((n) => n.item != null).toList()) {
        if (node.type == CraftNodeKind.item) {
          // Loose icons belong to the player's arrangement; only consume one
          // when its explicit route can accept it.
          if (_route(node, node.item!)) {
            _forget(node);
            changed = true;
          }
          continue;
        }
        if (_deliver(node)) changed = true;
      }
      for (final assembly in space.nodes.where(
        (n) => n.type == CraftNodeKind.assembly,
      )) {
        if (assembly.item != null ||
            assembly.remaining.values.any((n) => n > 0)) {
          continue;
        }
        final cost = assembly.craft.assemblyWork;
        final spend = math.min(budget, math.max(0, cost - assembly.progress));
        assembly.progress += spend;
        budget -= spend;
        if (spend > 0) changed = true;
        if (assembly.progress + 1e-6 >= cost) {
          assembly.item = _assembled(assembly);
          assembly.ingredients.clear();
          assembly.progress = 0;
          _deliver(assembly);
          changed = true;
        }
      }
      for (final sheet in space.nodes.where(
        (n) => n.type == CraftNodeKind.sheet,
      )) {
        final patterns = space.nodes
            .where(
              (n) =>
                  n.type == CraftNodeKind.pattern &&
                  sheet.region.containsRegion(n.region),
            )
            .toList();
        if (patterns.isEmpty) continue;
        if (!sheet.active) {
          if (finishBatchesOnly) continue;
          final cuts = <Region>[];
          var valid = true;
          for (final p in patterns) {
            if (placementIssue(p, cuts: cuts) != null) {
              valid = false;
              break;
            }
            cuts.add(p.region);
          }
          if (!valid) {
            space.issue = 'Patterns overlap';
            continue;
          }
          if (budget <= 0) continue;
          if ((space.paper[sheet.color] ?? 0) <= 0) {
            space.issue = 'Paper needed';
            continue;
          }
          // Do not buy another batch while its previous products are blocked.
          if (patterns.any((p) => p.item != null)) continue;
          space.paper[sheet.color] = space.paper[sheet.color]! - 1;
          economy.materialCosts.update(
            '$day/${space.id}',
            (n) => n + (sheet.color == 'white' ? 1 : 2),
            ifAbsent: () => sheet.color == 'white' ? 1 : 2,
          );
          sheet.active = true;
          sheet.cuts.clear();
          sheet.completed.clear();
          changed = true;
        }
        for (final p in patterns) {
          if (sheet.completed.contains(p.id) || p.item != null) continue;
          final cost = cutCost(p);
          final spend = math.min(budget, math.max(0, cost - p.progress));
          p.progress += spend;
          budget -= spend;
          if (spend > 0) changed = true;
          if (p.progress + 1e-6 >= cost) {
            p.item = CraftItem(
              p.definition,
              [sheet.color],
              '',
              p.contentRevision,
            );
            p.progress = 0;
            sheet.cuts.add(p.region);
            sheet.completed.add(p.id);
            _deliver(p);
            changed = true;
          }
        }
        if (patterns.every(
          (p) => sheet.completed.contains(p.id) && p.item == null,
        )) {
          sheet.active = false;
          sheet.cuts.clear();
          sheet.completed.clear();
          changed = true;
        }
      }
      if (!changed || budget <= 1e-6) break;
    }
    return original - budget;
  }

  bool locked(CraftNode n) =>
      space.automated &&
      (n.active ||
          n.progress > 0 ||
          n.item != null && n.type != CraftNodeKind.item ||
          n.type == CraftNodeKind.pattern &&
              space.nodes.any(
                (s) =>
                    s.type == CraftNodeKind.sheet &&
                    s.active &&
                    s.region.containsRegion(n.region),
              ));
  String? remove(CraftNode n) {
    if (locked(n)) return 'Finish the current batch first';
    if (n.parentAssembly != null) {
      return detach(
        space.node(n.parentAssembly!)!,
        space
            .node(n.parentAssembly!)!
            .attachments
            .entries
            .firstWhere((e) => e.value == n.id)
            .key,
      );
    }
    if (n.type == CraftNodeKind.sheet &&
        space.nodes.any((p) => p.sheet == n.id)) {
      return 'Remove the sheet’s parts first';
    }
    if (n.attachments.isNotEmpty) {
      for (final slot in n.attachments.keys.toList()) {
        final issue = detach(n, slot);
        if (issue != null) return issue;
      }
      n.ingredients.clear();
    }
    if (n.sheet != null && n.cutShape != null) {
      space
          .node(n.sheet!)
          ?.cuts
          .removeWhere(
            (r) => r.toJson().toString() == n.cutShape!.toJson().toString(),
          );
    }
    final items = n.ingredients;
    final spots = <Offset>[];
    for (
      var radius = 0;
      spots.length < items.length && radius < space.extent / 30 + 1;
      radius++
    ) {
      for (var y = -radius; y <= radius; y++) {
        for (var x = -radius; x <= radius; x++) {
          if (math.max(x.abs(), y.abs()) != radius) continue;
          final at = n.at + Offset(x * 30, y * 30);
          final r = Rect.fromLTWH(at.dx, at.dy, 26, 26);
          if (within(r) &&
              !space.nodes.any(
                (other) =>
                    other != n &&
                    other.type != CraftNodeKind.sheet &&
                    other.bounds.overlaps(r),
              )) {
            spots.add(at);
          }
          if (spots.length >= items.length) break;
        }
        if (spots.length >= items.length) break;
      }
    }
    if (spots.length < items.length) {
      return 'Make space for returned ingredients';
    }
    for (var i = 0; i < items.length; i++) {
      space.nodes.add(
        CraftNode(space.nextId(), CraftNodeKind.item, spots[i], item: items[i]),
      );
    }

    _forget(n);
    return null;
  }

  void _forget(CraftNode n) {
    space.nodes.remove(n);
    space.routes.removeWhere((r) => r.from == n.id || r.to == n.id);
    space.cursors.remove(n.id);
  }
}
