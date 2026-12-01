import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../gridcraft/scissor_glyph.dart';
import '../gridcraft/tool_animation.dart';
import '../gridcraft/tool_flight.dart';
import '../papercut/models.dart';
import 'blueprints.dart';
import 'geometry.dart';
import 'grid.dart';
import 'model.dart';

Path regionPath(PaperRegion region) {
  final path = Path()..fillType = PathFillType.evenOdd;
  for (final ring in region.rings) {
    if (ring.isEmpty) continue;
    path.moveTo(ring.first.dx, ring.first.dy);
    for (final p in ring.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();
  }
  return path;
}

Rect pipelineSceneBounds(
  List<PipelinePaper> papers,
  PipelineBlueprint? blueprint,
) {
  final points = <Offset>[
    for (final paper in papers)
      for (final region in paperRegions(paper)) ...region.ring,
    if (blueprint != null)
      for (final part in blueprint.parts) ...part.ring,
  ];
  if (points.isEmpty) return const Rect.fromLTWH(0, 0, 6, 6);
  var left = points.first.dx, right = left, top = points.first.dy, bottom = top;
  for (final p in points) {
    left = math.min(left, p.dx);
    right = math.max(right, p.dx);
    top = math.min(top, p.dy);
    bottom = math.max(bottom, p.dy);
  }
  return Rect.fromLTRB(left, top, right, bottom);
}

class PipelinePaperPainter extends CustomPainter {
  PipelinePaperPainter({
    required this.papers,
    this.blueprint,
    this.selected = const {},
    this.assignments = const {},
    this.assembly = const {},
    this.inputs = const {},
    this.center = const Offset(3, 3),
    this.zoom = 1,
    this.pan = Offset.zero,
    this.grid = true,
    this.showLabels = true,
    this.toolPoints = const [],
    this.folder = false,
    this.toolProgress = 1,
    this.measurement = const [],
  });
  final List<PipelinePaper> papers;
  final PipelineBlueprint? blueprint;
  final Set<String> selected;
  final Map<String, Port> assignments;
  final Set<String> assembly;
  final Map<String, Port> inputs;
  final Offset center;
  final double zoom;
  final Offset pan;
  final bool grid;
  final bool showLabels;
  final List<Offset> toolPoints;
  final bool folder;
  final double toolProgress;
  final List<Offset> measurement;
  Rect get _bounds => pipelineSceneBounds(papers, blueprint);
  Offset get _center => grid ? center : _bounds.center;
  double scale(Size size) =>
      math.min(size.width, size.height) /
      11 *
      zoom *
      (grid ? 1 : 8 / math.max(1, math.max(_bounds.width, _bounds.height)));
  Offset project(Offset p, Size size) =>
      (p - _center) * scale(size) + size.center(Offset.zero) + pan;
  Offset unproject(Offset p, Size size) =>
      (p - size.center(Offset.zero) - pan) / scale(size) + _center;

  @override
  void paint(Canvas canvas, Size size) {
    final s = scale(size);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (grid) {
      final left = unproject(Offset.zero, size);
      final right = unproject(Offset(size.width, size.height), size);
      final spacing = pipelineGridSpacing(s);
      final paint = Paint()..strokeWidth = .6;
      for (
        var i = (left.dx / spacing).floor();
        i <= (right.dx / spacing).ceil();
        i++
      ) {
        paint.color = Colors.white.withValues(alpha: i % 4 == 0 ? .18 : .07);
        canvas.drawLine(
          project(Offset(i * spacing, left.dy), size),
          project(Offset(i * spacing, right.dy), size),
          paint,
        );
      }
      for (
        var i = (left.dy / spacing).floor();
        i <= (right.dy / spacing).ceil();
        i++
      ) {
        paint.color = Colors.white.withValues(alpha: i % 4 == 0 ? .18 : .07);
        canvas.drawLine(
          project(Offset(left.dx, i * spacing), size),
          project(Offset(right.dx, i * spacing), size),
          paint,
        );
      }
    }
    canvas.translate(size.width / 2 + pan.dx, size.height / 2 + pan.dy);
    canvas.scale(s);
    canvas.translate(-_center.dx, -_center.dy);
    if (blueprint != null) {
      for (final part in blueprint!.parts) {
        canvas.drawPath(
          regionPath(part),
          Paint()..color = Colors.white.withValues(alpha: 0.06),
        );
      }
      for (final allowed in blueprint!.overlap) {
        canvas.drawPath(
          regionPath(allowed.region),
          Paint()..color = kPapercutGreen.withValues(alpha: 0.08),
        );
      }
    }
    for (final p in papers) {
      for (final face in p.sheet.pieces) {
        final region = PaperRegion(p.ring(face, face.vertices), [
          for (final h in face.holes) p.ring(face, h),
        ]);
        final path = regionPath(region);
        canvas.drawPath(
          path.shift(Offset(2 / s, 3 / s)),
          Paint()..color = Colors.black.withValues(alpha: 0.28),
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = face.color.withValues(
              alpha: selected.contains(p.id) ? 1 : 0.85,
            ),
        );
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (selected.contains(p.id) ? 2.5 : 0.8) / s
            ..color = selected.contains(p.id) ? Colors.white : Colors.black54,
        );
        // The same quiet lattice inside the paper as mixed crafting.
        if (grid) {
          canvas.save();
          canvas.clipPath(path);
          final viewport = Rect.fromPoints(
            unproject(Offset.zero, size),
            unproject(Offset(size.width, size.height), size),
          );
          final bounds = path.getBounds().intersect(viewport);
          final spacing = pipelineGridSpacing(s);
          final paint = Paint()..strokeWidth = .6 / s;
          for (
            var i = (bounds.left / spacing).ceil();
            i <= (bounds.right / spacing).floor();
            i++
          ) {
            paint.color = Colors.black.withValues(
              alpha: i % 4 == 0 ? .22 : .12,
            );
            canvas.drawLine(
              Offset(i * spacing, bounds.top),
              Offset(i * spacing, bounds.bottom),
              paint,
            );
          }
          for (
            var i = (bounds.top / spacing).ceil();
            i <= (bounds.bottom / spacing).floor();
            i++
          ) {
            paint.color = Colors.black.withValues(
              alpha: i % 4 == 0 ? .22 : .12,
            );
            canvas.drawLine(
              Offset(bounds.left, i * spacing),
              Offset(bounds.right, i * spacing),
              paint,
            );
          }
          canvas.restore();
        }
      }
    }
    if (blueprint != null) {
      for (final part in blueprint!.parts) {
        canvas.drawPath(
          regionPath(part),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 / s
            ..color = Colors.white70,
        );
      }
    }
    canvas.restore();
    if (showLabels) {
      for (final paper in papers) {
        final points = paperRegions(paper).expand((r) => r.ring).toList();
        if (points.isEmpty) continue;
        final at = project(
          points.reduce((a, b) => a + b) / points.length.toDouble(),
          size,
        );
        final label = assembly.contains(paper.id)
            ? 'Assemble'
            : assignments[paper.id]?.label ?? '♻';
        final from = inputs[paper.id];
        final text = TextPainter(
          text: TextSpan(
            text: from == null ? label : '${from.label} → $label',
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xff1a1a2e),
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: at,
              width: text.width + 8,
              height: text.height + 4,
            ),
            const Radius.circular(4),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.8),
        );
        text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
      }
    }
    if (measurement.length == 2) {
      final a = project(measurement[0], size),
          b = project(measurement[1], size);
      final delta = b - a;
      final normal = delta.distance > .01
          ? Offset(-delta.dy, delta.dx) / delta.distance
          : const Offset(0, -1);
      final paint = Paint()
        ..color = kPapercutGreen
        ..strokeWidth = 1.5;
      canvas.drawLine(a, b, paint);
      for (final point in [a, b]) {
        canvas.drawLine(point - normal * 6, point + normal * 6, paint);
        canvas.drawCircle(point, 3, Paint()..color = kPapercutGreen);
      }
      final units = (measurement[1] - measurement[0]).distance;
      final label = units
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'\.?0+$'), '');
      final text = TextPainter(
        text: TextSpan(
          text: '${label.isEmpty ? '0' : label} u',
          style: const TextStyle(
            fontSize: 15,
            color: kPapercutGreen,
            fontFamily: 'Roboto',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final mid = (a + b) / 2 + normal * 18;
      final at = Offset(
        (mid.dx - text.width / 2).clamp(
          4.0,
          math.max(4.0, size.width - text.width - 4),
        ),
        (mid.dy - text.height / 2).clamp(
          4.0,
          math.max(4.0, size.height - text.height - 4),
        ),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (at & text.size).inflate(4),
          const Radius.circular(4),
        ),
        Paint()..color = kPapercutBackground,
      );
      text.paint(canvas, at);
    }
    if (toolPoints.isNotEmpty) {
      final a = project(toolPoints.first, size);
      final b = project(toolPoints.last, size);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = folder ? Colors.orangeAccent : kPapercutGreen
          ..strokeWidth = 2,
      );
      paintCraftPoint(canvas, a, scale: 0.8, alpha: 1);
      final tip = Offset.lerp(a, b, toolProgress)!;
      final direction = b - a;
      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.scale(0.48);
      final angle = math.atan2(direction.dy, direction.dx);
      if (folder) {
        canvas.rotate(angle);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-70, -10, -5, 10),
            const Radius.circular(3),
          ),
          Paint()..color = Colors.orangeAccent,
        );
      } else {
        paintRolledTool(
          canvas: canvas,
          tool: ScissorToolAnimation(),
          pose: ToolPose(
            tip: Offset.zero,
            direction: direction,
            roll: kRestRoll,
            open:
                (0.5 + 0.5 * math.sin(toolProgress * math.pi * 8)) * kBladeOpen,
            lateral: 0,
            visible: 1,
            cutting: true,
          ),
          heading: angle,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant PipelinePaperPainter oldDelegate) => true;
}
