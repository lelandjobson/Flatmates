import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../geometry/geometry.dart' show MaterialModel;
import '../protoplane/meshes.dart';
import '../rendering/mesh.dart';
import '../rendering/mesh_edges.dart';
import '../rendering/scene/camera.dart';
import 'model.dart';
import 'controller.dart';
import 'pencil_ink.dart';
import 'dot_stroke.dart';

const roomDotColor = Color(0xff343731);
const roomSurfaceDepth = .01;

/// The render slab extends from zero to roomSurfaceDepth along the normal.
/// Put ink outside whichever side faces the eye, never inside/behind the slab.
double faceSurfaceOffset(Camera camera, CraftPlane frame) =>
    (camera.position - frame.origin).dot(frame.normal) >= 0
    ? roomSurfaceDepth
    : 0;

double faceInkOffset(Camera camera, CraftPlane frame) =>
    faceSurfaceOffset(camera, frame) == 0 ? -.004 : roomSurfaceDepth + .004;

const roomBackground = Color(0xff202323);
Color roomPhaseBackground(DayPhase phase) => switch (phase) {
  DayPhase.morning => const Color(0xff344c50),
  DayPhase.afternoon => const Color(0xff514735),
  DayPhase.evening => const Color(0xff272b49),
};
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
        creaseEdges: opacity == 1,
        edgeCategory: MeshEdgeCategory.furniture,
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

class FaceInkPainter extends CustomPainter {
  FaceInkPainter(
    this.world,
    this.camera,
    this.visible, {
    this.focus,
    this.stroke = const [],
    this.spacing = .125,
    this.cutting = false,
    RoomPencilInk? pencilInk,
  }) : pencilInk = pencilInk ?? RoomPencilInk();
  final RoomPencilInk pencilInk;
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
          .map(
            (p) => camera.projectToScreen(
              frame.point(p, faceInkOffset(camera, frame)),
              size,
            ),
          )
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

    for (final entry in pencilInk.segments(world, visible).entries) {
      final s = entry.key;
      final appearance = pencilAppearance(camera, size, s.frame);
      if (appearance.opacity <= 0) continue;
      for (final segment in entry.value) {
        path(
          s.frame,
          segment,
          pencilColor.withValues(alpha: appearance.opacity),
          appearance.pixels,
        );
      }
    }
    final s = focus;
    if (s == null) return;
    for (final p in faceDots(s, spacing)) {
      final at = camera.projectToScreen(
        s.frame.point(p, faceInkOffset(camera, s.frame)),
        size,
      );
      if (at != null) canvas.drawCircle(at, 1.7, Paint()..color = roomDotColor);
    }
    for (final vertex in s.frame.region.outer) {
      if (!s.regions.any((r) => r.contains(vertex))) continue;
      final at = camera.projectToScreen(
        s.frame.point(vertex, faceInkOffset(camera, s.frame)),
        size,
      );
      if (at != null) canvas.drawCircle(at, 2.5, Paint()..color = roomAccent);
    }
    if (cutting) {
      final region = contourCut(stroke, s.frame.region, spacing);
      if (region != null) {
        final projected = region.outer
            .map(
              (p) => camera.projectToScreen(
                s.frame.point(p, faceInkOffset(camera, s.frame)),
                size,
              ),
            )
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
    final appearance = pencilAppearance(camera, size, s.frame);
    if (cutting || appearance.opacity > 0) {
      path(
        s.frame,
        stroke,
        cutting
            ? roomAccent
            : roomAccent.withValues(alpha: appearance.opacity / .42 * .65),
        cutting ? 3 : appearance.pixels,
      );
    }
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
