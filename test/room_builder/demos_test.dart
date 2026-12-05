import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app;

void main() {
  for (final demo in RoomDemo.values) {
    test(
      '${demo.label} is deterministic, independently editable and ready to use',
      () {
        final first = demo.createWorld(), second = demo.createWorld();
        addTearDown(first.dispose);
        addTearDown(second.dispose);
        final original = second.encode();
        expect(first.encode(), original);
        expect(first.canUndo, false);
        expect(first.canRedo, false);
        if (demo.friends case final count?) {
          expect(first.volumes.length, 16);
          expect(first.visibleItems.length, 48);
          expect(first.friends.length, count);
          expect(
            () => RoomBuilderController.fromJson(first.toJson()),
            throwsFormatException,
          );
        }
        for (final friend in first.friends.values.where((f) => f.collected)) {
          expect(first.friendRoom(friend), isNotNull);
          expect(
            first
                .navigationFor(first.friendRoom(friend)!)
                .safe(friend.position),
            true,
          );
        }
        first.clear();
        expect(second.encode(), original);
        final again = demo.createWorld();
        addTearDown(again.dispose);
        expect(again.encode(), original);
      },
    );
  }

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'Load demo menu is above Devtools and returns intact world at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final player = RoomBuilderController();
        addTearDown(player.dispose);
        expect(
          player.place(player.preview(RoomItem.square, const Offset(.75, .75))),
          isNull,
        );
        final saved = player.encode();
        await tester.pumpWidget(app(player));
        await tester.pumpAndSettle();
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('load-demo')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('load-demo-assignment')).hitTestable(),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('load-demo-assignment')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<RoomBuilderView>(find.byType(RoomBuilderView)).demo,
          RoomDemo.assignment,
        );
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        final demoWorld = tester
            .widget<RoomBuilderDevTools>(find.byType(RoomBuilderDevTools))
            .world;
        expect(demoWorld.roomGraph.rooms.length, 2);
        await tester.tap(find.byKey(const Key('load-demo')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('load-demo-household32')),
        );
        await tester.tap(find.byKey(const Key('load-demo-household32')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        final crowd = tester
            .widget<RoomBuilderDevTools>(find.byType(RoomBuilderDevTools))
            .world;
        expect(crowd.friends.length, 32);
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final viewport = tester.getSize(find.byKey(const Key('room-world')));
        for (final volume in crowd.volumes) {
          for (final point in volume.object.region.outer) {
            final screen = scene.camera!.projectToScreen(
              volume.frame.point(point),
              viewport,
            )!;
            expect((Offset.zero & viewport).deflate(10).contains(screen), true);
          }
        }
        // Edit the disposable world and return across a replaced demo route.
        await tester.ensureVisible(find.byKey(const Key('clear-world')));
        await tester.tap(find.byKey(const Key('clear-world')));
        await tester.pumpAndSettle();
        expect(crowd.entities, isEmpty);
        await tester.tap(find.text('devtools'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('return-to-world')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<RoomBuilderView>(find.byType(RoomBuilderView))
              .controller,
          same(player),
        );
        expect(player.encode(), saved);
        expect(player.canUndo, true);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
