@Tags(['benchmark'])
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';

// Host/debug CPU measurements, not device GPU/FPS claims. Run serially:
// flutter test test/room_builder/performance_test.dart --reporter expanded
// --dart-define=ROOM_BENCHMARK_OUTPUT=/tmp/room-builder.json
Map<String, num> distribution(List<int> samples) {
  samples.sort();
  return {
    'medianMs': samples[samples.length ~/ 2] / 1000,
    'p95Ms': samples[((samples.length - 1) * .95).round()] / 1000,
  };
}

void main() {
  final report = <String, Object>{
    'kind':
        'Flutter widget-test host/debug CPU; gesture delay uses virtual clock',
  };
  tearDownAll(() {
    final json = const JsonEncoder.withIndent('  ').convert(report);
    debugPrint('ROOM BUILDER BENCHMARK $json');
    const output = String.fromEnvironment('ROOM_BENCHMARK_OUTPUT');
    if (output.isNotEmpty) File(output).writeAsStringSync('$json\n');
  });
  testWidgets('measure build tap latency and creation geometry churn', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RoomBuilderView(controller: world, animateFriends: false),
      ),
    );
    await tester.pumpAndSettle();
    final clock = tester.binding.clock;
    final start = clock.now();
    await tester.tap(find.byKey(const Key('room-world')));
    while (world.rooms.isEmpty &&
        clock.now().difference(start).inMilliseconds < 500) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(world.rooms.length, 1);
    report['tapCommitDelayMs'] = clock.now().difference(start).inMilliseconds;
    final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
    final geometries = <Object>{};
    final samples = <int>[];
    for (var i = 0; i < 32; i++) {
      final watch = Stopwatch()..start();
      await tester.pump(const Duration(milliseconds: 16));
      samples.add(watch.elapsedMicroseconds);
      geometries.addAll(
        scene.meshes.where((m) => m.id.contains('/')).map((m) => m.geometry),
      );
    }
    report['creation'] = {
      ...distribution(samples),
      'uniquePlacedGeometries': geometries.length,
      'frames': 32,
    };
    await tester.pumpWidget(const SizedBox());
  });

  for (final count in [1, 4, 16]) {
    testWidgets('$count occupied rooms: surfaces and navigation CPU', (
      tester,
    ) async {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      world.stock[RoomItem.square] = 100;
      for (var i = 0; i < count; i++) {
        expect(
          world.place(
            world.preview(RoomItem.square, Offset(i % 4 + .5, i ~/ 4 + .5)),
          ),
          isNull,
        );
        final exterior = world.surfaces.firstWhere(
          (s) =>
              s.owner == world.rooms.last.id && s.wall && s.regions.isNotEmpty,
        );
        expect(
          world.draw(world.rooms.last.id, exterior.key, [
            const Offset(.25, .25),
            const Offset(.5, .25),
            const Offset(.5, .5),
            const Offset(.25, .5),
            const Offset(.25, .25),
          ], cut: true),
          isNull,
        );
      }
      final surfaceSamples = <int>[];
      for (var i = 0; i < 35; i++) {
        final watch = Stopwatch()..start();
        expect(world.surfaces, isNotEmpty);
        if (i >= 5) surfaceSamples.add(watch.elapsedMicroseconds);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: RoomBuilderView(controller: world, animateFriends: false),
        ),
      );
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final view = find.byKey(const Key('room-world'));
      final samples = <int>[];
      final paint = <int>[];
      final geometries = <Object>{};
      for (var i = 0; i < 40; i++) {
        final watch = Stopwatch()..start();
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: tester.getCenter(view),
            scrollDelta: Offset(0, i.isEven ? 1 : -1),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        if (i >= 10) {
          samples.add(watch.elapsedMicroseconds);
          paint.add(((scene.paintStats?.paintMs ?? 0) * 1000).round());
          geometries.addAll(
            scene.meshes
                .where((m) => m.id.contains('/'))
                .map((m) => m.geometry),
          );
        }
      }
      report['rooms$count'] = {
        'surfaces': distribution(surfaceSamples),
        'navigation': distribution(samples),
        'paint': distribution(paint),
        'uniquePlacedGeometries': geometries.length,
        'meshes': scene.meshes.length,
      };
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }
}
