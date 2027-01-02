import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/assignment_links.dart';
import 'package:flatmates/room_builder/assignment_links_overlay.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'editing_helpers.dart';
import 'move_test.dart' show furniture;
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

({RoomBuilderController world, RoomEntity desk, RoomEntity bed}) fixture() {
  final world = RoomBuilderController();
  addTearDown(world.dispose);
  world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
  final floor = world.volumes.first.id;
  final desk = furniture(world, RoomItem.desk, const Offset(.35, .6));
  final bed = furniture(world, RoomItem.bed, const Offset(1, 1));
  final friend = world.friends['friend-1']!;
  friend.progressionLevel = 2;
  friend.daytimeDivisions = 2;
  final owner = RoomFriend(
    id: 'friend-2',
    kind: 1,
    level: 2,
    discovery: const Offset(1.25, .25),
    position: const Offset(1.25, .25),
    collected: true,
    homeVolume: floor,
  );
  world.friends[owner.id] = owner;
  world.assignResidency(
    friend.id,
    floor,
    const Offset(.25, .25),
    floorOnly: true,
  );
  world.assignResidency(owner.id, floor, const Offset(1, 1), bedId: bed.id);
  for (final phase in friend.daytimeSlots) {
    world.setActivityLocation(
      friend.id,
      phase,
      ActivityLocation(desk.id, Offset.zero),
    );
  }
  world.setActivityLocation(
    owner.id,
    DayPhase.morning,
    ActivityLocation(desk.id, Offset.zero),
  );
  return (world: world, desk: desk, bed: bed);
}

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'shared targets deduplicate occupants while retaining each slot color',
    () {
      final f = fixture();
      final before = f.world.encode();
      final links = FriendAssignmentLinks.build(
        f.world,
        f.world.friends['friend-1']!,
      );
      final desk = links.destinations.singleWhere((d) => d.key == f.desk.id);
      expect(desk.occupants.map((o) => o.friend.id), ['friend-1', 'friend-2']);
      expect(desk.occupants.first.slots, [
        AssignmentSlot.morning,
        AssignmentSlot.afternoon,
      ]);
      expect(desk.position.x, closeTo(.35, .001));
      expect(
        desk.position.y,
        closeTo(f.desk.frame.origin.y + RoomItem.desk.height, .001),
      );
      expect(desk.floor, isNull);
      final floor = links.destinations.singleWhere((d) => d.floor != null);
      expect(floor.occupants.single.friend.id, 'friend-1');
      expect(floor.position.x, closeTo(.25, 1e-8));
      expect(links.destinations.any((d) => d.key == f.bed.id), false);
      expect(f.world.encode(), before);
    },
  );

  test(
    'occupied candidate shows its owner; drafts do not transfer ownership',
    () {
      final f = fixture();
      final friend = f.world.friends['friend-1']!;
      final before = f.world.encode();
      final links = FriendAssignmentLinks.build(
        f.world,
        friend,
        candidate: ActivityLocation(f.bed.id, Offset.zero),
        overrides: {
          AssignmentSlot.morning: f.world.locationAtGround(
            const Offset(.8, .2),
          ),
        },
      );
      final bed = links.destinations.singleWhere((d) => d.key == f.bed.id);
      expect(bed.occupants.single.friend.id, 'friend-2');
      expect(bed.occupants.single.slots, [AssignmentSlot.residency]);
      expect(
        links.destinations
            .singleWhere((d) => d.key == f.desk.id)
            .occupants
            .first
            .slots,
        [AssignmentSlot.afternoon],
      );
      expect(f.world.encode(), before);
      f.world.delete(f.bed.id);
      final after = FriendAssignmentLinks.build(
        f.world,
        friend,
        candidate: ActivityLocation(f.bed.id, Offset.zero),
      );
      expect(after.destinations.any((d) => d.key == f.bed.id), false);
    },
  );

  testWidgets(
    'occupant dots persist across tools and dismissal, and Devtools toggles icons only',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final f = fixture();
      final before = f.world.encode();
      await tester.pumpWidget(app(f.world));
      await tester.pumpAndSettle();
      AssignmentLinksOverlay overlay() => tester.widget<AssignmentLinksOverlay>(
        find.byKey(const Key('friend-assignment-links')),
      );
      final owner = find.byKey(
        ValueKey('assignment-occupant-${f.bed.id}-friend-2'),
      );
      expect(owner, findsOneWidget);
      final floorArea = overlay().links.destinations.singleWhere(
        (d) => d.floor != null,
      );
      expect(
        find.byKey(ValueKey('assignment-area-${floorArea.key}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('assignment-occupant-${floorArea.key}-friend-1')),
        findsNothing,
      );

      expect(tester.getSize(owner), const Size.square(10));
      final decoration =
          tester.widget<DecoratedBox>(owner).decoration as BoxDecoration;
      expect(decoration.shape, BoxShape.circle);
      expect(
        decoration.color,
        f.world.friends['friend-2']!.template.color.withValues(alpha: 1),
      );
      expect(decoration.border, isNull);
      expect(overlay().links.connectionKeys, isEmpty);
      for (final tool in ['Properties', 'Statistics', 'Build controls']) {
        await tester.tap(find.byTooltip(tool));
        await tester.pumpAndSettle();
        expect(owner, findsOneWidget);
        expect(overlay().links.connectionKeys, isEmpty);
      }
      await openFriendCard(tester);
      expect(owner, findsOneWidget);
      expect(overlay().links.connectionKeys, isNotEmpty);
      await tester.tap(find.byKey(const Key('close-friend-card')));
      await tester.pumpAndSettle();
      expect(owner, findsOneWidget);
      expect(overlay().links.connectionKeys, isEmpty);
      await screenshot(tester, 'persistent-occupant-icons');
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('room-occupant-icons'));
      await tester.scrollUntilVisible(
        toggle,
        300,
        scrollable: find.descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, true);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(f.world.showAssignmentIcons.value, false);
      expect(owner, findsNothing);
      expect(f.world.encode(), before);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(owner, findsOneWidget);
      final sizeSlider = find.byKey(const Key('room-occupant-icon-size'));
      await tester.scrollUntilVisible(
        sizeSlider,
        200,
        scrollable: find.descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      final sliderRect = tester.getRect(sizeSlider);
      await tester.tapAt(
        Offset(sliderRect.left + sliderRect.width * .8, sliderRect.center.dy),
      );
      await tester.pumpAndSettle();
      final resized = f.world.assignmentIconSize.value;
      expect(resized, greaterThan(10));
      expect(tester.getSize(owner), Size.square(resized));
      expect(overlay().badgeSize, resized);
      expect(f.world.encode(), before);
      // Close Devtools through its own close control.
      await tester.tap(find.byTooltip('Close devtools'));
      await tester.pumpAndSettle();
      await openFriendCard(tester);
      f.world.showAssignmentIcons.value = false;
      await tester.pumpAndSettle();
      expect(owner, findsNothing);
      expect(overlay().links.connectionKeys, isNotEmpty);
      expect(
        find.byKey(const Key('assignment-object-outlines')),
        findsOneWidget,
      );
      expect(f.world.encode(), before);
      f.world.showAssignmentIcons.value = true;
      await tester.pumpAndSettle();
      expect(owner, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'occupant dots remain centered above objects and explain occupied beds in Picker',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final f = fixture();
      await tester.pumpWidget(app(f.world));
      await tester.pumpAndSettle();
      await openFriendCard(tester);
      final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
      state.navigation.animateDistance(3.5);
      await tester.pumpAndSettle();
      AssignmentLinksOverlay overlay() => tester.widget<AssignmentLinksOverlay>(
        find.byKey(const Key('friend-assignment-links')),
      );
      final desk = overlay().links.destinations.singleWhere(
        (d) => d.key == f.desk.id,
      );
      final portraits = [
        for (final o in desk.occupants)
          find.byKey(
            ValueKey('assignment-occupant-${desk.key}-${o.friend.id}'),
          ),
      ];
      for (final portrait in portraits) {
        expect(tester.widget(portrait), isA<DecoratedBox>());
      }
      final worldSize = tester.getSize(find.byKey(const Key('room-world')));
      final center = overlay().scene.camera!.projectToScreen(
        desk.position,
        worldSize,
      )!;
      expect(
        (tester.getCenter(portraits[0]).dx +
                tester.getCenter(portraits[1]).dx) /
            2,
        closeTo(center.dx, .01),
      );
      expect(tester.getCenter(portraits[0]).dy, lessThan(center.dy));
      expect(
        tester.getCenter(portraits[0]).dy,
        tester.getCenter(portraits[1]).dy,
      );
      expect(
        tester.getCenter(portraits[1]).dx - tester.getCenter(portraits[0]).dx,
        14,
      );
      await screenshot(tester, 'assignment-owner-links');
      await pickFriendSlot(tester, 'residency', 0);
      state.navigation.restorePose(
        lookAt: Vector3(1, 0, -1),
        distance: 3.5,
        yaw: state.navigation.yaw,
      );
      state.navigation.animateLookAt(
        Vector3(1, RoomItem.bed.height, -1),
        preserveHeight: true,
      );
      await tester.pumpAndSettle();
      final before = f.world.encode();
      final occupied = overlay().links.destinations.singleWhere(
        (d) => d.key == f.bed.id,
      );
      expect(occupied.occupants.single.friend.id, 'friend-2');
      expect(
        find.byKey(ValueKey('assignment-occupant-${f.bed.id}-friend-2')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('picker-confirm')))
            .onPressed,
        isNull,
      );
      await tester.tapAt(const Offset(65, 240));
      await tester.pump(const Duration(milliseconds: 200));
      expect(f.world.encode(), before);
      await screenshot(tester, 'assignment-occupied-bed-owner');
      await tester.tap(find.byKey(const Key('picker-cancel')));
      await tester.pumpAndSettle();
      expect(f.world.encode(), before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
