import 'dart:convert';
import 'dart:math' as math;
import 'definition.dart';
import 'geometry.dart';
import 'math2.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4, Vector3;

/// Authoring-only compiler. Runtime consumes its validated, immutable output.
class ContentCompiler {
  final compiled = <String, Map<String, dynamic>>{};
  final _visiting = <String>{};
  Map<String, Map<String, dynamic>> compile(
    List<Map<String, dynamic>> sources,
  ) {
    final index = <String, Map<String, dynamic>>{};
    for (final s in sources) {
      final key = '${s['id']}@${s['revision']}';
      if (index.containsKey(key)) throw FormatException('Duplicate $key');
      index[key] = s;
    }
    Map<String, dynamic> visit(String key) {
      if (compiled.containsKey(key)) return compiled[key]!;
      if (!_visiting.add(key)) throw FormatException('Assembly cycle: $key');
      final source = index[key];
      if (source == null) throw FormatException('Missing reference: $key');
      final s = jsonDecode(jsonEncode(source)) as Map<String, dynamic>;
      void require(bool ok, String error) {
        if (!ok) throw FormatException('$key: $error');
      }

      require(s['schema'] == 1, 'unsupported schema');
      require(
        s['id'] is String &&
            RegExp(r'^[A-Za-z][A-Za-z0-9_-]*$').hasMatch(s['id']),
        'invalid id',
      );
      require(s['revision'] is int && s['revision'] > 0, 'invalid revision');
      require(
        s['label'] is String && s['shortName'] is String,
        'missing labels',
      );
      require(['part', 'assembly'].contains(s['kind']), 'invalid kind');
      final workSize = s['workSize'] ?? 0;
      require(
        workSize is int && workSize >= 0 && workSize <= 3,
        'workSize must be 0–3',
      );
      require(
        s['published'] == null || s['published'] is bool,
        'invalid publication state',
      );
      require(
        s['readingEnergyCost'] == null ||
            (s['readingEnergyCost'] is num &&
                s['readingEnergyCost'].isFinite &&
                s['readingEnergyCost'] >= 0),
        'invalid reading cost',
      );

      final room = s['room'] as Map;
      require(
        room['roles'] == null ||
            (room['roles'] is List &&
                (room['roles'] as List).every((r) => r is String)),
        'invalid room roles',
      );
      require(
        room['activity'] == null ||
            ['work', 'rest', 'play'].contains(room['activity']),
        'invalid assignment activity',
      );
      for (final field in ['collisionHeight', 'quality']) {
        require(
          room[field] == null ||
              (room[field] is num && room[field].isFinite && room[field] >= 0),
          'invalid $field',
        );
      }
      for (final field in ['throughput', 'restBenefit']) {
        require(
          room[field] == null || (room[field] is int && room[field] > 0),
          'invalid $field',
        );
      }

      require(
        ['furniture', 'carpet'].contains(room['category']),
        'invalid room category',
      );
      require(
        (room['size'] as List).length == 2 &&
            (room['size'] as List).every(
              (v) => v is num && v.isFinite && v > 0,
            ),
        'invalid room size',
      );
      require(
        room['height'] is num && room['height'].isFinite && room['height'] >= 0,
        'invalid room height',
      );
      final slots = (s['slots'] ?? []) as List;
      final slotIds = <String>{};
      for (final slot in slots) {
        require(
          slot['id'] is String &&
              RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(slot['id']) &&
              slotIds.add(slot['id']),
          'duplicate slot',
        );
        visit(CraftRef.fromJson(slot['part']).key);
      }
      if (s['kind'] == 'part') {
        require(slots.isEmpty, 'parts cannot have assembly slots');
        s['net'] = expandNet(Map<String, dynamic>.from(s['net']));
        final net = NetDefinition.fromJson(s['net']);
        validateNet(net, key);
        if (s['legacy'] != true) {
          final grid = (s['grid'] as num? ?? 5).toDouble();
          require(grid > 0 && grid.isFinite, 'invalid authoring grid');
          require(
            net.faces
                .expand((f) => f.polygon.rings)
                .expand((r) => r)
                .every(
                  (p) =>
                      (p.dx / grid - (p.dx / grid).round()).abs() <
                          geometryEpsilon &&
                      (p.dy / grid - (p.dy / grid).round()).abs() <
                          geometryEpsilon,
                ),
            'face vertices must use the authoring grid',
          );
        }
      } else {
        require(
          slots.isNotEmpty && s['net'] == null,
          'assembly requires slots and no net',
        );
      }
      if (s['presentation'] == null) {
        s['presentation'] = [
          for (final slot in slots)
            ...expandPresentation(
              slot,
              compiled[CraftRef.fromJson(slot['part']).key]!,
            ),
        ];
      }
      final meshes = s['presentation'] as List;
      require(meshes.isNotEmpty, 'missing presentation');
      final ids = <String>{};
      List<String> leafPaths(Map<String, dynamic> d) => d['kind'] == 'part'
          ? ['body']
          : [
              for (final slot in d['slots'])
                for (final leaf in leafPaths(
                  compiled[CraftRef.fromJson(slot['part']).key]!,
                ))
                  leaf == 'body' ? slot['id'] as String : '${slot['id']}/$leaf',
            ];
      final paths = leafPaths(s).toSet();
      for (final mesh in meshes) {
        require(
          mesh['id'] is String && ids.add(mesh['id']),
          'duplicate presentation id',
        );
        // Decorative surfaces share their component's material identity.
        mesh['component'] ??= paths.contains(mesh['id']) ? mesh['id'] : 'body';
        require(
          paths.contains(mesh['component']),
          'presentation has unknown component ${mesh['component']}',
        );
        if (mesh['region'] != null) {
          final polygon = Polygon2.fromJson(
            Map<String, dynamic>.from(mesh['region']),
          );
          require(
            finitePolygon(polygon) && polygon.valid,
            'invalid presentation polygon',
          );
          require(
            mesh['base'] is num &&
                mesh['base'].isFinite &&
                mesh['height'] is num &&
                mesh['height'].isFinite &&
                mesh['height'] > 0,
            'invalid prism',
          );
        } else {
          final vertices = mesh['vertices'] as List;
          require(
            vertices.length >= 3 &&
                vertices.every(
                  (v) =>
                      (v as List).length == 3 &&
                      v.every((n) => n is num && n.isFinite),
                ),
            'invalid mesh vertices',
          );
          require(
            (mesh['faces'] as List).every(
              (f) =>
                  (f as List).length >= 3 &&
                  f.every((i) => i is int && i >= 0 && i < vertices.length),
            ),
            'invalid mesh faces',
          );
        }
      }
      require(
        paths.every((p) => meshes.any((m) => m['component'] == p)),
        'component has no presentation',
      );
      _visiting.remove(key);
      return compiled[key] = s;
    }

    for (final key in index.keys) {
      visit(key);
    }
    return compiled;
  }
}

