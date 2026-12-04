import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'wall_visibility.dart';
import 'package:flutter/material.dart';
import '../geometry/geometry.dart' show MaterialModel;
import '../protoplane/meshes.dart';
import '../protoplane/wall_reveal.dart';
import '../rendering/mesh.dart';
import '../rendering/scene/camera.dart';
import 'model.dart';
import 'controller.dart';

const roomBackground = Color(0xff202323);
const roomAccent = Color(0xffe9b975);
const roomWallColor = Color(0xffe8dfc6);
const roomFloorColor = Color(0xffccc8b7);

List<Mesh> itemMeshes(RoomEntity e, {double opacity = 1, Color? tint}) {
  final result = <Mesh>[];
  void box(String suffix, Rect rect, double base, double height) {
    result.add(
      Mesh(
        id: '${e.id}/$suffix',
        name: e.item.label,
        geometry: regionGeometry(
          '${e.id}/$suffix',
          e.frame,
          Region(
            rectangle(rect.width, rect.height, origin: rect.topLeft).outer
                .map(
                  (p) => rotatePlacementPoint(
                    p,
                    e.object.region.bounds.center,
                    e.quarterTurns,
                    e.alignment,
                  ),
                )
                .toList(),
          ),
          height,
          base: base,
        ),
        textureUp: e.frame.u,
        shadeEdges: true,
        material: MaterialModel(
          color: tint ?? const Color(0xffe8dfc6),
          doubleSided: true,
          opacity: opacity,
          strokeEdges: false,
        ),
      ),
    );
  }

  final footprint = e.object.region.bounds;
  final b = !e.item.isWallStructure && !e.item.isOpening
      ? Rect.fromCenter(
          center: footprint.center,
          width: e.item.size.width,
          height: e.item.size.height,
        )
      : footprint;
  final h = e.item.height;
  void legs(double height) {
    for (var x in [b.left, b.right - .035]) {
      for (var y in [b.top, b.bottom - .035]) {
        box('leg-$x-$y', Rect.fromLTWH(x, y, .035, .035), 0, height);
      }
    }
  }

  switch (e.item) {
    case RoomItem.desk:
      legs(h - .035);
      box('top', b, h - .035, .035);
    case RoomItem.chair:
      legs(.19);
      box('seat', b, .19, .035);
      box('back', Rect.fromLTWH(b.left, b.top, b.width, .025), .225, h - .225);
    case RoomItem.bed:
      legs(.1);
      box('mattress', b, .1, .12);
      box('head', Rect.fromLTWH(b.left, b.top, b.width, .025), .05, .3);
    case RoomItem.window:
      const w = .025;
      box('left', Rect.fromLTWH(b.left, b.top, w, b.height), 0, h);
      box('right', Rect.fromLTWH(b.right - w, b.top, w, b.height), 0, h);
      box('top', Rect.fromLTWH(b.left, b.top, b.width, w), 0, h);
      box('bottom', Rect.fromLTWH(b.left, b.bottom - w, b.width, w), 0, h);
      box(
        'middle',
        Rect.fromLTWH(b.center.dx - w / 2, b.top, w, b.height),
        0,
        h,
      );
    case RoomItem.door:
      box('left', Rect.fromLTWH(b.left, b.top, .025, b.height), 0, h);
      box('right', Rect.fromLTWH(b.right - .025, b.top, .025, b.height), 0, h);
      box(
        'lintel',
        Rect.fromLTWH(b.left, b.bottom - .025, b.width, .025),
        0,
        h,
      );
    default:
      box('body', b, 0, h);
  }
  return result;
}

double surfaceOpacity(
  RoomSurface s,
  RoomEntity e,
  Camera camera,
  double distance, {
  bool focused = false,
  bool preserveWalls = false,
  double fadeDistance = 5,
  Iterable<Vector3> revealTargets = const [],
}) {
  if (focused) return 1;
  if (s.key == 'roof') return 0;
  if (!s.wall || preserveWalls || fadeDistance <= 0) return 1;
  final obstruction = wallObstruction(
    s,
    camera,
    revealTargets,
    twoSided: e.item == RoomItem.partition,
  );
  if (obstruction == 0) return 1;
  final center = e.frame.point(e.object.region.bounds.center);
  final faded = wallRevealOpacity(
    // Use the face normal and view direction, not a radial approximation
    // from the footprint bounding-box center (incorrect for sloped walls).
    camera: camera.position,
    target: camera.target,
    roomCenter: center,
    wallCenter: s.frame.point(s.frame.region.bounds.center),
    wallNormal:
        e.item == RoomItem.partition && s.frame.normal.dot(-camera.forward) < 0
        ? -s.frame.normal
        : s.frame.normal,
    viewForward: camera.forward,
    settings: WallRevealSettings(
      closeDistance: fadeDistance / 2,
      farDistance: fadeDistance,
      innerRadius: 1,
      outerRadius: 3,
      minimumOpacity: .03,
    ),
  );
  return 1 - (1 - faded) * obstruction;
}

