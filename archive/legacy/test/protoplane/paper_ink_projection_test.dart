import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/protoplane/paper_ink_projection.dart';
import 'package:flatmates/rendering/scene/camera.dart';

void main() {
  test('ink follows the paper plane, perspective and camera zoom', () {
    final plane = CraftPlane(
      id: 'paper',
      origin: Vector3(0, 1, 0),
      u: Vector3(1, 0, 0),
      v: Vector3(0, 0, -1),
      region: rectangle(1, 1),
      grids: const [],
    );
    final camera = Camera(
      name: 'ink',
      position: Vector3(2, 4, 5),
      target: Vector3(.5, 1, -.5),
    );
    const size = Size(800, 600);
    Offset ink(Offset p) {
      final result = paperInkTransform(
        plane,
        camera,
        size,
      ).transformed(Vector4(p.dx * paperInkUnits, p.dy * paperInkUnits, 0, 1));
      return Offset(result.x / result.w, result.y / result.w);
    }

    for (final p in [Offset.zero, const Offset(.5, .5), const Offset(1, 1)]) {
      expect(
        (ink(p) - camera.projectToScreen(plane.point(p), size)!).distance,
        lessThan(.00001),
      );
    }
    final width = (ink(const Offset(.02, 0)) - ink(Offset.zero)).distance;
    camera.setPosition(camera.target + (camera.position - camera.target) * .5);
    expect(
      (ink(const Offset(.02, 0)) - ink(Offset.zero)).distance,
      greaterThan(width * 1.5),
    );
  });
}
