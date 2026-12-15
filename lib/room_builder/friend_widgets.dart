import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'friends.dart';
import 'friend_simulation.dart';
import 'selection.dart';
import 'tool_filters.dart';
import 'friend_work_widgets.dart';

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
        Flexible(
          child: Text(
            'Day ${world.day} · ${world.phase.label}',
            key: const Key('room-day'),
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
    required this.onRoster,
    this.onLocation,
    this.onPipeline,
  });
  final RoomBuilderController world;
  final RoomSelection selection;
  final VoidCallback onRoster;
  final void Function(RoomFriend, DayPhase)? onLocation;
  final ValueChanged<RoomFriend>? onPipeline;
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
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${f!.emoji} ${f.displayName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (selection.selected != null)
                    IconButton(
                      key: const Key('assign-friend'),
                      tooltip: 'Assign home',
                      icon: const Icon(Icons.home_outlined),
                      onPressed: () => selection.assign((
                        kind: SelectionKind.friend,
                        id: f.id,
                      )),
                      constraints: const BoxConstraints.tightFor(
                        width: 36,
                        height: 32,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                  if (selection.selected != null)
                    IconButton(
                      key: const Key('clear-selection'),
                      tooltip: 'Stop following',
                      onPressed: () => selection.select(null),
                      icon: const Icon(Icons.close),
                      constraints: const BoxConstraints.tightFor(
                        width: 36,
                        height: 32,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                ],
              ),
              Text(
                'Skill ${f.skillLevel} · ${f.moduleCapacity} modules · ${f.actionBudget} actions',
                style: const TextStyle(fontSize: 11),
              ),
              FriendScheduleCards(
                world: world,
                friend: f,
                onLocation: (phase) => onLocation?.call(f, phase),
                onPipeline: () => onPipeline?.call(f),
              ),
            ],
          ),
        );
      }
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: RoomToolFilters(
                    key: const Key('selection-filter'),
                    available: selection.assigning != null
                        ? const [SelectionKind.room]
                        : const [
                            SelectionKind.friend,
                            SelectionKind.object,
                            SelectionKind.room,
                          ],
                    enabled: selection.assigning != null
                        ? const {SelectionKind.room}
                        : selection.filters,
                    onToggle: selection.assigning != null
                        ? null
                        : selection.toggleFilter,
                  ),
                ),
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
                IconButton(
                  tooltip: 'Friends',
                  onPressed: onRoster,
                  icon: const Icon(Icons.people_outline),
                  constraints: const BoxConstraints(
                    minHeight: 44,
                    minWidth: 44,
                  ),
                ),
              ],
            ),
            if (title.isNotEmpty)
              Text(
                title,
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
                'Level ${f.skillLevel} · ${f.experience} XP · ${f.happiness} happiness',
              ),
            ],
          ],
        ),
      );
    },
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
    this.heldFriend,
  });
  final String? heldFriend;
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
    listenable: Listenable.merge([simulation, selection]),
    builder: (context, _) {
      if (viewport.isEmpty) return const SizedBox();
      final children = <Widget>[];
      final labelStyle = DefaultTextStyle.of(context).style.merge(
        const TextStyle(
          fontSize: 11,
          color: Colors.white,
          shadows: [Shadow(color: Colors.black, blurRadius: 3)],
        ),
      );
      final outlines = <RoomTarget, ({Rect bounds, String name})>{};
      if (properties) {
        for (final target in <RoomTarget>{
          ?selection.hovered,
          ?selection.selected,
        }) {
          final bounds = projectedBounds(
            target,
            world,
            scene,
            camera,
            viewport,
          );
          if (bounds == null) continue;
          final name = selection.title(world, target).toUpperCase();
          final label = TextPainter(
            text: TextSpan(text: name, style: labelStyle),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
            ellipsis: '…',
          )..layout(maxWidth: math.max(0, viewport.width - 12));
          final width = math.max(bounds.width, label.width + 12);
          // Reserve an inside header so the name clears the entity and reticle.
          outlines[target] = (
            bounds: Rect.fromLTRB(
              bounds.center.dx - width / 2,
              bounds.top - label.height - 12,
              bounds.center.dx + width / 2,
              bounds.bottom,
            ),
            name: name,
          );
          label.dispose();
        }
      }
      final safe = Rect.fromLTRB(
        28,
        70,
        math.max(28, viewport.width - 28),
        math.max(70, viewport.height - 28),
      );
      final occupied = <Rect>[];
      var overflow = 0;
      for (final f in world.friends.values) {
        if (f.id == heldFriend) continue;
        final actor = simulation.actors[f.id];
        if (actor == null || !actor.body.visible) continue;
        final projection = camera.projectToScreenOrEdge(
          actor.body.position,
          viewport,
          margin: 0,
        );
        if (projection == null) continue;
        final screen = projection.raw;
        if (!projection.onScreen) {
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
        } else if (!f.collected ||
            actor.thought.showFeelingCard ||
            selection.selected == (kind: SelectionKind.friend, id: f.id)) {
          final target = (kind: SelectionKind.friend, id: f.id);
          final bounds =
              outlines[target]?.bounds ??
              projectedBounds(target, world, scene, camera, viewport);
          if (bounds == null) continue;
          var left = (bounds.center.dx - 21)
              .clamp(4.0, math.max(4.0, viewport.width - 46))
              .toDouble();
          var top = math.max(4.0, bounds.top - 48);
          if (outlines.containsKey(target) && top + 43 > bounds.top) {
            // At the viewport's top edge, keep the thought beside the label.
            left = bounds.right + 8;
            if (left + 42 > viewport.width - 4) left = bounds.left - 50;
            if (left < 4) continue;
            top = bounds.top.clamp(4.0, math.max(4.0, viewport.height - 47));
          }
          children.add(
            Positioned(
              left: left,
              top: top,
              child: IgnorePointer(
                child: Column(
                  children: [
                    Container(
                      width: 42,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        f.collected ? actor.thought.feeling?.icon ?? '☺' : '?',
                        key: ValueKey('friend-thought-${f.id}'),
                        style: TextStyle(
                          fontSize: 23,
                          color: f.collected ? null : const Color(0xff50565c),
                          fontWeight: f.collected ? null : FontWeight.bold,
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
            right: 6,
            bottom: 6,
            child: TextButton(onPressed: onRoster, child: Text('+$overflow')),
          ),
        );
      }
      if (properties) {
        for (final entry in outlines.entries) {
          final target = entry.key;
          final box = entry.value.bounds;
          final name = entry.value.name;
          final key = target == selection.selected
              ? 'selection-outline'
              : 'hover-outline';
          children.add(
            Positioned.fromRect(
              rect: box,
              child: IgnorePointer(
                child: DecoratedBox(
                  key: ValueKey(key),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: ClipRect(
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          name,
                          key: ValueKey('$key-name'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: labelStyle,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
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
