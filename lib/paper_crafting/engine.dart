import 'dart:math' as math;
import 'dart:ui';
import '../protoplane/geometry.dart';
import 'catalog.dart';
import 'model.dart';

/// Shared deterministic engine: gestures never own material or reward state.
class PaperCraftEngine {
  PaperCraftEngine(this.economy, this.space, {this.day = 1});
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
    for (final (a, b) in edges(pattern.region.outer)) {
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

  String? sheetPlacementIssue(Rect bounds, {String? excluding}) {
    if (!within(bounds)) return 'Move inside the crafting area';
    if (space.nodes.any(
      (n) =>
          n.id != excluding &&
          n.type == CraftNodeKind.sheet &&
          n.bounds.overlaps(bounds),
    )) {
      return 'Sheets cannot overlap';
    }
    return null;
  }

  String? addSheet(String color, Offset at) {
    if (!paperColors.containsKey(color)) return 'Choose paper';
    final node = CraftNode(
      space.nextId(),
      CraftNodeKind.sheet,
      at,
      color: color,
    );
    final issue = sheetPlacementIssue(node.bounds);
    if (issue != null) return issue;
    if (!space.automated) {
      if ((space.paper[color] ?? 0) == 0) return 'Buy or transfer paper';
      space.paper[color] = space.paper[color]! - 1;
    }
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
    if (kind == CraftNodeKind.item && !space.inventory.take(source.item!)) {
      return 'No matching item in inventory';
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
    final cost = cutCost(pattern);
    if (economy.work + 1e-6 < cost) return 'Not enough work today';
    final sheet = sheetFor(pattern)!;
    sheet.cuts.add(pattern.region);
    pattern.color = sheet.color;
    pattern.type = CraftNodeKind.cutout;
    economy.work = math.max(0, economy.work - cost);
    return null;
  }

  String? fold(CraftNode node) {
    if (node.type != CraftNodeKind.cutout) return 'Choose a punched piece';
    node.item = CraftItem(node.definition, [node.color]);
    node.type = CraftNodeKind.item;
    if (_route(node, node.item!)) _forget(node);
    completePersonalAssemblies();
    return null;
  }

  String? supply(CraftNode target, CraftItem item) {
    if (target.type != CraftNodeKind.assembly ||
        (target.remaining[item.kind] ?? 0) <= 0 ||
        target.item != null) {
      return 'This ingredient is not needed';
    }
    target.ingredients.add(item);
    completePersonalAssemblies();
    return null;
  }

  void completePersonalAssemblies() {
    if (space.automated) return;
    final limit = space.nodes.length + 1;
    for (var iteration = 0; iteration < limit; iteration++) {
      var changed = false;
      for (final n in space.nodes.toList()) {
        if (n.type != CraftNodeKind.assembly ||
            n.remaining.values.any((c) => c > 0)) {
          continue;
        }
        final cost = craftDefinitions[n.definition]!.assemblyWork;
        if (economy.work < cost) continue;
        economy.work -= cost;
        n.item = _assembled(n);
        n.ingredients.clear();
        n.type = CraftNodeKind.item;
        if (_route(n, n.item!)) _forget(n);
        changed = true;
      }
      if (!changed) break;
    }
  }

  CraftItem _assembled(CraftNode n) {
    final colors = <String>[];
    for (final key in craftDefinitions[n.definition]!.inputs.keys) {
      for (final i in n.ingredients.where((i) => i.kind == key)) {
        colors.addAll(i.colors);
      }
    }
    return CraftItem(n.definition, colors);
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
        final cost = craftDefinitions[assembly.definition]!.assemblyWork;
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
            p.item = CraftItem(p.definition, [sheet.color]);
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
      n.active ||
      n.progress > 0 ||
      n.item != null && n.type != CraftNodeKind.item ||
      n.type == CraftNodeKind.pattern &&
          space.nodes.any(
            (s) =>
                s.type == CraftNodeKind.sheet &&
                s.active &&
                s.region.containsRegion(n.region),
          );
  String? remove(CraftNode n) {
    if (locked(n)) return 'Finish the current batch first';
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
    if (n.type == CraftNodeKind.sheet && !space.automated && n.cuts.isEmpty) {
      space.paper.update(n.color, (v) => v + 1, ifAbsent: () => 1);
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
