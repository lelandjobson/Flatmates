import 'dart:math' as math;
import 'dart:ui';
import '../protoplane/geometry.dart';
import 'assembly_slots.dart';
import 'engine.dart';
import 'model.dart';

class BlueprintOperation {
  const BlueprintOperation(this.node, this.kind, this.work);
  final String node, kind;
  final double work;
}

class BlueprintProgram {
  BlueprintProgram(this.layout);
  final CraftSpace layout;
  final List<BlueprintOperation> operations = [];
  final Map<String, int> paper = {};
  final List<CraftItem> outputs = [];
  String? issue;
  String? validate() {
    operations.clear();
    paper.clear();
    outputs.clear();
    final visiting = <String>{}, done = <String>{};
    final sheetCuts = <String, List<Region>>{};
    String? visit(CraftNode n) {
      if (done.contains(n.id)) return null;
      if (!visiting.add(n.id)) return 'Remove the circular relationship';
      if (n.type == CraftNodeKind.sheet) {
        final issue = layout.sheetPlacementIssue(n.bounds, excluding: n.id);
        if (issue != null) return issue;
        paper.update(n.color, (v) => v + 1, ifAbsent: () => 1);
      } else if (n.type == CraftNodeKind.assembly) {
        if (n.attachments.values.toSet().length != n.attachments.length) {
          return 'Use a separate component for each slot';
        }
        for (final slot in assemblySlots(n.definition, n.contentRevision)) {
          final child = layout.node(n.attachments[slot.id] ?? '');
          if (child == null ||
              child.item?.kind != slot.kind ||
              child.item?.contentRevision != slot.revision ||
              child.parentAssembly != n.id) {
            return 'Complete ${n.shortName}';
          }
          final issue = visit(child);
          if (issue != null) return issue;
          operations.add(BlueprintOperation(n.id, 'attach/${slot.id}', 10));
        }
      } else {
        final sheet = layout.node(n.sheet ?? '');
        if (n.item == null ||
            n.cutShape == null ||
            sheet?.type != CraftNodeKind.sheet) {
          return 'Cut and fold ${n.shortName}';
        }
        final issue = visit(sheet!);
        if (issue != null) return issue;
        if (!sheet.region.containsRegion(n.cutShape!)) {
          return 'Keep cuts inside their source sheet';
        }
        final cuts = sheetCuts.putIfAbsent(sheet.id, () => []);
        if (cuts.any((r) => r.overlaps(n.cutShape!))) {
          return 'Separate overlapping cuts';
        }
        operations.add(
          BlueprintOperation(
            n.id,
            'cut',
            newCutLength(n.cutShape!, [sheet.region, ...cuts]),
          ),
        );
        cuts.add(n.cutShape!);
        for (final hinge in n.craft.net!.hinges) {
          operations.add(BlueprintOperation(n.id, 'fold/${hinge.id}', 1));
        }
      }
      visiting.remove(n.id);
      done.add(n.id);
      return null;
    }

    for (final n in layout.nodes.where(
      (n) => n.visible && n.type != CraftNodeKind.sheet,
    )) {
      if (n.item == null) return 'Complete ${n.shortName}';
      final issue = visit(n);
      if (issue != null) return issue;
      outputs.add(n.item!);
    }
    if (outputs.isEmpty) return 'Select a completed creation';
    return null;
  }
}

