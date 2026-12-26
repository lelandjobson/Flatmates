import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../room_builder/model.dart';
import '../room_builder/presentation.dart' show itemMeshes;
import 'catalog.dart';

/// The same fixed corner view is used on blueprints, loose items and inventory.
/// Cached projected faces avoid creating a live 3D scene for every small tile.
class CraftIcon extends StatelessWidget {
  const CraftIcon({
    super.key,
    required this.kind,
    this.colors = const ['white'],
    this.blueprint = false,
  });
  final String kind;
  final List<String> colors;
  final bool blueprint;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: CraftIconPainter(kind, colors: colors, blueprint: blueprint),
    child: const SizedBox.expand(),
  );
}

class _IconFace {
  _IconFace(this.points, this.depth, this.light, this.part);
  final List<Offset> points;
  final double depth, light;
  final int part;
}

class CraftIconPainter extends CustomPainter {
  CraftIconPainter(
    this.kind, {
    this.colors = const ['white'],
    this.blueprint = false,
  });
  final String kind;
  final List<String> colors;
  final bool blueprint;
  static final _cache = <String, List<_IconFace>>{};

  static List<_IconFace> _faces(String kind) {
    final definition = craftDefinitions[kind]!;
    final faces = <_IconFace>[];
    void add(List<Vector3> vertices, List<List<int>> indices, int part) {
      final center =
          vertices.fold<Vector3>(Vector3.zero(), (sum, p) => sum + p) /
          vertices.length.toDouble();
      for (final face in indices.where((f) => f.length >= 3)) {
        final vs = face.map((i) => vertices[i]).toList();
        final normal = (vs[1] - vs[0]).cross(vs[2] - vs[0]);
        if (normal.length2 < 1e-12) continue;
        normal.normalize();
        final faceCenter =
            vs.fold<Vector3>(Vector3.zero(), (sum, p) => sum + p) /
            vs.length.toDouble();
        if (normal.dot(faceCenter - center) < 0) normal.negate();
        if (normal.dot(Vector3(-1, 1, 1)) <= 1e-8) continue;
        faces.add(
          _IconFace(
            vs
                .map(
                  (p) => Offset(
                    (p.x + p.z) / math.sqrt2,
                    (-p.x + p.z) / math.sqrt(6) - p.y * math.sqrt(2 / 3),
                  ),
                )
                .toList(),
            vs.fold<double>(0, (v, p) => v - p.x + p.y + p.z) / vs.length,
            .52 + .36 * normal.y.abs() + .12 * normal.z.abs(),
            part,
          ),
        );
      }
    }

    if (definition.pattern) {
      final (w, h, d) = definition.dimensions!;
      // Legs stand along their long axis; panels, cushions and rugs lie flat.
      final height = kind == 'leg' ? h : math.max(d, .5);
      final depth = kind == 'leg' ? d : h;
      add(
        [
          Vector3(0, 0, 0),
          Vector3(w, 0, 0),
          Vector3(w, 0, -depth),
          Vector3(0, 0, -depth),
          Vector3(0, height, 0),
          Vector3(w, height, 0),
          Vector3(w, height, -depth),
          Vector3(0, height, -depth),
        ],
        const [
          [0, 1, 2, 3],
          [4, 7, 6, 5],
          [0, 4, 5, 1],
          [1, 5, 6, 2],
          [2, 6, 7, 3],
          [3, 7, 4, 0],
        ],
        0,
      );
    } else {
      final item = RoomItem.values.byName(kind);
      final entity = RoomEntity(
        item,
        CraftObject(
          id: 'icon-$kind',
          planeId: 'icon',
          kind: CraftKind.solidVolume,
          region: rectangle(item.size.width, item.size.height),
        ),
        groundFrame('icon'),
      );
      final meshes = itemMeshes(entity);
      for (final (i, mesh) in meshes.indexed) {
        add(
          mesh.geometry.vertices
              .map((p) => mesh.transformMatrix.transformed3(p))
              .toList(),
          mesh.geometry.faces,
          i,
        );
      }
    }
    faces.sort((a, b) => a.depth.compareTo(b.depth));
    return faces;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final definition = craftDefinitions[kind];
    if (definition == null || size.isEmpty) return;
    final base =
        paperColors[colors.isEmpty ? 'white' : colors.first] ?? Colors.white;
    if (blueprint) {
      final nets = definition.pattern
          ? [definition]
          : definition.inputs.keys
                .map((id) => craftDefinitions[id]!)
                .where((d) => d.pattern)
                .toList();
      for (final (i, net) in nets.indexed) {
        final box = Rect.fromLTWH(
          1 + i * 2,
          2 + i * 3,
          size.width * .44,
          size.height * .78,
        );
        final b = net.outline.bounds;
        final scale = math.min(box.width / b.width, box.height / b.height);
        final origin = box.center - b.center * scale;
        final path = Path()
          ..addPolygon(
            net.outline.outer.map((p) => origin + p * scale).toList(),
            true,
          );
        canvas.drawPath(path, Paint()..color = base.withValues(alpha: .12));
        canvas.drawPath(
          path,
          Paint()
            ..color = base.withValues(alpha: .65)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .8,
        );
      }
    }
    final faces = _cache.putIfAbsent(kind, () => _faces(kind));
    if (faces.isEmpty) return;
    final points = faces.expand((f) => f.points);
    final bounds = points
        .map((p) => Rect.fromLTWH(p.dx, p.dy, 0, 0))
        .reduce((a, b) => a.expandToInclude(b));
    final box = blueprint
        ? Rect.fromLTWH(
            size.width * .42,
            size.height * .12,
            size.width * .57,
            size.height * .86,
          )
        : (Offset.zero & size).deflate(2);
    final scale = math.min(
      box.width / bounds.width,
      box.height / bounds.height,
    );
    final origin = box.center - bounds.center * scale;
    for (final face in faces) {
      final color =
          paperColors[colors.isEmpty
              ? 'white'
              : colors[face.part % colors.length]] ??
          base;
      final path = Path()
        ..addPolygon(face.points.map((p) => origin + p * scale).toList(), true);
      canvas.drawPath(
        path,
        Paint()..color = Color.lerp(Colors.black, color, face.light)!,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = Colors.black.withValues(alpha: .25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .45
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(CraftIconPainter old) =>
      old.kind != kind ||
      old.blueprint != blueprint ||
      old.colors.join(',') != colors.join(',');
}
