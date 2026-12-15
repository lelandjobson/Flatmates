import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/friend_sound.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native mystery silhouette, collection pop and audio', (
    tester,
  ) async {
    final world = RoomBuilderController();
    final capture = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: capture,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: RoomBuilderView(controller: world, animateFriends: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final renderer = tester.widget<SceneView>(find.byType(SceneView)).renderer!;
    for (var i = 0; i < 50 && renderer.active != SceneBackend.gpu; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }
    expect(renderer.active, SceneBackend.gpu);
    expect(renderer.failure, isNull);
    final actor = tester
        .widget<RoomFriendOverlay>(find.byType(RoomFriendOverlay))
        .simulation
        .actors['friend-1']!;
    expect(actor.body.material.color, mysteryFriendColor);
    expect(actor.eyes.visible, false);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('friend-thought-friend-1')))
          .data,
      '?',
    );
    Future<void> snapshot(String name) async {
      const path = String.fromEnvironment('FRIEND_SCREENSHOTS');
      if (path.isEmpty) return;
      await tester.runAsync(() async {
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(path).create(recursive: true);
        await File('$path/$name.png').writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    await snapshot('mystery-gpu');
    renderer.select(SceneBackend.canvas);
    await tester.pumpAndSettle();
    await snapshot('mystery-canvas');
    renderer.select(SceneBackend.gpu);
    await tester.pumpAndSettle();
    expect(
      world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
      isNull,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(actor.eyes.visible, true);
    expect(actor.revealProgress, isNotNull);
    expect(actor.body.position.y, greaterThan(actor.lift + .1));
    expect(find.byKey(const ValueKey('friend-pop-friend-1')), findsOneWidget);
    await snapshot('reveal-gpu');
    await tester.pumpAndSettle();
    expect(actor.revealProgress, isNull);
    expect(renderer.failure, isNull);
    final sound = FriendCollectionSound();
    final played = await tester.runAsync(sound.play);
    expect(
      played,
      true,
      reason: 'The bundled pop must prepare and play through the native plugin',
    );
    await tester.runAsync(sound.dispose);
    await tester.pumpWidget(const SizedBox());
    world.dispose();
  });
}
