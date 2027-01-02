import '../craft_content/component_geometry.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../room_builder/model.dart';
import '../room_builder/presentation.dart' show itemMeshes;
import 'catalog.dart';
import 'assembly_slots.dart';

/// The same fixed corner view is used on blueprints, loose items and inventory.
/// Cached projected faces avoid creating a live 3D scene for every small tile.
enum CraftIconSize { small, large }

class CraftIcon extends StatelessWidget {
  const CraftIcon({
    super.key,
    required this.kind,
    this.colors = const ['white'],
    this.blueprint = false,
    this.detail = CraftIconSize.large,
    this.style = CraftIconStyle.colored,
    this.contentRevision,
  });
  final String kind;
  final int? contentRevision;
  final List<String> colors;
  final bool blueprint;
  final CraftIconSize detail;
  final CraftIconStyle style;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: CraftIconPainter(
      kind,
      colors: colors,
      blueprint: blueprint,
      detail: detail,
      style: style,
      contentRevision: contentRevision,
    ),
    child: const SizedBox.expand(),
  );
}

class _IconFace {
  _IconFace(this.points, this.depth, this.light, this.part, this.visible);
  final List<Offset> points;
  final double depth, light;
  final int part;
  final bool visible;
}

class CraftIconPainter extends CustomPainter {
  CraftIconPainter(
    this.kind, {
    this.colors = const ['white'],
    this.blueprint = false,
    this.detail = CraftIconSize.large,
    this.style = CraftIconStyle.colored,
    this.contentRevision,
  });
  final String kind;
  final int? contentRevision;
  final List<String> colors;
  final bool blueprint;
  final CraftIconSize detail;
  final CraftIconStyle style;
  static final _cache = <String, List<_IconFace>>{};
  static final _boundsCache = <String, Rect>{};
  static final _silhouetteCache = <String, Path>{};
  static const silhouetteColor = Color(0xff999999);

  /// The actual silhouette bounds under the craft's configured preview camera.
  static Size projectedSize(String kind) =>
      _boundsFor(kind)?.size ?? const Size(1, 1);

  static Rect? _boundsFor(String kind, [int? contentRevision]) {
    if (!craftDefinitions.containsKey(kind)) return null;
    final faces = _cache.putIfAbsent(
      '$kind@${contentRevision ?? craftDefinitions[kind]!.revision}',
      () => _faces(kind, contentRevision),
    );
    if (faces.isEmpty) return null;
    return _boundsCache.putIfAbsent(
      '$kind@${contentRevision ?? craftDefinitions[kind]!.revision}',
      () => faces
          .expand((f) => f.points)
          .map((p) => Rect.fromLTWH(p.dx, p.dy, 0, 0))
          .reduce((a, b) => a.expandToInclude(b)),
    );
  }

  static List<_IconFace> _faces(String kind, [int? contentRevision]) {
    final definition = craftDefinition(kind, contentRevision);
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
        final visible =
            normal.dot(
              definition.iconView == CraftIconView.top
                  ? Vector3(0, 1, 0)
                  : Vector3(-1, 1, 1),
            ) >
            1e-8;
        faces.add(
          _IconFace(
            vs
                .map(
                  (p) => definition.iconView == CraftIconView.top
                      ? Offset(p.x, p.z)
                      : Offset(
                          (p.x + p.z) / math.sqrt2,
                          (-p.x + p.z) / math.sqrt(6) - p.y * math.sqrt(2 / 3),
                        ),
                )
                .toList(),
            vs.fold<double>(0, (v, p) => v - p.x + p.y + p.z) / vs.length,
            .52 + .36 * normal.y.abs() + .12 * normal.z.abs(),
            part,
            visible,
          ),
        );
      }
    }

    if (definition.pattern) {
      final geometry = foldedComponentGeometry(definition.content);
      add(geometry.vertices, geometry.faces, 0);
    } else {
      final item = RoomItem.craft(kind, contentRevision);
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
      for (final mesh in meshes) {
        add(
          mesh.geometry.vertices
              .map((p) => mesh.transformMatrix.transformed3(p))
              .toList(),
          mesh.geometry.faces,
          assemblyMaterialPaths(kind, contentRevision).indexOf(
            assemblyComponentPath(
              kind,
              mesh.id.substring(entity.id.length + 1),
              contentRevision,
            ),
          ),
        );
      }
    }
    faces.sort((a, b) => a.depth.compareTo(b.depth));
    return faces;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final definition = craftDefinitions.containsKey(kind)
        ? craftDefinition(kind, contentRevision)
        : null;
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
    final faces = _cache.putIfAbsent(
      '$kind@${contentRevision ?? craftDefinitions[kind]!.revision}',
      () => _faces(kind, contentRevision),
    );
    if (faces.isEmpty) return;
    final bounds = _boundsFor(kind, contentRevision)!;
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
    if (style == CraftIconStyle.silhouette) {
      final silhouette = _silhouetteCache.putIfAbsent(
        '$kind@${contentRevision ?? definition.revision}',
        () {
          final path = Path();
          for (final face in faces.where((face) => face.visible)) {
            path.addPolygon(face.points, true);
          }
          return path;
        },
      );
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      canvas.scale(scale);
      canvas.drawPath(silhouette, Paint()..color = silhouetteColor);
      canvas.restore();
      return;
    }
    final edges = <String>{};
    for (final face in faces) {
      if (style != CraftIconStyle.wireframe && !face.visible) continue;
      final color =
          paperColors[colors.isEmpty
              ? 'white'
              : colors[face.part < 0
                    ? 0
                    : face.part.clamp(0, colors.length - 1)]] ??
          base;
      final path = Path()
        ..addPolygon(face.points.map((p) => origin + p * scale).toList(), true);
      final ink = Paint()
        ..color = style == CraftIconStyle.colored
            ? Colors.black.withValues(alpha: .25)
            : Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = detail == CraftIconSize.small
            ? .8
            : style == CraftIconStyle.colored
            ? .45
            : .8
        ..strokeJoin = StrokeJoin.round;
      if (style == CraftIconStyle.wireframe) {
        // Transparent previews include back edges, drawing each projected edge once.
        String key(Offset p) =>
            '${(p.dx * 100000).round()},${(p.dy * 100000).round()}';
        for (var i = 0; i < face.points.length; i++) {
          final a = face.points[i],
              b = face.points[(i + 1) % face.points.length];
          final ka = key(a), kb = key(b);
          final edge = ka.compareTo(kb) < 0 ? '$ka/$kb' : '$kb/$ka';
          if (edges.add(edge)) {
            canvas.drawLine(origin + a * scale, origin + b * scale, ink);
          }
        }
      } else {
        canvas.drawPath(
          path,
          Paint()
            ..color = style == CraftIconStyle.whiteFaces
                ? Colors.white
                : Color.lerp(Colors.black, color, face.light)!,
        );
        canvas.drawPath(path, ink);
      }
    }
  }

  @override
  bool shouldRepaint(CraftIconPainter old) =>
      old.kind != kind ||
      old.contentRevision != contentRevision ||
      old.detail != detail ||
      old.style != style ||
      old.blueprint != blueprint ||
      old.colors.join(',') != colors.join(',');
}
