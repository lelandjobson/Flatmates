import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import '../gridcraft/fold.dart';
import '../geometry/polygon_union.dart';
import '../papercut/paper.dart';

enum ModuleKind { paper, cut, fold, craft, move, rotate, unfold }

extension ModuleLabel on ModuleKind {
  String get label => switch (this) {
    ModuleKind.paper => 'Add Paper',
    ModuleKind.cut => 'Cut',
    ModuleKind.fold => 'Fold',
    ModuleKind.craft => 'Craft',
    ModuleKind.move => 'Move',
    ModuleKind.rotate => 'Rotate',
    ModuleKind.unfold => 'Unfold',
  };
}

enum Port {
  n(0, -1),
  ne(1, -1),
  e(1, 0),
  se(1, 1),
  s(0, 1),
  sw(-1, 1),
  w(-1, 0),
  nw(-1, -1);

  const Port(this.dx, this.dy);
  final int dx;
  final int dy;
  String get name => const ['n', 'ne', 'e', 'se', 's', 'sw', 'w', 'nw'][index];
  Port get opposite => values[(index + 4) % 8];
  String get label => name.toUpperCase();
}

typedef Cell = ({int x, int y});
Cell neighbor(Cell cell, Port port) =>
    (x: cell.x + port.dx, y: cell.y + port.dy);
List<double> pointJson(Offset p) => [p.dx, p.dy];
Offset readPoint(dynamic value) {
  final list = value as List;
  final p = Offset((list[0] as num).toDouble(), (list[1] as num).toDouble());
  if (!p.dx.isFinite || !p.dy.isFinite) {
    throw const FormatException('Invalid coordinate');
  }
  return p;
}

enum CommandKind { move, rotate, cut, fold, unfold }

/// Coordinates are in the node workspace; target ids refer to physical pieces.
class PipelineCommand {
  PipelineCommand({
    required this.id,
    required this.kind,
    required this.targets,
    this.points = const [],
    this.angle = 0,
  });
  final String id;
  final CommandKind kind;
  final List<String> targets;
  final List<Offset> points;
  final double angle;
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'targets': targets,
    'points': points.map(pointJson).toList(),
    'angle': angle,
  };
  factory PipelineCommand.fromJson(Map<String, dynamic> j) => PipelineCommand(
    id: j['id'] as String,
    kind: CommandKind.values.byName(j['kind'] as String),
    targets: List<String>.from(j['targets'] as List),
    points: (j['points'] as List).map(readPoint).toList(),
    angle: (j['angle'] as num).toDouble(),
  );
}

class PipelineNode {
  PipelineNode({
    required this.id,
    required this.cell,
    required this.kind,
    this.width = 6,
    this.height = 6,
    this.color = 0xfffff3b0,
    this.blueprintId = 'desk',
    List<PipelineCommand>? commands,
    Map<String, Port>? outputs,
    Set<String>? assembly,
  }) : commands = commands ?? [],
       outputs = outputs ?? {},
       assembly = assembly ?? {};
  final String id;
  final Cell cell;
  final ModuleKind kind;
  int width;
  int height;
  int color;
  String blueprintId;
  bool get createsPaper => kind == ModuleKind.paper;
  bool get assemblesCraft => kind == ModuleKind.craft;
  final List<PipelineCommand> commands;
  final Map<String, Port> outputs;
  final Set<String> assembly;
  Map<String, dynamic> toJson() => {
    'id': id,
    'cell': [cell.x, cell.y],
    'kind': kind.name,
    'width': width,
    'height': height,
    'color': color,
    'blueprint': blueprintId,
    'commands': commands.map((c) => c.toJson()).toList(),
    'outputs': outputs.map((k, v) => MapEntry(k, v.name)),
    'assembly': assembly.toList(),
  };
  factory PipelineNode.fromJson(Map<String, dynamic> j) => PipelineNode(
    id: j['id'] as String,
    cell: (x: j['cell'][0] as int, y: j['cell'][1] as int),
    kind: ModuleKind.values.byName(j['kind'] as String),
    width: j['width'] as int,
    height: j['height'] as int,
    color: j['color'] as int,
    blueprintId: j['blueprint'] as String,
    commands: (j['commands'] as List)
        .map(
          (c) => PipelineCommand.fromJson(Map<String, dynamic>.from(c as Map)),
        )
        .toList(),
    outputs: (j['outputs'] as Map).map(
      (k, v) => MapEntry(k as String, Port.values.byName(v as String)),
    ),
    assembly: Set<String>.from(j['assembly'] as List),
  );
}

