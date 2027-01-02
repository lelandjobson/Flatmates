import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';
import '../protoplane/geometry.dart';
import '../protoplane/models.dart' show rectangle;
import 'catalog.dart';
import 'book_catalog.dart';

part 'blueprint_model.dart';

List<double> xy(Offset p) => [p.dx, p.dy];
Offset point(dynamic j) =>
    Offset((j[0] as num).toDouble(), (j[1] as num).toDouble());

class CraftItem {
  CraftItem(
    this.kind, [
    List<String>? colors,
    this.variant = '',
    int? contentRevision,
  ]) : contentRevision =
           contentRevision ?? craftDefinitions[kind]?.revision ?? 1,
       colors = List.unmodifiable(colors ?? ['white']);
  final String kind;
  final int contentRevision;
  CraftDefinition get craft => craftDefinition(kind, contentRevision);
  final String variant;
  String get fullName => craftDefinitions[kind]?.fullName ?? kind;
  String get shortName => craftDefinitions[kind]?.shortName ?? kind;
  final List<String> colors;
  String get key => jsonEncode([
    kind,
    colors,
    variant,
    if (contentRevision != 1) contentRevision,
  ]);
  Map<String, dynamic> toJson() => {
    'kind': kind,
    'contentRevision': contentRevision,
    'colors': colors,
    'variant': variant,
  };
  factory CraftItem.fromJson(dynamic j) {
    final colors = List<String>.from(j['colors']);
    if (colors.isEmpty || colors.any((c) => !paperColors.containsKey(c))) {
      throw const FormatException('Invalid item colors');
    }
    return CraftItem(
      j['kind'],
      colors,
      j['variant'] ?? '',
      j['contentRevision'] ?? 1,
    );
  }
}

class ItemStack {
  ItemStack(this.item, this.count);
  final CraftItem item;
  int count;
  Map<String, dynamic> toJson() => {'item': item.toJson(), 'count': count};
}

class CraftInventory {
  CraftInventory(this.capacity, {this.stackLimit = 100});
  final int capacity;
  final int stackLimit;
  final List<ItemStack> stacks = [];
  final List<ItemStack> overflow = [];
  int roomFor(CraftItem item) =>
      (capacity - stacks.length) * stackLimit +
      stacks
          .where((s) => s.item.key == item.key)
          .fold(0, (a, s) => a + stackLimit - s.count);
  int count(CraftItem item) => [
    ...stacks,
    ...overflow,
  ].where((s) => s.item.key == item.key).fold(0, (n, s) => n + s.count);
  bool add(CraftItem item, [int count = 1]) {
    if (count < 1 || roomFor(item) < count) return false;
    for (final stack in stacks.where((s) => s.item.key == item.key)) {
      final n = math.min(count, stackLimit - stack.count);
      stack.count += n;
      count -= n;
    }
    while (count > 0) {
      final n = math.min(count, stackLimit);
      stacks.add(ItemStack(item, n));
      count -= n;
    }
    return true;
  }

  bool take(CraftItem item, [int count = 1]) {
    if (count < 1 || this.count(item) < count) return false;
    for (final list in [overflow, stacks]) {
      for (final stack in list.where((s) => s.item.key == item.key)) {
        final n = math.min(count, stack.count);
        stack.count -= n;
        count -= n;
      }
      list.removeWhere((s) => s.count == 0);
    }
    return true;
  }

  int transferTo(CraftInventory target, CraftItem item, int amount) {
    if (identical(this, target) ||
        amount <= 0 ||
        amount > count(item) ||
        amount > target.roomFor(item)) {
      return 0;
    }
    take(item, amount);
    target.add(item, amount);
    return amount;
  }