Map<String, dynamic> expandNet(Map<String, dynamic> source) {
  if (source['template'] == null) return source;
  final d = (source['dimensions'] as List)
      .map((n) => (n as num).toDouble())
      .toList();
  if (d.length != 3 ||
      d.any((v) => !v.isFinite) ||
      d[0] <= 0 ||
      d[1] <= 0 ||
      d[2] < 0) {
    throw const FormatException('Invalid net dimensions');
  }
  final w = d[0], h = d[1], t = d[2];
  Polygon2 rect(double x, double y, double w, double h) => Polygon2([
    Point2(x, y),
    Point2(x + w, y),
    Point2(x + w, y + h),
    Point2(x, y + h),
  ]);
  final List<NetFace> faces;
  final hinges = <NetHinge>[];
  if (source['template'] == 'rectangle') {
    faces = [NetFace('front', rect(0, 0, w, h))];
  } else if (source['template'] == 'box' && t > 0) {
    faces = [
      NetFace('front', rect(t, t, w, h)),
      NetFace('left', rect(0, t, t, h)),
      NetFace('right', rect(w + t, t, t, h)),
      NetFace('top', rect(t, 0, w, t)),
      NetFace('bottom', rect(t, h + t, w, t)),
      NetFace('back', rect(t, h + 2 * t, w, h)),
    ];
    void hinge(String child, String parent, Point2 a, Point2 b, double sign) =>
        hinges.add(
          NetHinge('$parent-$child', parent, child, a, b, sign * math.pi / 2),
        );
    hinge('left', 'front', Point2(t, t), Point2(t, t + h), 1);
    hinge('right', 'front', Point2(t + w, t), Point2(t + w, t + h), -1);
    hinge('top', 'front', Point2(t, t), Point2(t + w, t), -1);
    hinge('bottom', 'front', Point2(t, t + h), Point2(t + w, t + h), 1);
    hinge('back', 'bottom', Point2(t, h + 2 * t), Point2(t + w, h + 2 * t), 1);
  } else {
    throw FormatException('Unknown net template ${source['template']}');
  }
  var outline = faces.first.polygon;
  for (final f in faces.skip(1)) {
    outline = outline.union(f.polygon).single;
  }
  return {
    'dimensions': d,
    'faces': faces.map((f) => f.toJson()).toList(),
    'hinges': hinges.map((h) => h.toJson()).toList(),
    'outline': outline.toJson(),
  };
}

