import 'dart:math' as math;
import 'dart:ui';

import 'package:vector_math/vector_math_64.dart';

import '../room_builder/furniture_parts.dart';
import '../room_builder/model.dart';
import 'geometry.dart';
import 'fused_geometry.dart';

enum UnfoldCraft {
  pillow('Pillow', RoomItem.pillow),
  table('Table', RoomItem.desk),
  fusedTable('fused_table', RoomItem.desk, fused: true),
  chair('Chair', RoomItem.chair),
  fusedChair('fused_chair', RoomItem.chair, fused: true),
  bed('Bed', RoomItem.bed),
  fusedBed('fused_bed', RoomItem.bed, fused: true);

  const UnfoldCraft(this.label, this.item, {this.fused = false});
  final String label;
  final RoomItem item;
  final bool fused;
}

class SourceFace {
  SourceFace(this.id, this.part, List<Vector3> vertices)
    : vertices = List.unmodifiable(vertices);
  final String id, part;
  final List<Vector3> vertices;
  Vector3 get center =>
      vertices.reduce((a, b) => a + b) / vertices.length.toDouble();
  Vector3 get normal =>
      (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]).normalized();
}

/// Uses the game's furniture dimensions and named parts, without mutating them.
/// Original crafts keep separate parts; fused crafts use their exterior union.
class UnfoldModel {
  UnfoldModel(this.craft, this.faces);
  final UnfoldCraft craft;
  final List<SourceFace> faces;
  late final byId = {for (final f in faces) f.id: f};

  factory UnfoldModel.furniture(UnfoldCraft craft) {
    final size = craft.item.size;
    final region = Region(rectangle(size.width, size.height).outer);
    final entity = RoomEntity(
      craft.item,
      CraftObject(
        id: 'unfold',
        planeId: 'floor',
        kind: CraftKind.solidVolume,
        region: region,
      ),
      CraftPlane(
        id: 'floor',
        origin: Vector3.zero(),
        u: Vector3(1, 0, 0),
        v: Vector3(0, 1, 0),
        region: region,
        grids: const [],
      ),
    );
    final faces = <SourceFace>[];
    final boxes = <CraftBox>[];
    for (final part in furnitureParts(entity)) {
      final ring = part.region.outer;
      final bottom = [
        for (final p in ring) Vector3(p.dx * 100, p.dy * 100, part.base * 100),
      ];
      final top = [
        for (final p in ring)
          Vector3(p.dx * 100, p.dy * 100, (part.base + part.height) * 100),
      ];
      if (craft.fused) {
        boxes.add((
          min: Vector3(
            bottom.map((v) => v.x).reduce(math.min),
            bottom.map((v) => v.y).reduce(math.min),
            bottom.first.z,
          ),
          max: Vector3(
            top.map((v) => v.x).reduce(math.max),
            top.map((v) => v.y).reduce(math.max),
            top.first.z,
          ),
        ));
        continue;
      }
      void add(String name, List<Vector3> points) =>
          faces.add(SourceFace('${part.id}/$name', part.id, points));
      add('top', top);
      add('bottom', bottom.reversed.toList());
      for (var i = 0; i < ring.length; i++) {
        final j = (i + 1) % ring.length;
        add('side-$i', [bottom[i], bottom[j], top[j], top[i]]);
      }
    }
    if (craft.fused) {
      final shell = fuseBoxSurfaces(boxes);
      return UnfoldModel(craft, [
        for (var i = 0; i < shell.length; i++)
          SourceFace('${craft.label}/$i', craft.label, shell[i]),
      ]);
    }
    return UnfoldModel(craft, faces);
  }

  late final Vector3 center = (min + max) / 2;
  late final Vector3 centroid =
      faces.expand((f) => f.vertices).reduce((a, b) => a + b) /
      faces.fold<int>(0, (n, f) => n + f.vertices.length).toDouble();
  late final Vector3 min = Vector3(
    faces.expand((f) => f.vertices).map((p) => p.x).reduce(math.min),
    faces.expand((f) => f.vertices).map((p) => p.y).reduce(math.min),
    faces.expand((f) => f.vertices).map((p) => p.z).reduce(math.min),
  );
  late final Vector3 max = Vector3(
    faces.expand((f) => f.vertices).map((p) => p.x).reduce(math.max),
    faces.expand((f) => f.vertices).map((p) => p.y).reduce(math.max),
    faces.expand((f) => f.vertices).map((p) => p.z).reduce(math.max),
  );
}

class FlatFace {
  FlatFace(this.id, List<Offset> ring) : ring = List.unmodifiable(ring);
  final String id;

  /// Vertex order matches the source face, even after reflection.
  final List<Offset> ring;
}

class NetHinge {
  const NetHinge(this.a, this.b, this.edgeA, this.edgeB);
  final String a, b;
  final int edgeA, edgeB;
}

