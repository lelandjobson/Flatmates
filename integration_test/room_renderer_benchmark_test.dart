// flutter drive --driver=test_driver/renderer_benchmark.dart
// --target=integration_test/room_renderer_benchmark_test.dart -d <device>
// --profile --dart-define=ROOM_RENDER_BENCHMARK=true
// Add --dart-define=MOBILE_BENCHMARK=true for graph/retro/shadow comparisons.
import 'dart:convert';
import 'dart:ui' show FrameTiming;
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final count in [1, 4, 16, 64]) {
    testWidgets('$count furnished rooms: native Canvas/GPU frame timings', (
      tester,
    ) async {
      final world = RoomBuilderController(random: math.Random(42));
      for (final item in RoomItem.values) {
        world.stock[item] = 1000;
      }
      final width = math.sqrt(count).ceil();
      for (var i = 0; i < count; i++) {
        final p = Offset((i % width + .5) * 1.5, (i ~/ width + .5) * 1.5);
        expect(world.place(world.preview(RoomItem.square, p)), isNull);
        final floor = world.surface(world.rooms.last.id, 'floor')!;
        for (final (item, delta) in [
          (RoomItem.desk, const Offset(-.4, -.35)),
          (RoomItem.chair, const Offset(-.4, 0)),
          (RoomItem.bed, const Offset(.35, .15)),
        ]) {
          expect(
            world.place(world.preview(item, p + delta, support: floor)),
            isNull,
          );
        }
        expect(
          world.draw(floor.owner, floor.key, [
            p + const Offset(-.2, .3),
            p + const Offset(.2, .3),
          ], cut: false),
          isNull,
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: RoomBuilderView(controller: world, animateFriends: false),
        ),
      );
      await tester.pumpAndSettle();
      final view = tester.widget<SceneView>(find.byType(SceneView));
      final renderer = view.renderer!;
      final position = tester.getCenter(find.byKey(const Key('room-world')));
      Future<void> navigate(int frames) async {
        for (var i = 0; i < frames; i++) {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: position,
              scrollDelta: Offset(0, i % 40 < 20 ? 2 : -2),
            ),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      const retroBenchmark = bool.fromEnvironment('RETRO_BENCHMARK');
      const mobileBenchmark = bool.fromEnvironment('MOBILE_BENCHMARK');
      const edgeBenchmark = bool.fromEnvironment('MESH_EDGE_BENCHMARK');
      final configurations = edgeBenchmark
          ? [
              for (final enabled in [false, true])
                (
                  enabled ? 'edges_on' : 'edges_off',
                  SceneBackend.gpu,
                  const RetroRenderSettings(),
                  false,
                  false,
                ),
            ]
          : mobileBenchmark
          ? [
              (
                'gpu_graphs_on',
                SceneBackend.gpu,
                const RetroRenderSettings(),
                false,
                false,
              ),
              (
                'gpu_graphs_off',
                SceneBackend.gpu,
                const RetroRenderSettings(),
                false,
                false,
              ),
              (
                'retro_graphs_on',
                SceneBackend.gpu,
                RetroRenderSettings.preset,
                false,
                false,
              ),
              if (count == 16) ...[
                (
                  'shadows_graphs_on',
                  SceneBackend.gpu,
                  const RetroRenderSettings(),
                  true,
                  false,
                ),
                (
                  'edit_graphs_on',
                  SceneBackend.gpu,
                  const RetroRenderSettings(),
                  false,
                  true,
                ),
              ],
            ]
          : retroBenchmark
          ? [
              (
                'modern',
                SceneBackend.gpu,
                const RetroRenderSettings(),
                false,
                false,
              ),
              (
                'pixelated',
                SceneBackend.gpu,
                const RetroRenderSettings(pixelation: true, smoothing: false),
                false,
                false,
              ),
              (
                'retro',
                SceneBackend.gpu,
                RetroRenderSettings.preset,
                false,
                false,
              ),
              if (count == 16) ...[
                (
                  'modern_edit',
                  SceneBackend.gpu,
                  const RetroRenderSettings(),
                  false,
                  true,
                ),
                (
                  'retro_edit',
                  SceneBackend.gpu,
                  RetroRenderSettings.preset,
                  false,
                  true,
                ),
                (
                  'retro_edit_shadows',
                  SceneBackend.gpu,
                  RetroRenderSettings.preset,
                  true,
                  true,
                ),
              ],
            ]
          : [
              for (final mode in [SceneBackend.canvas, SceneBackend.gpu])
                (mode.name, mode, const RetroRenderSettings(), false, false),
            ];
      var editing = false;
      for (final (label, mode, retro, shadows, guides) in configurations) {
        world.showGraph.value = label != 'gpu_graphs_off';
        renderer.select(mode);
        renderer.updateRetro(retro);
        renderer.setShadows(shadows);
        if (edgeBenchmark) {
          renderer.updateMeshEdges(
            renderer.meshEdges.copyWith(enabled: label == 'edges_on'),
          );
        }
        await tester.pumpAndSettle();
        for (
          var i = 0;
          i < 100 && renderer.active != mode && renderer.failure == null;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();
        }
        expect(renderer.failure, isNull);
        expect(renderer.active, mode);
        if (guides != editing) {
          await tester.tap(find.byTooltip('Edit controls'));
          await tester.pumpAndSettle();
          editing = guides;
          if (guides) {
            await tester.tapAt(position);
            await tester.pump(const Duration(milliseconds: 60));
            await tester.tapAt(position);
            await tester.pumpAndSettle();
          }
        }
        if (guides) expect(view.scene.gpuOverlays.any((m) => m.gpuGuide), true);
        Future<void> measureFrames(int count) async {
          if (!guides) return navigate(count);
          for (var i = 0; i < count; i++) {
            await tester.sendEventToBinding(
              PointerHoverEvent(position: position + Offset(i % 2 * .5, 0)),
            );
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        // A complete scroll cycle leaves every style at the same camera pose.
        await measureFrames(
          retroBenchmark || mobileBenchmark || edgeBenchmark ? 40 : 30,
        );
        final uploads = renderer.stats.value.geometryUploads;
        final graph = world.objectGraph;
        final syncSamples = <double>[], encodeSamples = <double>[];
        void sampleSceneStats() {
          syncSamples.add(renderer.stats.value.syncMs);
          encodeSamples.add(renderer.stats.value.encodeMs);
        }

        final key = '${label}_$count';
        // Collect engine timings directly: watchPerformance's GC tracing
        // connects to a host VM-service URL that wireless iOS cannot reach.
        await Future<void>.delayed(const Duration(seconds: 2));
        final frames = <FrameTiming>[];
        final callback = frames.addAll;
        binding.addTimingsCallback(callback);
        renderer.stats.addListener(sampleSceneStats);
        try {
          await measureFrames(120);
          await Future<void>.delayed(const Duration(seconds: 2));
        } finally {
          binding.removeTimingsCallback(callback);
          renderer.stats.removeListener(sampleSceneStats);
        }
        expect(frames, isNotEmpty);
        expect(world.objectGraph, same(graph));
        Map<String, Object> distribution(List<double> values) {
          final sorted = values.toList()..sort();
          if (sorted.isEmpty) return {'samples': 0};
          return {
            'samples': sorted.length,
            'meanMs': sorted.reduce((a, b) => a + b) / sorted.length,
            'p95Ms': sorted[(sorted.length * .95).ceil() - 1],
            'maxMs': sorted.last,
          };
        }

        binding.reportData ??= {};
        binding.reportData![key] = FrameTimingSummarizer(frames).summary;
        final stats = renderer.stats.value;
        if (mode == SceneBackend.gpu) {
          expect(
            stats.geometryUploads,
            uploads,
            reason: 'Navigation must reuse placed meshes and ink endpoints',
          );
        }
        final result = <String, Object?>{
          'fixture': key,
          'graphDisplay': world.showGraph.value,
          'objectNodes': graph.nodes.length,
          'objectLinks': graph.proximity.length,
          'objectCandidateChecks': graph.candidateChecks,
          'ui': distribution(
            frames.map((f) => f.buildDuration.inMicroseconds / 1000).toList(),
          ),
          'raster': distribution(
            frames.map((f) => f.rasterDuration.inMicroseconds / 1000).toList(),
          ),
          'sync': distribution(syncSamples),
          'encode': distribution(encodeSamples),
          'overBudgetFrames': frames
              .where(
                (f) =>
                    f.buildDuration.inMicroseconds > 16667 ||
                    f.rasterDuration.inMicroseconds > 16667,
              )
              .length,
          'timings': binding.reportData?[key],
          'meshes': view.scene.meshes.length,
          'draws': mode == SceneBackend.gpu
              ? stats.draws
              : view.scene.paintStats?.drawCalls,
          if (mode == SceneBackend.gpu) ...{
            'triangles': stats.triangles,
            'renderScale': stats.renderScale,
            'renderWidth': stats.renderWidth,
            'renderHeight': stats.renderHeight,
            'guideDraws': stats.guideDraws,
            'geometryUploadsDuringMeasurement': stats.geometryUploads - uploads,
            'atlasUploads': stats.textureUploads,
          },
        };
        // The driver preserves these alongside raw Flutter frame samples.
        binding.reportData!['${key}_scene'] = Map.of(result)..remove('timings');
        debugPrint('ROOM_RENDER_RESULT ${jsonEncode(result)}');
      }
      await tester.pumpWidget(const SizedBox());
      world.dispose();
      expect(tester.takeException(), isNull);
    }, skip: !const bool.fromEnvironment('ROOM_RENDER_BENCHMARK'));
  }
}
