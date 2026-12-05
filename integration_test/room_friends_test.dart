import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native friend selection, assignment, motion and scoped GPU updates',
    (tester) async {
      final w = RoomDemo.assignment.createWorld();
      w.wallFadeDistance.value = 12;
      final capture = GlobalKey();
      Widget app(bool animate) => RepaintBoundary(
        key: capture,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: RoomBuilderView(controller: w, animateFriends: animate),
        ),
      );
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      final view = tester.widget<SceneView>(find.byType(SceneView));
      final renderer = view.renderer!;
      for (
        var i = 0;
        i < 50 &&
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
      await tester.tap(find.byTooltip('Previous controls'));
      await tester.pumpAndSettle();
      final overlay = tester.widget<RoomFriendOverlay>(
        find.byType(RoomFriendOverlay),
      );
      final friend = w.friends['friend-1']!,
          actor = overlay.simulation.actors['friend-1']!;
      overlay.onFriend(friend);
      await tester.pumpAndSettle();
      expect(overlay.selection.selected, (
        kind: SelectionKind.friend,
        id: friend.id,
      ));
      await tester.tap(find.byKey(const Key('assign-friend')));
      await tester.pumpAndSettle();
      final right = w.volumes.last;
      final navigation =
          (tester.state(find.byType(RoomBuilderView)) as dynamic).navigation
              as MapLookCameraController;
      navigation.animateLookAt(right.frame.point(const Offset(2.25, .75)));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byKey(const Key('room-world'))));
      await tester.pumpAndSettle();
      expect(w.friendRoom(friend), w.roomGraph.roomOfVolume[right.id]);
      final staticUploads = renderer.stats.value.staticGeometryUploads;
      final graph = w.objectGraph, builds = w.navigationBuilds;
      final before = actor.body.position.clone();
      await tester.pumpWidget(app(true));
      for (var i = 0; i < 180; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      expect(actor.body.position, isNot(before));
      expect(w.objectGraph, same(graph));
      expect(w.navigationBuilds, builds);
      expect(renderer.stats.value.staticGeometryUploads, staticUploads);
      final target = (kind: SelectionKind.friend, id: friend.id);
      expect(overlay.selection.selected, target);
      expect(
        (view.scene.camera!.target -
                overlay.selection.center(target, w, view.scene)!)
            .length,
        lessThan(1e-6),
      );
      expect(actor.body.selectionGlow, 0);
      expect(find.byKey(const Key('selection-outline')), findsOneWidget);
      expect(renderer.failure, isNull);
      const dir = String.fromEnvironment('FRIEND_SCREENSHOTS');
      if (dir.isNotEmpty) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        view.scene.markMeshesChanged(overlay.simulation.meshes.toSet());
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image =
              await (capture.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(dir).create(recursive: true);
          await File(
            '$dir/friends-native.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.pumpWidget(const SizedBox());
      w.dispose();
      expect(tester.takeException(), isNull);
    },
  );
  for (final count in [1, 8, 32]) {
    testWidgets('$count animated friends in sixteen furnished volumes', (
      tester,
    ) async {
      final demo = RoomDemo.values.singleWhere((demo) => demo.friends == count);
      final w = demo.createWorld();
      Widget app(bool animate) => MaterialApp(
        home: RoomBuilderView(controller: w, animateFriends: animate),
      );
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      final view = tester.widget<SceneView>(find.byType(SceneView)),
          renderer = tester.widget<SceneView>(find.byType(SceneView)).renderer!;
      for (
        var i = 0;
        i < 50 &&
            renderer.active != SceneBackend.gpu &&
            renderer.failure == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();
      }
      expect(renderer.active, SceneBackend.gpu);
      expect(renderer.failure, isNull);
      await tester.pumpWidget(app(true));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final graph = w.objectGraph,
          builds = w.navigationBuilds,
          uploads = renderer.stats.value.staticGeometryUploads;
      final frames = <ui.FrameTiming>[];
      final sync = <double>[];
      final updated = <int>[];
      void sample() {
        sync.add(renderer.stats.value.syncMs);
        updated.add(renderer.stats.value.updatedMeshes);
      }

      final callback = frames.addAll;
      binding.addTimingsCallback(callback);
      renderer.stats.addListener(sample);
      for (var i = 0; i < 240; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpWidget(app(false));
      await tester.pumpAndSettle();
      await Future<void>.delayed(const Duration(seconds: 2));
      binding.removeTimingsCallback(callback);
      renderer.stats.removeListener(sample);
      expect(frames, isNotEmpty);
      expect(w.objectGraph, same(graph));
      expect(w.navigationBuilds, builds);
      expect(renderer.stats.value.staticGeometryUploads, uploads);
      expect(renderer.failure, isNull);
      Map<String, num> distribution(List<double> values) {
        values.sort();
        return {
          'samples': values.length,
          'meanMs': values.reduce((a, b) => a + b) / values.length,
          'p95Ms': values[(values.length * .95).ceil() - 1],
          'maxMs': values.last,
        };
      }

      final result = {
        'friends': count,
        'volumes': 16,
        'meshes': view.scene.meshes.length,
        'ui': distribution(
          frames.map((f) => f.buildDuration.inMicroseconds / 1000).toList(),
        ),
        'raster': distribution(
          frames.map((f) => f.rasterDuration.inMicroseconds / 1000).toList(),
        ),
        'sync': distribution(sync),
        'maximumUpdatedMeshes': updated.reduce((a, b) => a > b ? a : b),
        'staticUploadsDuringAnimation':
            renderer.stats.value.staticGeometryUploads - uploads,
        'overBudgetFrames': frames
            .where(
              (f) =>
                  f.buildDuration.inMicroseconds > 16667 ||
                  f.rasterDuration.inMicroseconds > 16667,
            )
            .length,
      };
      binding.reportData ??= {};
      binding.reportData!['friends_$count'] = result;
      debugPrint('FRIEND_BENCHMARK ${jsonEncode(result)}');
      await tester.pumpWidget(const SizedBox());
      w.dispose();
      expect(tester.takeException(), isNull);
    }, skip: !const bool.fromEnvironment('FRIEND_BENCHMARK'));
  }
}
