import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'friends.dart';
import 'model.dart';

extension ScheduledActivityDisplay on ScheduledActivity {
  IconData get icon => switch (this) {
    ScheduledActivity.play => Icons.sports_esports_outlined,
    ScheduledActivity.work => Icons.construction,
    ScheduledActivity.rest => Icons.bedtime_outlined,
  };
  Color get color => switch (this) {
    ScheduledActivity.play => const Color(0xff51436b),
    ScheduledActivity.work => const Color(0xff755536),
    ScheduledActivity.rest => const Color(0xff345c72),
  };
}

class FriendScheduleCards extends StatelessWidget {
  const FriendScheduleCards({
    super.key,
    required this.world,
    required this.friend,
    required this.onLocation,
    required this.onPipeline,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final ValueChanged<DayPhase> onLocation;
  final VoidCallback onPipeline;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final phase in DayPhase.values)
        Expanded(
          child: Card(
            key: ValueKey('schedule-${phase.name}'),
            margin: const EdgeInsets.symmetric(horizontal: 2),
            color: friend.schedule[phase]!.activity.color,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  phase.label,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 11),
                ),
                SizedBox(
                  height: 36,
                  child: IconButton(
                    key: ValueKey('activity-${phase.name}'),
                    tooltip: friend.schedule[phase]!.activity.name,
                    padding: EdgeInsets.zero,
                    icon: Icon(friend.schedule[phase]!.activity.icon, size: 22),
                    onPressed: () => world.setFriendActivity(
                      friend.id,
                      phase,
                      ScheduledActivity
                          .values[(friend.schedule[phase]!.activity.index + 1) %
                          ScheduledActivity.values.length],
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 40,
                      height: 36,
                      child: IconButton(
                        key: ValueKey('location-${phase.name}'),
                        tooltip: world.activityLocationLabel(
                          world.scheduledLocation(friend, phase),
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.place_outlined, size: 20),
                        onPressed: () => onLocation(phase),
                      ),
                    ),
                    if (friend.schedule[phase]!.activity ==
                        ScheduledActivity.work)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          key: ValueKey('pipeline-${phase.name}'),
                          tooltip: 'Crafting pipeline',
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.code, size: 20),
                          onPressed: onPipeline,
                        ),
                      ),
                  ],
                ),
              ],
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
                  '${friend.displayName} · ${phase.label}${entry.complete ? ' · Completed' : ''}',
              child: InkWell(
                onTap: () => onFriend(friend),
                child: Material(
                  color: const Color(0xdd755536),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in items) Icon(item.icon, size: 20),
                        if (items.isEmpty) const Icon(Icons.code, size: 20),
                        Text(
                          '${phase.index + 1}',
                          style: const TextStyle(fontSize: 10),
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
                  leading: Text(friend.emoji),
                  title: Text(
                    '${phase.label} · ${rooms.map((r) => 'Room ${world.roomGraph.rooms.keys.toList().indexOf(r) + 1}').join(', ')}',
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