class FaceInkPainter extends CustomPainter {
  FaceInkPainter(
    this.world,
    this.camera,
    this.visible, {
    this.focus,
    this.stroke = const [],
    this.spacing = .125,
    this.cutting = false,
  });
  final RoomBuilderController world;
  final Camera camera;
  final Set<String> visible;
  final RoomSurface? focus;
  final List<Offset> stroke;
  final double spacing;
  final bool cutting;
  @override
  void paint(Canvas canvas, Size size) {
    void path(
      CraftPlane frame,
      List<Offset> points,
      Color color,
      double width,
    ) {
      final projected = points
          .map((p) => camera.projectToScreen(frame.point(p, .014), size))
          .toList();
      if (projected.any((p) => p == null) || projected.length < 2) return;
      final p = Path()..moveTo(projected.first!.dx, projected.first!.dy);
      for (final v in projected.skip(1)) {
        p.lineTo(v!.dx, v.dy);
      }
      canvas.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    for (final m in world.marks.where((m) => !m.cut)) {
      if (!visible.contains('${m.room}/${m.face}')) continue;
      final s = world.surface(m.room, m.face);
      if (s != null) {
        for (var i = 1; i < m.points.length; i++) {
          for (final (a, b) in intactSegments(
            m.points[i - 1],
            m.points[i],
            s.regions,
          )) {
            path(s.frame, [a, b], const Color(0xff686052), 2);
          }
        }
      }
    }
    final s = focus;
    if (s == null) return;
    final b = s.frame.region.bounds;
    for (
      var x = (b.left / spacing).ceil() * spacing;
      x <= b.right + geometryEpsilon;
      x += spacing
    ) {
      for (
        var y = (b.top / spacing).ceil() * spacing;
        y <= b.bottom + geometryEpsilon;
        y += spacing
      ) {
        final p = Offset(x, y);
        if (!s.regions.any((r) => r.contains(p))) continue;
        final at = camera.projectToScreen(s.frame.point(p, .015), size);
        if (at != null) {
          canvas.drawCircle(at, 1.7, Paint()..color = const Color(0x99726e65));
        }
      }
    }
    for (final vertex in s.frame.region.outer) {
      final at = camera.projectToScreen(s.frame.point(vertex, .015), size);
      if (at != null) canvas.drawCircle(at, 2.5, Paint()..color = roomAccent);
    }
    if (cutting) {
      final region = contourCut(stroke, s.frame.region, spacing);
      if (region != null) {
        final projected = region.outer
            .map((p) => camera.projectToScreen(s.frame.point(p, .014), size))
            .toList();
        if (projected.every((p) => p != null)) {
          final outline = Path()..addPolygon(projected.cast<Offset>(), true);
          canvas.drawPath(
            outline,
            Paint()..color = roomAccent.withValues(alpha: .25),
          );
        }
      }
    }
    path(s.frame, stroke, roomAccent, 3);
  }

  @override
  bool shouldRepaint(covariant FaceInkPainter oldDelegate) => true;
}

double faceSpacing(Camera camera, Size size, CraftPlane frame) {
  final a = camera.projectToScreen(frame.origin, size),
      b = camera.projectToScreen(frame.point(const Offset(1, 0)), size);
  final pixels = a == null || b == null ? 100.0 : (a - b).distance;
  return math
      .pow(2, (math.log(32 / math.max(1, pixels)) / math.ln2).ceil())
      .toDouble()
      .clamp(1 / 64, .5);
}

class FaceScaleIndicator extends StatelessWidget {
  const FaceScaleIndicator({
    super.key,
    required this.camera,
    required this.viewport,
    required this.frame,
  });
  final Camera camera;
  final Size viewport;
  final CraftPlane frame;
  @override
  Widget build(BuildContext context) {
    final spacing = faceSpacing(camera, viewport, frame);
    final a = camera.projectToScreen(frame.origin, viewport)!;
    final b = camera.projectToScreen(
      frame.point(Offset(spacing, 0)),
      viewport,
    )!;
    return Semantics(
      label: 'Grid cell size',
      value: '$spacing units',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${spacing}u',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
          Container(
            width: (b - a).distance,
            height: 6,
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Colors.white54),
                left: BorderSide(color: Colors.white54),
                right: BorderSide(color: Colors.white54),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
