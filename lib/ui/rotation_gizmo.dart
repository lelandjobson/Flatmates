import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'game/floating_game_content.dart';

class RotationGizmo extends StatelessWidget {
  const RotationGizmo({
    super.key,
    required this.center,
    required this.rotationDeg,
    required this.objectName,
    required this.screenRefAngle,
    required this.rotationSign,
    required this.onRotationChanged,
    required this.onDismiss,
    this.ringRadius = 90.0,
    this.snapDegrees = 5.0,
    this.tickCount = 8,
  });

  final Offset center;
  final double rotationDeg;
  final String objectName;

  /// Screen-space angle (radians) of the face U-axis, from atan2.
  final double screenRefAngle;

  /// +1 or -1: maps screen-space angular direction to face-plane rotation.
  final double rotationSign;
  final ValueChanged<double> onRotationChanged;
  final VoidCallback onDismiss;

  /// Distance from the pivot to the rotation handle, in screen pixels.
  final double ringRadius;

  /// Dragged angles land on multiples of this; zero allows continuous rotation.
  final double snapDegrees;
  final int tickCount;

  static const double _handleRadius = 12.0;

  static const _labelShadows = floatingGameShadows;

  double get _ringRadius => ringRadius;

  double _snapAngle(double deg) {
    var snapped = snapDegrees <= 0
        ? deg
        : (deg / snapDegrees).round() * snapDegrees;
    snapped = snapped % 360;
    if (snapped < 0) snapped += 360;
    return snapped.toDouble();
  }

  double _toScreenAngle(double deg) =>
      screenRefAngle + rotationSign * deg * math.pi / 180;

  @override
  Widget build(BuildContext context) {
    final angleLabel = snapDegrees <= 0
        ? rotationDeg.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')
        : '${rotationDeg.round()}';
    final handleScreenAngle = _toScreenAngle(rotationDeg);
    final handleDx = center.dx + math.cos(handleScreenAngle) * _ringRadius;
    final handleDy = center.dy + math.sin(handleScreenAngle) * _ringRadius;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _RotationPivotPainter(
                center,
                Offset(handleDx, handleDy),
              ),
            ),
          ),
        ),
        Positioned(
          left: center.dx - 50,
          top: center.dy - _ringRadius - 40,
          child: IgnorePointer(
            child: SizedBox(
              width: 100,
              child: Text(
                '$angleLabel°',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  shadows: _labelShadows,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: center.dx - 50,
          top: center.dy + _ringRadius + 12,
          child: IgnorePointer(
            child: SizedBox(
              width: 100,
              child: Text(
                objectName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 10,
                  shadows: _labelShadows,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: handleDx - 24,
          top: handleDy - 24,
          child: Semantics(
            label: 'Rotate',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) {
                final box = context.findRenderObject()! as RenderBox;
                final point =
                    box.globalToLocal(details.globalPosition) - center;
                final screenAngle = math.atan2(point.dy, point.dx);
                final deg =
                    rotationSign *
                    (screenAngle - screenRefAngle) *
                    180 /
                    math.pi;
                onRotationChanged(_snapAngle(deg));
              },
              child: const SizedBox.square(dimension: 48),
            ),
          ),
        ),
        Positioned(
          left: handleDx - _handleRadius,
          top: handleDy - _handleRadius,
          child: IgnorePointer(
            child: Container(
              width: _handleRadius * 2,
              height: _handleRadius * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.cyanAccent,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .75),
                    offset: const Offset(0, 2),
                    blurRadius: 5,
                  ),
                ],
              ),
              child: const Icon(
                Icons.rotate_right,
                color: Color(0xff15343a),
                size: 18,
              ),
            ),
          ),
        ),
        Positioned(
          left: center.dx + _ringRadius + 8,
          top: center.dy - _ringRadius - 8,
          child: GestureDetector(
            onTap: onDismiss,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.85),
                border: Border.all(color: Colors.white30),
              ),
              child: const Icon(Icons.close, color: Colors.white70, size: 14),
            ),
          ),
        ),
      ],
    );
  }
}

class _RotationPivotPainter extends CustomPainter {
  const _RotationPivotPainter(this.pivot, this.handle);
  final Offset pivot, handle;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      pivot,
      handle,
      Paint()
        ..color = Colors.black54
        ..strokeWidth = 3,
    );
    canvas.drawLine(
      pivot,
      handle,
      Paint()
        ..color = Colors.white70
        ..strokeWidth = 1,
    );
    canvas.drawCircle(pivot, 4, Paint()..color = Colors.black87);
    canvas.drawCircle(pivot, 2.5, Paint()..color = Colors.cyanAccent);
  }

  @override
  bool shouldRepaint(_RotationPivotPainter old) =>
      pivot != old.pivot || handle != old.handle;
}
