import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../protoplane/geometry.dart' show inRing;
import '../rendering/scene/camera.dart';
import 'geometry.dart';
import 'model.dart';
import 'session.dart';
import 'settings.dart';

const unfoldBackground = Color(0xff202638);
const unfoldAccent = Color(0xffecc58b);
const unfoldPaper = Color(0xffa9c9be);
const unfoldHover = Color(0xffefa55d);
const unfoldSelected = Color(0xffb6a7c7);
const unfoldInvalid = Color(0xffed7777);

Color ghostToneColor(GhostTone tone) => switch (tone) {
  GhostTone.mint => unfoldPaper,
  GhostTone.ivory => const Color(0xffd8d0b7),
  GhostTone.blue => const Color(0xff9cbacb),
  GhostTone.amber => unfoldAccent,
};

Color paperStockColor(int count) => switch (count) {
  2 => const Color(0xff9cbacb),
  3 => const Color(0xffb6a7c7),
  4 => const Color(0xffd4bd8f),
  _ => unfoldPaper,
};

/// Coarse 1/2/5 grid multiples preserve the world origin at every zoom level.
double sheetGridSpacing(double scale, double snapStep) {
  var step = snapStep;
  var i = 0;
  while (step * scale < 32) {
    step *= const [2.0, 2.5, 2.0][i++ % 3];
  }
  return step;
}

Path ringPath(List<Offset> ring) => Path()..addPolygon(ring, true);

class ProjectedFace {
  const ProjectedFace(this.face, this.ring, this.depth, this.front);
  final SourceFace face;
  final List<Offset> ring;
  final double depth;
  final bool front;
}

class ModelCamera {
  double yaw = -.65, elevation = .6, zoom = 1;
  Offset pan = Offset.zero;
  Vector3? focus;
  // 24 mm sensor height: 50 mm perspective, 1000 mm near-parallel.
  double lens = 50;
  Vector3 get eye => Vector3(
    math.sin(yaw) * math.cos(elevation),
    math.cos(yaw) * math.cos(elevation),
    math.sin(elevation),
  );
  Vector3 get right => Vector3(-math.cos(yaw), math.sin(yaw), 0);
  Vector3 get up => eye.cross(right);
  double scale(UnfoldModel model, Size size) =>
      math.min(size.width, size.height) *
      .62 /
      (model.max - model.min).length *
      zoom;
  Offset project(Vector3 point, UnfoldModel model, Size size) =>
      sceneCamera(model, size).projectToScreen(point, size) ??
      const Offset(-100000, -100000);

  /// Dolly and lens move together to keep the target plane's framing stable.
  Camera sceneCamera(UnfoldModel model, Size size) {
    final pixels = scale(model, size);
    final target =
        (focus ?? model.center) -
        right * (pan.dx / pixels) +
        up * (pan.dy / pixels);
    final distance = size.height * lens / (24 * pixels);
    return Camera(
      name: 'unfold',
      position: target + eye * distance,
      target: target,
      up: up,
      projection: ProjectionType.perspective,
      // The shared edge renderer uses this target-plane scale for pixel widths.
      orthographicScale: size.height / (2 * pixels),
      fovDegrees: 2 * math.atan(12 / lens) * 180 / math.pi,
      near: math.max(.01, distance * .0001),
      far: distance + (model.max - model.min).length * 4,
    );
  }

  /// Tight perspective fit around the existing neighborhood pivot. Solve each
  /// vertex against both viewport half-angles, including its camera-space depth.
  double faceFitZoom(
    UnfoldModel model,
    Size size,
    SourceFace face,
    Vector3 target,
  ) {
    return pointsFitZoom(model, size, face.vertices, target);
  }

  double pointsFitZoom(
    UnfoldModel model,
    Size size,
    Iterable<Vector3> vertices,
    Vector3 target,
  ) {
    if (size.isEmpty) return zoom;
    final tanY = 12 / lens, tanX = tanY * size.width / size.height;
    var distance = .1;
    for (final vertex in vertices) {
      final p = vertex - target, z = (vertex - target).dot(eye);
      distance = math.max(
        distance,
        z +
            math.max(
              .1,
              math.max(p.dot(right).abs() / tanX, p.dot(up).abs() / tanY),
            ),
      );
    }
    final unitDistance = size.height * lens * zoom / (24 * scale(model, size));
    return unitDistance / distance;
  }

