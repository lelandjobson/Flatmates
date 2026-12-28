import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/assignment_widgets.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'move_test.dart' show furniture;

void main() {
  test('explicit slots remain unset despite the home fallback', () {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    final friend = world.friends['friend-1']!;
    friend.progressionLevel = 3;
    friend.daytimeDivisions = 3;
    expect(world.scheduledLocation(friend, DayPhase.morning), isNotNull);
    expect(friendAssignmentPatches(world, friend), isEmpty);
    world.assignResidency(friend.id, world.volumes.first.id, friend.position);
    expect(friendAssignmentPatches(world, friend).single.slots, [
      AssignmentSlot.residency,
    ]);
    expect(explicitAssignment(world, friend, AssignmentSlot.morning), isNull);
  });

  test('four shared assignments group once and survive serialization', () {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    final friend = world.friends['friend-1']!;
    friend.progressionLevel = 3;
    friend.daytimeDivisions = 3;
    final floor = world.volumes.first.id;
    world.assignResidency(friend.id, floor, const Offset(.75, .75));
    for (final phase in DayPhase.values) {
      world.setActivityLocation(
        friend.id,
        phase,
        world.locationAtGround(const Offset(.75, .75)),
      );
    }
    expect(
      friendAssignmentPatches(world, friend).single.slots,
      AssignmentSlot.values,
    );
    final loaded = RoomBuilderController.fromJson(world.toJson());
    addTearDown(loaded.dispose);
    expect(
      friendAssignmentPatches(loaded, loaded.friends[friend.id]!).single.slots,
      AssignmentSlot.values,
    );
    expect(
      FriendAssignmentTheme.sequence.where(
        (s) => s == AssignmentSlot.residency,
      ),
      hasLength(2),
    );
    expect(
      AssignmentSlot.values.map(friendAssignmentTheme.color).toSet(),
      hasLength(4),
    );
    expect(
      DayPhase.afternoon.assignmentColor,
      friendAssignmentTheme.color(AssignmentSlot.afternoon),
    );
  });

  test('floor, furniture, and outdoor colors keep their distinct surfaces', () {
    final world = RoomBuilderController();
    addTearDown(world.dispose);
    world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
    final friend = world.friends['friend-1']!;
    friend.progressionLevel = 3;
    friend.daytimeDivisions = 3;
    final desk = furniture(world, RoomItem.desk, const Offset(.75, .75));
    world.assignResidency(
      friend.id,
      world.volumes.first.id,
      const Offset(.75, .75),
    );
    world.setActivityLocation(
      friend.id,
      DayPhase.morning,
      ActivityLocation(desk.id, Offset.zero),
    );
    world.setActivityLocation(
      friend.id,
      DayPhase.afternoon,
      const ActivityLocation.ground(Offset(3.1, 3.2)),
    );
    world.setActivityLocation(
      friend.id,
      DayPhase.evening,
      const ActivityLocation.ground(Offset(3.2, 3.3)),
    );
    final patches = friendAssignmentPatches(world, friend);
    expect(patches, hasLength(4));
    expect(patches.last.key, desk.id);
    expect(patches.last.surface.key, 'top');
    final zones = patches.where((p) => p.zoneCenter != null).toList();
    expect(zones, hasLength(3));
    expect(zones.map((p) => p.key).toSet(), hasLength(3));
    expect(zones.every((p) => p.slots.length == 1), true);
    world.delete(desk.id);
    expect(
      explicitAssignment(
        world,
        world.friends[friend.id]!,
        AssignmentSlot.morning,
      ),
      isNull,
    );
    expect(
      friendAssignmentPatches(world, world.friends[friend.id]!),
      hasLength(3),
    );
  });

  test('shared colors cover a square equally without overlapping', () {
    const bounds = Rect.fromLTWH(3, 7, 6, 4);
    for (var count = 1; count <= 4; count++) {
      final sections = assignmentSections(bounds, count);
      expect(sections, hasLength(count));
      for (var i = 0; i < count; i++) {
        final a = sections[i];
        expect(a.width * a.height, closeTo(24 / count, 1e-9));
        expect(a.intersect(bounds), a);
        for (var j = i + 1; j < count; j++) {
          expect(a.overlaps(sections[j]), false);
        }
      }
      expect(sections.reduce((a, b) => a.expandToInclude(b)), bounds);
    }
  });
  test(
    'clearing assignments preserves activities and round-trips through saves and undo',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final friend = world.friends['friend-1']!;
      friend.progressionLevel = 3;
      friend.daytimeDivisions = 3;
      final location = world.locationAtGround(const Offset(.75, .75));
      world.assignResidency(
        friend.id,
        location.entityId,
        const Offset(.75, .75),
      );
      for (final phase in DayPhase.values) {
        world.setActivityLocation(friend.id, phase, location);
      }
      final activity = world.scheduledActivity(friend, DayPhase.morning);
      world.setActivityLocation(friend.id, DayPhase.morning, null);
      expect(world.scheduledActivity(friend, DayPhase.morning), activity);
      expect(friend.schedule[DayPhase.afternoon]!.location, isNotNull);
      expect(friend.residency, isNotNull);
      world.clearResidency(friend.id);
      expect(world.needsResidency(friend), true);
      final saved = RoomBuilderController.fromJson(world.toJson());
      addTearDown(saved.dispose);
      expect(saved.friends[friend.id]!.residency, isNull);
      expect(
        saved.friends[friend.id]!.schedule[DayPhase.morning]!.location,
        isNull,
      );
      world.history(false);
      expect(world.friends[friend.id]!.residency, isNotNull);
      world.history(false);
      expect(
        world.friends[friend.id]!.schedule[DayPhase.morning]!.location,
        isNotNull,
      );
    },
  );
}
