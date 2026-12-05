import 'dart:math' as math;
import 'dart:ui';
import 'package:vector_math/vector_math_64.dart';
import '../geometry/geometry.dart';
import '../rendering/mesh.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'model.dart';
import 'presentation.dart';

/// Batched, depth-tested face decorations. Cache by content; camera panning
/// does not re-upload unchanged marks. Zoom changes line shader widths without uploading endpoints.
class RoomGpuInk {
  final _cache = <String, (Object, Mesh)>{};
  List<Mesh> build(
    RoomBuilderController world,
    Camera camera,
    Size viewport,
    Set<String> visible, {
    RoomSurface? focus,
    List<Offset> stroke = const [],
    bool cutting = false,
  }) {
    final output = <Mesh>[];
    final used = <String>{};
    void add(
      String id,
      CraftPlane frame,
      List<List<Offset>> polygons,
      Color color, {
      double coverage = 1,
      double? lineWidth,
    }) {
      if (polygons.isEmpty) return;
      used.add(id);
      final lift = faceInkOffset(camera, frame);
      final key = (
        lift,
        frame.id,
        frame.origin.x,
        frame.origin.y,
        frame.origin.z,
        Object.hashAll(polygons.map(Object.hashAll)),
        color,
        coverage,
      );
      final old = _cache[id];
      if (old != null && old.$1 == key) {
        old.$2.gpuLineWidth = lineWidth;
        output.add(old.$2);
        return;
      }
      final vertices = <Vector3>[], faces = <List<int>>[];
      for (final polygon in polygons) {
        final offset = vertices.length;
        vertices.addAll(polygon.map((p) => frame.point(p, lift)));
        faces.add(List.generate(polygon.length, (i) => offset + i));
      }
      final mesh = Mesh(
        id: id,
        name: 'Face ink',
        gpuUnlit: true,
        gpuGuide: !id.startsWith('@ink/'),
        gpuLineWidth: lineWidth,
        geometry: Geometry(
          id: id,
          name: id,
          vertices: vertices,
          faces: faces,
          colorSeed: 0,
        ),
        material: MaterialModel(
          color: color,
          opacity: coverage,
          doubleSided: true,
          strokeEdges: false,
        ),
      );
      _cache[id] = (key, mesh);
      output.add(mesh);
    }

    double pixel(CraftPlane f) {
      final a = camera.projectToScreen(f.origin, viewport);
      final b = camera.projectToScreen(f.point(const Offset(1, 0)), viewport);
      return 1 / math.max(1, a == null || b == null ? 100 : (b - a).distance);
    }

    final byFace = <String, List<FaceMark>>{};
    for (final mark in world.marks.where((m) => !m.cut)) {
      final key = '${mark.room}/${mark.face}';
      if (visible.contains(key)) byFace.putIfAbsent(key, () => []).add(mark);
    }
    for (final marks in byFace.values) {
      final s = world.surface(marks.first.room, marks.first.face);
      if (s == null) continue;
      add(
        '@ink/${s.owner}/${s.key}',
        s.frame,
        [
          for (final mark in marks)
            for (var i = 1; i < mark.points.length; i++)
              for (final (a, b) in intactSegments(
                mark.points[i - 1],
                mark.points[i],
                s.regions,
              ))
                [a, b],
        ],
        const Color(0xff686052),
        lineWidth: pixel(s.frame) * 2,
      );
    }
    if (focus != null) {
      final s = focus,
          f = s.frame,
          spacing = faceSpacing(camera, viewport, focus.frame);
      final b = f.region.bounds, unit = pixel(f);
      List<Offset> disc(Offset at, double radius) => [
        for (var i = 0; i < 12; i++)
          at +
              Offset(math.cos(i * math.pi / 6), math.sin(i * math.pi / 6)) *
                  radius,
      ];
      add('@grid/${s.owner}/${s.key}', f, [
        for (
          var x = (b.left / spacing).ceil() * spacing;
          x <= b.right + geometryEpsilon;
          x += spacing
        )
          for (
            var y = (b.top / spacing).ceil() * spacing;
            y <= b.bottom + geometryEpsilon;
            y += spacing
          )
            if (s.regions.any((r) => r.contains(Offset(x, y))))
              disc(Offset(x, y), unit * 1.7),
      ], const Color(0xff726e65));
      add('@vertices/${s.owner}/${s.key}', f, [
        for (final p in f.region.outer)
          if (s.regions.any((r) => r.contains(p))) disc(p, unit * 2.5),
      ], roomAccent);
      add(
        '@stroke',
        f,
        [
          for (var i = 1; i < stroke.length; i++)
            for (final (a, b) in intactSegments(
              stroke[i - 1],
              stroke[i],
              s.regions,
            ))
              [a, b],
        ],
        roomAccent,
        lineWidth: unit * 3,
      );
      if (cutting) {
        final region = contourCut(stroke, f.region, spacing);
        if (region != null) {
          add(
            '@cut',
            f,
            [for (final r in region.clipTo(s.regions)) ...r.triangles],
            roomAccent,
            coverage: .25,
          );
        }
      }
    }
    _cache.removeWhere((id, _) => !used.contains(id));
    return output;
  }
}