  /// Grab a point on a view-facing plane at the touched geometry's depth.
  /// Empty space uses the current face/focus depth instead.
  Vector3? panAnchor(UnfoldSession session, Size size, Offset at) {
    final ray = sceneCamera(session.model, size).unprojectRay(at, size);
    if (ray == null) return null;
    final face = session.model.byId[hit(session, size, at)];
    if (face != null) {
      return Camera.intersectPlane(
        ray: ray,
        point: face.vertices.first,
        normal: face.normal,
      );
    }
    final plane =
        session.model.byId[session.currentFace]?.center ??
        focus ??
        session.model.center;
    return Camera.intersectPlane(ray: ray, point: plane, normal: eye);
  }

  /// Move the eye opposite the gesture so the grabbed point follows the
  /// fingers exactly, including during simultaneous zoom and lens changes.
  void panTo(
    UnfoldModel model,
    Size size,
    Vector3 anchor,
    Offset at,
    double nextZoom,
  ) {
    zoom = nextZoom;
    final ray = sceneCamera(model, size).unprojectRay(at, size);
    if (ray == null) return;
    final underPointer = Camera.intersectPlane(
      ray: ray,
      point: anchor,
      normal: eye,
    );
    if (underPointer == null) return;
    final translation = anchor - underPointer;
    pan +=
        Offset(-translation.dot(right), translation.dot(up)) *
        scale(model, size);
  }

  String? targetNeighbor(
    UnfoldSession session,
    Size size, {
    String? previous,
    bool useReticle = false,
  }) {
    if (!useReticle &&
        session.settings.faceTargeting == FaceTargeting.normals) {
      return facingNeighbor(session, previous: previous);
    }
    final current = session.currentFace;
    if (current == null) return null;
    // Filter before depth testing: contextual geometry must not occlude an
    // eligible next face, even when that geometry is closer to the camera.
    return hit(
      session,
      size,
      size.center(Offset.zero),
      candidates: session.candidateFaces,
    );
  }

  /// Choose by surface orientation, independent of the drag vector. The current
  /// face competes too, so a small orbit cannot accidentally add a side face.
  String? facingNeighbor(UnfoldSession session, {String? previous}) {
    final current = session.currentFace;
    if (current == null) return null;
    final scores = {
      for (final face in session.navigationFaces) face.id: face.normal.dot(eye),
    };
    var best = current, score = scores[current]!;
    for (final entry in scores.entries) {
      if (entry.value > score) {
        best = entry.key;
        score = entry.value;
      }
    }
    if (score <= 0) return null;
    // About two degrees at a typical shared-face bisector.
    if (previous != null &&
        (scores[previous] ?? -1) > 0 &&
        scores[previous]! + .035 >= score) {
      return previous;
    }
    return best == current ? null : best;
  }

  List<ProjectedFace> faces(
    UnfoldSession session,
    Size size, {
    bool includeUnloaded = false,
  }) {
    final removed = session.unloaded;
    final result = [
      for (final face in session.model.faces)
        if (includeUnloaded || !removed.contains(face.id))
          ProjectedFace(
            face,
            [for (final p in face.vertices) project(p, session.model, size)],
            face.center.dot(eye),
            face.normal.dot(eye) > 1e-5,
          ),
    ];
    result.sort((a, b) => a.depth.compareTo(b.depth));
    return result;
  }

  String? hit(
    UnfoldSession session,
    Size size,
    Offset p, {
    Set<String>? candidates,
    Map<String, List<Vector3>>? faceVertices,
  }) {
    if (size.isEmpty) return null;
    final ray = sceneCamera(session.model, size).unprojectRay(p, size);
    if (ray == null) return null;
    final opacities = session.faceOpacities;
    String? picked;
    var nearest = double.infinity;
    final removed = session.unloaded;
    for (final face in session.model.faces) {
      if (faceVertices == null && session.isPeeled(face.id)) continue;
      if (candidates != null && !candidates.contains(face.id)) continue;
      if (removed.contains(face.id) || (opacities[face.id] ?? 1) <= .01) {
        continue;
      }
      final vertices = faceVertices?[face.id] ?? face.vertices;
      final normal = (vertices[1] - vertices[0])
          .cross(vertices[2] - vertices[0])
          .normalized();
      final denominator = normal.dot(ray.direction);
      if (denominator.abs() < 1e-8) continue;
      final origin = vertices.first;
      final depth = normal.dot(origin - ray.origin) / denominator;
      if (depth < 0 || depth >= nearest) continue;
      // Test in the face's own plane, so near-plane clipping cannot create
      // false screen polygons when zooming close to or inside the model.
      final u = (vertices[1] - origin).normalized(), v = normal.cross(u);
      Offset local(Vector3 point) =>
          Offset((point - origin).dot(u), (point - origin).dot(v));
      if (!inRing(local(ray.pointAt(depth)), vertices.map(local).toList())) {
        continue;
      }
      nearest = depth;
      picked = face.id;
    }
    return picked;
  }
}