void validateNet(NetDefinition net, String key) {
  Never fail(String s) => throw FormatException('$key: $s');
  if (net.faces.isEmpty || !finitePolygon(net.outline) || !net.outline.valid) {
    fail('invalid net outline');
  }
  final faces = <String, NetFace>{};
  for (final f in net.faces) {
    if (faces.containsKey(f.id) ||
        !finitePolygon(f.polygon) ||
        !f.polygon.valid) {
      fail('invalid or duplicate face ${f.id}');
    }
    faces[f.id] = f;
  }
  final parent = <String, String>{}, ids = <String>{};
  for (final h in net.hinges) {
    if (!ids.add(h.id) ||
        !faces.containsKey(h.parent) ||
        !faces.containsKey(h.child) ||
        parent.containsKey(h.child) ||
        !h.angle.isFinite ||
        near(h.a, h.b)) {
      fail('invalid hinge ${h.id}');
    }
    bool onBoundary(NetFace f) => f.polygon.rings
        .expand(edges)
        .any((e) => onSegment(h.a, e.$1, e.$2) && onSegment(h.b, e.$1, e.$2));
    if (!onBoundary(faces[h.parent]!) || !onBoundary(faces[h.child]!)) {
      fail('hinge ${h.id} is not a shared edge');
    }
    parent[h.child] = h.parent;
  }
  if (net.hinges.length != faces.length - 1) fail('fold graph must be a tree');
  for (final id in faces.keys) {
    final seen = <String>{};
    String? next = id;
    while (next != null) {
      if (!seen.add(next)) fail('fold graph cycle');
      next = parent[next];
    }
  }
  var union = net.faces.first.polygon;
  for (final f in net.faces.skip(1)) {
    if (net.faces
        .where((other) => other != f)
        .any((other) => f.polygon.overlaps(other.polygon))) {
      fail('flat faces overlap');
    }
    final merged = union.union(f.polygon);
    // Authored order need not be topological: union all faces through slab coverage below.
    if (merged.length == 1) union = merged.single;
  }
  final polygons = net.faces.map((f) => f.polygon).toList();
  final error = measure([
    net.outline,
    ...polygons,
  ], (p) => net.outline.contains(p) != polygons.any((f) => f.contains(p)));
  if (error > geometryEpsilon) fail('outline differs from face material');
}

bool finitePolygon(Polygon2 p) =>
    p.rings.expand((r) => r).every((v) => v.dx.isFinite && v.dy.isFinite);

/// Slots may reuse a nested component's mesh or explicitly replace its shape.
/// Matrices use column-major [x footprint, y footprint, z height] coordinates.
List<Map<String, dynamic>> expandPresentation(
  dynamic slot,
  Map<String, dynamic> child,
) {
  final meshes = slot['presentation'] ?? child['presentation'];
  final raw = slot['transform'];
  if (raw != null &&
      ((raw as List).length != 16 ||
          raw.any((v) => v is! num || !v.isFinite) ||
          raw[3] != 0 ||
          raw[7] != 0 ||
          raw[11] != 0 ||
          raw[15] != 1)) {
    throw const FormatException('Invalid slot affine transform');
  }
  final matrix = raw == null
      ? null
      : Matrix4.fromList([for (final n in raw) (n as num).toDouble()]);
  if (matrix != null && matrix.determinant().abs() < 1e-10) {
    throw const FormatException('Singular slot transform');
  }
  return [
    for (final original in meshes)
      (() {
        final m = Map<String, dynamic>.from(original);
        final component =
            m['component'] ?? (child['kind'] == 'part' ? 'body' : m['id']);
        m['id'] = m['id'] == 'body'
            ? '${slot['id']}'
            : '${slot['id']}/${m['id']}';
        m['component'] = component == 'body'
            ? '${slot['id']}'
            : '${slot['id']}/$component';
        if (matrix != null) {
          if (m['region'] != null) {
            final polygon = Polygon2.fromJson(
              Map<String, dynamic>.from(m.remove('region')),
            );
            final base = (m.remove('base') as num).toDouble(),
                height = (m.remove('height') as num).toDouble();
            final vertices = <List<double>>[], faces = <List<int>>[];
            void face(List<List<double>> points) {
              final start = vertices.length;
              vertices.addAll(points);
              faces.add([for (var i = 0; i < points.length; i++) start + i]);
            }

            for (final t in polygon.triangles) {
              face([
                for (final p in t.reversed) [p.dx, p.dy, base],
              ]);
              face([
                for (final p in t) [p.dx, p.dy, base + height],
              ]);
            }
            for (final (a, b) in polygon.rings.expand(edges)) {
              face([
                [a.dx, a.dy, base],
                [b.dx, b.dy, base],
                [b.dx, b.dy, base + height],
                [a.dx, a.dy, base + height],
              ]);
            }
            m['vertices'] = vertices;
            m['faces'] = faces;
          }
          m['vertices'] = [
            for (final v in m['vertices'])
              (() {
                final p = matrix.transformed3(
                  Vector3(
                    (v[0] as num).toDouble(),
                    (v[1] as num).toDouble(),
                    (v[2] as num).toDouble(),
                  ),
                );
                return [p.x, p.y, p.z];
              })(),
          ];
        }
        return m;
      })(),
  ];
}