class UnfoldPattern {
  UnfoldPattern(List<FlatFace> faces, List<NetHinge> hinges)
    : faces = List.unmodifiable(faces),
      hinges = List.unmodifiable(hinges);
  final List<FlatFace> faces;
  final List<NetHinge> hinges;
  Rect get bounds => boundsOf(faces.expand((f) => f.ring));
  Iterable<CutSegment> get cuts sync* {
    for (final face in faces) {
      for (var e = 0; e < face.ring.length; e++) {
        if (hinges.any(
          (h) =>
              (h.a == face.id && h.edgeA == e) ||
              (h.b == face.id && h.edgeB == e),
        )) {
          continue;
        }
        yield CutSegment(face.ring[e], face.ring[(e + 1) % face.ring.length]);
      }
    }
  }

  UnfoldPattern transformed(Offset Function(Offset) transform) => UnfoldPattern(
    [for (final f in faces) FlatFace(f.id, f.ring.map(transform).toList())],
    hinges,
  );
}

class PaperPiece {
  PaperPiece({
    required this.id,
    required List<UnfoldPattern> layers,
    this.position = Offset.zero,
    this.turns = 0,
    this.mirrored = false,
  }) : layers = List.unmodifiable(layers);
  final int id;
  final List<UnfoldPattern> layers;
  final Offset position;
  final int turns;
  final bool mirrored;
  int get count => layers.length;
  Offset transform(Offset p) {
    final x = mirrored ? -p.dx : p.dx, a = turns * math.pi / 12;
    return position +
        Offset(
          x * math.cos(a) - p.dy * math.sin(a),
          x * math.sin(a) + p.dy * math.cos(a),
        );
  }

  Offset inverse(Offset p) {
    final v = p - position, a = -turns * math.pi / 12;
    final x = v.dx * math.cos(a) - v.dy * math.sin(a);
    return Offset(mirrored ? -x : x, v.dx * math.sin(a) + v.dy * math.cos(a));
  }

  Iterable<List<Offset>> get rings =>
      layers.first.faces.map((f) => f.ring.map(transform).toList());
  Iterable<CutSegment> get cuts =>
      layers.first.cuts.map((s) => CutSegment(transform(s.a), transform(s.b)));
  Rect get bounds => boundsOf(rings.expand((r) => r));

  /// Keep the rotation pivot on the remaining material after splitting a net.
  PaperPiece centered() {
    final center = layers.first.bounds.center;
    if (center.distance < unfoldEpsilon) return this;
    return copyWith(
      layers: [
        for (final layer in layers) layer.transformed((p) => p - center),
      ],
      position: transform(center),
    );
  }

  PaperPiece copyWith({
    List<UnfoldPattern>? layers,
    Offset? position,
    int? turns,
    bool? mirrored,
  }) => PaperPiece(
    id: id,
    layers: layers ?? this.layers,
    position: position ?? this.position,
    turns: turns ?? this.turns,
    mirrored: mirrored ?? this.mirrored,
  );
}

class PaperStock {
  PaperStock(this.count, this.pieces);
  final int count;
  final List<PaperPiece> pieces;
  Rect get bounds => boundsOf(pieces.expand((p) => p.rings.expand((r) => r)));
}

List<PaperStock> paperStocks(List<PaperPiece> pieces) => [
  for (var count = 1; count <= 4; count++)
    if (pieces.any((p) => p.count == count))
      PaperStock(count, pieces.where((p) => p.count == count).toList()),
];

/// Distinct layer counts occupy separate rectangular sheets, including their
/// unused space. Touching sheet boundaries are allowed; positive area is not.
Set<int> overlappingStockIds(List<PaperPiece> pieces) {
  final stocks = paperStocks(pieces), invalid = <int>{};
  for (var i = 0; i < stocks.length; i++) {
    for (var j = i + 1; j < stocks.length; j++) {
      final contact = stocks[i].bounds.intersect(stocks[j].bounds);
      if (contact.width > unfoldEpsilon && contact.height > unfoldEpsilon) {
        invalid.addAll(
          [...stocks[i].pieces, ...stocks[j].pieces].map((p) => p.id),
        );
      }
    }
  }
  return invalid;
}

class CraftScore {
  const CraftScore({
    required this.paper,
    required this.cutLength,
    required this.straightCuts,
    required this.pieces,
  });
  final double paper, cutLength;
  final int straightCuts, pieces;
  double get cost => cutLength + straightCuts * 2 + paper * .05 + pieces * 12;

  factory CraftScore.measure(List<PaperPiece> pieces) {
    double paper = 0, length = 0;
    var lines = 0;
    for (final stock in paperStocks(pieces)) {
      final group = stock.pieces, bounds = stock.bounds;
      paper += bounds.width * bounds.height * stock.count;
      final cuts = mergeCuts(group.expand((p) => p.cuts));
      length += cuts.fold(0.0, (sum, s) => sum + s.length);
      lines += cuts.length;
    }
    return CraftScore(
      paper: paper,
      cutLength: length,
      straightCuts: lines,
      pieces: pieces.fold(0, (sum, p) => sum + p.count),
    );
  }
}
