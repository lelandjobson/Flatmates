import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/friend_card.dart';
import 'package:flatmates/room_builder/friend_carousel.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/ui/game/friend_portrait.dart';
import 'editing_helpers.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

RoomBuilderController roster(int count) {
  final world = RoomBuilderController();
  addTearDown(world.dispose);
  world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
  world.friends.clear();
  for (var i = 0; i < count; i++) {
    world.friends['friend-${i + 1}'] = RoomFriend(
      id: 'friend-${i + 1}',
      name: 'Friend ${i + 1}',
      kind: i % 3,
      level: i + 1,
      discovery: Offset(.3 + (i % 3) * .4, .4 + (i ~/ 3) * .3),
      collected: true,
      discoveryOrder: i + 1,
      homeVolume: world.volumes.first.id,
    );
  }
  return world;
}

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'collection order is recorded, saved and restored independently of encounter ID',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.friends.clear();
      world.friends['friend-3'] = RoomFriend(
        id: 'friend-3',
        kind: 2,
        level: 3,
        discovery: const Offset(.3, .3),
      );
      world.friends['friend-1'] = RoomFriend(
        id: 'friend-1',
        kind: 0,
        level: 1,
        discovery: const Offset(2, .3),
      );
      expect(
        world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
        isNull,
      );
      expect(
        world.place(world.preview(RoomItem.square, const Offset(2.25, .75))),
        isNull,
      );
      expect(world.discoveredFriends.map((f) => f.id).take(2), [
        'friend-3',
        'friend-1',
      ]);
      final saved = RoomBuilderController.fromJson(jsonDecode(world.encode()));
      addTearDown(saved.dispose);
      expect(
        saved.discoveredFriends.map((f) => f.id),
        world.discoveredFriends.map((f) => f.id),
      );
      world.history(false);
      expect(world.friends['friend-1']!.collected, false);
      world.history(true);
      expect(world.discoveredFriends.map((f) => f.id).take(2), [
        'friend-3',
        'friend-1',
      ]);
      final legacy = saved.toJson();
      for (final f in legacy['friends']) {
        f.remove('discoveryOrder');
      }
      final migrated = RoomBuilderController.fromJson(legacy);
      addTearDown(migrated.dispose);
      expect(migrated.discoveredFriends.first.id, 'friend-1');
    },
  );

  for (final pointer in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'card and icon swipes select friends in discovery order with $pointer',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = roster(3);
        world.friends['friend-3']!.discoveryOrder = 0;
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await openFriendCard(tester);
        final pages = find.byKey(const Key('friend-card-pages'));
        final strip = find.byKey(const Key('friend-icon-strip'));
        String selected() => tester
            .widget<RoomFriendCard>(find.byType(RoomFriendCard))
            .friend
            .id;
        Future<void> swipe(Finder area, double x) async {
          final gesture = await tester.startGesture(
            tester.getCenter(area),
            kind: pointer,
          );
          await gesture.moveBy(Offset(x.sign * 20, 0));
          await tester.pump();
          await gesture.moveBy(Offset(x - x.sign * 20, 0));
          await gesture.up();
          await tester.pumpAndSettle();
        }

        expect(selected(), 'friend-1');
        final activeFrame = tester.getRect(
          find.byKey(const ValueKey('friend-card-frame-friend-1')),
        );
        final nextFrame = tester.getRect(
          find.byKey(const ValueKey('friend-preview-frame-friend-2')),
        );
        expect(activeFrame.bottom, lessThan(tester.getRect(strip).top - 10));
        expect(nextFrame.center.dy, closeTo(activeFrame.center.dy, .01));
        expect(nextFrame.height, lessThan(activeFrame.height));
        expect(nextFrame.width, greaterThan(activeFrame.width * .9));
        expect(
          tester.getRect(find.byKey(const Key('friend-card-residence'))).bottom,
          lessThan(activeFrame.bottom),
        );
        final portraits = tester.widgetList<FriendPortrait>(
          find.descendant(of: strip, matching: find.byType(FriendPortrait)),
        );
        expect(portraits.every((p) => !p.showBackground), true);
        await screenshot(tester, 'friend-carousel-centered-${pointer.name}');
        expect(
          tester.widget<PageView>(pages).childrenDelegate.estimatedChildCount,
          3,
        );
        expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
        expect(
          find.byKey(const ValueKey('friend-preview-friend-2')),
          findsOneWidget,
        );
        expect(find.byType(Scrollbar), findsNothing);
        await swipe(pages, -250);
        expect(selected(), 'friend-2');
        final dynamic state = tester.state(find.byType(RoomBuilderView));
        expect((state.selection as RoomSelection).selected?.id, 'friend-2');
        await swipe(pages, -250); // No wrapping when all icons fit.
        expect(selected(), 'friend-2');
        await swipe(pages, 250);
        expect(selected(), 'friend-1');
        final third = find.descendant(
          of: strip,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Friend 3',
          ),
        );
        await tester.tap(third, kind: pointer);
        await tester.pumpAndSettle();
        expect(selected(), 'friend-3');
        final selectedIcon = find
            .descendant(
              of: strip,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.selected == true,
              ),
            )
            .hitTestable();
        expect(
          (tester.getCenter(selectedIcon).dx - tester.getCenter(strip).dx)
              .abs(),
          lessThan(1),
        );
        await swipe(strip, -104);
        expect(selected(), 'friend-2');
        final residence = find.byKey(const Key('friend-card-residence'));
        await tester.ensureVisible(residence);
        await tester.tap(residence);
        await tester.pumpAndSettle();
        expect(state.residencyPick, 'friend-2');
        await tester.tap(find.byKey(const Key('picker-cancel')));
        await tester.pumpAndSettle();
        expect(selected(), 'friend-2');
        await screenshot(tester, 'friend-carousel-${pointer.name}');
        expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'overflow wraps, fast icon flings skip cards, and stats stay lazy',
    (tester) async {
      tester.view.physicalSize = const Size(390, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = roster(100);
      var selected = 'friend-1';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => RoomFriendCarousel(
                world: world,
                selectedId: selected,
                onSelected: (f) => setState(() => selected = f.id),
                onAssignment: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pages = find.byKey(const Key('friend-card-pages'));
      expect(
        tester.widget<PageView>(pages).childrenDelegate.estimatedChildCount,
        isNull,
      );
      expect(find.byType(RoomFriendCard), findsOneWidget);
      expect(find.byType(FriendPortrait).evaluate().length, lessThan(30));
      await tester.drag(pages, const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(selected, 'friend-100');
      await tester.drag(pages, const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(selected, 'friend-1');
      await tester.fling(
        find.byKey(const Key('friend-icon-strip')),
        const Offset(-260, 0),
        1600,
      );
      await tester.pumpAndSettle();
      expect(int.parse(selected.split('-').last), greaterThan(3));
      expect(find.byType(RoomFriendCard), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      expect(find.byType(FriendPortrait).evaluate().length, lessThan(30));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'resizing switches wrapping without losing selection, with reduced motion and large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = roster(8);
      var selected = 'friend-4';
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              disableAnimations: true,
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => RoomFriendCarousel(
                  world: world,
                  selectedId: selected,
                  onSelected: (f) => setState(() => selected = f.id),
                  onAssignment: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pages = find.byKey(const Key('friend-card-pages'));
      expect(
        tester.widget<PageView>(pages).childrenDelegate.estimatedChildCount,
        isNull,
      );
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PageView>(pages).childrenDelegate.estimatedChildCount,
        8,
      );
      expect(
        tester.widget<RoomFriendCard>(find.byType(RoomFriendCard)).friend.id,
        'friend-4',
      );
      final strip = find.byKey(const Key('friend-icon-strip'));
      final icon = find
          .descendant(
            of: strip,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.selected == true,
            ),
          )
          .hitTestable();
      expect(tester.getCenter(icon).dx, closeTo(tester.getCenter(strip).dx, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'card scale follows page position continuously in both directions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = roster(3);
      var selected = 'friend-1';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => RoomFriendCarousel(
                world: world,
                selectedId: selected,
                onSelected: (friend) => setState(() => selected = friend.id),
                onAssignment: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final controller = tester
          .widget<PageView>(find.byKey(const Key('friend-card-pages')))
          .controller!;
      final stride =
          controller.position.viewportDimension * controller.viewportFraction;
      for (final position in [0.0, .25, .49, .51, .75, 1.0, .75, .25, 0.0]) {
        controller.jumpTo(position * stride);
        await tester.pump();
        for (var index = 0; index < 2; index++) {
          final transform = tester.widget<Transform>(
            find.byKey(ValueKey('friend-card-transform-friend-${index + 1}')),
          );
          final proximity = 1 - (position - index).abs().clamp(0.0, 1.0);
          expect(
            transform.transform.entry(0, 0),
            closeTo(.94 + .06 * proximity, 1e-7),
          );
          expect(
            transform.transform.entry(1, 1),
            closeTo(.90 + .10 * proximity, 1e-7),
          );
          expect(transform.alignment, Alignment.center);
        }
        expect(find.byType(RoomFriendCard), findsOneWidget);
      }
      final strip = tester.getRect(find.byKey(const Key('friend-icon-strip')));
      expect(strip.center.dy, 552);
      expect(strip.bottom, 584);
      expect(selected, 'friend-1');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
