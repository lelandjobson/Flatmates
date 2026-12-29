import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'friends.dart';
import 'friend_simulation.dart';
import 'selection.dart';
import 'alerts_widget.dart';
import 'friend_desires.dart';
import 'friend_signals.dart';
import '../paper_crafting/craft_icon.dart';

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
            world.isNight ? Icons.bedtime_outlined : Icons.light_mode_outlined,
            key: ValueKey(world.dayTick),
            semanticLabel: world.isNight ? 'Sleep' : 'Daytime',
            size: 22,
          ),
        ),
        IconButton(
          key: const Key('advance-phase'),
          tooltip: world.isNight ? 'Next day' : 'Next phase',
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
        return Text(
          f!.displayName,
          key: const Key('properties-name'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
    required this.urgent,
    this.onResidency,
    this.caretAlignment = Alignment.bottomCenter,
    this.desire = 'bed',
  });
  final Alignment caretAlignment;
  final RoomFriend friend;
  final String desire;
  final bool urgent;
  final VoidCallback? onResidency;
  @override
  Widget build(BuildContext context) => !urgent && friend.collected
      ? IgnorePointer(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 58, maxHeight: 52),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: DesireBubble(kind: desire),
            ),
          ),
        )
      : IgnorePointer(
          ignoring: !urgent || onResidency == null,
          child: GestureDetector(
            key: ValueKey('friend-alert-${friend.id}'),
            onTap: urgent && onResidency != null ? () => onResidency!() : null,
            child: AlertPulse(
              severity: urgent
                  ? RoomAlertSeverity.urgent
                  : RoomAlertSeverity.info,
              child: CustomPaint(
                painter: ThoughtBubblePainter(caretAlignment),
                child: SizedBox(
                  width: 58,
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Center(
                      child: urgent
                          ? const Icon(
                              Icons.home_outlined,
                              color: Color(0xffb75145),
                              semanticLabel: 'Residency needed',
                            )
                          : friend.collected
                          ? CraftIcon(
                              kind: desire,
                              detail: CraftIconSize.small,
                              colors: const ['sage', 'ochre', 'white'],
                            )
                          : Text(
                              '?',
                              key: ValueKey('friend-thought-${friend.id}'),
                              style: const TextStyle(
                                fontSize: 23,
                                color: Color(0xff50565c),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                ),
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
    required this.signalSessions,
    required this.desireCache,
    this.cardFriendId,
    this.onThought,
  });
  final ValueChanged<RoomFriend>? onResidency;
  final FriendSignalSessions signalSessions;
  final FriendDesireCache desireCache;
  final String? cardFriendId;
  final void Function(RoomFriend, Rect)? onThought;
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
        } else if (!controlled && !f.collected) {
          final bounds = projectedBounds(
            target,
            world,
            scene,
            camera,
            viewport,
          );
          if (bounds == null) continue;
          final left = (bounds.right + 12)
              .clamp(4.0, math.max(4.0, viewport.width - 62))
              .toDouble();
          final top = math.max(4.0, bounds.top - 52);
          final thoughtRect = Rect.fromLTWH(left, top, 58, 52);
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
                caretAlignment: Alignment.bottomLeft,
                friend: f,
                urgent: urgent,
                onResidency: onResidency == null ? null : () => onResidency!(f),
              ),
            ),
          );
        }
        if (projection.onScreen && f.collected) {
          final bounds = projectedBounds(
            target,
            world,
            scene,
            camera,
            viewport,
          );
          if (bounds != null) {
            final expanded = cardFriendId == f.id;
            final width = expanded ? 150.0 : 90.0;
            final height = expanded ? 128.0 : 100.0;
            children.add(
              Positioned(
                key: ValueKey('friend-signals-${f.id}'),
                left: (bounds.center.dx - 20).clamp(
                  0.0,
                  math.max(0.0, viewport.width - width),
                ),
                top: math.max(4.0, bounds.top - height),
                width: width,
                height: height,
                child: FriendSignals(
                  id: f.id,
                  desires: desireCache.read(world, f),
                  sessions: signalSessions,
                  selected: expanded,
                  showBubble: !controlled || expanded,
                  emotes: FriendEmoteSequence([
                    actor.thought.feeling?.icon ?? '☺',
                    f.happiness >= 50 ? '♥' : '…',
                  ], style: FriendEmoteStyle.batch),
                  onThought: expanded && onThought != null
                      ? (rect) => onThought!(f, rect)
                      : (_) => onFriend(f),
                ),
              ),
            );
          }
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

/// The attachment can be moved to any edge or corner without changing content.
class ThoughtBubblePainter extends CustomPainter {
  const ThoughtBubblePainter(this.caretAlignment);
  final Alignment caretAlignment;

  @override
  void paint(Canvas canvas, Size size) {
    final body = (Offset.zero & size).deflate(8);
    final paint = Paint()..color = Colors.white;
    final anchor =
        caretAlignment.alongSize(Size(body.width - 6, body.height - 6)) +
        body.topLeft +
        const Offset(3, 3);
    final vector = Offset(caretAlignment.x, caretAlignment.y);
    final direction = vector.distance == 0
        ? const Offset(0, 1)
        : vector / vector.distance;
    canvas.drawCircle(anchor + direction * 9, 3.2, paint);
    canvas.drawCircle(anchor + direction * 17, 2, paint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, const Radius.circular(9)),
      paint,
    );
  }

  @override
  bool shouldRepaint(ThoughtBubblePainter oldDelegate) =>
      oldDelegate.caretAlignment != caretAlignment;
}
