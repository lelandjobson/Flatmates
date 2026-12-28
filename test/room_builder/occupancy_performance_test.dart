@Tags(['benchmark'])
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/geometry/geometry.dart' show MaterialModel;
import 'package:flatmates/rendering/mesh.dart';
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/rendering/scene/scene.dart';
import 'package:flatmates/room_builder/assignment_links.dart';
import 'package:flatmates/room_builder/assignment_links_overlay.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/render_cache.dart';
import 'performance_test.dart' show distribution;

// Paired host/debug overlay CPU measurements; excludes 3D rendering, simulation,
// and GPU execution. All room walls are visible to stress occupancy occlusion.
void main() {
  final report = <String, Object>{
    'kind': 'Flutter host/debug occupancy overlay CPU',
  };
  tearDownAll(() {
    final json = const JsonEncoder.withIndent('  ').convert(report);
    debugPrint(json);
    const output = String.fromEnvironment('OCCUPANCY_BENCHMARK_OUTPUT');
    if (output.isNotEmpty) File(output).writeAsStringSync('$json\n');
  });
  for (final count in [8, 32]) {
    testWidgets('$count destinations: idle, animated friend, and camera pan', (
      tester,
    ) async {
      final world = RoomDemo.household32.createWorld();
      addTearDown(world.dispose);
      final scene = Scene();
      addTearDown(scene.dispose);
      final camera = Camera(
        name: 'benchmark',
        position: Vector3(9, 9, 9),
        target: Vector3(3, 0, -3),
        projection: ProjectionType.orthographic,
        orthographicScale: 6,
      );
      scene.camera = camera;
      final cache = RoomRenderCache();
      scene.addMeshes([
        for (final surface in world.surfaces.where((s) => s.wall))
          for (final (i, geometry) in cache.surfaceGeometry(surface).indexed)
            Mesh(
              id: '${surface.owner}/${surface.key}/$i',
              name: 'Wall',
              geometry: geometry,
              material: const MaterialModel(
                color: Colors.white,
                doubleSided: true,
              ),
            ),
      ]);
      final destinations = <AssignmentDestination>[];
      final items = world.entities.values
          .where((e) => e.item.category == 2)
          .toList();
      final friends = world.friends.values.toList();
      for (var i = 0; i < count; i++) {
        final item = items[i];
        destinations.add(
          AssignmentDestination(
            item.id,
            item.frame.point(
              item.object.region.bounds.center,
              item.item.height,
            ),
            [
              AssignmentOccupant(friends[i], [AssignmentSlot.morning]),
            ],
          ),
        );
      }
      // Also exercise the world-sized floor circles.
      for (final volume in world.volumes.take(count ~/ 4)) {
        final floor = world.surface(volume.id, 'floor')!;
        destinations.add(
          AssignmentDestination(
            'area-${volume.id}',
            floor.frame.point(floor.frame.region.bounds.center),
            [
              AssignmentOccupant(friends.first, [AssignmentSlot.residency]),
            ],
            floor: floor,
          ),
        );
      }
      final links = FriendAssignmentLinks(destinations);
      final moving = Mesh(
        id: '@friend/test/body',
        name: 'Animated friend',
        geometry: cache.itemMeshes(items.first).first.geometry,
        material: const MaterialModel(color: Colors.blue),
      );
      scene.addMesh(moving);
      final results = <String, Object>{
        'walls': scene.meshes.length - 1,
        'markers': destinations.length,
      };
      for (final enabled in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox.expand(
              child: AssignmentLinksOverlay(
                scene: scene,
                links: links,
                showIcons: enabled,
              ),
            ),
          ),
        );
        await tester.pump();
        for (final mode in ['unchanged', 'friend', 'pan']) {
          final samples = <int>[];
          for (var i = 0; i < 45; i++) {
            if (mode == 'pan') {
              final dx = i.isEven ? .01 : -.01;
              camera.setPosition(camera.position + Vector3(dx, 0, 0));
              camera.setTarget(camera.target + Vector3(dx, 0, 0));
            }
            final clock = Stopwatch()..start();
            if (mode == 'friend') {
              moving.position.x += .001;
              scene.markMeshesChanged({moving});
            } else {
              scene.notifyListeners();
            }
            await tester.pump(const Duration(milliseconds: 16));
            if (i >= 15) samples.add(clock.elapsedMicroseconds);
          }
          results['${enabled ? 'on' : 'off'}-$mode'] = distribution(samples);
        }
      }
      report['destinations$count'] = results;
      await tester.pumpWidget(const SizedBox());
    });
  }
}
