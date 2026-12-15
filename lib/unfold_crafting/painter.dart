import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../protoplane/geometry.dart' show inRing;
import '../rendering/scene/camera.dart';
import 'geometry.dart';
import 'model.dart';
import 'session.dart';
import 'settings.dart';

const unfoldBackground = Color(0xff202323);
const unfoldAccent = Color(0xffecc58b);
const unfoldPaper = Color(0xffa9c9be);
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
  Offset project(Vector3 point, UnfoldModel model, Size size) {
    final p = point - model.center;
    return size.center(Offset.zero) +
        pan +
        Offset(p.dot(right), -p.dot(up)) * scale(model, size);
  }

  /// Shared right-handed projection for GPU rendering, picking and paper flights.
  Camera sceneCamera(UnfoldModel model, Size size) {
    final pixels = scale(model, size);
    final target =
        model.center - right * (pan.dx / pixels) + up * (pan.dy / pixels);
    final distance = (model.max - model.min).length * 3 + 100;
    return Camera(
      name: 'unfold',
      position: target + eye * distance,
      target: target,
      up: up,
      projection: ProjectionType.orthographic,
      orthographicScale: size.height / (2 * pixels),
      near: .1,
      far: distance * 2,
    );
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

  String? hit(UnfoldSession session, Size size, Offset p) {
    if (size.isEmpty) return null;
    final local =
        (p - size.center(Offset.zero) - pan) / scale(session.model, size);
    final origin = session.model.center + right * local.dx - up * local.dy;
    String? picked;
    var nearest = -double.infinity;
    // The actual ray-plane depth can differ from the face center's depth,
    // especially on a long chair leg crossing the seat in projection.
    for (final face in faces(session, size)) {
      if (!inRing(p, face.ring)) continue;
      final normal = face.face.normal;
      if (normal.dot(eye).abs() < 1e-5) continue;
      final depth =
          normal.dot(face.face.vertices.first - origin) / normal.dot(eye);
      if (depth > nearest) {
        nearest = depth;
        picked = face.face.id;
      }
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

  List<PaperPiece> get displayPieces => [
    for (final piece in [
      for (final p in session.pieces)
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
    for (double x = origin.dx % spacing; x < size.width; x += spacing) {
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
    }
    for (final piece in pieces) {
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
                    ..color = Color.lerp(
                      const Color(0xffb7e4be),
                      unfoldInvalid,
                      math.max(
                        invalidAmounts[singles[i].id] ?? 0,
                        invalidAmounts[singles[j].id] ?? 0,
                      ),
                    )!
                    ..strokeWidth = 3,
                );
              }
            }
          }
        }
      }
    }
    for (final piece in previews) {
      for (final ring in piece.rings) {
        canvas.drawPath(
          ringPath(ring.map(screen).toList()),
          Paint()..color = unfoldAccent.withValues(alpha: .55),
        );
      }
      for (final cut in mergeCuts(piece.cuts)) {
        canvas.drawLine(
          screen(cut.a),
          screen(cut.b),
          Paint()
            ..color = unfoldAccent.withValues(alpha: .85)
            ..strokeWidth = 1.8,
        );
      }
    }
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
