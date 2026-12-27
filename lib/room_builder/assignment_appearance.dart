import 'dart:convert';
import 'package:flutter/material.dart';
import 'assignment_map.dart';
import 'assignment_theme.dart';
import 'assignment_widgets.dart' show AssignmentPatch, friendAssignmentPatches;
import 'controller.dart';
import 'friends.dart';

/// Retains outgoing room colors while saved assignments update immediately.
class AssignmentAppearance {
  AssignmentAppearance(TickerProvider vsync, VoidCallback onTick)
    : animation = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 240),
        value: 1,
      ) {
    animation.addListener(onTick);
  }
  final AnimationController animation;
  Map<String, Color> _from = {}, _to = {};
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
  }) {
    if (friend == null) {
      animation.stop();
      _signature = null;
      _from = _to = {};
      previousPatches = patches = [];
      previousMap = map = null;
      return;
    }
    final locations = [
      for (final slot in AssignmentSlot.values)
        explicitAssignment(world, friend, slot)?.toJson(),
    ];
    final signature = '${friend.id}/$selected/${jsonEncode(locations)}';
    final surfaces = world.surfaces;
    if (_signature == signature && identical(_surfaces, surfaces)) return;
    _signature = signature;
    _surfaces = surfaces;
    _from = {
      for (final id in {..._from.keys, ..._to.keys}) id: ?color(id),
    };
    final volumes = <String, List<AssignmentSlot>>{};
    for (final slot in AssignmentSlot.values) {
      for (final volume in assignmentVolumes(
        world,
        explicitAssignment(world, friend, slot),
      )) {
        volumes.putIfAbsent(volume, () => []).add(slot);
      }
    }
    // Follow actual supports instead of logical room membership: the latter
    // would tint every object in one connected outdoor area.
    final supports = <String, Set<String>>{};
    for (final (child, parent) in world.objectGraph.supports) {
      supports.putIfAbsent(child, () => {}).add(parent);
    }
    final membership = <String, Set<String>>{};
    final visiting = <String>{};
    Set<String> supportedVolumes(String id) {
      if (world.entities[id]?.item.isRoom == true) return {id};
      if (membership[id] case final cached?) return cached;
      if (!visiting.add(id)) return {};
      final result = {
        for (final parent in supports[id] ?? <String>{})
          ...supportedVolumes(parent),
      };
      visiting.remove(id);
      return membership[id] = result;
    }

    _to = {};
    for (final entity in world.entities.values) {
      final slots = {
        for (final volume in supportedVolumes(entity.id)) ...?volumes[volume],
      };
      if (slots.isEmpty) continue;
      final slot = slots.contains(selected) ? selected! : slots.first;
      _to[entity.id] = friendAssignmentTheme.color(slot);
    }
    previousMap = map;
    map = FriendAssignmentMap.build(world, friend);
    previousPatches = patches;
    patches = [
      for (final entry in volumes.entries)
        if (world.surface(entry.key, 'floor') case final floor?)
          if (floor.regions.isNotEmpty)
            AssignmentPatch(entry.key, floor, entry.value),
      for (final patch in friendAssignmentPatches(world, friend))
        if (patch.key.startsWith('@assignment/')) patch,
    ];
    if (reducedMotion) {
      animation.value = 1;
    } else {
      animation.forward(from: 0);
    }
  }

  void dispose() => animation.dispose();
}