  Map<String, dynamic> toJson() => {
    'capacity': capacity,
    if (stackLimit != 100) 'stackLimit': stackLimit,
    'stacks': stacks.map((s) => s.toJson()).toList(),
    'overflow': overflow.map((s) => s.toJson()).toList(),
  };
  factory CraftInventory.fromJson(dynamic j) {
    final result = CraftInventory(
      j['capacity'],
      stackLimit: j['stackLimit'] ?? 100,
    );
    if (result.capacity < 1 ||
        result.capacity > (result.stackLimit == 999 ? 1000 : 100) ||
        ![100, 999].contains(result.stackLimit)) {
      throw const FormatException('Invalid inventory size');
    }
    for (final (key, list) in [
      ('stacks', result.stacks),
      ('overflow', result.overflow),
    ]) {
      for (final raw in j[key] as List? ?? []) {
        final n = raw['count'] as int;
        if (n < 1 || (key == 'stacks' && n > result.stackLimit)) {
          throw const FormatException('Invalid stack');
        }
        list.add(ItemStack(CraftItem.fromJson(raw['item']), n));
      }
    }
    if (result.stacks.length > result.capacity) {
      throw const FormatException('Inventory is full');
    }
    return result;
  }
}

enum CraftNodeKind { sheet, pattern, cutout, item, assembly }

class CraftNode {
  CraftNode(
    this.id,
    this.type,
    this.at, {
    this.definition = '',
    int? contentRevision,
    this.color = 'white',
    this.angle = 0,
    this.mirrored = false,
    this.item,
    this.sheet,
    this.progress = 0,
    this.active = false,
  }) : contentRevision =
           contentRevision ?? craftDefinitions[definition]?.revision ?? 1;
  int contentRevision;
  CraftDefinition get craft => craftDefinition(definition, contentRevision);
  final String id;
  String get fullName =>
      craftDefinitions[definition]?.fullName ?? item?.fullName ?? '';
  String get shortName =>
      craftDefinitions[definition]?.shortName ?? item?.shortName ?? '';
  CraftNodeKind type;
  Offset at;
  String definition, color;
  double angle, progress;
  bool mirrored, active;
  CraftItem? item;
  String? sheet;
  final List<Region> cuts = [];
  final List<CraftItem> ingredients = [];
  final Set<String> completed = {};

  /// Authoring provenance survives folding, moving and attachment.
  Region? cutShape;
  String? parentAssembly;
  final Map<String, String> attachments = {};
  bool get visible => parentAssembly == null;
  Offset transform(Offset p) {
    final c = math.cos(angle), s = math.sin(angle), x = mirrored ? -p.dx : p.dx;
    return at + Offset(x * c - p.dy * s, x * s + p.dy * c);
  }

  Region get region => type == CraftNodeKind.sheet
      ? rectangle(100, 100, origin: at)
      : Region(
          craft.outline.outer.map(transform).toList(),
          craft.outline.holes.map((h) => h.map(transform).toList()).toList(),
        );
  Rect get bounds => switch (type) {
    CraftNodeKind.sheet ||
    CraftNodeKind.pattern ||
    CraftNodeKind.cutout => region.bounds,
    CraftNodeKind.assembly => Rect.fromLTWH(at.dx, at.dy, 86, 82),
    CraftNodeKind.item => Rect.fromLTWH(at.dx, at.dy, 26, 26),
  };
  Map<String, int> get remaining {
    final result = Map<String, int>.of(definition.isEmpty ? {} : craft.inputs);
    for (final i in ingredients) {
      result[i.kind] = (result[i.kind] ?? 0) - 1;
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'at': xy(at),
    'definition': definition,
    'contentRevision': contentRevision,
    'color': color,
    'angle': angle,
    'mirrored': mirrored,
    'item': item?.toJson(),
    'sheet': sheet,
    'progress': progress,
    'active': active,
    'cuts': cuts.map((r) => r.toJson()).toList(),
    'ingredients': ingredients.map((i) => i.toJson()).toList(),
    'completed': completed.toList(),
    'cutShape': cutShape?.toJson(),
    'parentAssembly': parentAssembly,
    'attachments': attachments,
  };
  factory CraftNode.fromJson(dynamic j) {
    final n = CraftNode(
      j['id'],
      CraftNodeKind.values.byName(j['type']),
      point(j['at']),
      definition: j['definition'],
      contentRevision: j['contentRevision'] ?? 1,
      color: j['color'],
      angle: (j['angle'] as num).toDouble(),
      mirrored: j['mirrored'],
      item: j['item'] == null ? null : CraftItem.fromJson(j['item']),
      sheet: j['sheet'],
      progress: (j['progress'] as num).toDouble(),
      active: j['active'],
    );
    if (!n.at.dx.isFinite ||
        !n.at.dy.isFinite ||
        !n.angle.isFinite ||
        !n.progress.isFinite ||
        n.progress < 0 ||
        !paperColors.containsKey(n.color)) {
      throw const FormatException('Invalid workspace object');
    }
    if ((n.type == CraftNodeKind.pattern ||
            n.type == CraftNodeKind.cutout ||
            n.type == CraftNodeKind.assembly) &&
        !craftDefinitions.containsKey(n.definition)) {
      throw const FormatException('Unknown pattern');
    }
    if (n.definition.isNotEmpty) {
      n.craft;
    }
    n.cuts.addAll((j['cuts'] as List).map((r) => Region.fromJson(r)));
    n.ingredients.addAll((j['ingredients'] as List).map(CraftItem.fromJson));
    n.completed.addAll(List<String>.from(j['completed']));
    n.cutShape = j['cutShape'] == null ? null : Region.fromJson(j['cutShape']);
    n.parentAssembly = j['parentAssembly'];
    n.attachments.addAll(Map<String, String>.from(j['attachments'] ?? {}));
    return n;
  }
}

class CraftRoute {
  CraftRoute(this.from, this.to);
  String from, to;
  Map<String, dynamic> toJson() => {'from': from, 'to': to};
}

class CraftSpace {
  CraftSpace(this.id, this.size)
    : inventory = CraftInventory(id == 'personal' ? 16 : size * 3);
  final String id;
  final int size;
  String designator = '';
  bool get automated => id != 'personal';
  double get extent => automated ? size * 200.0 : 1000;
  CraftInventory inventory;
  final Map<String, int> paper = {};

