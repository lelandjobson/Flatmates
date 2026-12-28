import 'package:flatmates/room_builder/assignment_widgets.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/assignment_map.dart';
import 'assignment_map_test.dart' show assignmentRouteWorld;
import 'editing_helpers.dart' show openFriendCard, pickFriendSlot;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friend_card.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;
import 'view_test.dart' show app, screenshot;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(390, 844),
    const Size(844, 390),
    const Size(320, 640),
  ]) {
    testWidgets(
      'friend card crops viewport, locks camera, and returns from assignments at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final selection = state.selection as RoomSelection;
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        const target = (kind: SelectionKind.friend, id: 'friend-1');
        state.navigation.animateLookAt(
          selection.center(target, world, scene)!,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('selection-move')).hitTestable(),
          findsOneWidget,
        );
        final move = tester.getRect(find.byKey(const Key('selection-move')));
        final thought = tester.getRect(
          find.byKey(const Key('friend-alert-friend-1')),
        );
        expect(move.overlaps(thought), false);
        expect(thought.center.dx, greaterThan(move.center.dx));
        await screenshot(tester, 'friend-hover-combined-${size.width.toInt()}');
        final before = state.navigation.distance as double;
        final worldView = find.byKey(const Key('room-world'));
        await tester.tapAt(tester.getCenter(worldView));
        await tester.pumpAndSettle();
        expect(find.byType(RoomFriendCard), findsOneWidget);
        expect(find.byKey(const Key('friend-card-level')), findsOneWidget);
        expect(find.text('XP'), findsOneWidget);
        expect(find.text('Experience'), findsNothing);
        expect(find.text('Happiness'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
        expect(tester.getSize(worldView).height, lessThan(size.height * .65));
        expect(state.navigation.distance, lessThan(before));
        final focused = scene.camera!.target.clone();
        final center = scene.camera!.projectToScreen(
          selection.center(target, world, scene)!,
          tester.getSize(worldView),
        )!;
        expect(
          (center - tester.getSize(worldView).center(Offset.zero)).distance,
          lessThan(1),
        );
        await tester.drag(worldView, const Offset(70, 25));
        await tester.pumpAndSettle();
        expect((scene.camera!.target - focused).length, lessThan(.001));
        await screenshot(tester, 'friend-card-${size.width.toInt()}');
        await pickFriendSlot(tester, 'morning', 1);
        expect(find.byKey(const Key('picker-confirm')), findsOneWidget);
        expect(tester.getSize(worldView), size);
        await tester.tap(find.byKey(const Key('picker-cancel')));
        await tester.pumpAndSettle();
        expect(find.byType(RoomFriendCard), findsOneWidget);
        final residence = find.byKey(const Key('friend-card-residence'));
        await tester.ensureVisible(residence);
        await tester.tap(residence);
        await tester.pumpAndSettle();
        expect(state.residencyPick, 'friend-1');
        await tester.tap(find.byKey(const Key('picker-cancel')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('close-friend-card')));
        await tester.pumpAndSettle();
        expect(tester.getSize(worldView), size);
        expect(state.navigation.distance, closeTo(before, .01));
        expect(find.byType(RoomFriendCard), findsNothing);
        // Opening again after close and escaping must remain reliable.
        state.navigation.animateLookAt(
          selection.center(target, world, scene)!,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getCenter(worldView));
        await tester.pumpAndSettle();
        expect(find.byType(RoomFriendCard), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(RoomFriendCard), findsNothing);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'world double tap dismisses the friend card and restores framing with $kind',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
        final before = state.navigation.distance as double;
        final view = find.byKey(const Key('room-world'));
        await openFriendCard(tester);
        await tester.tap(
          find.byKey(const Key('close-friend-card')),
          kind: kind,
        );
        await tester.pumpAndSettle();
        for (final onFriend in [false, true]) {
          await openFriendCard(tester);
          final at = onFriend ? tester.getCenter(view) : const Offset(70, 100);
          await tester.tapAt(at, kind: kind);
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byType(RoomFriendCard), findsOneWidget);
          await tester.tapAt(at, kind: kind);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tapAt(at, kind: kind);
          await tester.pumpAndSettle();
          expect(find.byType(RoomFriendCard), findsNothing);
          expect(find.byKey(const Key('friend-selection-map')), findsNothing);
          expect(tester.getSize(view), const Size(390, 844));
          expect(state.navigation.distance, closeTo(before, .01));
          expect(state.globalFocus, false);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'selected friend shows quiet room colors and undirected graph routes, then clears them',
    (tester) async {
      final world = assignmentRouteWorld();
      final friend = world.friends['friend-1']!;
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final base = {
        for (final mesh in scene.meshes)
          mesh.id: (mesh.material.color, mesh.appearanceFilter),
      };
      await openFriendCard(tester);
      FriendAssignmentPainter painter() =>
          tester
                  .widget<CustomPaint>(
                    find.byKey(const Key('friend-selection-map')),
                  )
                  .painter!
              as FriendAssignmentPainter;
      expect(painter().overview, true);
      expect(painter().selected, isNull);
      expect(painter().candidate, isNull);
      expect(painter().map.routes, hasLength(4));
      expect(
        painter().patches.expand((p) => p.slots),
        containsAll(AssignmentSlot.values),
      );
      final first = world.volumes.first.id;
      final floor = scene.meshes.firstWhere(
        (m) => m.id.startsWith('$first/floor'),
      );
      expect(floor.selectionGlow, 0);
      for (final mesh in scene.meshes) {
        if (base[mesh.id] case final original?) {
          expect((mesh.material.color, mesh.appearanceFilter), original);
        }
      }
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      state.navigation.animateDistance(5.0);
      await tester.pumpAndSettle();
      await screenshot(tester, 'friend-selected-room-context');
      // A newly added blocking wall must invalidate the displayed routes.
      world.place(world.preview(RoomItem.partition, const Offset(1.5, .75)));
      await tester.pumpAndSettle();
      expect(painter().map.routes.length, lessThan(4));
      expect(
        painter().map.routes.length,
        FriendAssignmentMap.build(world, friend).routes.length,
      );
      world.setActivityLocation(friend.id, DayPhase.morning, null);
      await tester.pumpAndSettle();
      expect(
        painter().map.markers.expand((m) => m.slots),
        isNot(contains(AssignmentSlot.morning)),
      );
      await tester.tap(find.byKey(const Key('close-friend-card')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('friend-selection-map')), findsNothing);
      expect(
        scene.meshes
            .firstWhere((m) => m.id.startsWith('$first/floor'))
            .selectionColor,
        world.uiTheme.highlightColor,
      );
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('card retains accessible assignment controls with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: RoomFriendCard(
              world: world,
              friend: world.friends['friend-1']!,
              onAssignment: (_) => pressed++,
              onCrafting: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Unassigned'), findsNWidgets(2));
    for (final key in ['friend-card-residence', 'friend-card-morning']) {
      final button = find.byKey(ValueKey(key));
      await tester.ensureVisible(button);
      await tester.tap(button);
    }
    expect(pressed, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('paper crafting opened from a friend returns to the card', (
    tester,
  ) async {
    final world = RoomBuilderController(paperGame: true);
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await openFriendCard(tester);
    await tester.tap(find.byKey(const Key('friend-card-crafting')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('room-crafting-overlay')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('room-crafting-overlay')), findsNothing);
    expect(find.byType(RoomFriendCard), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('rename saves a trimmed personal name and can be undone', (
    tester,
  ) async {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    final friend = world.friends['friend-1']!;
    final previous = friend.name;
    friend.gainXp(75);
    await tester.pumpWidget(app(world));
    await tester.pumpAndSettle();
    await openFriendCard(tester);
    final bars = tester
        .widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .toList();
    expect(bars.first.value, .25);
    expect(bars.first.semanticsLabel, 'XP 75, 50 to 150');
    expect(find.text('150'), findsOneWidget);
    await tester.tap(find.byKey(const Key('friend-card-rename')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('friend-name-input')), '   ');
    await tester.pump();
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('friend-name-save')))
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.byKey(const Key('friend-name-input')),
      '  Cubeboy  ',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('friend-name-save')));
    await tester.pumpAndSettle();
    expect(friend.name, 'Cubeboy');
    expect(friend.toJson()['name'], 'Cubeboy');
    expect(find.text('Cubeboy'), findsOneWidget);
    world.history(false);
    await tester.pumpAndSettle();
    expect(world.friends[friend.id]!.name, previous);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'discovery opens the split and preserves hop, reduced=$reduced',
      (tester) async {
        final world = RoomBuilderController();
        addTearDown(world.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: RoomBuilderView(controller: world, animateFriends: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final overlay = tester.widget<RoomFriendOverlay>(
          find.byType(RoomFriendOverlay),
        );
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(RoomFriendCard), findsOneWidget);
        final actor = overlay.simulation.actors['friend-1']!;
        expect(actor.revealProgress, reduced ? isNull : isNotNull);
        if (!reduced) {
          expect(actor.body.position.y, greaterThan(actor.lift + .1));
        }
        await tester.pumpAndSettle();
        expect(actor.revealProgress, isNull);
        world.history(false);
        await tester.pumpAndSettle();
        expect(find.byType(RoomFriendCard), findsNothing);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }
}
