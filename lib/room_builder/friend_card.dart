import 'dart:math' as math;
import 'assignment_map.dart';
import 'friend_work_widgets.dart' show assignmentLocationIcon, FriendIncome;
import 'package:flutter/material.dart';
import 'assignment_theme.dart';
import 'controller.dart';
import 'friends.dart';

/// Selection data, independent of the world viewport and camera.
class RoomFriendCard extends StatelessWidget {
  const RoomFriendCard({
    super.key,
    required this.world,
    required this.friend,
    required this.onAssignment,
    this.onClearAssignment,
    required this.onCrafting,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final ValueChanged<AssignmentSlot> onAssignment;
  final ValueChanged<AssignmentSlot>? onClearAssignment;
  final VoidCallback onCrafting;

  Future<void> _rename(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameFriendDialog(name: friend.name),
    );
    if (context.mounted && name != null) world.renameFriend(friend.id, name);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: world,
    builder: (context, _) {
      final accent = friend.template.color;
      Widget stat({
        required Widget label,
        required String semantics,
        required int value,
        required int start,
        required int end,
        required Color color,
      }) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: FractionallySizedBox(
              widthFactor: .82,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label,
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: ((value - start) / (end - start)).clamp(0, 1),
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(4),
                    color: color,
                    backgroundColor: Colors.white12,
                    semanticsLabel: '$semantics $value, $start to $end',
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        '$start',
                        style: const TextStyle(color: Colors.white54),
                      ),
                      Expanded(
                        child: Text(
                          '$value',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        '$end',
                        style: const TextStyle(color: Colors.white54),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return Material(
        key: const Key('friend-card'),
        color: Colors.transparent,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.lerp(
                      const Color(0xff202b36),
                      accent,
                      .08,
                    )!.withValues(alpha: .55),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: accent.withValues(alpha: .65),
                      width: 2,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: DefaultTextStyle(
                      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                key: const Key('friend-card-level'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.white38),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  '${friend.progressionLevel}',
                                  semanticsLabel:
                                      'Level ${friend.progressionLevel}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        friend.displayName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      key: const Key('friend-card-rename'),
                                      onPressed: world.productionBusy
                                          ? null
                                          : () => _rename(context),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        color: Color(0x80ffffff),
                                        size: 19,
                                        semanticLabel: 'Rename',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                key: const Key('friend-card-crafting'),
                                tooltip: 'Crafting',
                                onPressed: onCrafting,
                                icon: const Icon(
                                  Icons.account_tree_outlined,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          stat(
                            label: const Text('XP'),
                            semantics: 'XP',
                            value: friend.totalXp,
                            start: friend.levelStartXp,
                            end: friend.levelEndXp,
                            color: accent,
                          ),
                          stat(
                            label: const Icon(
                              Icons.sentiment_satisfied_alt,
                              size: 20,
                              color: Colors.white70,
                              semanticLabel: 'Happiness',
                            ),
                            semantics: 'Happiness percent',
                            value: friend.happiness,
                            start: 0,
                            end: 100,
                            color: const Color(0xffa8d5b1),
                          ),
                          FriendIncome(world: world, friend: friend),
                          const SizedBox(height: 14),
                          FriendAssignmentCards(
                            world: world,
                            friend: friend,
                            onSelected: onAssignment,
                            onClear: onClearAssignment,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _RenameFriendDialog extends StatefulWidget {
  const _RenameFriendDialog({required this.name});
  final String name;
  @override
  State<_RenameFriendDialog> createState() => _RenameFriendDialogState();
}

class _RenameFriendDialogState extends State<_RenameFriendDialog> {
  late final controller = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void save() {
    final name = controller.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rename'),
    content: TextField(
      key: const Key('friend-name-input'),
      controller: controller,
      autofocus: true,
      maxLength: 32,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(labelText: 'Name', counterText: ''),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        key: const Key('friend-name-save'),
        onPressed: controller.text.trim().isEmpty ? null : save,
        child: const Text('Save'),
      ),
    ],
  );
}

/// Residence owns one quarter; the remaining three quarters divide evenly
/// between the active daytime slots. Appended slots grow without moving Home.
class FriendAssignmentCards extends StatelessWidget {
  const FriendAssignmentCards({
    super.key,
    required this.world,
    required this.friend,
    required this.onSelected,
    this.onClear,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final ValueChanged<AssignmentSlot> onSelected;
  final ValueChanged<AssignmentSlot>? onClear;

  String locationName(AssignmentSlot slot) {
    final location = explicitAssignment(world, friend, slot);
    if (location == null) return 'Unassigned';
    if (location.isGround) return 'Outside';
    final entity = world.entities[location.entityId];
    if (entity != null && !entity.item.isWallStructure) {
      return entity.item.label;
    }
    final room = world.roomGraph.roomOfVolume[location.entityId];
    return room == null
        ? 'Outside'
        : 'Room ${world.roomGraph.rooms.keys.toList().indexOf(room) + 1}';
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 8.0;
      final homeWidth = (box.maxWidth - 3 * gap) / 4;
      final dayStart = homeWidth + gap;
      final dayWidth = box.maxWidth - dayStart;
      final height =
          132.0 +
          math.max(0, MediaQuery.textScalerOf(context).scale(12) - 12) * 6;
      Widget card(AssignmentSlot slot) {
        final location = explicitAssignment(world, friend, slot);
        final assigned = location != null;
        final name = locationName(slot);
        final color = friendAssignmentTheme.color(
          slot,
          divisions: friend.daytimeCount,
        );
        final label = slot == AssignmentSlot.residency
            ? 'Home'
            : slot.labelFor(friend.daytimeCount);
        return Tooltip(
          message: '${slot.labelFor(friend.daytimeCount)} · $name',
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            decoration: BoxDecoration(
              color: color.withValues(alpha: assigned ? .16 : 0),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: color.withValues(alpha: assigned ? .65 : .28),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: ValueKey('friend-card-${slot.phase?.name ?? 'residence'}'),
                borderRadius: BorderRadius.circular(12),
                onTap: world.productionBusy ? null : () => onSelected(slot),
                onDoubleTap:
                    assigned && onClear != null && !world.productionBusy
                    ? () => onClear!(slot)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        slot == AssignmentSlot.residency
                            ? Icons.home_outlined
                            : assignmentLocationIcon(world, location),
                        color: color.withValues(alpha: assigned ? 1 : .5),
                        size: 25,
                      ),
                      const SizedBox(height: 7),
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return TweenAnimationBuilder<double>(
        tween: Tween(end: friend.daytimeCount.toDouble()),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        curve: Curves.easeInOutCubic,
        builder: (context, count, _) {
          final stride = (dayWidth + gap) / count;
          return SizedBox(
            key: const Key('friend-assignment-cards'),
            height: height,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: homeWidth,
                  child: card(AssignmentSlot.residency),
                ),
                for (var i = 0; i < 3; i++)
                  if (i < count && i < friend.daytimeCount)
                    Positioned(
                      left: dayStart + stride * i,
                      top: 0,
                      bottom: 0,
                      width: math.max(
                        0,
                        stride * (count - i).clamp(0, 1) - gap,
                      ),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          minWidth: stride - gap,
                          maxWidth: stride - gap,
                          child: Opacity(
                            opacity: (count - i).clamp(0, 1),
                            child: card(AssignmentSlot.values[i + 1]),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          );
        },
      );
    },
  );
}
