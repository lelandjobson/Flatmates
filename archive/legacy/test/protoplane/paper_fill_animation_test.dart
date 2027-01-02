import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flatmates/protoplane/completion.dart';
import 'package:flatmates/protoplane/dev_settings.dart';
import 'package:flatmates/protoplane/geometry.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/protoplane/paper_effects.dart';
import 'package:flatmates/protoplane/paper_fill_animation.dart';
import 'package:flatmates/protoplane/storage.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;

void main() {
  test(
    'fill preference round-trips, defaults for old saves, rejects unknowns',
    () {
      final settings = ProtoplaneSettings();
      for (final mode in PaperFillAnimation.values) {
        settings.paperFillAnimation = mode;
        final restored = ProtoplaneSettings()..load(settings.toJson());
        expect(restored.paperFillAnimation, mode);
      }
      settings.load(settings.toJson()..remove('paperFillAnimation'));
      expect(settings.paperFillAnimation, PaperFillAnimation.flyIn);
      expect(
        () => settings.load({
          ...settings.toJson(),
          'paperFillAnimation': 'unknown',
        }),
        throwsFormatException,
      );
    },
  );

  testWidgets('devtools dropdown selects each fill style on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = ProtoplaneSettings();
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 350,
            height: 460,
            child: ProtoplaneDevToolsPanel(
              settings: settings,
              store: ProtoplaneStorage(),
              changed: () => changes++,
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    final dropdown = find.byKey(const ValueKey('paper-fill-animation'));
    final scrollable = find
        .ancestor(
          of: find.text('Implied protoplanes'),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(dropdown, 180, scrollable: scrollable);
    for (final mode in [
      PaperFillAnimation.fade,
      PaperFillAnimation.pixelFill,
      PaperFillAnimation.flyIn,
    ]) {
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('${mode.label} · ${mode.durationMs} ms').last);
      await tester.pumpAndSettle();
      expect(settings.paperFillAnimation, mode);
      expect(tester.takeException(), isNull);
    }
    expect(changes, 3);
  });

  for (final mode in PaperFillAnimation.values) {
    testWidgets(
      '${mode.label} renders progressively, preserves holes, and finishes on time',
      (tester) async {
        final region = Region(
          const [Offset.zero, Offset(1, 0), Offset(1, 1), Offset(0, 1)],
          [
            const [
              Offset(.35, .35),
              Offset(.65, .35),
              Offset(.65, .65),
              Offset(.35, .65),
            ],
          ],
        );
        final plane = CraftPlane(
          id: 'fill-plane',
          origin: Vector3.zero(),
          u: Vector3(1, 0, 0),
          v: Vector3(0, 1, 0),
          region: region,
          grids: const [],
        );
        final paper = CraftObject(
          id: 'fill-paper',
          planeId: plane.id,
          kind: CraftKind.paperSheet,
          region: region,
        );
        final completion = PaperCompletion(
          action: PaperAction.placement,
          plane: plane,
          trace: region.outer,
          paper: [paper],
          placedIds: {paper.id},
          affectedIds: {paper.id},
        );
        final scene = Scene(globalIllumination: 1)
          ..camera = Camera(
            name: 'fill-camera',
            position: Vector3(.5, .5, 3),
            target: Vector3(.5, .5, 0),
            projection: ProjectionType.orthographic,
            orthographicScale: 1,
          );
        addTearDown(scene.dispose);
        late PaperEffects effects;
        await tester.runAsync(() async {
          effects = PaperEffects(const TestVSync(), random: math.Random(42));
        });
        addTearDown(effects.dispose);
        Future<ByteData> render({String? stage}) async {
          return (await tester.runAsync(() async {
            final recorder = ui.PictureRecorder();
            PaperEffectsPainter(
              effects,
              scene,
            ).paint(Canvas(recorder), const Size(400, 400));
            final picture = recorder.endRecording();
            final image = await picture.toImage(400, 400);
            picture.dispose();
            final bytes = (await image.toByteData())!;
            if (stage != null) {
              final png = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File(
                '/tmp/paper-fill-${mode.name}-$stage.png',
              ).writeAsBytes(png.buffer.asUint8List());
            }
            image.dispose();
            return bytes;
          }))!;
        }

        (double, double) massAndCenter(ByteData bytes) {
          var mass = 0.0, weightedX = 0.0;
          for (var y = 0; y < 400; y++) {
            for (var x = 0; x < 400; x++) {
              final a = bytes.getUint8((y * 400 + x) * 4 + 3).toDouble();
              mass += a;
              weightedX += x * a;
            }
          }
          return (mass, weightedX / mass);
        }

        Future<void> play({bool reduced = false}) => effects.play(
          completion,
          duration: const Duration(milliseconds: 850),
          shake: true,
          reducedMotion: reduced,
          fillAnimation: mode,
        );

        await play();
        expect(effects.hiddenIds, {paper.id});
        await tester.pump();
        final quarter = mode.durationMs ~/ 4;
        await tester.pump(Duration(milliseconds: quarter));
        final early = await render(stage: 'early');
        await tester.pump(Duration(milliseconds: quarter * 2));
        final late = await render(stage: 'late');
        final earlyStats = massAndCenter(early),
            lateStats = massAndCenter(late);
        if (mode == PaperFillAnimation.flyIn) {
          expect(lateStats.$2, greaterThan(earlyStats.$2 + 30));
          expect(lateStats.$1 / earlyStats.$1, closeTo(1, .02));
        } else {
          expect(lateStats.$1 / earlyStats.$1, closeTo(3, .3));
          // The central hole remains fully transparent throughout the reveal.
          for (final bytes in [early, late]) {
            expect(bytes.getUint8((200 * 400 + 200) * 4 + 3), 0);
            expect(bytes.getUint8((90 * 400 + 200) * 4 + 3), 0);
          }
        }
        if (mode == PaperFillAnimation.pixelFill) {
          expect(
            (await render()).buffer.asUint8List(),
            late.buffer.asUint8List(),
            reason: 'The shuffled cell order must stay stable between paints',
          );
        }
        expect(effects.bakedSurfaces, 0);
        await tester.pump(Duration(milliseconds: quarter - 1));
        expect(effects.activeCount, 1);
        await tester.pump(const Duration(milliseconds: 1));
        expect(effects.activeCount, 0);
        expect(effects.hiddenIds, isEmpty);

        // Reduced motion uses a stationary, short fade for every selection.
        await play(reduced: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final reduced = await render();
        expect(massAndCenter(reduced).$2, closeTo(199.5, 1));
        expect(reduced.getUint8((150 * 400 + 150) * 4 + 3), closeTo(128, 1));
        expect(effects.shake, Offset.zero);
        await play(reduced: true);
        expect(
          effects.activeCount,
          1,
          reason: 'Replacing a fill cancels its predecessor',
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(effects.activeCount, 0);
        expect(effects.hiddenIds, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