  /// Slots displayed by the unified inventory, including legacy overflow.
  int get occupiedInventorySlots =>
      inventory.stacks.length +
      inventory.overflow.length +
      paper.values.where((count) => count > 0).length;

  /// Shop deliveries reuse an existing color stack or need one free slot.
  /// Paper quantities remain unbounded within a color, as in existing saves.
  bool hasRoomForPaper(String color) =>
      occupiedInventorySlots < inventory.capacity ||
      (occupiedInventorySlots == inventory.capacity && (paper[color] ?? 0) > 0);

  final List<CraftNode> nodes = [];
  final List<CraftRoute> routes = [];
  final List<CraftingBlueprintInstance> blueprints = [];
  int productionCursor = 0;
  final Map<String, int> cursors = {};
  int serial = 0;
  String? issue;
  String nextId() => '$id-${serial++}';
  CraftNode? node(String id) => nodes.where((n) => n.id == id).firstOrNull;
  bool get empty =>
      blueprints.isEmpty &&
      nodes.isEmpty &&
      inventory.stacks.isEmpty &&
      inventory.overflow.isEmpty &&
      paper.values.every((n) => n == 0);
  Map<String, dynamic> toJson() => {
    'id': id,
    'size': size,
    'designator': designator,
    'serial': serial,
    'inventory': inventory.toJson(),
    'paper': paper,
    'nodes': nodes.map((n) => n.toJson()).toList(),
    'routes': routes.map((r) => r.toJson()).toList(),
    'cursors': cursors,
    'blueprints': blueprints.map((b) => b.toJson()).toList(),
    'productionCursor': productionCursor,
  };
  factory CraftSpace.fromJson(dynamic j) {
    final s = CraftSpace(j['id'], j['size']);
    s.designator = j['designator'] as String? ?? '';
    if (s.size < 1 || s.size > 3) {
      throw const FormatException('Invalid work area');
    }
    s.serial = j['serial'];
    s.inventory = CraftInventory.fromJson(j['inventory']);
    s.paper.addAll(Map<String, int>.from(j['paper']));
    if (s.paper.entries.any(
      (e) => e.value < 0 || !paperColors.containsKey(e.key),
    )) {
      throw const FormatException('Invalid paper stock');
    }
    s.nodes.addAll((j['nodes'] as List).map(CraftNode.fromJson));
    if (s.nodes.map((n) => n.id).toSet().length != s.nodes.length) {
      throw const FormatException('Duplicate workspace object');
    }
    s.routes.addAll(
      (j['routes'] as List).map((r) => CraftRoute(r['from'], r['to'])),
    );
    s.cursors.addAll(Map<String, int>.from(j['cursors']));
    s.blueprints.addAll(
      (j['blueprints'] as List? ?? []).map(CraftingBlueprintInstance.fromJson),
    );
    s.productionCursor = j['productionCursor'] as int? ?? 0;
    return s;
  }
}

class CraftBalance {
  double personalWork = 1200, friendWork = 600;
  int chevrons = 4;
  Map<String, dynamic> toJson() => {
    'personalWork': personalWork,
    'friendWork': friendWork,
    'chevrons': chevrons,
  };
  void read(dynamic j) {
    if (j == null) return;
    personalWork = (j['personalWork'] as num).toDouble().clamp(100, 100000);
    friendWork = (j['friendWork'] as num).toDouble().clamp(10, 100000);
    chevrons = (j['chevrons'] as int).clamp(0, 20);
  }
}

class PaperEconomy {
  PaperEconomy({bool starterSupplies = true}) {
    spaces['personal'] = CraftSpace('personal', 3)
      ..designator = 'P'
      ..paper['white'] = 36;
    if (starterSupplies) {
      personal.paper.addAll({'sage': 2, 'rose': 2});
      personal.inventory
        ..add(CraftItem('desk'))
        ..add(CraftItem('bed'), 2);
    }
    unlocked.addAll(
      craftDefinitions.keys.where(
        (id) => !const {'twinBed', 'lamp', 'rug'}.contains(id),
      ),
    );
  }
  int coins = 20;
  double work = 1200;
  double readingEnergy = 100;
  // Retained only for save compatibility; catalog books are freely readable.
  final Set<String> ownedBooks = {};
  final Map<String, double> readingProgress = {};
  double readProgress(String craft) =>
      unlocked.contains(craft) ? 1 : readingProgress[craft] ?? 0;

