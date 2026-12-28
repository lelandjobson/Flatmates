import 'assignment_theme.dart';
import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'friends.dart';
import 'model.dart';

const _assignmentForeground = Color(0xff202b36);

IconData assignmentLocationIcon(
  RoomBuilderController world,
  ActivityLocation? location,
) =>
    world.entities[location?.entityId]?.item.icon ??
    (location?.isGround == true
        ? Icons.landscape_outlined
        : Icons.place_outlined);

/// The friend's current scheduled income; spending limits remain internal.
class FriendIncome extends StatelessWidget {
  const FriendIncome({super.key, required this.world, required this.friend});
  final RoomBuilderController world;
  final RoomFriend friend;

  @override
  Widget build(BuildContext context) {
    final income = world.estimatedFriendIncome(friend);
    return Semantics(
      label: 'Income $income coins',
      excludeSemantics: true,
      child: Row(
        key: const Key('friend-income'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.toll, size: 18, color: Color(0xfff1d184)),
          const SizedBox(width: 5),
          Text(
            '$income',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class FriendStats extends StatelessWidget {
  const FriendStats({super.key, required this.world, required this.friend});
  final RoomBuilderController world;
  final RoomFriend friend;
  @override
  Widget build(BuildContext context) {
    Widget stat(IconData icon, String value, String label) => Semantics(
      label: '$label $value',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: Colors.white70),
          const SizedBox(width: 5),
          Text(value, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
    return Wrap(
      key: const Key('friend-stats'),
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        stat(
          Icons.sentiment_satisfied_alt,
          '${friend.happiness}%',
          'Happiness',
        ),
        FriendIncome(world: world, friend: friend),
        stat(Icons.star_outline, '${friend.progressionLevel}', 'Level'),
      ],
    );
  }
}

class FriendScheduleCards extends StatelessWidget {
  const FriendScheduleCards({
    super.key,
    required this.world,
    required this.friend,
    required this.selected,
    required this.onSelected,
    required this.onLocation,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final DayPhase selected;
  final ValueChanged<DayPhase> onSelected, onLocation;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final phase in friend.daytimeSlots)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Material(
              key: ValueKey('schedule-${phase.name}'),
              color: friendAssignmentTheme
                  .color(
                    AssignmentSlot.forPhase(phase),
                    divisions: friend.daytimeCount,
                  )
                  .withValues(alpha: .2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: selected == phase ? Colors.white : Colors.transparent,
                  width: 2,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onSelected(phase),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        AssignmentSlot.forPhase(
                          phase,
                        ).labelFor(friend.daytimeCount),
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: IconButton(
                              key: ValueKey('location-${phase.name}'),
                              color: Colors.white,
                              tooltip: 'Assign location',
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                assignmentLocationIcon(
                                  world,
                                  world.scheduledLocation(friend, phase),
                                ),
                                size: 20,
                              ),
                              onPressed: () => onLocation(phase),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        world.activityLocationLabel(
                          world.scheduledLocation(friend, phase),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// The daily view is a projection of friend schedules, never a spatial pipeline.
class DailyCraftingOverlay extends StatelessWidget {
  const DailyCraftingOverlay({
    super.key,
    required this.world,
    required this.camera,
    required this.onFriend,
  });
  final RoomBuilderController world;
  final Camera camera;
  final ValueChanged<RoomFriend> onFriend;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final children = <Widget>[];
      for (final entry in world.dailyCrafting) {
        final work = entry.work, friend = world.friends[entry.work.friend]!;
        final phase = work.phase;
        final location = work.location;
        final point = world.activityLocationPoint(location);
        if (point == null) continue;
        final at = camera.projectToScreen(point, box.biggest);
        if (at == null || !(Offset.zero & box.biggest).contains(at)) continue;
        final items = work.products.keys
            .map(
              (id) => RoomItem.buildable
                  .where((i) => i.blueprint == id)
                  .firstOrNull,
            )
            .nonNulls
            .toSet();
        children.add(
          Positioned(
            left: (at.dx - 22).clamp(
              0,
              (box.maxWidth - 44).clamp(0, double.infinity),
            ),
            top: (at.dy - 24 + phase.index * 36).clamp(
              0,
              (box.maxHeight - 44).clamp(0, double.infinity),
            ),
            child: Tooltip(
              message:
                  '${friend.displayName} · ${AssignmentSlot.forPhase(phase).labelFor(friend.daytimeCount)}${entry.complete ? ' · Completed' : ''}',
              child: InkWell(
                onTap: () => onFriend(friend),
                child: Material(
                  color: friendAssignmentTheme.color(
                    AssignmentSlot.forPhase(phase),
                    divisions: friend.daytimeCount,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in items)
                          Icon(
                            item.icon,
                            size: 20,
                            color: _assignmentForeground,
                          ),
                        if (items.isEmpty)
                          const Icon(
                            Icons.code,
                            size: 20,
                            color: _assignmentForeground,
                          ),
                        Text(
                          '${phase.index + 1}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: _assignmentForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return Stack(clipBehavior: Clip.hardEdge, children: children);
    },
  );
}

class DailyCraftingTools extends StatelessWidget {
  const DailyCraftingTools({
    super.key,
    required this.world,
    required this.onFriend,
  });
  final RoomBuilderController world;
  final ValueChanged<RoomFriend> onFriend;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: world,
    builder: (context, _) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Day ${world.day} · Crafting'),
          for (final entry in world.dailyCrafting)
            Builder(
              builder: (context) {
                final record = entry.work,
                    friend = world.friends[entry.work.friend]!;
                final phase = record.phase, location = record.location;
                final entity = world.entities[location?.entityId];
                final rooms = entity == null
                    ? <String>{}
                    : entity.item.isRoom
                    ? {world.roomGraph.roomOfVolume[entity.id]!}
                    : world.objectGraph.nodes[entity.id]?.rooms ?? <String>{};
                return ListTile(
                  dense: true,
                  tileColor: friendAssignmentTheme
                      .color(
                        AssignmentSlot.forPhase(phase),
                        divisions: friend.daytimeCount,
                      )
                      .withValues(alpha: .18),
                  leading: Text(friend.emoji),
                  title: Text(
                    '${AssignmentSlot.forPhase(phase).labelFor(friend.daytimeCount)} · ${rooms.map((r) => 'Room ${world.roomGraph.rooms.keys.toList().indexOf(r) + 1}').join(', ')}',
                  ),
                  subtitle: Text(
                    record.issue ??
                        '${entry.complete ? 'Completed' : world.activityLocationLabel(location)} · ${record.products.entries.map((e) => '${e.key} ×${e.value}').join(', ')} · Q ${record.quality}',
                  ),
                  trailing: const Icon(Icons.code),
                  onTap: () => onFriend(friend),
                );
              },
            ),
        ],
      ),
    ),
  );
}
