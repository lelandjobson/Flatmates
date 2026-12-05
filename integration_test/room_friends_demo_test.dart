// A paced native walkthrough for app-window recording, separate from benchmarks.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/scene/map_look_camera_controller.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'record collectible friends walkthrough',
    (tester) async {
      const output = String.fromEnvironment('DEMO_OUTPUT');
      const helper = String.fromEnvironment('DEMO_WINDOW_HELPER');
      expect(output, isNotEmpty);
      expect(helper, isNotEmpty);
      final w = RoomDemo.discovery.createWorld();
      final tapPoint = ValueNotifier<Offset?>(null);
      Widget app(RoomBuilderController world) => MaterialApp(
        theme: ThemeData.dark(),
        home: Stack(
          children: [
            RoomBuilderView(key: ObjectKey(world), controller: world),
            ValueListenableBuilder<Offset?>(
              valueListenable: tapPoint,
              builder: (_, p, _) => p == null
                  ? const SizedBox()
                  : Positioned(
                      left: p.dx - 22,
                      top: p.dy - 22,
                      child: IgnorePointer(
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0x33e9b975),
                            border: Border.all(
                              color: const Color(0xffe9b975),
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      );
      Future<void> hold(double seconds) async {
        final watch = Stopwatch()..start();
        while (watch.elapsedMilliseconds < seconds * 1000) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      Future<void> tap(Offset p) async {
        tapPoint.value = p;
        await hold(.25);
        await tester.tapAt(p);
        await hold(.35);
        tapPoint.value = null;
      }

      await tester.pumpWidget(app(w));
      await hold(2);
      final recording = await tester.runAsync(() async {
        await Directory(output).create(recursive: true);
        final previous = File('$output/raw.mov');
        if (await previous.exists()) await previous.delete();
        final found = await Process.run(helper, ['$pid']);
        final window = (found.stdout as String).trim();
        expect(int.tryParse(window), isNotNull);
        return Process.start('/usr/sbin/screencapture', [
          '-v',
          '-l$window',
          '-V75',
          '-x',
          '$output/raw.mov',
        ]);
      });
      expect(recording, isNotNull);
      addTearDown(() {
        recording?.kill(ProcessSignal.sigint);
      });
      final clock = Stopwatch()..start();
      final chapters = <Map<String, Object>>[];
      void chapter(String title, String detail) => chapters.add({
        'start': clock.elapsedMilliseconds / 1000,
        'title': title,
        'detail': detail,
      });
      // Leave time for ScreenCaptureKit to start its stream.
      await hold(2);
      chapter('A friend to discover', 'Build a volume to welcome Cubeboy');
      await hold(3);
      await tap(tester.getCenter(find.byKey(const Key('room-world'))));
      expect(w.friends['friend-1']!.collected, true);
      await hold(4);

      chapter('A place to call home', 'Select a friend, then assign a room');
      expect(
        w.place(w.preview(RoomItem.square, const Offset(2.25, .75))),
        isNull,
      );
      await hold(1);
      expect(
        w.place(w.preview(RoomItem.partition, const Offset(1.5, .75))),
        isNull,
      );
      w.wallFadeDistance.value = 12;
      await hold(1);
      await tap(tester.getCenter(find.byTooltip('Previous controls')));
      await hold(1);
      var overlay = tester.widget<RoomFriendOverlay>(
        find.byType(RoomFriendOverlay),
      );
      await tap(tester.getCenter(find.byTooltip('Friends')));
      await hold(.5);
      await tap(
        tester.getCenter(
          find.descendant(
            of: find.byType(ListTile),
            matching: find.text('Cubeboy'),
          ),
        ),
      );
      await hold(.5);
      expect(overlay.selection.selected?.id, 'friend-1');
      await hold(2);
      await tap(tester.getCenter(find.byKey(const Key('assign-friend'))));
      final right = w.volumes.last;
      final navigation =
          (tester.state(find.byType(RoomBuilderView)) as dynamic).navigation
              as MapLookCameraController;
      navigation.animateLookAt(right.frame.point(const Offset(2.25, .75)));
      await hold(.5);
      await tap(tester.getCenter(find.byKey(const Key('room-world'))));
      expect(
        w.friendRoom(w.friends['friend-1']!),
        w.roomGraph.roomOfVolume[right.id],
      );
      await hold(5);

      chapter(
        'Room to wander',
        'Animated faces, thoughts, and obstacle avoidance',
      );
      furnishFriendRoom(w, right.id);
      tester
          .widget<RoomFriendOverlay>(find.byType(RoomFriendOverlay))
          .onFriend(w.friends['friend-1']!);
      await hold(.8);
      final zoom = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      final center = tester.getCenter(find.byKey(const Key('room-world')));
      await zoom.panZoomStart(center);
      for (var i = 1; i <= 20; i++) {
        await zoom.panZoomUpdate(center, scale: 1 + i * .04);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await zoom.panZoomEnd();
      await hold(8);

      chapter('Beyond the current rooms', 'Frontier friends stay within reach');
      overlay = tester.widget<RoomFriendOverlay>(
        find.byType(RoomFriendOverlay),
      );
      final wild = w.friends.values.firstWhere((f) => !f.collected);
      overlay.onFriend(wild);
      await hold(4);
      RoomPlacement? discovery;
      for (final item in [RoomItem.square, RoomItem.triangle]) {
        final candidate = w.preview(item, wild.position);
        if (candidate.valid &&
            candidate.entity!.object.region.contains(wild.position)) {
          discovery = candidate;
          break;
        }
      }
      expect(discovery, isNotNull);
      expect(w.place(discovery!), isNull);
      expect(wild.collected, true);
      await hold(5);

      chapter('A growing household', '32 friends / 16 furnished volumes');
      final crowd = RoomDemo.household32.createWorld();
      crowd.showGraph.value = false;
      crowd.wallFadeDistance.value = 12;
      await tester.pumpWidget(app(crowd));
      await hold(1);
      final view = tester.widget<SceneView>(find.byType(SceneView));
      final camera = view.scene.camera!;
      camera.orthographicScale = 4.8;
      camera.setTarget(Vector3(3, 0, -3));
      camera.setPosition(Vector3(7, 7, 1));
      view.scene.notifyListeners();
      await tap(tester.getCenter(find.byTooltip('Previous controls')));
      await hold(10);
      final end = clock.elapsedMilliseconds / 1000;
      await tester.runAsync(() async {
        await File(
          '$output/chapters.json',
        ).writeAsString(jsonEncode({'chapters': chapters, 'end': end}));
      });
      // Continue rendering until the bounded screen recording completes.
      await hold((77 - end).clamp(0, 77).toDouble());
      final result = await tester.runAsync(() => recording!.exitCode);
      expect(result, 0);
      await tester.pumpWidget(const SizedBox());
      w.dispose();
      crowd.dispose();
      tapPoint.dispose();
      expect(tester.takeException(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: const String.fromEnvironment('DEMO_OUTPUT').isEmpty,
  );
}