  final balance = CraftBalance();
  final Map<String, CraftSpace> spaces = {};
  final Map<String, CraftingBlueprintDefinition> blueprints = {};
  final Map<String, CraftingBlueprintDraft> blueprintDrafts = {};
  final Map<String, dynamic> legacyCrafting = {};
  int blueprintSerial = 0;
  int _nextAreaNumber = 0;

  /// Stable labels survive furniture removal, save/load, and reordered tabs.
  /// P is reserved for the personal workspace.
  void ensureAreaDesignators() {
    personal.designator = 'P';
    final used = <String>{'P'};
    for (final space in spaces.values.where((s) => s.automated)) {
      if (space.designator.isNotEmpty && used.add(space.designator)) continue;
      String candidate;
      do {
        var number = ++_nextAreaNumber;
        candidate = '';
        while (number > 0) {
          number--;
          candidate = String.fromCharCode(65 + number % 26) + candidate;
          number ~/= 26;
        }
      } while (used.contains(candidate) ||
          spaces.values.any((s) => s.designator == candidate));
      space.designator = candidate;
      used.add(candidate);
    }
  }

  CraftSpace get personal => spaces['personal']!;
  final Set<String> unlocked = {};
  final Map<String, int> rents = {}, paidArchitecture = {};
  final Map<String, CraftItem> placed = {};
  final Map<String, Map<String, dynamic>> archivedPrograms = {};
  final Map<String, int> revenue = {}, materialCosts = {};
  final Set<String> settled = {};
  void unlock(String id) {
    if (!unlocked.add(id)) return;
    for (final input in craftDefinitions[id]?.inputs.keys ?? <String>[]) {
      unlock(input);
    }
  }

