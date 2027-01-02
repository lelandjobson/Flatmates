import 'dart:convert';
import 'package:vector_math/vector_math_64.dart';
import 'geometry.dart';
import 'math2.dart';

class CraftRef {
  const CraftRef(this.id, this.revision);
  final String id;
  final int revision;
  String get key => '$id@$revision';
  Map<String, dynamic> toJson() => {'id': id, 'revision': revision};
  factory CraftRef.fromJson(dynamic j) => CraftRef(j['id'], j['revision']);
}

class PaperDefinition {
  const PaperDefinition(this.id, this.width, this.height, this.grid);
  final String id;
  final double width, height, grid;
  static const standard = PaperDefinition('standard', 100, 100, 5);
}

class NetFace {
  NetFace(this.id, this.polygon);
  final String id;
  final Polygon2 polygon;
  factory NetFace.fromJson(dynamic j) =>
      NetFace(j['id'], Polygon2.fromJson(j['polygon']));
  Map<String, dynamic> toJson() => {'id': id, 'polygon': polygon.toJson()};
}

class NetHinge {
  NetHinge(this.id, this.parent, this.child, this.a, this.b, this.angle);
  final String id, parent, child;
  final Point2 a, b;
  final double angle;
  factory NetHinge.fromJson(dynamic j) => NetHinge(
    j['id'],
    j['parent'],
    j['child'],
    decodePoints([j['a']]).single,
    decodePoints([j['b']]).single,
    (j['angle'] as num).toDouble(),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'parent': parent,
    'child': child,
    'a': [a.dx, a.dy],
    'b': [b.dx, b.dy],
    'angle': angle,
  };
}

class NetDefinition {
  NetDefinition(this.faces, this.hinges, this.outline, this.dimensions);
  final List<NetFace> faces;
  final List<NetHinge> hinges;
  final Polygon2 outline;
  final List<double>? dimensions;
  factory NetDefinition.fromJson(dynamic j) => NetDefinition(
    [for (final f in j['faces']) NetFace.fromJson(f)],
    [for (final h in j['hinges']) NetHinge.fromJson(h)],
    Polygon2.fromJson(j['outline']),
    j['dimensions'] == null
        ? null
        : [for (final x in j['dimensions']) (x as num).toDouble()],
  );

  List<NetHinge> get order {
    final byChild = {for (final h in hinges) h.child: h};
    int depth(NetHinge h) =>
        byChild[h.parent] == null ? 1 : 1 + depth(byChild[h.parent]!);
    return [...hinges]..sort((a, b) {
      final d = depth(b).compareTo(depth(a));
      return d == 0 ? hinges.indexOf(a).compareTo(hinges.indexOf(b)) : d;
    });
  }

  Map<String, Matrix4> pose(double progress) {
    final sequence = order, byChild = {for (final h in hinges) h.child: h};
    final result = <String, Matrix4>{};
    Matrix4 visit(String id) {
      if (result.containsKey(id)) return result[id]!;
      final h = byChild[id];
      if (h == null) return result[id] = Matrix4.identity();
      final phase =
          (progress.clamp(0, 1) * sequence.length - sequence.indexOf(h)).clamp(
            0.0,
            1.0,
          );
      final axis = Vector3(h.b.dx - h.a.dx, h.b.dy - h.a.dy, 0)..normalize();
      final rotation = Matrix4.identity()
        ..setRotation(
          Quaternion.axisAngle(axis, h.angle * phase).asRotationMatrix(),
        );
      final local = Matrix4.identity()
        ..translateByDouble(h.a.dx, h.a.dy, 0, 1)
        ..multiply(rotation)
        ..translateByDouble(-h.a.dx, -h.a.dy, 0, 1);
      return result[id] = visit(h.parent) * local;
    }

    for (final f in faces) {
      visit(f.id);
    }
    return result;
  }
}

/// Metadata remains cheap. Geometry is decoded only when a definition is used.
class ContentDefinition {
  ContentDefinition(this.metadata, this._loader);
  final Map<String, dynamic> metadata;
  final String Function() _loader;
  Map<String, dynamic>? _body;
  Map<String, dynamic> get body =>
      _body ??= jsonDecode(_loader()) as Map<String, dynamic>;
  String get id => metadata['id'];
  int get revision => metadata['revision'];
  CraftRef get ref => CraftRef(id, revision);
  bool get isPart => metadata['kind'] == 'part';
  late final NetDefinition? net = body['net'] == null
      ? null
      : NetDefinition.fromJson(body['net']);
  late final List<Map<String, dynamic>> slots = [
    for (final s in metadata['slots'] ?? []) Map<String, dynamic>.from(s),
  ];
  late final Map<String, dynamic> room = Map<String, dynamic>.unmodifiable(
    metadata['room'],
  );
  late final List<Map<String, dynamic>> presentation = [
    for (final m in body['presentation']) Map<String, dynamic>.from(m),
  ];
  bool get geometryLoaded => _body != null;
}

class ContentRegistry {
  ContentRegistry(Iterable<ContentDefinition> definitions) {
    for (final d in definitions) {
      register(d);
    }
  }

  /// Append a compiled revision. Replacing an existing identity is forbidden.
  void register(ContentDefinition d) {
    if (_versions.containsKey(d.ref.key)) {
      throw FormatException('Duplicate ${d.ref.key}');
    }
    _versions[d.ref.key] = d;
    if (d.metadata['published'] != false &&
        (latest[d.id]?.revision ?? 0) < d.revision) {
      latest[d.id] = d;
    }
  }

  final _versions = <String, ContentDefinition>{};
  final latest = <String, ContentDefinition>{};
  Iterable<ContentDefinition> get versions => _versions.values;
  ContentDefinition resolve(CraftRef ref) =>
      _versions[ref.key] ??
      (throw FormatException('Missing content ${ref.key}'));
  List<String> materialPaths(CraftRef ref) {
    final d = resolve(ref);
    if (d.isPart) return ['body'];
    return [
      for (final slot in d.slots)
        for (final child in materialPaths(CraftRef.fromJson(slot['part'])))
          child == 'body' ? '${slot['id']}' : '${slot['id']}/$child',
    ];
  }
}
