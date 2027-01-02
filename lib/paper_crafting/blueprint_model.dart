part of 'model.dart';

/// A revision owns a serialized snapshot, never live mutable authoring nodes.
class CraftingBlueprintRevision {
  CraftingBlueprintRevision(this.number, CraftSpace layout)
    : _layout = jsonEncode(layout.toJson());
  final int number;
  final String _layout;
  CraftSpace get layout => CraftSpace.fromJson(jsonDecode(_layout));
  Rect get bounds => blueprintLayoutBounds(layout);
  List<CraftItem> get outputs {
    final source = layout;
    return [
      for (final n in source.nodes.where(
        (n) =>
            n.visible &&
            n.type != CraftNodeKind.sheet &&
            !source.routes.any((r) => r.from == n.id),
      ))
        if (n.item != null)
          n.item!
        else if (craftDefinitions.containsKey(n.definition))
          CraftItem(n.definition, [n.color], '', n.contentRevision),
    ];
  }

  Map<String, dynamic> toJson() => {
    'number': number,
    'layout': jsonDecode(_layout),
  };
  factory CraftingBlueprintRevision.fromJson(dynamic j) =>
      CraftingBlueprintRevision(j['number'], CraftSpace.fromJson(j['layout']));
}

class CraftingBlueprintDefinition {
  CraftingBlueprintDefinition(this.id, this.designation, this.revisions);
  final String id;
  String designation;
  final List<CraftingBlueprintRevision> revisions;
  CraftingBlueprintRevision get latest => revisions.last;
  CraftingBlueprintRevision revision(int number) =>
      revisions.firstWhere((r) => r.number == number);
  Map<String, dynamic> toJson() => {
    'id': id,
    'designation': designation,
    'revisions': revisions.map((r) => r.toJson()).toList(),
  };
  factory CraftingBlueprintDefinition.fromJson(dynamic j) =>
      CraftingBlueprintDefinition(
        j['id'],
        j['designation'],
        (j['revisions'] as List)
            .map(CraftingBlueprintRevision.fromJson)
            .toList(),
      );
}

class CraftingBlueprintInstance {
  CraftingBlueprintInstance(this.id, this.blueprintId, this.revision, this.at);
  final String id, blueprintId;
  int revision;
  Offset at;
  bool active = false;
  int operation = 0, delivered = 0;
  double progress = 0;
  String? issue;
  CraftSpace? legacy;
  Map<String, dynamic> toJson() => {
    'id': id,
    'blueprintId': blueprintId,
    'revision': revision,
    'at': xy(at),
    'active': active,
    'operation': operation,
    'delivered': delivered,
    'progress': progress,
    'issue': issue,
    'legacy': legacy?.toJson(),
  };
  factory CraftingBlueprintInstance.fromJson(dynamic j) {
    final b = CraftingBlueprintInstance(
      j['id'],
      j['blueprintId'],
      j['revision'],
      point(j['at']),
    );
    b.active = j['active'] ?? false;
    b.operation = j['operation'] ?? 0;
    b.delivered = j['delivered'] ?? 0;
    b.progress = (j['progress'] as num? ?? 0).toDouble();
    b.issue = j['issue'];
    b.legacy = j['legacy'] == null ? null : CraftSpace.fromJson(j['legacy']);
    if (!b.at.dx.isFinite ||
        !b.at.dy.isFinite ||
        !b.progress.isFinite ||
        b.progress < 0 ||
        b.operation < 0 ||
        b.delivered < 0) {
      throw const FormatException('Invalid blueprint production');
    }
    return b;
  }
}

class CraftingBlueprintDraft {
  CraftingBlueprintDraft(this.layout, {this.blueprintId});
  final CraftSpace layout;
  final String? blueprintId;
  Map<String, dynamic> toJson() => {
    'layout': layout.toJson(),
    'blueprintId': blueprintId,
  };
  factory CraftingBlueprintDraft.fromJson(dynamic j) => CraftingBlueprintDraft(
    CraftSpace.fromJson(j['layout']),
    blueprintId: j['blueprintId'],
  );
}

extension BlueprintMigration on PaperEconomy {
  void migrateCrafting() {
    // Keep a lossless source snapshot. Old automation remains a compatibility
    // program until explicitly replaced; it never becomes free authoring stock.
    for (final space in spaces.values) {
      if (space.nodes.isEmpty) continue;
      legacyCrafting[space.id] = jsonDecode(jsonEncode(space.toJson()));
      if (space.automated) {
        final old = CraftSpace.fromJson(space.toJson());
        final id = 'blueprint-${blueprintSerial++}';
        blueprints[id] = CraftingBlueprintDefinition(id, 'OLD', [
          CraftingBlueprintRevision(1, old),
        ]);
        final instance = CraftingBlueprintInstance(
          space.nextId(),
          id,
          1,
          Offset.zero,
        )..legacy = old;
        instance.active = old.nodes.any(
          (n) =>
              n.active ||
              n.progress > 0 ||
              n.ingredients.isNotEmpty ||
              (n.item != null && n.type != CraftNodeKind.item),
        );
        space.blueprints.add(instance);
        space.nodes.clear();
        space.routes.clear();
        space.cursors.clear();
        continue;
      }
      void credit(CraftItem item) {
        if (!space.inventory.add(item)) {
          space.inventory.overflow.add(ItemStack(item, 1));
        }
      }

      for (final n in space.nodes) {
        if (n.item != null) credit(n.item!);
        for (final i in n.ingredients) {
          credit(i);
        }
        if (n.type == CraftNodeKind.cutout) {
          credit(CraftItem(n.definition, [n.color], '', n.contentRevision));
        }
        if (n.type == CraftNodeKind.sheet && n.cuts.isEmpty) {
          space.paper.update(n.color, (v) => v + 1, ifAbsent: () => 1);
        }
        // Recreate the authoring pattern; old saves did not retain cut provenance.
        if (n.type == CraftNodeKind.cutout || n.type == CraftNodeKind.item) {
          n.definition = n.definition.isEmpty
              ? n.item?.kind ?? ''
              : n.definition;
          if (craftDefinitions.containsKey(n.definition)) {
            n.type = n.craft.pattern
                ? CraftNodeKind.pattern
                : CraftNodeKind.assembly;
          }
        }
        n.item = null;
        n.ingredients.clear();
        n.progress = 0;
      }
      space.nodes.removeWhere((n) => n.type == CraftNodeKind.item);
      for (final n in space.nodes.where((n) => n.type == CraftNodeKind.sheet)) {
        n.cuts.clear();
      }
      space.routes.clear();
    }
  }
}

Rect blueprintLayoutBounds(CraftSpace layout) {
  final bounds = <Rect>[
    for (final n in layout.nodes) ...[
      if (n.visible) n.bounds,
      if (n.cutShape != null) n.cutShape!.bounds,
    ],
  ];
  return bounds.isEmpty
      ? Rect.zero
      : bounds.reduce((a, b) => a.expandToInclude(b));
}
