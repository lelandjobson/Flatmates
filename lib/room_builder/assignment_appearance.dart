import 'dart:convert';
import 'package:flutter/material.dart';
import 'assignment_map.dart';
import 'assignment_theme.dart';
import 'assignment_widgets.dart' show AssignmentPatch, friendAssignmentPatches;
import 'controller.dart';
import 'friends.dart';

/// Animates saved assignments or a Picker draft without mutating the world.
class AssignmentAppearance {
  AssignmentAppearance(TickerProvider vsync, VoidCallback onTick)
    : animation = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 200),
        value: 1,
      ) {
    animation.addListener(onTick);
  }
  final AnimationController animation;
  Map<String, Color> _from = {}, _to = {};
  Map<String, List<Color>> previousObjects = {}, objects = {};
  List<AssignmentPatch> previousPatches = [], patches = [];
  FriendAssignmentMap? previousMap, map;
  String? _signature;
  Object? _surfaces;
  double get progress => Curves.easeInOut.transform(animation.value);
  Color? color(String owner) => Color.lerp(_from[owner], _to[owner], progress);

  void update(
    RoomBuilderController world,
    RoomFriend? friend,
    AssignmentSlot? selected, {
    required bool reducedMotion,
    Map<AssignmentSlot, ActivityLocation> overrides = const {},
  }) {
    if (friend == null) {
      animation.stop();
      _signature = null;
      _from = _to = {};
      previousPatches = patches = [];
      previousObjects = objects = {};
      previousMap = map = null;
      return;
    }
    final locations = [
      for (final slot in AssignmentSlot.values)
        (overrides[slot] ?? explicitAssignment(world, friend, slot))?.toJson(),
    ];
    final signature =
        '${friend.id}/${friend.daytimeCount}/$selected/${jsonEncode(locations)}';
    final surfaces = world.surfaces;
    if (_signature == signature && identical(_surfaces, surfaces)) return;
    _signature = signature;
    _surfaces = surfaces;
    _from = {
      for (final id in {..._from.keys, ..._to.keys}) id: ?color(id),
    };
    previousObjects = objects;
    objects = {};
    for (final slot in AssignmentSlot.values) {
      final location =
          overrides[slot] ?? explicitAssignment(world, friend, slot);
      final entity = world.entities[location?.entityId];
      if (entity == null ||
          entity.item.isRoom ||
          world.activityLocationPoint(location) == null) {
        continue;
      }
      objects
          .putIfAbsent(entity.id, () => [])
          .add(
            friendAssignmentTheme.color(slot, divisions: friend.daytimeCount),
          );
    }
    _to = {for (final entry in objects.entries) entry.key: entry.value.first};
    if (selected != null) {
      final location =
          overrides[selected] ?? explicitAssignment(world, friend, selected);
      if (objects.containsKey(location?.entityId)) {
        _to[location!.entityId] = friendAssignmentTheme.color(
          selected,
          divisions: friend.daytimeCount,
        );
      }
    }
    previousMap = map;
    map = FriendAssignmentMap.build(world, friend, overrides: overrides);
    previousPatches = patches;
    patches = friendAssignmentPatches(world, friend, overrides: overrides);
    if (reducedMotion) {
      animation.value = 1;
    } else {
      animation.forward(from: 0);
    }
  }

  void dispose() => animation.dispose();
}
