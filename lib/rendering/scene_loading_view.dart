import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3, Matrix4;
import '../geometry/prefabs/prefab_factory.dart';
import '../tiles/tiles.dart';
import '../gameplay/friends/friend_instance.dart' show kCubeboyFriend;

/// Canvas-only Cubeboy: loading never depends on the GPU being initialized.
class SceneLoadingView extends StatefulWidget {
  const SceneLoadingView({super.key});
  @override
  State<SceneLoadingView> createState() => _SceneLoadingViewState();
}

class _SceneLoadingViewState extends State<SceneLoadingView>
    with SingleTickerProviderStateMixin {
  late final spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      spin.stop();
      spin.value = .12;
    } else if (!spin.isAnimating) {
      spin.repeat();
    }
  }

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xff202323),
    child: Semantics(
      label: 'Loading room',
      liveRegion: true,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              child: CustomPaint(
                key: const Key('loading-friend-cube'),
                size: const Size(132, 132),
                painter: _LoadingCube(spin),
              ),
            ),
            const Text(
              'Loading',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LoadingCube extends CustomPainter {
  _LoadingCube(this.spin) : super(repaint: spin);
  final Animation<double> spin;
  static final cube = buildGeometry(
    GeometryFeature(
      id: 'loading-cubeboy',
      geometry: GeometryPrefabs.cube,
      scale: 1 / 120,
    ),
    colorSeed: 7,
  );
  @override
  void paint(Canvas canvas, Size size) {
    final angle = spin.value * math.pi * 2;
    final rotation = Matrix4.identity()
      ..rotateX(.4)
      ..rotateY(angle + .6);
    final origin = Offset(size.width / 2, size.height / 2 - 4);
    final scale = size.width * .52;
    Offset project(Vector3 v) => origin + Offset(v.x, -v.y) * scale;
    final vertices = [for (final v in cube.vertices) rotation.transformed3(v)];
    final faces = cube.faces.toList()
      ..sort(
        (a, b) => a
            .fold<double>(0, (sum, i) => sum + vertices[i].z)
            .compareTo(b.fold<double>(0, (sum, i) => sum + vertices[i].z)),
      );
    canvas.save();
    canvas.translate(size.width / 2, size.height * .84);
    canvas.scale(1, .25);
    canvas.drawCircle(
      Offset.zero,
      size.width * .36,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, size.width * .36, [
          Colors.black38,
          Colors.transparent,
        ]),
    );
    canvas.restore();
    for (final face in faces) {
      final a = vertices[face[0]], b = vertices[face[1]], c = vertices[face[2]];
      final n = (b - a).cross(c - a).normalized();
      if (n.z <= 0) continue;
      final shade = (.74 + .2 * n.y + .08 * n.z).clamp(.5, 1.0);
      final color = Color.lerp(Colors.black, kCubeboyFriend.color, shade)!;
      canvas.drawPath(
        Path()..addPolygon([for (final i in face) project(vertices[i])], true),
        Paint()..color = color,
      );
    }
    // Eyes rotate with the front face, rather than floating over the cube.
    if (rotation.transformed3(Vector3(0, 0, 1)).z > 0) {
      void patch(
        double x,
        double y,
        double w,
        double h,
        Color color,
        double z,
      ) {
        canvas.drawPath(
          Path()..addPolygon([
            for (final p in [
              Vector3(x, y, z),
              Vector3(x + w, y, z),
              Vector3(x + w, y + h, z),
              Vector3(x, y + h, z),
            ])
              project(rotation.transformed3(p)),
          ], true),
          Paint()..color = color,
        );
      }

      for (final x in [-.28, .1]) {
        patch(x, -.02, .18, .24, Colors.white, .502);
        patch(x + .06, .03, .08, .13, const Color(0xff202323), .504);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LoadingCube oldDelegate) =>
      oldDelegate.spin != spin;
}
