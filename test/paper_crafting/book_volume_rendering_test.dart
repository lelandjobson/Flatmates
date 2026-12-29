import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/ui/book/page_turn.dart';

void main() {
  testWidgets('angled slab covers remain painted across the whole fan', (
    tester,
  ) async {
    const size = Size(132, 214);
    const thickness = 12.0, perspective = 1 / 660, depth = -88.0;
    for (final degrees in [0.0, -65.0, 65.0, -73.0, 73.0, -81.0, 81.0]) {
      final angle = degrees * math.pi / 180;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: const Key('capture'),
              child: SizedBox(
                width: 300,
                height: 360,
                child: ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: Opacity(
                      opacity: .9,
                      child: BookVolume(
                        angle: angle,
                        size: size,
                        thickness: thickness,
                        perspective: perspective,
                        viewDepth: depth,
                        front: const ColoredBox(color: Color(0xff00ff00)),
                        back: const ColoredBox(color: Color(0xffff0000)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('capture')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final projection = bookVolumeProjection(
            angle: angle,
            perspective: perspective,
            depth: depth,
          )..translateByDouble(0, 0, thickness / 2, 1);
          for (final fraction in [-.25, 0.0, .25]) {
            final point =
                const Offset(150, 180) +
                MatrixUtils.transformPoint(
                  projection,
                  Offset(size.width * fraction, 0),
                );
            final pixel =
                (point.dy.floor() * image.width + point.dx.floor()) * 4;
            expect(
              pixels.getUint8(pixel + 1),
              greaterThan(200),
              reason: 'Front cover missing at $degrees°, fraction $fraction',
            );
            expect(pixels.getUint8(pixel), lessThan(20));
          }
        } finally {
          image.dispose();
        }
      });
    }
  });
}
