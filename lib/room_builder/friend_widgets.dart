import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'friends.dart';
import 'friend_simulation.dart';
import 'selection.dart';
import 'friend_work_widgets.dart';
import 'alerts_widget.dart';
import 'assignment_widgets.dart';

class RoomDayControls extends StatelessWidget {
  const RoomDayControls({
    super.key,
    required this.world,
    required this.onAdvance,
  });
  final RoomBuilderController world;
  final VoidCallback onAdvance;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: world,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text('Day ${world.day}', key: const Key('room-day'))),
        const SizedBox(width: 8),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          child: Icon(
            switch (world.phase) {
              DayPhase.morning => Icons.wb_twilight,
              DayPhase.afternoon => Icons.light_mode_outlined,
              DayPhase.evening => Icons.dark_mode_outlined,
            },
            key: ValueKey(world.phase),
            semanticLabel: world.phase.label,
            size: 22,
          ),
        ),
        IconButton(
          key: const Key('advance-phase'),
          tooltip: world.phase == DayPhase.evening ? 'Next day' : 'Next phase',
          onPressed: onAdvance,
          icon: const Icon(Icons.skip_next),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
      ],
    ),
  );
}

class RoomProperties extends StatelessWidget {
  const RoomProperties({
    super.key,
    required this.world,
    required this.selection,
    this.onResidency,
    this.onAssignments,
  });
  final ValueChanged<RoomFriend>? onResidency, onAssignments;
  final RoomBuilderController world;
  final RoomSelection selection;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([world, selection]),
    builder: (context, _) {
      final target = selection.selected ?? selection.hovered;
      final f = target?.kind == SelectionKind.friend
          ? world.friends[target!.id]
          : null;
      final e = target == null ? null : world.entities[target.id];
      final roomId = f == null
          ? target?.kind == SelectionKind.room
                ? target!.id
                : world.roomGraph.roomOfVolume[target?.id]
          : world.friendRoom(f);
      final room = world.roomGraph.rooms[roomId];
      final title = selection.title(world, target);
      final details = f != null
          ? (!f.collected
                ? 'Undiscovered'
                : roomId == null
                ? 'Unassigned'
                : selection.title(world, (
                    kind: SelectionKind.room,
                    id: roomId,
                  )))
          : room != null
          ? '${room.volumes.length} ▧  ·  ${world.friends.values.where((f) => f.collected && world.friendRoom(f) == roomId).length} ☺'
          : e != null
          ? '${e.object.region.bounds.width.toStringAsFixed(2)} × ${e.object.region.bounds.height.toStringAsFixed(2)} u'
          : '';
      if (f?.collected == true && selection.assigning == null) {
        final header = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                '${f!.emoji} ${f.displayName}',
                key: const Key('properties-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onResidency != null)
              IconButton(
                key: const Key('friend-residency'),
                onPressed: () => onResidency!(f),
                icon: const Icon(
                  Icons.home_outlined,
                  semanticLabel: 'Residency',
                ),
              ),
            if (selection.selected != null)
              IconButton(
                key: const Key('clear-selection'),
                tooltip: 'Stop following',
                onPressed: () => selection.select(null),
                icon: const Icon(Icons.close),
              ),
          ],
        );
        final stats = FriendStats(world: world, friend: f);
        final summary = onAssignments == null
            ? null
            : FriendAssignmentSummary(
                world: world,
                friend: f,
                onPressed: () => onAssignments!(f),
              );
        return LayoutBuilder(
          builder: (context, constraints) {
            if (MediaQuery.sizeOf(context).height < 500 &&
                constraints.maxWidth >= 460) {
              return Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [header, stats],
                    ),
                  ),
                  if (summary != null) ...[const SizedBox(width: 12), summary],
                ],
              );
            }
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [header, stats, ?summary],
              ),
            );
          },
        );
      }
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Spacer(),
                if (selection.assigning != null)
                  IconButton(
                    key: const Key('cancel-assignment'),
                    tooltip: 'Cancel assignment',
                    onPressed: selection.cancel,
                    icon: const Icon(Icons.close),
                  )
                else if (f?.collected == true && selection.selected != null)
                  IconButton(
                    key: const Key('assign-friend'),
                    tooltip: 'Assign home',
                    onPressed: selection.assign,
                    icon: const Icon(Icons.home_outlined),
                  ),
                if (selection.selected != null && selection.assigning == null)
                  IconButton(
                    key: const Key('clear-selection'),
                    tooltip: 'Stop following',
                    onPressed: () => selection.select(null),
                    icon: const Icon(Icons.close),
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                  ),
              ],
            ),
            if (title.isNotEmpty)
              Text(
                title,
                key: const Key('properties-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: selectionSilver,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (details.isNotEmpty)
              Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (f?.collected == true) ...[
              Text(world.activityLabel(f!)),
              Text(
                'Level ${world.paper == null ? f.skillLevel : f.progressionLevel} · ${f.experience} XP · ${f.happiness} happiness',
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// The same thought card is used in the world and in the friend action switcher.
class RoomFriendThought extends StatelessWidget {
  const RoomFriendThought({
    super.key,
    required this.friend,
    required this.feeling,
    required this.urgent,
    this.onResidency,
  });
  final RoomFriend friend;
  final String feeling;
  final bool urgent;
  final VoidCallback? onResidency;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !urgent || onResidency == null,
    child: GestureDetector(
      key: ValueKey('friend-alert-${friend.id}'),
      onTap: urgent && onResidency != null ? () => onResidency!() : null,
      child: AlertPulse(
        severity: urgent ? RoomAlertSeverity.urgent : RoomAlertSeverity.info,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(9),
              ),
              child: urgent
                  ? const Icon(
                      Icons.home_outlined,
                      color: Color(0xffb75145),
                      semanticLabel: 'Residency needed',
                    )
                  : Text(
                      friend.collected ? feeling : '?',
                      key: ValueKey('friend-thought-${friend.id}'),
                      style: TextStyle(
                        fontSize: 23,
                        color: friend.collected
                            ? null
                            : const Color(0xff50565c),
                        fontWeight: friend.collected ? null : FontWeight.bold,
                      ),
                    ),
            ),
            CustomPaint(size: const Size(10, 7), painter: _Caret()),
          ],
        ),
      ),
    ),
  );
}

