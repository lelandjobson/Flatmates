import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:flatmates/geometry/geometry.dart' show Geometry, MaterialModel;
import 'package:flatmates/protoplane/meshes.dart' show regionGeometry;
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/cut_animation.dart';
import 'package:flatmates/room_builder/cut_effect.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/rendering/scene/planar_texture.dart';

void main() {
  testWidgets(
    'moving cut texture matches the same transformed paper geometry',
    (tester) async {
      final atlas = PlanarTextureAtlas();
      addTearDown(atlas.dispose);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      for (final (i, color) in [
        Colors.red,
        Colors.green,
        Colors.blue,
        Colors.yellow,
      ].indexed) {
        canvas.drawRect(
          Rect.fromLTWH((i % 2) * 16.0, (i ~/ 2) * 16.0, 16, 16),
          Paint()..color = color,
        );
      }
      final picture = recorder.endRecording();
      atlas.replace(picture.toImageSync(32, 32));
      picture.dispose();
      final frame = CraftPlane(
        id: 'paper',
        origin: Vector3.zero(),
        u: Vector3(1, 0, 0),
        v: Vector3(0, 1, 0),
        region: rectangle(1, 1),
        grids: [],
      );
      final texture = PlanarTexture(
        origin: frame.origin,
        u: frame.u,
        v: frame.v,
        bounds: frame.region.bounds,
        source: const Rect.fromLTWH(0, 0, 32, 32),
        atlas: atlas,
        onFaces: true,
      );
      final piece = CutPieceMesh(
        id: 'piece',
        geometry: regionGeometry('paper', frame, frame.region, .01),
        material: const MaterialModel(
          color: Colors.white,
          doubleSided: true,
          strokeEdges: false,
        ),
        pivot: Vector3(.5, .5, 0),
        normal: frame.normal,
        direction: frame.normal,
        style: CutEffectStyle.pop,
        planarTexture: texture,
      )..update(.5);
      final transform = piece.transformMatrix;
      final expected = Mesh(
        id: 'expected',
        name: 'Expected paper',
        geometry: Geometry(
          id: 'expected',
          name: 'Expected paper',
          vertices: [
            for (final p in piece.geometry.vertices) transform.transformed3(p),
          ],
          faces: piece.geometry.faces,
          colorSeed: 0,
        ),
        material: piece.material,
        shadeEdges: true,
        planarTexture: PlanarTexture(
          origin: transform.transformed3(frame.origin),
          u: transform.rotate3(frame.u.clone()),
          v: transform.rotate3(frame.v.clone()),
          bounds: frame.region.bounds,
          source: texture.source,
          atlas: atlas,
          onFaces: true,
        ),
      );
      final scene = Scene(globalIllumination: 1)
        ..camera = Camera(
          name: 'Paper',
          position: Vector3(1.5, 1.5, 3),
          target: Vector3(.5, .5, 0),
          projection: ProjectionType.orthographic,
          orthographicScale: .8,
        );
      addTearDown(scene.dispose);
      await tester.runAsync(() async {
        Future<List<int>> render(Mesh mesh) async {
          scene.setMeshes([mesh]);
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder)
            ..drawColor(Colors.black, ui.BlendMode.src);
          ScenePainter(
            scene: scene,
            debugOptions: const SceneDebugOptions(showWorldXyPlane: false),
          ).paint(canvas, const Size(200, 200));
          final picture = recorder.endRecording(),
              image = picture.toImageSync(200, 200);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final result = List<int>.of(bytes!.buffer.asUint8List());
          image.dispose();
          picture.dispose();
          return result;
        }

        final actual = await render(piece), reference = await render(expected);
        var different = 0, colored = 0;
        for (var i = 0; i < actual.length; i += 4) {
          if (actual[i] + actual[i + 1] + actual[i + 2] > 30) colored++;
          if ((actual[i] - reference[i]).abs() > 5 ||
              (actual[i + 1] - reference[i + 1]).abs() > 5 ||
              (actual[i + 2] - reference[i + 2]).abs() > 5) {
            different++;
          }
        }
        expect(colored, greaterThan(1000));
        expect(different, lessThan(50));
      });
    },
  );
}