double newCutLength(Region shape, List<Region> existing) {
  var length = 0.0;
  for (final (a, b) in shape.rings.expand(edges)) {
    final v = b - a, vv = v.distanceSquared;
    if (vv < geometryEpsilon * geometryEpsilon) continue;
    final covered = <(double, double)>[];
    for (final r in existing) {
      for (final ring in r.rings) {
        for (final (p, q) in edges(ring)) {
          if (cross(v, p - a).abs() > geometryEpsilon * v.distance ||
              cross(v, q - a).abs() > geometryEpsilon * v.distance) {
            continue;
          }
          double t(Offset p) => ((p - a).dx * v.dx + (p - a).dy * v.dy) / vv;
          final start = math.max(0.0, math.min(t(p), t(q))),
              end = math.min(1.0, math.max(t(p), t(q)));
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

CraftSpace captureBlueprint(CraftSpace source, Set<String> selection) {
  final included = <String>{};
  void include(String id) {
    final n = source.node(id);
    if (n == null || !included.add(id)) return;
    if (n.sheet != null) include(n.sheet!);
    for (final child in n.attachments.values) {
      include(child);
    }
  }

  for (final id in selection) {
    include(id);
    if (source.node(id)?.type == CraftNodeKind.sheet) {
      for (final child in source.nodes.where(
        (n) => n.sheet == id && n.visible,
      )) {
        include(child.id);
      }
    }
  }
  final result = CraftSpace('personal', 3)..serial = source.serial;
  for (final n in source.nodes.where((n) => included.contains(n.id))) {
    final copy = CraftNode.fromJson(n.toJson());
    if (!included.contains(copy.parentAssembly)) copy.parentAssembly = null;
    copy.cuts.clear();
    result.nodes.add(copy);
  }
  for (final n in result.nodes.where((n) => n.cutShape != null)) {
    result.node(n.sheet ?? '')?.cuts.add(n.cutShape!);
  }
  if (result.nodes.isNotEmpty) {
    final origin = blueprintLayoutBounds(result).topLeft;
    translateLayout(result, -origin);
  }
  return result;
}

void translateLayout(CraftSpace layout, Offset delta) {
  Region shift(Region r) => Region(
    r.outer.map((p) => p + delta).toList(),
    r.holes.map((h) => h.map((p) => p + delta).toList()).toList(),
  );
  for (final n in layout.nodes) {
    n.at += delta;
    if (n.cutShape != null) n.cutShape = shift(n.cutShape!);
    for (var i = 0; i < n.cuts.length; i++) {
      n.cuts[i] = shift(n.cuts[i]);
    }
  }
}

extension BlueprintAuthoring on PaperEconomy {
  String? saveBlueprint(
    CraftSpace source,
    Set<String> selection,
    String designation, {
    String? updating,
  }) {
    final name = designation.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{1,5}$').hasMatch(name)) return 'Use 1–5 letters';
    final captured = captureBlueprint(source, selection);
    for (final sheet in captured.nodes.where(
      (n) => n.type == CraftNodeKind.sheet,
    )) {
      final original = source.node(sheet.id)!;
      final issue = source.sheetPlacementIssue(
        original.bounds,
        excluding: sheet.id,
      );
      if (issue != null) return issue;
    }
    final issue = BlueprintProgram(captured).validate();
    if (issue != null) return issue;
    final old = updating == null ? null : blueprints[updating];
    if (updating != null && old == null) return 'Blueprint no longer exists';
    if (old == null) {
      final id = 'blueprint-${blueprintSerial++}';
      blueprints[id] = CraftingBlueprintDefinition(id, name, [
        CraftingBlueprintRevision(1, captured),
      ]);
    } else {
      old.designation = name;
      old.revisions.add(
        CraftingBlueprintRevision(old.latest.number + 1, captured),
      );
      for (final area in spaces.values) {
        for (final instance in area.blueprints.where(
          (b) => b.blueprintId == old.id && !b.active && b.legacy == null,
        )) {
          instance.issue = placementIssue(
            area,
            old.latest,
            instance.at,
            excluding: instance.id,
          );
          if (instance.issue == null) instance.revision = old.latest.number;
        }
      }
    }
    return null;
  }

  String? placementIssue(
    CraftSpace area,
    CraftingBlueprintRevision revision,
    Offset at, {
    String? excluding,
  }) {
    final bounds = revision.bounds.shift(at);
    if (bounds.left < 0 ||
        bounds.top < 0 ||
        bounds.right > area.extent ||
        bounds.bottom > area.extent) {
      return 'Move the blueprint inside the work area';
    }
    for (final other in area.blueprints.where((b) => b.id != excluding)) {
      final definition = blueprints[other.blueprintId];
      if (definition != null &&
          definition
              .revision(other.revision)
              .bounds
              .shift(other.at)
              .overlaps(bounds)) {
        return 'Separate the blueprints';
      }
    }
    if (area.nodes.any((n) => n.visible && n.bounds.overlaps(bounds))) {
      return 'Move the blueprint clear of existing work';
    }
    return null;
  }

  String? placeBlueprint(CraftSpace area, String id, Offset at) {
    final definition = blueprints[id];
    if (definition == null) return 'Blueprint no longer exists';
    if (!area.automated) {
      final layout = definition.latest.layout;
      translateLayout(layout, at);
      if (layout.nodes.any(
        (n) =>
            n.type != CraftNodeKind.sheet &&
            (n.bounds.right > area.extent ||
                n.bounds.bottom > area.extent ||
                n.bounds.left < 0 ||
                n.bounds.top < 0),
      )) {
        return 'Move the blueprint inside the work area';
      }
      final existing = blueprintDrafts[area.id];
      if (existing != null) {
        appendBlueprintLayout(existing.layout, layout, Offset.zero);
      } else {
        blueprintDrafts[area.id] = CraftingBlueprintDraft(
          layout,
          blueprintId: id,
        );
      }
      return null;
    }
    final issue = placementIssue(area, definition.latest, at);
    if (issue != null) return issue;
    area.blueprints.add(
      CraftingBlueprintInstance(
        area.nextId(),
        id,
        definition.latest.number,
        at,
      ),
    );
    return null;
  }
}

extension BlueprintProduction on PaperCraftEngine {
  double produceBlueprints(double budget) {
    final original = budget;
    var idle = 0;
    final programs = <String, BlueprintProgram>{};
    while (budget > 1e-6 && idle < space.blueprints.length) {
      final b =
          space.blueprints[space.productionCursor++ % space.blueprints.length];
      final definition = economy.blueprints[b.blueprintId];
      if (definition == null) {
        b.issue = 'Blueprint missing';
        idle++;
        continue;
      }
      b.issue = null;
      if (b.legacy != null) {
        final legacy = b.legacy!;
        final updating = definition.latest.number != b.revision;
        if (updating && !b.active) {
          b.legacy = null;
        } else {
          legacy.inventory = space.inventory;
          legacy.paper
            ..clear()
            ..addAll(space.paper);
          final used = PaperCraftEngine(
            economy,
            legacy,
            day: day,
            finishBatchesOnly: updating,
          ).produce(math.min(10, budget));
          space.paper
            ..clear()
            ..addAll(legacy.paper);
          budget -= used;
          b.active = legacy.nodes.any(
            (n) =>
                n.active ||
                n.progress > 0 ||
                n.ingredients.isNotEmpty ||
                (n.item != null && n.type != CraftNodeKind.item),
          );
          b.issue = legacy.issue;
          if (updating && used == 0 && b.active && b.issue == null) {
            b.issue = 'Finish the imported work before updating';
          }
          if (used <= 1e-6) {
            idle++;
          } else {
            idle = 0;
          }
          continue;
        }
      }
      if (!b.active) {
        final issue = economy.placementIssue(
          space,
          definition.latest,
          b.at,
          excluding: b.id,
        );
        if (issue != null) {
          b.issue = issue;
          idle++;
          continue;
        }
        b.revision = definition.latest.number;
      }
      final program = programs.putIfAbsent(
        '${definition.id}/${b.revision}',
        () {
          final p = BlueprintProgram(definition.revision(b.revision).layout);
          p.issue = p.validate();
          return p;
        },
      );
      if (program.issue != null ||
          program.outputs.isEmpty ||
          program.operations.isEmpty) {
        b.issue = 'Repair the blueprint';
        idle++;
        continue;
      }
      if (!b.active) {
        if (program.paper.entries.any(
          (e) => (space.paper[e.key] ?? 0) < e.value,
        )) {
          b.issue = 'Paper needed';
          idle++;
          continue;
        }
        for (final e in program.paper.entries) {
          space.paper[e.key] = space.paper[e.key]! - e.value;
          economy.materialCosts.update(
            '$day/${space.id}',
            (v) => v + e.value * (e.key == 'white' ? 1 : 2),
            ifAbsent: () => e.value * (e.key == 'white' ? 1 : 2),
          );
        }
        b.active = true;
      }
      var used = 0.0;
      var allowance = math.min(10.0, budget);
      while (b.operation < program.operations.length) {
        final cost = program.operations[b.operation].work;
        final spend = math.min(allowance, math.max(0.0, cost - b.progress));
        b.progress += spend;
        allowance -= spend;
        used += spend;
        if (b.progress + 1e-6 < cost) break;
        b.operation++;
        b.progress = 0;
        if (allowance <= 1e-6) break;
      }
      budget -= used;
      if (b.operation == program.operations.length) {
        while (b.delivered < program.outputs.length &&
            space.inventory.add(program.outputs[b.delivered])) {
          b.delivered++;
        }
        if (b.delivered == program.outputs.length) {
          b.active = false;
          b.operation = 0;
          b.progress = 0;
          b.delivered = 0;
        } else {
          b.issue = 'Output blocked';
        }
      }
      if (used <= 1e-6) {
        idle++;
      } else {
        idle = 0;
      }
    }
    space.issue = space.blueprints
        .map((b) => b.issue)
        .whereType<String>()
        .firstOrNull;
    return original - budget;
  }
}

/// Layout edits preserve cut-time geometry in the owning sheet's coordinates.
String? moveAuthoringNodes(
  PaperCraftEngine engine,
  Set<String> selected,
  Offset delta,
) {
  final layout = engine.space;
  final ids = <String>{...selected};
  void children(String id) {
    for (final child in layout.node(id)?.attachments.values ?? <String>[]) {
      if (ids.add(child)) children(child);
    }
  }

  for (final id in ids.toList()) {
    children(id);
  }
  Region shift(Region r) => Region(
    r.outer.map((p) => p + delta).toList(),
    r.holes.map((h) => h.map((p) => p + delta).toList()).toList(),
  );
  for (final n in layout.nodes.where((n) => ids.contains(n.id))) {
    if (n.type != CraftNodeKind.sheet &&
        !engine.within(n.bounds.shift(delta))) {
      return 'Move inside the crafting area';
    }
  }
  for (final n in layout.nodes) {
    if (ids.contains(n.id)) {
      n.at += delta;
      for (var i = 0; i < n.cuts.length; i++) {
        n.cuts[i] = shift(n.cuts[i]);
      }
    }
    if (n.cutShape != null && ids.contains(n.sheet)) {
      n.cutShape = shift(n.cutShape!);
    }
  }
  return null;
}

/// Remap all graph identities when composing independently saved creations.
void appendBlueprintLayout(
  CraftSpace destination,
  CraftSpace source,
  Offset at,
) {
  final copy = CraftSpace.fromJson(source.toJson());
  translateLayout(copy, at);
  final ids = {for (final node in copy.nodes) node.id: destination.nextId()};
  for (final node in copy.nodes) {
    final json = node.toJson();
    json['id'] = ids[node.id];
    json['sheet'] = ids[node.sheet];
    json['parentAssembly'] = ids[node.parentAssembly];
    json['attachments'] = {
      for (final entry in node.attachments.entries) entry.key: ids[entry.value],
    };
    destination.nodes.add(CraftNode.fromJson(json));
  }
}