class SheetCamera {
  static const padding = 32.0;
  static const maxScale = 35.0;
  double scale = 6;
  Offset pan = Offset.zero;
  Offset screen(Offset p, Size size) =>
      size.center(Offset.zero) + pan + p * scale;
  Offset world(Offset p, Size size) =>
      (p - size.center(Offset.zero) - pan) / scale;
  static Rect? paperBounds(List<PaperPiece> pieces) => pieces.isEmpty
      ? null
      : boundsOf(pieces.expand((p) => p.rings.expand((r) => r)));

  double fitScale(Rect bounds, Size size) => math.min(
    maxScale,
    math.min(
      math.max(1, size.width - padding * 2) / math.max(.01, bounds.width),
      math.max(1, size.height - padding * 2) / math.max(.01, bounds.height),
    ),
  );

  bool containsBounds(Rect bounds, Size size) {
    final a = screen(bounds.topLeft, size),
        b = screen(bounds.bottomRight, size);
    return a.dx >= -1 &&
        a.dy >= -1 &&
        b.dx <= size.width + 1 &&
        b.dy <= size.height + 1;
  }

  /// Diminishing resistance allows at most 16% travel below the padded fit.
  double resistedScale(double requested, Rect? bounds, Size size) {
    final minimum = bounds == null ? 6.0 : fitScale(bounds, size);
    if (requested >= minimum) return requested.clamp(minimum, maxScale);
    return minimum *
        (1 - .16 * (1 - math.exp(-3 * (1 - math.max(0, requested) / minimum))));
  }

  Offset constrainedPan(Rect bounds, Size size, double zoom, Offset requested) {
    double axis(double start, double end, double extent, double value) {
      if ((end - start) * zoom <= extent - 2 * padding) {
        return -(start + end) / 2 * zoom;
      }
      final low = extent / 2 - padding - end * zoom;
      final high = padding - extent / 2 - start * zoom;
      return value.clamp(low, high);
    }

    return Offset(
      axis(bounds.left, bounds.right, size.width, requested.dx),
      axis(bounds.top, bounds.bottom, size.height, requested.dy),
    );
  }

  Offset resistedPan(Rect? bounds, Size size, Offset requested) {
    if (bounds == null) return Offset.zero;
    final target = constrainedPan(bounds, size, scale, requested);
    double resist(double distance) => 48 * distance / (48 + distance.abs());
    final excess = requested - target;
    return target + Offset(resist(excess.dx), resist(excess.dy));
  }

  void fit(List<PaperPiece> pieces, Size size) {
    final bounds = paperBounds(pieces);
    if (bounds == null || size.isEmpty) return;
    scale = fitScale(bounds, size);
    pan = -bounds.center * scale;
  }
}

void dashedLine(
  Canvas canvas,
  Offset a,
  Offset b,
  Color color, [
  double width = 1,
]) {
  final length = (b - a).distance;
  if (length < .01) return;
  final u = (b - a) / length;
  for (double d = 0; d < length; d += 9) {
    canvas.drawLine(
      a + u * d,
      a + u * math.min(d + 4, length),
      Paint()
        ..color = color
        ..strokeWidth = width,
    );
  }
}

void paintLabel(
  Canvas canvas,
  String text,
  Offset p, {
  Color color = unfoldPaper,
  double fontSize = 12,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, p);
}

class SheetPainter extends CustomPainter {
  SheetPainter(
    this.session,
    this.camera, {
    this.hidden = const {},
    this.stack,
    this.invalidAmounts = const {},
    this.previews = const [],
    this.turnOffsets = const {},
    this.stockBounds,
    this.positionOffsets = const {},
    this.scissors = false,
    this.showPlaced = true,
    this.pieceOpacities = const {},
    this.previewOpacity = 1,
    this.previewCursor,
  });
  final UnfoldSession session;
  final SheetCamera camera;
  final Set<String> hidden;
  final StackCandidate? stack;
  final Map<int, double> invalidAmounts;
  final List<PaperPiece> previews;
  final Map<int, double> turnOffsets;
  final Map<int, Rect>? stockBounds;
  final Map<int, Offset> positionOffsets;
  final bool scissors;
  final bool showPlaced;
  final Map<int, double> pieceOpacities;
  final double previewOpacity;
  final String? previewCursor;

