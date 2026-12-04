// Run via integration_test/gpu_renderer_test.dart on a native device
// with --dart-define=GPU_TEST=true (headless tests have no GPU context).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_scene/scene.dart' as fs;
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:flatmates/geometry/geometry.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/gpu/camera_adapter.dart';
import 'package:flatmates/rendering/gpu/scene_adapter.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';

const enabled = bool.fromEnvironment('GPU_TEST');
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'real GPU resolves intersecting surfaces independent of submission order',
    (tester) async {
      await tester.runAsync(() async {
        await fs.Scene.initializeStaticResources();
        final source = Scene(globalIllumination: 1)
          ..camera = Camera(
            name: 'fixture',
            position: Vector3(0, 0, 5),
            target: Vector3.zero(),
            projection: ProjectionType.orthographic,
            orthographicScale: 1.5,
          );
        final controller = SceneRendererController();
        final adapter = GpuSceneAdapter(source, controller);
        addTearDown(() {
          adapter.dispose();
          source.dispose();
          controller.dispose();
        });
        Mesh crossed(String id, Color color, double slope) => Mesh(
          id: id,
          name: id,
          geometry: Geometry(
            id: id,
            name: id,
            colorSeed: 0,
            vertices: [
              Vector3(-1, -1, -slope),
              Vector3(1, -1, slope),
              Vector3(1, 1, slope),
              Vector3(-1, 1, -slope),
            ],
            faces: [
              [0, 1, 2, 3],
            ],
          ),
          material: MaterialModel(
            color: color,
            doubleSided: true,
            strokeEdges: false,
          ),
        );
        final red = crossed('red', Colors.red, 1),
            blue = crossed('blue', Colors.blue, -1);
        Future<Uint8List> render(String name) async {
          await adapter.sync();
          // Deterministic native fixture: await engine lighting resources too.
          // ignore: invalid_use_of_internal_member
          await adapter.scene.deferredResourcesSettled([
            fs.RenderView(camera: gpuCamera(source.camera!)),
          ]);
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          adapter.scene.render(
            gpuCamera(source.camera!),
            canvas,
            viewport: const Rect.fromLTWH(0, 0, 192, 192),
            pixelRatio: 1,
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(192, 192);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          const dir = String.fromEnvironment('GPU_SCREENSHOTS');
          if (dir.isNotEmpty) {
            await Directory(dir).create(recursive: true);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '$dir/$name.png',
            ).writeAsBytes(png!.buffer.asUint8List());
          }
          image.dispose();
          picture.dispose();
          return bytes!.buffer.asUint8List();
        }

        source.setMeshes([red, blue]);
        final first = await render('crossed');
        final left = (96 * 192 + 64) * 4, right = (96 * 192 + 128) * 4;
        expect(first[left + 2], greaterThan(first[left] + 80));
        expect(first[right], greaterThan(first[right + 2] + 80));
        source.setMeshes([blue, red]);
        final second = await render('crossed-reversed');
        expect(second, first);
        expect(controller.stats.value.geometryUploads, 2);
        for (var i = 0; i < 12; i++) {
          source.camera!.setPosition(Vector3(.01 * i, 0, 5));
          await adapter.sync();
        }
        expect(controller.stats.value.geometryUploads, 2);
        source.camera!.setPosition(Vector3(0, 0, 5));
        final back = crossed('back', Colors.blue, 0)..position.z = -1;
        final front = crossed('front', Colors.red, 0)..position.z = 1;
        source.setMeshes([back, front]);
        final opaque = await render('opaque');
        final center = (96 * 192 + 96) * 4;
        expect(opaque[center], greaterThan(opaque[center + 2] + 80));
        final stableUploads = controller.stats.value.geometryUploads;
        front.material = const MaterialModel(
          color: Colors.red,
          opacity: .5,
          doubleSided: true,
          strokeEdges: false,
        );
        final faded = await render('coverage-half');
        source.setMeshes([front, back]);
        expect(await render('coverage-reversed'), faded);
        var redPixels = 0, bluePixels = 0;
        for (var y = 50; y < 140; y++) {
          for (var x = 50; x < 140; x++) {
            final i = (y * 192 + x) * 4;
            if (faded[i] > faded[i + 2]) {
              redPixels++;
            } else {
              bluePixels++;
            }
          }
        }
        expect(redPixels / (redPixels + bluePixels), closeTo(.5, .08));
        front.material = const MaterialModel(
          color: Colors.red,
          opacity: 0,
          doubleSided: true,
          strokeEdges: false,
        );
        final invisible = await render('coverage-zero');
        expect(invisible[center + 2], greaterThan(invisible[center] + 80));
        expect(controller.stats.value.geometryUploads, stableUploads);
        front.material = const MaterialModel(
          color: Colors.red,
          doubleSided: true,
          strokeEdges: false,
        );
        // A real hole is absent geometry, not an alpha layer or a draw-order trick.
        front.geometry = Geometry(
          id: 'opening',
          name: 'opening',
          colorSeed: 0,
          vertices: [
            Vector3(-1, -1, 0),
            Vector3(1, -1, 0),
            Vector3(1, 1, 0),
            Vector3(-1, 1, 0),
            Vector3(-.3, -.3, 0),
            Vector3(.3, -.3, 0),
            Vector3(.3, .3, 0),
            Vector3(-.3, .3, 0),
          ],
          faces: [
            [0, 1, 5, 4],
            [1, 2, 6, 5],
            [2, 3, 7, 6],
            [3, 0, 4, 7],
          ],
        );
        final opening = await render('opening');
        expect(opening[center + 2], greaterThan(opening[center] + 80));
        expect(opening[left], greaterThan(opening[left + 2] + 80));
        expect(controller.stats.value.geometryUploads, stableUploads + 1);
        // A surface annotation still obeys occlusion by nearer geometry.
        final ink = Mesh(
          id: 'ink',
          name: 'ink',
          gpuUnlit: true,
          gpuLineWidth: .05,
          geometry: Geometry(
            id: 'ink',
            name: 'ink',
            colorSeed: 0,
            vertices: [Vector3(-1, 0, .5), Vector3(1, 0, .5)],
            faces: [
              [0, 1],
            ],
          ),
          material: const MaterialModel(
            color: Colors.green,
            doubleSided: true,
            strokeEdges: false,
          ),
        );
        source.setMeshes([front, back, ink]);
        final inked = await render('ink-occluded');
        expect(inked[center + 1], greaterThan(inked[center] + 30));
        expect(inked[left], greaterThan(inked[left + 1] + 30));
        final oneSided = crossed('one-sided', Colors.red, 0);
        oneSided.material = const MaterialModel(
          color: Colors.red,
          strokeEdges: false,
        );
        source.setMeshes([back, oneSided]);
        final frontFace = await render('front-face');
        expect(frontFace[center], greaterThan(frontFace[center + 2] + 80));
        oneSided.geometry = Geometry(
          id: 'back-face',
          name: 'back-face',
          colorSeed: 0,
          vertices: oneSided.geometry.vertices,
          faces: [
            [3, 2, 1, 0],
          ],
        );
        final backFace = await render('back-face');
        expect(backFace[center + 2], greaterThan(backFace[center] + 80));
        final floor = crossed('shadow-floor', Colors.white, 0);
        final caster = crossed('shadow-caster', Colors.white, 0)
          ..setScale(Vector3.all(.15))
          ..position.z = .3;
        source.setMeshes([floor, caster]);
        final shadowOff = await render('shadows-off');
        final beforeShadows = controller.stats.value.geometryUploads;
        controller.setShadows(true);
        final shadowOn = await render('shadows-on');
        var darkened = 0;
        for (var y = 112; y < 155; y++) {
          for (var x = 45; x < 100; x++) {
            final p = (y * 192 + x) * 4;
            if (shadowOff[p] - shadowOn[p] > 15) darkened++;
          }
        }
        expect(
          darkened,
          greaterThan(20),
          reason: 'The caster must shadow the receiving plane',
        );
        for (final resolution in SceneRendererController.shadowResolutions) {
          controller.setShadowResolution(resolution);
          final pixels = await render('shadows-$resolution');
          expect(adapter.sun.shadowMapResolution, resolution);
          expect(pixels, isNot(shadowOff));
          if (resolution != 1024) expect(pixels, isNot(shadowOn));
          expect(controller.stats.value.geometryUploads, beforeShadows);
        }
        controller.setShadowResolution(1024);
        expect(await render('shadows-resolution-restored'), shadowOn);
        caster.material = const MaterialModel(
          color: Colors.white,
          opacity: .5,
          doubleSided: true,
          strokeEdges: false,
        );
        final halfShadow = await render('shadows-half-caster');
        var fullDarkness = 0, halfDarkness = 0;
        for (var y = 112; y < 155; y++) {
          for (var x = 45; x < 100; x++) {
            final p = (y * 192 + x) * 4;
            fullDarkness += shadowOff[p] - shadowOn[p];
            halfDarkness += shadowOff[p] - halfShadow[p];
          }
        }
        expect(halfDarkness, greaterThan(0));
        expect(
          halfDarkness,
          lessThan(fullDarkness * .9),
          reason: 'A faded caster must not leave a solid shadow',
        );
        caster.material = const MaterialModel(
          color: Colors.white,
          doubleSided: true,
          strokeEdges: false,
        );
        controller.setSunAngle(2, 180);
        final rotated = await render('shadows-rotated');
        expect(rotated, isNot(shadowOn));
        controller.setShadows(false);
        expect(await render('shadows-disabled-again'), shadowOff);
        expect(controller.stats.value.geometryUploads, beforeShadows);
        controller.setShadows(true);
        caster.castsShadow = false;
        expect(await render('preview-no-shadow'), shadowOff);
        caster.castsShadow = true;
        caster.material = const MaterialModel(
          color: Colors.white,
          opacity: 0,
          doubleSided: true,
          strokeEdges: false,
        );
        expect(await render('hidden-caster'), shadowOff);
        controller.setShadows(false);
        source.clearMeshes();
        await adapter.sync();
        expect(controller.stats.value.nodes, 0);
      });
    },
    skip: !enabled,
  );
}
