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
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart' show RoomItem;
import 'package:flatmates/room_builder/render_cache.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/planar_texture.dart';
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
        final adapter = GpuSceneAdapter(source, controller)
          ..viewport = const Size(192, 192);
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
          if (adapter.guideScene case final guides?) {
            guides.render(
              gpuCamera(source.camera!),
              canvas,
              viewport: const Rect.fromLTWH(0, 0, 192, 192),
              pixelRatio: 1,
            );
          }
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
        // Selection is material-only, including shadowed and retro variants.
        for (final shadows in [false, true]) {
          controller.setShadows(shadows);
          for (final retro in [false, true]) {
            controller.updateRetro(
              retro ? RetroRenderSettings.preset : const RetroRenderSettings(),
            );
            front.selectionGlow = 1;
            source.markMeshesChanged({front});
            final white = await render('selection-$shadows-$retro');
            for (var channel = 0; channel < 3; channel++) {
              expect(white[center + channel], greaterThanOrEqualTo(250));
            }
            front.selectionGlow = .5;
            source.markMeshesChanged({front});
            final half = await render('selection-half-$shadows-$retro');
            expect(half[center + 2], lessThan(white[center + 2]));
            front.selectionGlow = 0;
            source.markMeshesChanged({front});
            final restored = await render('selection-restored-$shadows-$retro');
            expect(restored[center + 2], lessThan(half[center + 2]));
            expect(controller.stats.value.geometryUploads, stableUploads);
          }
        }
        controller.setShadows(false);
        controller.updateRetro(const RetroRenderSettings());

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
        controller.resetSun();
        // A textured, non-axis-aligned surface exposes every independent effect.
        final atlas = PlanarTextureAtlas();
        addTearDown(atlas.dispose);
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        for (var y = 0; y < 32; y++) {
          for (var x = 0; x < 32; x++) {
            canvas.drawRect(
              Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
              Paint()
                ..color = (x + y) % 2 == 0
                    ? const Color(0xff869c73)
                    : const Color(0xffcabe9a),
            );
          }
        }
        final picture = recorder.endRecording();
        atlas.replace(await picture.toImage(32, 32));
        picture.dispose();
        final retroMesh = Mesh(
          id: 'retro',
          name: 'retro',
          geometry: floor.geometry,
          rotation: Vector3(0, 0, .17),
          position: Vector3(.023, .017, 0),
          planarTexture: PlanarTexture(
            origin: Vector3.zero(),
            u: Vector3(1, 0, 0),
            v: Vector3(0, 1, 0),
            bounds: const Rect.fromLTWH(-1, -1, 2, 2),
            source: const Rect.fromLTWH(0, 0, 32, 32),
            atlas: atlas,
          ),
          material: const MaterialModel(
            color: Colors.white,
            doubleSided: true,
            strokeEdges: false,
          ),
        );
        source.setMeshes([retroMesh]);
        final clean = await render('retro-clean');
        final retroUploads = controller.stats.value.geometryUploads;
        final atlasUploads = controller.stats.value.textureUploads;
        for (final (name, settings) in [
          (
            'pixels',
            const RetroRenderSettings(pixelation: true, smoothing: false),
          ),
          ('colors', const RetroRenderSettings(reducedColors: true)),
          ('dither', const RetroRenderSettings(dithering: true)),
          ('textures', const RetroRenderSettings(coarseTextures: true)),
          ('vertices', const RetroRenderSettings(vertexSnapping: true)),
          ('wobble', const RetroRenderSettings(textureWobble: true)),
          ('preset', RetroRenderSettings.preset),
        ]) {
          controller.updateRetro(settings);
          final rendered = await render('retro-$name');
          expect(rendered, isNot(clean), reason: '$name must affect the image');
          if (name == 'pixels') {
            for (var y = 0; y < 192; y += 3) {
              for (var x = 0; x < 192; x += 3) {
                final first = (y * 192 + x) * 4;
                for (var dy = 0; dy < 3; dy++) {
                  for (var dx = 0; dx < 3; dx++) {
                    final p = ((y + dy) * 192 + x + dx) * 4;
                    expect(
                      rendered.sublist(p, p + 4),
                      rendered.sublist(first, first + 4),
                    );
                  }
                }
              }
            }
          }
          expect(
            await render('retro-$name-idle'),
            rendered,
            reason: 'No idle shimmer',
          );
          expect(controller.stats.value.geometryUploads, retroUploads);
          expect(controller.stats.value.textureUploads, atlasUploads);
        }
        controller.setShadows(true);
        source.setMeshes([
          retroMesh,
          crossed('retro-caster', Colors.white, 0)
            ..setScale(Vector3.all(.2))
            ..position.z = .3,
        ]);
        await render('retro-shadows');
        controller.setShadows(false);
        source.setMeshes([retroMesh]);
        controller.resetRetro();
        expect(await render('retro-reset'), clean);

        // Full-resolution guides remain visible through holes and occluded by solids.
        final guide = Mesh(
          id: 'guide',
          name: 'guide',
          gpuUnlit: true,
          gpuGuide: true,
          gpuLineWidth: .02,
          geometry: ink.geometry,
          material: const MaterialModel(
            color: Colors.green,
            doubleSided: true,
            strokeEdges: false,
          ),
        );
        source.setMeshes([front, back]);
        source.gpuOverlays = [guide];
        controller.applyRetroPreset();
        final guided = await render('retro-guides');
        expect(adapter.guideScene, isNotNull);
        expect(guided[center + 1], greaterThan(guided[center] + 30));
        expect(guided[left], greaterThan(guided[left + 1] + 30));
        int greenCount(Uint8List pixels) {
          var count = 0;
          for (var i = 0; i < pixels.length; i += 4) {
            if (pixels[i + 1] > pixels[i] + 30 &&
                pixels[i + 1] > pixels[i + 2] + 30) {
              count++;
            }
          }
          return count;
        }

        front.material = const MaterialModel(
          color: Colors.red,
          opacity: .5,
          doubleSided: true,
          strokeEdges: false,
        );
        final halfGuided = await render('retro-guide-fade');
        front.material = const MaterialModel(
          color: Colors.red,
          opacity: 0,
          doubleSided: true,
          strokeEdges: false,
        );
        final openGuided = await render('retro-guide-hidden-wall');
        expect(greenCount(halfGuided), greaterThan(greenCount(guided)));
        expect(greenCount(halfGuided), lessThan(greenCount(openGuided)));
        source.gpuOverlays = [];
        await render('retro-guides-removed');
        expect(adapter.guideScene, isNull);
        controller.resetRetro();
        controller.setShadows(false);
        source.camera = Camera(
          name: 'blob',
          position: Vector3(0, 5, 0),
          target: Vector3.zero(),
          up: Vector3(0, 0, -1),
          projection: ProjectionType.orthographic,
          orthographicScale: 1.5,
        );
        final receiver = crossed('blob-floor', Colors.white, 0)
          ..rotation.x = -1.5707963267948966;
        final blob =
            Mesh(
                id: '@blob/fixture',
                name: 'Blob',
                geometry: receiver.geometry,
                rotation: receiver.rotation.clone(),
                position: Vector3(0, .002, 0),
                gpuUnlit: true,
                castsShadow: false,
                material: const MaterialModel(
                  color: Colors.black,
                  opacity: .38,
                  strokeEdges: false,
                  doubleSided: true,
                ),
              )
              ..blobShadow = const BlobShadow(
                center: Offset.zero,
                radius: Size(.65, .65),
                blur: .8,
              );
        source.setMeshes([receiver]);
        final noBlob = await render('blob-off');
        source.setMeshes([receiver, blob]);
        final softBlob = await render('blob-on');
        expect(softBlob[center], lessThan(noBlob[center] - 20));
        expect(softBlob[center], greaterThan(100));
        final rim = (96 * 192 + 131) * 4;
        expect(softBlob[rim], greaterThan(softBlob[center]));
        final outside = (96 * 192 + 149) * 4;
        expect(softBlob[outside], noBlob[outside]);
        final blobUploads = controller.stats.value.geometryUploads;
        blob.blobShadow = const BlobShadow(
          center: Offset(.6, 0),
          radius: Size(.65, .65),
          blur: .8,
        );
        source.markMeshesChanged({blob});
        final movedBlob = await render('blob-moved');
        expect(movedBlob[center], greaterThan(softBlob[center]));
        expect(controller.stats.value.geometryUploads, blobUploads);
        // Foreground geometry must occlude the translucent shadow.
        final occluder = crossed('blob-occluder', Colors.red, 0)
          ..rotation.x = -1.5707963267948966
          ..position.y = .1;
        source.setMeshes([receiver, blob, occluder]);
        final blockedBlob = await render('blob-occluded');
        source.setMeshes([receiver, occluder]);
        expect(await render('blob-occluded-off'), blockedBlob);
        // Creases use the same depth and coverage rules as their parent.
        controller.setShadows(false);
        controller.resetRetro();
        source.camera = Camera(
          name: 'edge-fixture',
          position: Vector3(0, 0, 5),
          target: Vector3.zero(),
          projection: ProjectionType.orthographic,
          orthographicScale: 1.5,
        );
        final edged = Mesh(
          id: 'edged',
          name: 'edged',
          creaseEdges: true,
          geometry: Geometry(
            id: 'edged',
            name: 'edged',
            vertices: [
              Vector3(-.75, -.75, 0),
              Vector3(.75, -.75, 0),
              Vector3(.75, .75, 0),
              Vector3(-.75, .75, 0),
            ],
            faces: [
              [0, 1, 2],
              [0, 2, 3],
            ],
          ),
          material: const MaterialModel(
            color: Colors.white,
            doubleSided: true,
            strokeEdges: false,
          ),
        );
        source.setMeshes([edged]);
        controller.updateMeshEdges(const MeshEdgeSettings(width: 3));
        final outlined = await render('mesh-edges');
        final edgePixel = (96 * 192 + 48) * 4;
        expect(outlined[edgePixel], inInclusiveRange(45, 95));
        expect(outlined[center], greaterThan(240)); // No triangle diagonal.
        final edgeUploads = controller.stats.value.geometryUploads;
        final patternPixels = <LinePattern, int>{};
        for (final pattern in LinePattern.values) {
          controller.updateMeshEdges(
            MeshEdgeSettings(width: 3, color: Colors.black, pattern: pattern),
          );
          final image = await render('mesh-pattern-${pattern.name}');
          patternPixels[pattern] = [
            for (var y = 50; y < 142; y++)
              if (image[(y * 192 + 48) * 4] < 100) y,
          ].length;
        }
        expect(patternPixels[LinePattern.solid], greaterThan(85));
        expect(patternPixels[LinePattern.dotted], inInclusiveRange(10, 35));
        expect(patternPixels[LinePattern.dashed], inInclusiveRange(45, 70));
        expect(patternPixels[LinePattern.longDash], inInclusiveRange(65, 85));
        expect(patternPixels[LinePattern.dashDot], inInclusiveRange(30, 60));
        expect(controller.stats.value.geometryUploads, edgeUploads);
        controller.updateMeshEdges(const MeshEdgeSettings(width: 3));

        controller.updateMeshEdges(
          controller.meshEdges.copyWith(enabled: false),
        );
        final plain = await render('mesh-edges-off');
        expect(plain[edgePixel], greaterThan(outlined[edgePixel] + 100));
        controller.updateMeshEdges(
          controller.meshEdges.copyWith(
            enabled: true,
            color: const Color(0xffff0000),
            width: 4,
          ),
        );
        final recolored = await render('mesh-edges-color-width');
        expect(recolored[edgePixel], greaterThan(220));
        expect(recolored[edgePixel + 1], lessThan(30));
        expect(controller.stats.value.geometryUploads, edgeUploads);
        // The foreground must hide the lines as well as the surface.
        final edgeCover = crossed('edge-cover', Colors.blue, 0)
          ..position.z = .1;
        source.setMeshes([edged, edgeCover]);
        final covered = await render('mesh-edges-covered');
        controller.updateMeshEdges(
          controller.meshEdges.copyWith(enabled: false),
        );
        expect(await render('mesh-edges-covered-off'), covered);
        source.setMeshes([edged]);
        edged.material = const MaterialModel(
          color: Colors.white,
          doubleSided: true,
          strokeEdges: false,
          opacity: .25,
        );
        controller.updateMeshEdges(
          controller.meshEdges.copyWith(enabled: true),
        );
        final fadedEdges = await render('mesh-edges-faded');
        final coveredPixels = [
          for (var y = 64; y < 128; y++)
            if (fadedEdges[(y * 192 + 48) * 4 + 3] > 0) y,
        ].length;
        expect(coveredPixels, inInclusiveRange(8, 25));
        edged.material = const MaterialModel(
          color: Colors.white,
          doubleSided: true,
          strokeEdges: false,
          opacity: 0,
        );
        controller.updateMeshEdges(
          controller.meshEdges.copyWith(enabled: true),
        );
        final hiddenEdges = await render('mesh-edges-hidden');
        expect(hiddenEdges[edgePixel + 3], 0);

        // Real room adjacency: floor borders remain solid, the shared top edge
        // is one patterned batch, and disabling it does not leave a solid copy.
        final rooms = RoomBuilderController();
        addTearDown(rooms.dispose);
        for (final p in [const Offset(.75, .75), const Offset(2.25, .75)]) {
          expect(rooms.place(rooms.preview(RoomItem.square, p)), isNull);
        }
        final cache = RoomRenderCache();
        cache.floorEdges.update(
          rooms.surfaces,
          rooms.volumeGraph,
          cache.surfaceGeometry,
        );
        source.camera = Camera(
          name: 'floor-seams',
          position: Vector3(1.5, 5, -.75),
          target: Vector3(1.5, 0, -.75),
          up: Vector3(0, 0, -1),
          projection: ProjectionType.orthographic,
          orthographicScale: 2,
        );
        source.setMeshes([
          for (final surface in rooms.surfaces.where((s) => s.key == 'floor'))
            for (final geometry in cache.surfaceGeometry(surface))
              Mesh(
                id: geometry.id,
                name: geometry.id,
                geometry: geometry,
                creaseEdges: true,
                edgeCategory: MeshEdgeCategory.floors,
                edgeTopology: cache.floorEdges.topology[geometry],
                material: const MaterialModel(
                  color: Colors.white,
                  doubleSided: true,
                  strokeEdges: false,
                ),
              ),
        ]);
        controller.updateMeshEdges(
          const MeshEdgeSettings(width: 3, color: Colors.black),
        );
        controller.updateMeshEdges(const MeshEdgeSettings(color: Colors.black));
        final thinDots = await render('floor-seams-thin-dots');
        expect(
          [
            for (var y = 64; y < 128; y++)
              if (thinDots[(y * 192 + 96) * 4] < 230) y,
          ].length,
          greaterThan(3),
        );
        controller.updateMeshEdges(
          const MeshEdgeSettings(width: 3, color: Colors.black),
        );
        final dottedFloor = await render('floor-seams-dotted');
        int darkAt(Uint8List bytes, int x) => [
          for (var y = 64; y < 128; y++)
            if (bytes[(y * 192 + x) * 4] < 100) y,
        ].length;
        expect(darkAt(dottedFloor, 96), inInclusiveRange(8, 25));
        expect(darkAt(dottedFloor, 24), greaterThan(60));
        final floorUploads = controller.stats.value.geometryUploads;
        controller.updateMeshEdges(
          controller.meshEdges.withCategory(
            MeshEdgeCategory.floorSeams,
            const MeshEdgeSettings(enabled: false),
          ),
        );
        final noSeams = await render('floor-seams-hidden');
        expect(darkAt(noSeams, 96), 0);
        expect(darkAt(noSeams, 24), greaterThan(60));
        controller.updateMeshEdges(
          controller.meshEdges
              .withCategory(
                MeshEdgeCategory.floors,
                const MeshEdgeSettings(enabled: false),
              )
              .withCategory(
                MeshEdgeCategory.floorSeams,
                const MeshEdgeSettings(
                  width: 3,
                  color: Color(0xffff0000),
                  pattern: LinePattern.dashed,
                ),
              ),
        );
        final onlySeams = await render('floor-seams-only');
        expect(onlySeams[(96 * 192 + 24) * 4], greaterThan(240));
        expect(
          [
            for (var y = 64; y < 128; y++)
              if (onlySeams[(y * 192 + 96) * 4] > 200 &&
                  onlySeams[(y * 192 + 96) * 4 + 1] < 50)
                y,
          ].length,
          greaterThan(20),
        );
        expect(controller.stats.value.geometryUploads, floorUploads);
        source.clearMeshes();
        await adapter.sync();
        expect(controller.stats.value.nodes, 0);
      });
    },
    skip: !enabled,
  );
}
