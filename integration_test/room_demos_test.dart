import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native Load demo menu, GPU worlds and return to player world', (
    tester,
  ) async {
    final player = RoomBuilderController();
    expect(
      player.place(player.preview(RoomItem.square, const Offset(.75, .75))),
      isNull,
    );
    final saved = player.encode();
    await tester.pumpWidget(
      MaterialApp(
        home: RoomBuilderView(controller: player, animateFriends: false),
      ),
    );
    await tester.pumpAndSettle();
    for (final demo in [
      RoomDemo.assignment,
      RoomDemo.household32,
      RoomDemo.frontier,
    ]) {
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('load-demo')));
      await tester.pumpAndSettle();
      final option = find.byKey(Key('load-demo-${demo.name}'));
      await tester.ensureVisible(option);
      expect(option.hitTestable(), findsOneWidget);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(
        tester.widget<RoomBuilderView>(find.byType(RoomBuilderView)).demo,
        demo,
      );
      final renderer = tester
          .widget<SceneView>(find.byType(SceneView))
          .renderer!;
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
      if (demo == RoomDemo.household32) {
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<RoomBuilderDevTools>(find.byType(RoomBuilderDevTools))
              .world
              .friends
              .length,
          32,
        );
        await tester.tap(find.byTooltip('Close devtools'));
        await tester.pumpAndSettle();
      }
    }
    await tester.tap(find.text('devtools'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('return-to-world')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RoomBuilderView>(find.byType(RoomBuilderView)).controller,
      same(player),
    );
    expect(player.encode(), saved);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    player.dispose();
  });
}