  Map<String, dynamic> toJson() => {
    'blueprintVersion': 1,
    'blueprintSerial': blueprintSerial,
    'blueprints': blueprints.map((k, v) => MapEntry(k, v.toJson())),
    'blueprintDrafts': blueprintDrafts.map((k, v) => MapEntry(k, v.toJson())),
    'legacyCrafting': legacyCrafting,
    'nextAreaNumber': _nextAreaNumber,
    'coins': coins,
    'work': work,
    'library': {
      'energy': readingEnergy,
      'owned': ownedBooks.toList(),
      'progress': Map<String, double>.from(readingProgress),
    },
    'balance': balance.toJson(),
    'spaces': spaces.map((k, v) => MapEntry(k, v.toJson())),
    'unlocked': unlocked.toList(),
    'rents': rents,
    'paidArchitecture': paidArchitecture,
    'placed': placed.map((k, v) => MapEntry(k, v.toJson())),
    'archivedPrograms': archivedPrograms,
    'revenue': revenue,
    'materialCosts': materialCosts,
    'settled': settled.toList(),
  };
  factory PaperEconomy.fromJson(dynamic j) {
    final e = PaperEconomy(starterSupplies: false);
    e._nextAreaNumber = j['nextAreaNumber'] as int? ?? 0;
    e.coins = j['coins'];
    e.work = (j['work'] as num).toDouble();
    e.balance.read(j['balance']);
    if (e.coins < 0 || !e.work.isFinite || e.work < 0) {
      throw const FormatException('Invalid economy');
    }
    e.spaces
      ..clear()
      ..addAll(
        (j['spaces'] as Map).map(
          (k, v) => MapEntry(k as String, CraftSpace.fromJson(v)),
        ),
      );
    if (!e.spaces.containsKey('personal')) {
      throw const FormatException('Missing personal workspace');
    }
    e.ensureAreaDesignators();
    e.unlocked
      ..clear()
      ..addAll(List<String>.from(j['unlocked']));
    final library = j['library'];
    if (library == null) {
      // Earlier purchases unlocked recipes directly; retain ownership and knowledge.
      e.ownedBooks.addAll(
        craftBooks.values
            .where((book) => e.unlocked.contains(book.legacyRecipe))
            .map((book) => book.id),
      );
    } else {
      e.readingEnergy = (library['energy'] as num).toDouble();
      e.ownedBooks.addAll(List<String>.from(library['owned']));
      e.readingProgress.addAll(
        (library['progress'] as Map).map(
          (key, value) => MapEntry(key as String, (value as num).toDouble()),
        ),
      );
      if (!e.readingEnergy.isFinite ||
          e.readingEnergy < 0 ||
          e.readingEnergy > 100 ||
          e.readingProgress.values.any((p) => !p.isFinite || p < 0 || p > 1)) {
        throw const FormatException('Invalid reading progress');
      }
    }
    e.rents.addAll(Map<String, int>.from(j['rents']));
    if (e.rents.values.any((n) => n < 0 || n > 20)) {
      throw const FormatException('Invalid rent');
    }
    e.paidArchitecture.addAll(Map<String, int>.from(j['paidArchitecture']));
    e.placed.addAll(
      (j['placed'] as Map).map(
        (k, v) => MapEntry(k as String, CraftItem.fromJson(v)),
      ),
    );
    e.archivedPrograms.addAll(
      (j['archivedPrograms'] as Map).map(
        (k, v) => MapEntry(k as String, Map<String, dynamic>.from(v)),
      ),
    );
    e.revenue.addAll(Map<String, int>.from(j['revenue']));
    e.materialCosts.addAll(Map<String, int>.from(j['materialCosts']));
    e.settled.addAll(List<String>.from(j['settled']));
    e.blueprintSerial = j['blueprintSerial'] as int? ?? 0;
    e.blueprints.addAll(
      (j['blueprints'] as Map? ?? {}).map(
        (k, v) =>
            MapEntry(k as String, CraftingBlueprintDefinition.fromJson(v)),
      ),
    );
    e.blueprintDrafts.addAll(
      (j['blueprintDrafts'] as Map? ?? {}).map(
        (k, v) => MapEntry(k as String, CraftingBlueprintDraft.fromJson(v)),
      ),
    );
    e.legacyCrafting.addAll(
      Map<String, dynamic>.from(j['legacyCrafting'] ?? {}),
    );
    if (j['blueprintVersion'] == null) e.migrateCrafting();
    return e;
  }
}
