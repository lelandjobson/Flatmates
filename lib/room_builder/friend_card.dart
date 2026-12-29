import 'dart:math' as math;
import '../ui/game/status_bar.dart';
import 'assignment_map.dart';
import 'friend_work_widgets.dart' show assignmentLocationIcon, FriendIncome;
import 'package:flutter/material.dart';
import 'assignment_theme.dart';
import 'controller.dart';
import 'friends.dart';

/// Card styling can be supplied by future friend themes.
@immutable
class FriendCardTheme {
  const FriendCardTheme({this.background = const Color(0xff101114)});
  final Color background;
}

/// Selection data, independent of the world viewport and camera.
class RoomFriendCard extends StatelessWidget {
  const RoomFriendCard({
    super.key,
    required this.world,
    required this.friend,
    required this.onAssignment,
    this.onClearAssignment,
    this.theme = const FriendCardTheme(),
    this.padding = const EdgeInsets.all(16),
    this.compact = false,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final ValueChanged<AssignmentSlot> onAssignment;
  final ValueChanged<AssignmentSlot>? onClearAssignment;
  final FriendCardTheme theme;
  final EdgeInsets padding;
  final bool compact;

  Future<void> _rename(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameFriendDialog(name: friend.name),
    );
    if (context.mounted && name != null) world.renameFriend(friend.id, name);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([world, world.uiTheme]),
    builder: (context, _) {
      final accent = friend.template.color;
      final content = Padding(
        padding: EdgeInsets.all(compact ? 12 : 16),
        child: DefaultTextStyle(
          style: Theme.of(
            context,
          ).textTheme.bodyMedium!.copyWith(color: Colors.white, fontSize: 12),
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
                      semanticsLabel: 'Level ${friend.progressionLevel}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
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
                  const SizedBox(width: 8),
                  FriendIncome(world: world, friend: friend),
                ],
              ),
              SizedBox(height: compact ? 6 : 14),
              StatusBar(
                key: const Key('friend-xp-bar'),
                label: const Text('XP'),
                semantics: 'XP',
                value: friend.totalXp,
                start: friend.levelStartXp,
                end: friend.levelEndXp,
                color: accent,
                showLowerLimit: world.uiTheme.showXpLowerLimit,
              ),
              SizedBox(height: compact ? 6 : 12),
              StatusBar(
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
              SizedBox(height: compact ? 6 : 14),
              FriendAssignmentCards(
                compact: compact,
                world: world,
                friend: friend,
                onSelected: onAssignment,
                onClear: onClearAssignment,
              ),
            ],
          ),
        ),
      );
      Widget frame(Widget child) => DecoratedBox(
        key: ValueKey('friend-card-frame-${friend.id}'),
        decoration: BoxDecoration(
          color: theme.background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: accent.withValues(alpha: .65), width: 2),
        ),
        child: child,
      );
      final scrollKey = PageStorageKey('friend-stats-${friend.id}');
      return Material(
        key: const Key('friend-card'),
        color: Colors.transparent,
        child: compact
            ? Padding(
                padding: padding,
                child: frame(
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: SingleChildScrollView(
                      key: scrollKey,
                      child: content,
                    ),
                  ),
                ),
              )
            : SafeArea(
                top: false,
                child: SingleChildScrollView(
                  key: scrollKey,
                  padding: padding,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: frame(content),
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
    this.compact = false,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final ValueChanged<AssignmentSlot> onSelected;
  final ValueChanged<AssignmentSlot>? onClear;
  final bool compact;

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
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: Colors.white24),
      gradient: LinearGradient(
        colors: [
          friendAssignmentTheme
              .color(AssignmentSlot.morning)
              .withValues(alpha: .22),
          friendAssignmentTheme
              .color(AssignmentSlot.evening)
              .withValues(alpha: .22),
        ],
      ),
    ),
    padding: const EdgeInsets.all(5),
    child: LayoutBuilder(
      builder: (context, box) {
        const gap = 4.0;
        final homeWidth = (box.maxWidth - 3 * gap) / 4;
        final dayStart = homeWidth + gap;
        final dayWidth = box.maxWidth - dayStart;
        final height =
            (compact ? 100.0 : 132.0) +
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
                color: color.withValues(alpha: assigned ? .14 : 0),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: color.withValues(alpha: assigned ? .45 : .12),
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: ValueKey(
                    'friend-card-${slot.phase?.name ?? 'residence'}',
                  ),
                  borderRadius: BorderRadius.circular(12),
                  onTap: world.productionBusy ? null : () => onSelected(slot),
                  onDoubleTap:
                      assigned && onClear != null && !world.productionBusy
                      ? () => onClear!(slot)
                      : null,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: compact ? 5 : 10,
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
                          maxLines: 1,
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
    ),
  );
}
