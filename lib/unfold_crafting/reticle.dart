import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'painter.dart';
import 'session.dart';
import '../room_builder/focus_reticle.dart';

/// Screen-space targeting ink; the furniture itself stays in Flutter Scene.
class ReticlePainter extends CustomPainter {
  ReticlePainter(
    this.session,
    this.camera,
    this.candidate,
    this.progress, {
    this.faceVertices = const {},
  });
  final UnfoldSession session;
  final ModelCamera camera;
  final String? candidate;
  final double progress;
  final Map<String, List<Vector3>> faceVertices;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final target =
        candidate ?? session.currentFace ?? camera.hit(session, size, center);
    if (target != null) {
      final face = session.model.byId[target]!;
      final path = ringPath([
        for (final p in faceVertices[target] ?? face.vertices)
          camera.project(p, session.model, size),
      ]);
      final color = candidate != null
          ? const Color(0xffffda72)
          : session.selectedFaces.contains(target)
          ? Colors.white
          : unfoldAccent;
      final ink = Path();
      for (final metric in path.computeMetrics()) {
        ink.addPath(
          metric.extractPath(
            0,
            metric.length * (candidate == null ? 1 : progress),
          ),
          Offset.zero,
        );
      }
      canvas.drawPath(
        ink,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..color = color.withValues(alpha: .28)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5),
      );
      canvas.drawPath(
        ink,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = color.withValues(alpha: .9),
      );
    }
    if (session.pinnedFace case final pin?) {
      final face = session.model.byId[pin]!;
      final points = [
        for (final p in face.vertices) camera.project(p, session.model, size),
      ];
      canvas.drawPath(
        ringPath(points),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = unfoldPaper,
      );
      final center = camera.project(face.center, session.model, size);
      canvas.drawCircle(center, 5, Paint()..color = unfoldBackground);
      canvas.drawCircle(center, 3, Paint()..color = unfoldPaper);
    }
    RoomFocusReticlePainter(
      progress: 0,
      color: Colors.white,
      selectable: true,
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant ReticlePainter oldDelegate) => true;
}