  List<PaperPiece> get displayPieces => [
    for (final piece in [
      for (final p in showPlaced ? session.pieces : <PaperPiece>[])
        p.copyWith(
          position: p.position + (positionOffsets[p.id] ?? Offset.zero),
        ),
    ])
      if ((turnOffsets[piece.id] ?? 0).abs() < 1e-8)
        piece
      else
        piece.copyWith(
          turns: 0,
          mirrored: false,
          layers: [
            for (final layer in piece.layers)
              layer.transformed((p) {
                final local = piece.transform(p) - piece.position;
                final angle = turnOffsets[piece.id]! * math.pi / 12;
                return Offset(
                  local.dx * math.cos(angle) - local.dy * math.sin(angle),
                  local.dx * math.sin(angle) + local.dy * math.cos(angle),
                );
              }),
          ],
        ),
  ];
  @override
  void paint(Canvas canvas, Size size) {
    Offset screen(Offset p) => camera.screen(p, size);
    final spacing =
        camera.scale *
        sheetGridSpacing(camera.scale, session.settings.gridSpacing);
    final origin = screen(Offset.zero);
    for (
      double x = origin.dx % spacing;
      showPlaced && x < size.width;
      x += spacing
    ) {
      for (double y = origin.dy % spacing; y < size.height; y += spacing) {
        canvas.drawCircle(
          Offset(x, y),
          .8,
          Paint()
            ..color = Colors.white.withValues(
              alpha: session.gridSnap ? .10 : .035,
            ),
        );
      }
    }
    final pieces = displayPieces;
    final stocks = paperStocks(pieces);
    for (final stock in stocks) {
      final opacity = stock.pieces.fold(
        0.0,
        (a, p) => math.max(a, pieceOpacities[p.id] ?? 1),
      );
      canvas.saveLayer(
        null,
        Paint()..color = Colors.white.withValues(alpha: opacity),
      );
      final b = stockBounds?[stock.count] ?? stock.bounds;
      final invalid = stock.pieces.fold(
        0.0,
        (value, p) => math.max(value, invalidAmounts[p.id] ?? 0),
      );
      final stockColor = Color.lerp(
        paperStockColor(stock.count),
        unfoldInvalid,
        invalid,
      )!;
      final rect = Rect.fromPoints(screen(b.topLeft), screen(b.bottomRight));
      canvas.drawRect(
        rect,
        Paint()..color = stockColor.withValues(alpha: .035),
      );
      final corners = [
        rect.topLeft,
        rect.topRight,
        rect.bottomRight,
        rect.bottomLeft,
      ];
      for (var i = 0; i < 4; i++) {
        dashedLine(
          canvas,
          corners[i],
          corners[(i + 1) % 4],
          stockColor.withValues(alpha: .5),
        );
      }
      canvas.restore();
    }
    for (final piece in pieces) {
      canvas.saveLayer(
        null,
        Paint()
          ..color = Colors.white.withValues(
            alpha: pieceOpacities[piece.id] ?? 1,
          ),
      );
      final selected = piece.id == session.selectedPiece;
      final color = Color.lerp(
        selected ? unfoldAccent : paperStockColor(piece.count),
        unfoldInvalid,
        invalidAmounts[piece.id] ?? 0,
      )!;
      for (final f in piece.layers.first.faces) {
        if (hidden.contains(f.id)) continue;
        final ring = f.ring.map((p) => screen(piece.transform(p))).toList();
        canvas.drawPath(
          ringPath(ring),
          Paint()..color = color.withValues(alpha: selected ? .27 : .19),
        );
      }
      if (piece.layers.first.faces.every((f) => hidden.contains(f.id))) {
        canvas.restore();
        continue;
      }
      for (final cut in mergeCuts(piece.cuts)) {
        canvas.drawLine(
          screen(cut.a),
          screen(cut.b),
          Paint()
            ..color = color
            ..strokeWidth = selected ? 2.2 : 1.3,
        );
      }
      for (final hinge in piece.layers.first.hinges) {
        final f = piece.layers.first.faces.firstWhere((f) => f.id == hinge.a);
        dashedLine(
          canvas,
          screen(piece.transform(f.ring[hinge.edgeA])),
          screen(piece.transform(f.ring[(hinge.edgeA + 1) % f.ring.length])),
          scissors ? unfoldAccent : color.withValues(alpha: .5),
          scissors ? 2.4 : 1,
        );
      }
      if (piece.count > 1) {
        final p = screen(piece.bounds.topRight) + const Offset(0, -4);
        canvas.drawCircle(
          p,
          14,
          Paint()
            ..color = Color.lerp(
              paperStockColor(piece.count),
              unfoldInvalid,
              invalidAmounts[piece.id] ?? 0,
            )!,
        );
        paintLabel(
          canvas,
          '${piece.count}',
          p + const Offset(-4, -8),
          color: unfoldBackground,
          fontSize: 14,
        );
      }
      canvas.restore();
    }
    // Shared cuts are counted only within the same stock layer count.
    for (final stock in stocks) {
      final singles = stock.pieces;
      for (var i = 0; i < singles.length; i++) {
        for (var j = i + 1; j < singles.length; j++) {
          for (final a in singles[i].cuts) {
            for (final b in singles[j].cuts) {
              final u = (a.b - a.a) / a.length;
              if (cross2(u, b.a - a.a).abs() > unfoldEpsilon ||
                  cross2(u, b.b - a.a).abs() > unfoldEpsilon) {
                continue;
              }
              final x = dot2(b.a - a.a, u), y = dot2(b.b - a.a, u);
              final lo = math.max(0.0, math.min(x, y)),
                  hi = math.min(a.length, math.max(x, y));
              if (hi > lo + unfoldEpsilon) {
                canvas.drawLine(
                  screen(a.a + u * lo),
                  screen(a.a + u * hi),
                  Paint()
                    ..color =
                        Color.lerp(
                          const Color(0xffb7e4be),
                          unfoldInvalid,
                          math.max(
                            invalidAmounts[singles[i].id] ?? 0,
                            invalidAmounts[singles[j].id] ?? 0,
                          ),
                        )!.withValues(
                          alpha: math.min(
                            pieceOpacities[singles[i].id] ?? 1,
                            pieceOpacities[singles[j].id] ?? 1,
                          ),
                        )
                    ..strokeWidth = 3,
                );
              }
            }
          }
        }
      }
    }
    canvas.saveLayer(
      null,
      Paint()..color = Colors.white.withValues(alpha: previewOpacity),
    );
    final cursor = previewCursor ?? session.cursorFace;
    for (final piece in previews) {
      for (final face in piece.layers.first.faces) {
        canvas.drawPath(
          ringPath(face.ring.map(piece.transform).map(screen).toList()),
          Paint()
            ..color = (face.id == cursor ? Colors.white : unfoldSelected)
                .withValues(alpha: face.id == cursor ? .6 : .48),
        );
      }
      for (final cut in mergeCuts(piece.cuts)) {
        canvas.drawLine(
          screen(cut.a),
          screen(cut.b),
          Paint()
            ..color = unfoldSelected.withValues(alpha: .85)
            ..strokeWidth = 1.8,
        );
      }
    }
    // Cursor ink is drawn last, including shared hinges, and never follows hover.
    for (final piece in previews) {
      for (final face in piece.layers.first.faces.where(
        (f) => f.id == cursor,
      )) {
        canvas.drawPath(
          ringPath(face.ring.map(piece.transform).map(screen).toList()),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 8
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
    canvas.restore();
    if (stack != null && session.selection != null) {
      final moving = session.selection!.copyWith(position: stack!.position);
      for (final s in moving.cuts) {
        dashedLine(canvas, screen(s.a), screen(s.b), unfoldAccent, 2);
      }
      final target = session.pieces.firstWhere((p) => p.id == stack!.target);
      final p = screen(moving.bounds.center);
      canvas.drawCircle(p, 16, Paint()..color = unfoldAccent);
      paintLabel(
        canvas,
        '${moving.count + target.count}',
        p + const Offset(-4, -8),
        color: unfoldBackground,
        fontSize: 14,
      );
    }
  }

  @override
  bool shouldRepaint(covariant SheetPainter oldDelegate) => true;
}

class FlyingFace {
  const FlyingFace(
    this.id,
    this.from,
    this.to,
    this.index, {
    this.stacking = false,
  });
  final String id;

  /// Resolve against the current viewport: tool rows and status may change
  /// height when selection or completion commits at the start of a flight.
  final List<Offset> Function(Size) from, to;
  final int index;
  final bool stacking;
}

class FlightPainter extends CustomPainter {
  FlightPainter(this.faces, this.progress);
  final List<FlyingFace> faces;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    for (final face in faces) {
      final from = face.from(size), to = face.to(size);
      final delay = math.min(face.index, 5) * .035;
      final t = Curves.easeInOutCubic.transform(
        ((progress - delay) / (1 - delay)).clamp(0.0, 1.0),
      );
      final arc = Offset(0, -math.sin(math.pi * t) * (face.stacking ? 0 : 30));
      final ring = [
        for (var i = 0; i < from.length; i++)
          Offset.lerp(from[i], to[i], t)! + arc,
      ];
      final path = ringPath(ring);
      canvas.drawPath(
        path,
        Paint()..color = unfoldAccent.withValues(alpha: .6 - .3 * t),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = unfoldAccent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant FlightPainter oldDelegate) => true;
}