/// A null destination is a border export unless [pending] marks a naked pipe.
class PipelineLink {
  const PipelineLink(this.from, this.port, this.to, {this.pending = false});
  final String from;
  final Port port;
  final String? to;
  final bool pending;
  Map<String, dynamic> toJson() => {
    'from': from,
    'port': port.name,
    'to': to,
    if (pending) 'pending': true,
  };
  factory PipelineLink.fromJson(Map<String, dynamic> j) => PipelineLink(
    j['from'] as String,
    Port.values.byName(j['port'] as String),
    j['to'] as String?,
    pending: j['pending'] as bool? ?? false,
  );
}

class PipelineDefinition {
  PipelineDefinition({
    this.name = 'Untitled pipeline',
    Set<Cell>? cells,
    List<PipelineNode>? nodes,
    List<PipelineLink>? links,
  }) : cells =
           cells ??
           {
             for (var y = 0; y < 3; y++)
               for (var x = 0; x < 3; x++) (x: x, y: y),
           },
       nodes = nodes ?? [],
       links = links ?? [];
  String name;
  final Set<Cell> cells;
  final List<PipelineNode> nodes;
  final List<PipelineLink> links;
  PipelineNode? node(String id) => nodes.where((n) => n.id == id).firstOrNull;
  PipelineNode? at(Cell cell) => nodes.where((n) => n.cell == cell).firstOrNull;
  Map<String, dynamic> toJson() => {
    'version': 1,
    'name': name,
    'cells': cells.map((c) => [c.x, c.y]).toList(),
    'nodes': nodes.map((n) => n.toJson()).toList(),
    'links': links.map((l) => l.toJson()).toList(),
  };
  factory PipelineDefinition.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1) {
      throw const FormatException('Unsupported pipeline version');
    }
    return PipelineDefinition(
      name: j['name'] as String,
      cells: (j['cells'] as List)
          .map((c) => (x: c[0] as int, y: c[1] as int))
          .toSet(),
      nodes: (j['nodes'] as List)
          .map(
            (n) => PipelineNode.fromJson(Map<String, dynamic>.from(n as Map)),
          )
          .toList(),
      links: (j['links'] as List)
          .map(
            (l) => PipelineLink.fromJson(Map<String, dynamic>.from(l as Map)),
          )
          .toList(),
    );
  }
  PipelineDefinition clone() => PipelineDefinition.fromJson(
    jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>,
  );
  String get revision => jsonEncode(toJson());
}

/// One physically connected piece, potentially composed of several folded faces.
/// Rigid placement is separate from material geometry and fold joints.
class PipelinePaper {
  const PipelinePaper({
    required this.id,
    required this.sheet,
    this.position = Offset.zero,
    this.rotation = 0,
  });
  final String id;
  final PapercutSheet sheet;
  final Offset position;
  final double rotation;
  Offset world(Offset p) =>
      Offset(
        p.dx * math.cos(rotation) - p.dy * math.sin(rotation),
        p.dx * math.sin(rotation) + p.dy * math.cos(rotation),
      ) +
      position;
  Offset local(Offset p) {
    final d = p - position;
    return Offset(
      d.dx * math.cos(rotation) + d.dy * math.sin(rotation),
      -d.dx * math.sin(rotation) + d.dy * math.cos(rotation),
    );
  }

  List<Offset> ring(PapercutPiece face, List<Offset> vertices) => shownRing(
    vertices,
    Offset.zero,
    sheet.folds,
    pieceId: face.id,
  ).map(world).toList();
  double get area => sheet.pieces.fold(
    0,
    (sum, p) =>
        sum +
        polygonSignedArea(p.vertices).abs() -
        p.holes.fold<double>(0, (s, h) => s + polygonSignedArea(h).abs()),
  );
  PipelinePaper placed(Offset offset, double angle) =>
      PipelinePaper(id: id, sheet: sheet, position: offset, rotation: angle);
}

/// Stable across VM sessions (unlike Object.hash), used with full signatures
/// for naming outputs; signatures remain available for inventory inspection.
String stableHash(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
