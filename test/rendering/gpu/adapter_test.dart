import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:flatmates/geometry/geometry.dart';
import 'package:flatmates/rendering/gpu/geometry_adapter.dart';
import 'package:flatmates/rendering/gpu/camera_adapter.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
  test('concave faces triangulate on vertical and horizontal planes', () {
    for (final vertical in [true, false]) {
      final outline = [
        const Offset(0, 0),
        const Offset(2, 0),
        const Offset(2, 1),
        const Offset(1, 1),
        const Offset(1, 2),
        const Offset(0, 2),
      ];
      final geometry = Geometry(
        id: 'concave',
        name: 'concave',
        colorSeed: 0,
        vertices: [
          for (final p in outline)
            vertical ? Vector3(p.dx, p.dy, 0) : Vector3(p.dx, 0, p.dy),
        ],
        faces: [List.generate(6, (i) => i)],
      );
      final packed = packGeometry(geometry);
      expect(packed.triangles, 4);
      var area = 0.0;
      for (var i = 0; i < packed.indices.length; i += 3) {
        final a = geometry.vertices[packed.indices[i]],
            b = geometry.vertices[packed.indices[i + 1]],
            c = geometry.vertices[packed.indices[i + 2]];
        area += (b - a).cross(c - a).length / 2;
      }
      expect(area, closeTo(3, 1e-6));
    }
  });
  for (final projection in ProjectionType.values) {
    test('${projection.name} GPU camera preserves screen coordinates', () {
      final source = Camera(
        name: 'test',
        position: Vector3(3, 4, 5),
        target: Vector3(.75, 0, -.75),
        projection: projection,
        orthographicScale: 2.3,
      );
      final target = gpuCamera(source);
      for (final size in [const Size(390, 844), const Size(844, 390)]) {
        for (final p in [
          Vector3.zero(),
          Vector3(1, 0, -1),
          Vector3(.5, .7, -.3),
        ]) {
          final a = source.projectToScreen(p, size)!;
          final b = target.worldToScreen(vm.Vector3(p.x, p.y, p.z), size)!;
          expect((a - b).distance, lessThan(.001));
        }
      }
    });
  }
}
