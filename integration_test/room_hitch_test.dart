// flutter drive --driver=test_driver/renderer_benchmark.dart
// --target=integration_test/room_hitch_test.dart -d <device> --profile --no-dds
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'package:vm_service/vm_service_io.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'cold entry and first-use room interactions',
    (tester) async {
      final world = RoomDemo.household8.createWorld();
      Widget app(bool animate) => MaterialApp(
        home: RoomBuilderView(controller: world, animateFriends: animate),
      );
      final frames = <ui.FrameTiming>[];
      final callback = frames.addAll;
      binding.addTimingsCallback(callback);
      SceneRendererController? renderer;
      Map<String, num> stats(List<double> v) {
        if (v.isEmpty) return {'samples': 0};
        v.sort();
        return {
          'samples': v.length,
          'meanMs': v.reduce((a, b) => a + b) / v.length,
          'p95Ms': v[(v.length * .95).ceil() - 1],
          'maxMs': v.last,
        };
      }

      Future<void> phase(
        String name,
        Future<void> Function() action, {
        int ticks = 90,
      }) async {
        frames.clear();
        final sync = <double>[];
        void sample() {
          sync.add(renderer!.stats.value.syncMs);
        }

        renderer?.stats.addListener(sample);
        final watch = Stopwatch()..start();
        await action();
        final actionMs = watch.elapsedMicroseconds / 1000;
        for (var i = 0; i < ticks; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump();
        renderer?.stats.removeListener(sample);
        final result = {
          'phase': name,
          'actionMs': actionMs,
          'ui': stats(
            frames.map((f) => f.buildDuration.inMicroseconds / 1000).toList(),
          ),
          'raster': stats(
            frames.map((f) => f.rasterDuration.inMicroseconds / 1000).toList(),
          ),
          'sync': stats(sync),
          'overBudgetFrames': frames
              .where(
                (f) =>
                    f.buildDuration.inMicroseconds > 16667 ||
                    f.rasterDuration.inMicroseconds > 16667,
              )
              .length,
        };
        debugPrint('ROOM_HITCH ${jsonEncode(result)}');
        binding.reportData ??= {};
        binding.reportData![name] = result;
        expect(tester.takeException(), isNull);
      }

      await phase('cold_entry', () async {
        await tester.pumpWidget(app(false));
        await tester.pumpAndSettle();
      });
      renderer = tester.widget<SceneView>(find.byType(SceneView)).renderer!;
      for (
        var i = 0;
        i < 100 &&
            renderer.active != SceneBackend.gpu &&
            renderer.failure == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }
      expect(renderer.failure, isNull);
      expect(renderer.active, SceneBackend.gpu);
      final navigation =
          (tester.state(find.byType(RoomBuilderView)) as dynamic).navigation
              as MapLookCameraController;
      await phase('first_navigation', () async {
        navigation.rotateClockwise();
        navigation.animateDistance(3.5);
        await tester.pump(const Duration(milliseconds: 100));
        navigation.pan(const Offset(60, 25));
      });
      await phase('first_follow', () async {
        final overlay = tester.widget<RoomFriendOverlay>(
          find.byType(RoomFriendOverlay),
        );
        overlay.onFriend(world.friends['friend-1']!);
        await tester.pumpWidget(app(true));
      }, ticks: 210);
      await phase('sun_shadows_on', () async {
        renderer!.setShadows(true);
      });
      await phase('retro_on', () async {
        renderer!.applyRetroPreset();
      });
      await phase('modern_again', () async {
        renderer!.resetRetro();
        renderer.setShadows(false);
      });
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      binding.removeTimingsCallback(callback);
      await tester.pumpWidget(const SizedBox());
      world.dispose();
    },
    skip: !const bool.fromEnvironment('ROOM_HITCH_PHASES', defaultValue: true),
  );
  testWidgets(
    'E2E build, furniture, camera, edit, clear and reload memory soak',
    (tester) async {
      final serviceInfo = await developer.Service.getInfo();
      final uri = serviceInfo.serverUri!;
      // Run with --no-dds: desktop DDS advertises a host-side loopback port
      // that the phone cannot use for these on-device allocation checkpoints.
      final service = await vmServiceConnectUri(
        uri
            .replace(scheme: 'ws', host: '127.0.0.1', path: '${uri.path}ws')
            .toString(),
      );
      final isolate = developer.Service.getIsolateId(Isolate.current)!;
      final memory = <Map<String, Object?>>[];
      Future<void> checkpoint(int cycle) async {
        await service.getAllocationProfile(isolate, gc: true);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 350)),
        );
        final usage = await service.getMemoryUsage(isolate);
        final result = <String, Object?>{
          'cycle': cycle,
          'rssBytes': ProcessInfo.currentRss,
          'heapBytes': usage.heapUsage,
          'externalBytes': usage.externalUsage,
        };
        memory.add(result);
        debugPrint('ROOM_MEMORY ${jsonEncode(result)}');
      }

      final timings = <ui.FrameTiming>[];
      final callback = timings.addAll;
      binding.addTimingsCallback(callback);
      Future<void> cycle(int index) async {
        final world = RoomBuilderController();
        for (final item in RoomItem.values) {
          world.stock[item] = 1000;
        }
        await tester.pumpWidget(
          MaterialApp(
            home: RoomBuilderView(controller: world, animateFriends: false),
          ),
        );
        await tester.pumpAndSettle();
        final view = tester.widget<SceneView>(find.byType(SceneView));
        final renderer = view.renderer!;
        expect(renderer.preparing, false);
        expect(renderer.active, SceneBackend.gpu);
        expect(renderer.failure, isNull);
        final navigation =
            (tester.state(find.byType(RoomBuilderView)) as dynamic).navigation
                as MapLookCameraController;
        final viewport = find.byKey(const Key('room-world'));
        final phases = <String, num>{};
        Future<void> action(
          String name,
          Future<void> Function() operation,
        ) async {
          final watch = Stopwatch()..start();
          await operation();
          phases[name] = watch.elapsedMicroseconds / 1000;
        }

        await action('buildFourVolumes', () async {
          for (final target in [
            const Offset(.75, .75),
            const Offset(2.25, .75),
            const Offset(2.25, 2.25),
            const Offset(.75, 2.25),
          ]) {
            navigation.animateLookAt(Vector3(target.dx, 0, -target.dy));
            await tester.pumpAndSettle();
            await tester.tapAt(tester.getCenter(viewport));
            await tester.pumpAndSettle();
          }
          expect(world.volumes.length, 4);
        });
        await action('furniture', () async {
          await tester.fling(
            find.byKey(const Key('room-catalog')),
            const Offset(0, -90),
            600,
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('catalog-desk')).hitTestable().first,
          );
          await tester.pumpAndSettle();
          for (final target in [
            const Offset(.75, .75),
            const Offset(2.25, 2.25),
          ]) {
            navigation.animateLookAt(Vector3(target.dx, 0, -target.dy));
            await tester.pumpAndSettle();
            await tester.tapAt(tester.getCenter(viewport));
            await tester.pumpAndSettle();
          }
          expect(
            world.entities.values.where((e) => e.item == RoomItem.desk).length,
            2,
          );
        });
        await action('camera', () async {
          for (var turn = 0; turn < 4; turn++) {
            await tester.tap(find.byTooltip('Rotate right'));
            await tester.pumpAndSettle();
            await tester.drag(viewport, Offset(turn.isEven ? 65 : -65, 30));
            await tester.pumpAndSettle();
            final center = tester.getCenter(viewport);
            final a = await tester.startGesture(
              center - const Offset(25, 0),
              pointer: 101,
            );
            final b = await tester.startGesture(
              center + const Offset(25, 0),
              pointer: 102,
            );
            await a.moveTo(center - const Offset(40, 0));
            await b.moveTo(center + const Offset(40, 0));
            await tester.pump(const Duration(milliseconds: 16));
            await a.up();
            await b.up();
            await tester.pumpAndSettle();
          }
        });
        await action('editAndUndo', () async {
          navigation.animateDistance(2.5);
          navigation.configureView(
            orthographic: true,
            pitch: 1.5707963267948966,
          );
          navigation.animateLookAt(Vector3(.45, 0, -.35));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Next controls'));
          await tester.pumpAndSettle();
          final center = tester.getCenter(viewport);
          await tester.tapAt(center);
          await tester.pump(const Duration(milliseconds: 80));
          await tester.tapAt(center);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<RoomFocusReticle>(find.byType(RoomFocusReticle))
                .focused,
            true,
          );
          final size = tester.getSize(viewport),
              origin = tester.getTopLeft(viewport);
          final a =
              view.scene.camera!.projectToScreen(
                Vector3(.2, .012, -.2),
                size,
              )! +
              origin;
          final b =
              view.scene.camera!.projectToScreen(
                Vector3(.65, .012, -.2),
                size,
              )! +
              origin;
          await tester.dragFrom(a, b - a);
          await tester.pumpAndSettle();
          expect(world.marks, isNotEmpty);
          await tester.tap(find.byTooltip('Undo'));
          await tester.pumpAndSettle();
          expect(world.marks, isEmpty);
          await tester.tap(find.byTooltip('Redo'));
          await tester.pumpAndSettle();
          expect(world.marks, isNotEmpty);
        });
        await action('clear', () async {
          await tester.tap(find.text('devtools'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byKey(const Key('clear-world')));
          await tester.tap(find.byKey(const Key('clear-world')));
          await tester.pumpAndSettle();
          expect(world.entities, isEmpty);
          expect(renderer.stats.value.nodes, lessThan(10));
        });
        debugPrint(
          'ROOM_E2E ${jsonEncode({'cycle': index, 'actionsMs': phases, 'nodesAfterClear': renderer.stats.value.nodes})}',
        );
        expect(renderer.failure, isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        world.dispose();
        expect(tester.takeException(), isNull);
      }

      for (
        var i = 0;
        i < const int.fromEnvironment('ROOM_SOAK_CYCLES', defaultValue: 6);
        i++
      ) {
        await cycle(i);
        await checkpoint(i);
      }
      binding.removeTimingsCallback(callback);
      service.dispose();
      binding.reportData ??= {};
      binding.reportData!['memoryCycles'] = memory;
      binding.reportData!['e2eFrames'] = {
        'count': timings.length,
        'maxUiMs': timings
            .map((t) => t.buildDuration.inMicroseconds / 1000)
            .reduce((a, b) => a > b ? a : b),
        'overBudgetFrames': timings
            .where(
              (t) =>
                  t.buildDuration.inMicroseconds > 16667 ||
                  t.rasterDuration.inMicroseconds > 16667,
            )
            .length,
      };
    },
  );
}
