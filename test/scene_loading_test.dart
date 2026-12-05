import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/rendering/scene_loading_view.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';

void main() {
  test('renderer only leaves preparing after reporting readiness/fallback', () {
    final c = SceneRendererController();
    addTearDown(c.dispose);
    expect(c.preparing, true);
    c.report(SceneBackend.gpu);
    expect(c.preparing, false);
    c.beginPreparing();
    expect(c.preparing, true);
    c.report(SceneBackend.canvas, reason: 'Unavailable');
    expect(c.preparing, false);
    c.beginPreparing();
    c.select(SceneBackend.canvas);
    expect(c.preparing, false);
    c.select(SceneBackend.gpu);
    expect(c.preparing, true);
    c.report(SceneBackend.gpu);
    expect(c.preparing, false);
  });
  testWidgets(
    'loading friend rotates, fits phones, and respects reduced motion',
    (tester) async {
      for (final reduced in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: RepaintBoundary(
                key: const Key('capture'),
                child: const SizedBox(
                  width: 320,
                  height: 440,
                  child: SceneLoadingView(),
                ),
              ),
            ),
          ),
        );
        expect(find.byKey(const Key('loading-friend-cube')), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.binding.hasScheduledFrame, !reduced);
        const dir = String.fromEnvironment('LOADING_SCREENSHOTS');
        if (dir.isNotEmpty) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('capture')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory(dir).create(recursive: true);
            await File(
              '$dir/loading-$reduced.png',
            ).writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
