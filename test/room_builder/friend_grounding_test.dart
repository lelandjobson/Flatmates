import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:flatmates/geometry/geometry.dart' show MaterialModel;
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/blob_shadows.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/model.dart';
import 'view_test.dart' show app;

void main() {
  test(
    'idle, walking and reveal keep all friend bottoms above floor shadows without rebuilding bodies',
    () {
      final world = RoomBuilderController();
      final simulation = RoomFriendSimulation();
      addTearDown(world.dispose);
      addTearDown(simulation.dispose);
      world.place(world.preview(RoomItem.floor, const Offset(.75, .75)));
      final floor = world.volumes.single;
      world.friends.clear();
      for (var kind = 0; kind < 3; kind++) {
        final f = RoomFriend(
          id: 'friend-$kind',
          kind: kind,
          level: 1,
          discovery: const Offset(.75, .75),
          collected: true,
          homeVolume: floor.id,
        );
        world.friends[f.id] = f;
      }
      simulation.sync(world);
      final shadows = RoomBlobShadows()
        ..rebuild(world, simulation, const BlobShadowSettings());
      final shadowTop = shadows.meshes
          .expand((m) => m.geometry.vertices)
          .map((p) => p.y)
          .reduce(math.max);
      final geometry = {
        for (final a in simulation.actors.values) a.id: a.body.geometry,
      };
      final builds = shadows.geometryBuilds;
      for (var sample = 0; sample <= 120; sample++) {
        for (final actor in simulation.actors.values) {
          actor.phase = sample * math.pi / 60;
          actor.moving = sample.isOdd;
        }
        simulation.tick(world, 0);
        for (final actor in simulation.actors.values) {
          for (final reveal in <double?>[null, sample / 120]) {
            if (reveal != null) simulation.reveal(world, actor.id, reveal);
            final bottom = actor.body.geometry.vertices
                .map((p) => actor.body.transformMatrix.transformed3(p).y)
                .reduce(math.min);
            expect(
              bottom,
              greaterThanOrEqualTo(shadowTop + .0029),
              reason: '${actor.id}, sample $sample, reveal $reveal',
            );
            expect(actor.body.geometry, same(geometry[actor.id]));
            expect(actor.eyes.position, actor.body.position);
            expect(actor.eyes.scale, actor.body.scale);
          }
          simulation.reveal(world, actor.id, 1);
        }
        shadows.updateFriends(world, simulation, const BlobShadowSettings());
      }
      expect(shadows.geometryBuilds, builds);
    },
  );

  testWidgets(
    'Canvas floors and floor shadows never erase friend silhouettes at different camera angles',
    (tester) async {
      final world = RoomBuilderController();
      final simulation = RoomFriendSimulation();
      addTearDown(world.dispose);
      addTearDown(simulation.dispose);
      world.place(world.preview(RoomItem.floor, const Offset(.75, .75)));
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final rendered = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final floors = rendered.meshes
          .where((m) => m.id.contains('/floor/') && !m.id.startsWith('@'))
          .toList();
      expect(floors, isNotEmpty);
      final scene = Scene(globalIllumination: 1);
      addTearDown(scene.dispose);
      final floor = world.volumes.single;
      world.friends.clear();
      for (var kind = 0; kind < 3; kind++) {
        final f = RoomFriend(
          id: 'friend-$kind',
          kind: kind,
          level: 1,
          discovery: const Offset(.75, .75),
          collected: true,
          homeVolume: floor.id,
        );
        world.friends[f.id] = f;
      }
      simulation.sync(world);
      final shadows = RoomBlobShadows()
        ..rebuild(world, simulation, const BlobShadowSettings(offset: 0));
      Future<int> bodyPixels(List<Mesh> meshes) async {
        scene.setMeshes(meshes);
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..drawColor(Colors.black, BlendMode.src);
        ScenePainter(
          scene: scene,
          debugOptions: const SceneDebugOptions(showWorldXyPlane: false),
        ).paint(canvas, const Size(240, 240));
        final picture = recorder.endRecording();
        final image = picture.toImageSync(240, 240);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        var count = 0;
        for (var i = 0; i < bytes.lengthInBytes; i += 4) {
          if (bytes.getUint8(i) > 150 &&
              bytes.getUint8(i + 1) < 80 &&
              bytes.getUint8(i + 2) > 150) {
            count++;
          }
        }
        image.dispose();
        picture.dispose();
        return count;
      }

      await tester.runAsync(() async {
        for (var angle = 0; angle < 4; angle++) {
          final yaw = math.pi / 4 + angle * math.pi / 2;
          scene.camera = Camera(
            name: 'Grounding',
            position: Vector3(
              .75 + 3 * math.cos(yaw),
              3,
              -.75 + 3 * math.sin(yaw),
            ),
            target: Vector3(.75, 0, -.75),
            projection: ProjectionType.orthographic,
            orthographicScale: 1.8,
          );
          for (final actor in simulation.actors.values) {
            actor.body.material = const MaterialModel(
              color: Color(0xffff00ff),
              doubleSided: true,
              strokeEdges: false,
            );
            for (final offset in [
              const Offset(.3, .3),
              const Offset(.75, .75),
              const Offset(1.2, 1.2),
            ]) {
              actor.body.position.setValues(
                offset.dx,
                actor.body.position.y,
                -offset.dy,
              );
              shadows.updateFriends(
                world,
                simulation,
                const BlobShadowSettings(offset: 0),
              );
              final isolated = await bodyPixels([actor.body]);
              final grounded = await bodyPixels([
                ...floors,
                ...shadows.meshes,
                actor.body,
              ]);
              expect(isolated, greaterThan(20));
              expect(
                grounded,
                greaterThanOrEqualTo(isolated * .98),
                reason:
                    '${actor.id}, yaw $yaw, $offset: $grounded / $isolated pixels',
              );
            }
          }
        }
      });
      await tester.pumpWidget(const SizedBox());
    },
  );
}
