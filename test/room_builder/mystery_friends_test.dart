import 'editing_helpers.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app, screenshot;

void main() {
  test('mystery appearance survives saves; reveal does not replay on sync', () {
    final world = RoomBuilderController();
    final simulation = RoomFriendSimulation();
    addTearDown(world.dispose);
    addTearDown(simulation.dispose);
    simulation.sync(world);
    final actor = simulation.actors['friend-1']!;
    expect(actor.body.material.color, mysteryFriendColor);
    expect(actor.body.gpuUnlit, true);
    expect(actor.body.creaseEdges, false);
    expect(actor.eyes.visible, false);
    expect(world.friends['friend-1']!.displayName, 'Mystery friend');
    final mystery = actor.body;
    simulation.tick(world, .1);
    simulation.sync(world);
    expect(actor.body, same(mystery));
    expect(actor.eyes.visible, false);

    expect(
      world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
      isNull,
    );
    simulation.sync(world);
    final friend = world.friends['friend-1']!;
    expect(actor.body.material.color, friend.template.color);
    expect(actor.body.gpuUnlit, false);
    expect(actor.body.creaseEdges, true);
    expect(actor.eyes.visible, true);
    expect(actor.revealProgress, isNull);
    final body = actor.body, geometry = body.geometry;
    final y = body.position.y;
    simulation.reveal(world, friend.id, .5);
    expect(body.position.y, greaterThan(y + .25));
    simulation.sync(world);
    expect(actor.revealProgress, .5);
    expect(actor.body, same(body));
    expect(actor.body.geometry, same(geometry));
    simulation.reveal(world, friend.id, 1);
    expect(actor.revealProgress, isNull);
    expect(body.position.y, closeTo(y, 1e-6));
    expect(body.scale.x, 1);
    expect(body.scale.y, 1);

    final restored = RoomBuilderController.fromJson(jsonDecode(world.encode()));
    final loaded = RoomFriendSimulation()..sync(restored);
    addTearDown(restored.dispose);
    addTearDown(loaded.dispose);
    expect(loaded.actors[friend.id]!.revealProgress, isNull);
    expect(loaded.actors[friend.id]!.eyes.visible, true);
    world.history(false);
    simulation.sync(world);
    expect(actor.body.material.color, mysteryFriendColor);
    expect(actor.eyes.visible, false);
    expect(actor.revealProgress, isNull);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'collection replaces question mark and honors reduced motion=$reduced',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(
          reduced
              ? MaterialApp(
                  home: MediaQuery(
                    data: const MediaQueryData(disableAnimations: true),
                    child: RoomBuilderView(
                      controller: world,
                      animateFriends: false,
                    ),
                  ),
                )
              : app(world),
        );
        await tester.pumpAndSettle();
        final simulation = tester
            .widget<RoomFriendOverlay>(find.byType(RoomFriendOverlay))
            .simulation;
        final actor = simulation.actors['friend-1']!;
        final thought = find.byKey(const ValueKey('friend-thought-friend-1'));
        expect(tester.widget<Text>(thought).data, '?');
        if (!reduced) await screenshot(tester, 'mystery-friend-before');

        expect(
          world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
          isNull,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(actor.eyes.visible, true);
        expect(
          actor.body.material.color,
          world.friends['friend-1']!.template.color,
        );
        expect(thought, findsNothing);
        expect(find.byIcon(Icons.home_outlined), findsWidgets);
        expect(world.alerts.single.friendId, 'friend-1');
        expect(
          find.byKey(const ValueKey('friend-pop-friend-1')),
          reduced ? findsNothing : findsOneWidget,
        );
        if (!reduced) {
          expect(actor.body.position.y, greaterThan(actor.lift + .1));
          await screenshot(tester, 'mystery-friend-reveal');
          // Enter architectural focus before the reveal finishes. Its animation
          // must keep the non-focused friend at the background opacity.
          await selectCutTool(tester);
          await tester.pump();
          final center = tester.getCenter(find.byKey(const Key('room-world')));
          await tester.tapAt(center);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tapAt(center);
          await tester.pump(const Duration(milliseconds: 100));
          expect(actor.body.material.opacity, .15);
          expect(actor.eyes.material.opacity, .15);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('exit-isolation')));
          await tester.pumpAndSettle();
          expect(actor.body.visible, true);
          expect(actor.eyes.visible, true);
        }
        await tester.pumpAndSettle();
        expect(actor.revealProgress, isNull);
        expect(find.byKey(const ValueKey('friend-pop-friend-1')), findsNothing);
        world.history(false);
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(thought).data, '?');
        expect(actor.eyes.visible, false);
        world.history(true);
        await tester.pumpAndSettle();
        expect(actor.revealProgress, isNull);
        expect(actor.eyes.visible, true);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
