import 'dart:ui' as ui;

import 'package:flatmates/geometry/geometry.dart';
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/room_builder/friend_hover_outline.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/selection_glow.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Scene scene;
  late Mesh body;
  late RoomSelectionGlow glow;
  late RoomFriendHoverOutlinePainter painter;
  setUp(() {
    body = Mesh(
      id: '@friend/test/body',
      name: 'Friend',
      geometry: Geometry(
        id: 'body',
        name: 'Body',
        vertices: [
          Vector3(-.5, -.5, 0),
          Vector3(.5, -.5, 0),
          Vector3(.5, .5, 0),
          Vector3(-.5, .5, 0),
        ],
        // Deliberately mixed winding: no diagonal seam or canceling fills.
        faces: [
          [0, 1, 2],
          [3, 2, 0],
        ],
      ),
      material: const MaterialModel(color: ui.Color(0xffaa66bb)),
    );
    scene = Scene()
      ..camera = Camera(
        name: 'Test',
        position: Vector3(0, 0, 4),
        projection: ProjectionType.orthographic,
        orthographicScale: 1,
      )
      ..addMesh(body);
    glow = RoomSelectionGlow()
      ..hovered = (kind: SelectionKind.friend, id: 'test');
    painter = RoomFriendHoverOutlinePainter(scene: scene, glow: glow);
    addTearDown(scene.dispose);
  });

  Future<ui.Color Function(int, int)> render() async {
    final recorder = ui.PictureRecorder();
    painter.paint(ui.Canvas(recorder), const ui.Size(100, 100));
    final picture = recorder.endRecording();
    final image = await picture.toImage(100, 100);
    final bytes = (await image.toByteData())!;
    image.dispose();
    picture.dispose();
    return (x, y) {
      final i = (y * 100 + x) * 4;
      return ui.Color.fromARGB(
        bytes.getUint8(i + 3),
        bytes.getUint8(i),
        bytes.getUint8(i + 1),
        bytes.getUint8(i + 2),
      );
    };
  }

  test(
    'solid thick configured-color contour, no shadow, fill or triangle seams',
    () async {
      final pixel = await render();
      expect(pixel(22, 50), glow.color);
      expect(pixel(23, 50), glow.color);
      expect(pixel(20, 50).a, 0);
      expect(pixel(19, 50).a, 0);
      for (var x = 27; x < 74; x++) {
        for (var y = 27; y < 74; y++) {
          expect(pixel(x, y).a, 0, reason: 'Internal mesh ink at $x, $y');
        }
      }
      glow.color = const ui.Color(0xffaabb33);
      final repeat = await render();
      expect(repeat(22, 50), glow.color);
    },
  );

  test(
    'camera/actor changes retain screen width and update cached shape',
    () async {
      await render();
      scene.camera!.orthographicScale = 2;
      var pixel = await render();
      expect(pixel(35, 50), glow.color);
      expect(pixel(22, 50).a, 0);
      body.setPosition(Vector3(.5, 0, 0));
      pixel = await render();
      expect(pixel(47, 50), glow.color);
      expect(pixel(35, 50).a, 0);
      body.geometry = Geometry(
        id: 'cut',
        name: 'Cut',
        vertices: body.geometry.vertices,
        faces: [
          [0, 1, 2],
        ],
      );
      pixel = await render();
      expect(pixel(47, 50).a, 0);
    },
  );

  test('only visible, currently hovered friends receive the contour', () async {
    for (final target in <RoomTarget?>[
      null,
      (kind: SelectionKind.object, id: 'test'),
      (kind: SelectionKind.friend, id: 'missing'),
    ]) {
      glow.hovered = target;
      expect((await render())(22, 50).a, 0);
    }
    glow.hovered = (kind: SelectionKind.friend, id: 'test');
    body.visible = false;
    expect((await render())(22, 50).a, 0);
    body.visible = true;
    expect((await render())(22, 50).a, 1);
    body.material = const MaterialModel(
      color: ui.Color(0xffaa66bb),
      opacity: .25,
    );
    expect((await render())(22, 50).a, closeTo(.25, .01));
    body.material = const MaterialModel(
      color: ui.Color(0xffaa66bb),
      opacity: 0,
    );
    expect((await render())(22, 50).a, 0);
  });
}