class RoomFriendOverlay extends StatelessWidget {
  const RoomFriendOverlay({
    super.key,
    required this.world,
    required this.simulation,
    required this.selection,
    required this.scene,
    required this.camera,
    required this.viewport,
    required this.properties,
    required this.onFriend,
    required this.onRoster,
    this.onResidency,
    this.heldFriend,
    this.availableBounds,
  });
  final ValueChanged<RoomFriend>? onResidency;
  final String? heldFriend;
  final Rect? availableBounds;
  final RoomBuilderController world;
  final RoomFriendSimulation simulation;
  final RoomSelection selection;
  final Scene scene;
  final Camera camera;
  final Size viewport;
  final bool properties;
  final ValueChanged<RoomFriend> onFriend;
  final VoidCallback onRoster;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      simulation,
      world,
      selection,
      world.showFriendWaypoints,
    ]),
    builder: (context, _) {
      if (viewport.isEmpty) return const SizedBox();
      final children = <Widget>[];
      final safe =
          availableBounds?.deflate(22) ??
          Rect.fromLTRB(
            28,
            70,
            math.max(28, viewport.width - 28),
            math.max(70, viewport.height - 28),
          );
      final occupied = <Rect>[];
      var overflow = 0;
      for (final f in world.friends.values) {
        if (f.id == heldFriend) continue;
        final urgent = world.needsResidency(f);
        final actor = simulation.actors[f.id];
        if (actor == null || !actor.body.visible) continue;
        final projection = camera.projectToScreenOrEdge(
          actor.body.position,
          viewport,
          margin: 0,
        );
        if (projection == null) continue;
        final screen = projection.raw;
        final target = (kind: SelectionKind.friend, id: f.id);
        final controlled =
            properties &&
            f.collected &&
            selection.assigning == null &&
            (selection.selected ?? selection.hovered) == target;
        if (!projection.onScreen) {
          if (!world.showFriendWaypoints.value ||
              (availableBounds != null && availableBounds!.height < 44)) {
            continue;
          }
          final direction = screen - safe.center;
          final sx = direction.dx.abs() < .001
              ? double.infinity
              : safe.width / 2 / direction.dx.abs();
          final sy = direction.dy.abs() < .001
              ? double.infinity
              : safe.height / 2 / direction.dy.abs();
          var at = safe.center + direction * math.min(sx, sy).clamp(0.0, 1.0);
          final vertical = sx < sy;
          Rect box() => Rect.fromCenter(center: at, width: 44, height: 44);
          var tries = 0;
          while (occupied.any((r) => r.overlaps(box())) && tries < 20) {
            tries++;
            final shift = ((tries + 1) ~/ 2) * 46.0 * (tries.isOdd ? 1 : -1);
            at = vertical
                ? Offset(
                    at.dx,
                    (screen.dy.clamp(safe.top, safe.bottom) + shift).clamp(
                      safe.top,
                      safe.bottom,
                    ),
                  )
                : Offset(
                    (screen.dx.clamp(safe.left, safe.right) + shift).clamp(
                      safe.left,
                      safe.right,
                    ),
                    at.dy,
                  );
          }
          if (occupied.any((r) => r.overlaps(box()))) {
            overflow++;
            continue;
          }
          occupied.add(box());
          children.add(
            Positioned.fromRect(
              rect: box(),
              child: Tooltip(
                message: f.displayName,
                child: Material(
                  color: const Color(0xee38454b),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    key: ValueKey('friend-waypoint-${f.id}'),
                    onTap: () => onFriend(f),
                    borderRadius: BorderRadius.circular(14),
                    child: Center(
                      child: Text(
                        f.displayIcon,
                        style: const TextStyle(fontSize: 23),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        } else if (!controlled &&
            (urgent ||
                !f.collected ||
                actor.thought.showFeelingCard ||
                selection.selected == target)) {
          final bounds = projectedBounds(
            target,
            world,
            scene,
            camera,
            viewport,
          );
          if (bounds == null) continue;
          final left = (bounds.center.dx - 21)
              .clamp(4.0, math.max(4.0, viewport.width - 46))
              .toDouble();
          final top = math.max(4.0, bounds.top - 48);
          final thoughtRect = Rect.fromLTWH(left, top, 42, 43);
          if (availableBounds != null &&
              (!availableBounds!.contains(thoughtRect.topLeft) ||
                  !availableBounds!.contains(thoughtRect.bottomRight))) {
            continue;
          }
          children.add(
            Positioned(
              left: left,
              top: top,
              child: RoomFriendThought(
                friend: f,
                feeling: actor.thought.feeling?.icon ?? '☺',
                urgent: urgent,
                onResidency: onResidency == null ? null : () => onResidency!(f),
              ),
            ),
          );
        }
        final progress = actor.revealProgress;
        if (projection.onScreen && progress != null) {
          children.add(
            Positioned.fromRect(
              rect: Rect.fromCenter(center: screen, width: 120, height: 120),
              child: IgnorePointer(
                child: CustomPaint(
                  key: ValueKey('friend-pop-${f.id}'),
                  painter: FriendPopPainter(progress, f.template.color),
                ),
              ),
            ),
          );
        }
      }
      if (overflow > 0) {
        children.add(
          Positioned(
            right: availableBounds == null
                ? 6
                : viewport.width - availableBounds!.right,
            bottom: availableBounds == null
                ? 6
                : viewport.height - availableBounds!.bottom,
            child: TextButton(onPressed: onRoster, child: Text('+$overflow')),
          ),
        );
      }
      return Stack(clipBehavior: Clip.hardEdge, children: children);
    },
  );
}

/// A short expanding ring and radial flecks, shared by both scene backends.
class FriendPopPainter extends CustomPainter {
  const FriendPopPainter(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = (progress / .7).clamp(0.0, 1.0);
    if (t >= 1) return;
    final center = size.center(Offset.zero);
    final radius = 12 + 38 * Curves.easeOut.transform(t);
    final paint = Paint()
      ..color = Color.lerp(color, Colors.white, .6)!.withValues(alpha: 1 - t)
      ..strokeWidth = 2 * (1 - t) + .5
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, paint);
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        center + direction * (radius + 4),
        center + direction * (radius + 4 + 8 * (1 - t)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(FriendPopPainter oldDelegate) =>
      progress != oldDelegate.progress || color != oldDelegate.color;
}

class _Caret extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close(),
    Paint()..color = Colors.white,
  );
  @override
  bool shouldRepaint(_Caret oldDelegate) => false;
}
