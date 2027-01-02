import 'furniture_parts.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../geometry/geometry.dart' show MaterialModel, Geometry;
import '../protoplane/meshes.dart';
import '../rendering/mesh.dart';
import '../rendering/mesh_edges.dart';
import '../rendering/scene/camera.dart';
import 'model.dart';
import 'controller.dart';
import 'pencil_ink.dart';
import 'dot_stroke.dart';
import 'grid_dots.dart';

const roomDotColor = Color(0xff343731);
const roomSurfaceDepth = .01;
const roomBlobSurfaceGap = .002;
// Logical attachment frames sit at the floor slab's base. Lift the shared
// furniture presentation above the slab and its shadow, without changing saves.
const roomFurnitureLift = roomSurfaceDepth + roomBlobSurfaceGap + .003;

double furniturePresentationLift(RoomEntity entity) =>
    entity.item.isWallStructure || entity.item.isOpening
    ? 0
    : roomFurnitureLift;

/// The render slab extends from zero to roomSurfaceDepth along the normal.
/// Put ink outside whichever side faces the eye, never inside/behind the slab.
double faceSurfaceOffset(Camera camera, CraftPlane frame) =>
    frame.id.startsWith('@mesh/')
    ? 0
    : (camera.position - frame.origin).dot(frame.normal) >= 0
    ? roomSurfaceDepth
    : 0;

double faceInkOffset(Camera camera, CraftPlane frame) =>
    frame.id.startsWith('@mesh/')
    ? ((camera.position - frame.origin).dot(frame.normal) >= 0 ? .004 : -.004)
    : faceSurfaceOffset(camera, frame) == 0
    ? -.004
    : roomSurfaceDepth + .004;

const roomBackground = Color(0xff202323);
Color roomPhaseBackground(DayPhase phase) => switch (phase) {
  DayPhase.morning => const Color(0xff344c50),
  DayPhase.afternoon => const Color(0xff514735),
  DayPhase.evening => const Color(0xff272b49),
};
const roomAccent = Color(0xffe9b975);
const roomCutColor = Color(0xffffeb3b);
const roomWallColor = Color(0xffe8dfc6);
const roomFloorColor = Color(0xffccc8b7);

List<Mesh> itemMeshes(RoomEntity e, {double opacity = 1, Color? tint}) => [
  for (final part in furnitureParts(e))
    Mesh(
      id: '${e.id}/${part.id}',
      name: e.item.label,
      position: Vector3(0, furniturePresentationLift(e), 0),
      geometry: regionGeometry(
        '${e.id}/${part.id}',
        e.frame,
        part.region,
        part.height,
        base: part.base,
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
  if (e.item.content != null)
    for (final m in e.item.content!.presentation.where(
      (m) => m['vertices'] != null,
    ))
      Mesh(
        id: '${e.id}/${m['id']}',
        name: e.item.label,
        position: Vector3(0, furniturePresentationLift(e), 0),
        geometry: Geometry(
          id: '${e.id}/${m['id']}',
          name: e.item.label,
          vertices: [for (final v in m['vertices']) _presentationVertex(e, v)],
          faces: [for (final f in m['faces']) List<int>.from(f)],
          colorSeed: 0,
        ),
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
];

Vector3 _presentationVertex(RoomEntity e, dynamic v) {
  final center = e.object.region.bounds.center;
  final origin = center - Offset(e.item.size.width / 2, e.item.size.height / 2);
  final p = rotatePlacementPoint(
    origin + Offset((v[0] as num).toDouble(), (v[1] as num).toDouble()),
    center,
    e.quarterTurns,
    e.alignment,
  );
  return e.frame.origin +
      e.frame.u * p.dx +
      e.frame.v * p.dy +
      e.frame.normal * (v[2] as num).toDouble();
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
    this.gridDots,
    RoomPencilInk? pencilInk,
  }) : pencilInk = pencilInk ?? RoomPencilInk(),
       super(repaint: gridDots);
  final RoomPencilInk pencilInk;
  final RoomGridDots? gridDots;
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
    final layers =
        gridDots?.layers ??
        [
          if (focus case final surface?)
            GridDotLayer(0, faceDots(surface, spacing), 1, 1, surface: surface),
        ];
    for (final layer in layers) {
      if (layer.opacity <= 0) continue;
      final frame = layer.surface.frame;
      final dotPaint = Paint()
        ..color = roomDotColor.withValues(alpha: layer.opacity);
      for (final p in layer.points) {
        final at = camera.projectToScreen(
          frame.point(p, faceInkOffset(camera, frame)),
          size,
        );
        if (at != null) canvas.drawCircle(at, 1.7, dotPaint);
      }
    }
    for (final face in gridDotFaces(layers)) {
      if (face.opacity <= 0) continue;
      final s = face.surface;
      for (final vertex
          in s.regions.expand((r) => r.rings).expand((ring) => ring)) {
        if (!s.regions.any((r) => r.contains(vertex))) continue;
        final at = camera.projectToScreen(
          s.frame.point(vertex, faceInkOffset(camera, s.frame)),
          size,
        );
        if (at != null) {
          canvas.drawCircle(
            at,
            2.5,
            Paint()
              ..color = (cutting ? roomCutColor : roomAccent).withValues(
                alpha: face.opacity,
              ),
          );
        }
      }
    }
    final s = focus;
    if (s == null) return;
    if (cutting) {
      final region = contourCut(
        stroke,
        s.frame.region,
        spacing,
        material: s.regions,
      );
      if (region != null) {
        final outline = Path()..fillType = PathFillType.evenOdd;
        for (final part in region.clipTo(s.regions)) {
          for (final ring in part.rings) {
            final projected = ring
                .map(
                  (p) => camera.projectToScreen(
                    s.frame.point(p, faceInkOffset(camera, s.frame)),
                    size,
                  ),
                )
                .toList();
            if (projected.every((p) => p != null)) {
              outline.addPolygon(projected.cast<Offset>(), true);
            }
          }
        }
        canvas.drawPath(
          outline,
          Paint()..color = roomCutColor.withValues(alpha: .25),
        );
      }
    }
    final appearance = pencilAppearance(camera, size, s.frame);
    if (cutting || appearance.opacity > 0) {
      path(
        s.frame,
        stroke,
        cutting
            ? roomCutColor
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
  // Small furniture faces need interior targets too: screen spacing alone can
  // leave a desk top with only its corners and boundary dots. Keep at least four
  // subdivisions across the short side, on the same power-of-two snap lattice.
  final shortSide = frame.region.bounds.shortestSide;
  final faceLimit = shortSide > geometryEpsilon
      ? math.pow(2, (math.log(shortSide / 4) / math.ln2).floor()).toDouble()
      : .5;
  final zoomSpacing = math
      .pow(2, (math.log(32 / math.max(1, pixels)) / math.ln2).ceil())
      .toDouble();
  return math.min(zoomSpacing, faceLimit).clamp(1 / 64, .5);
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
