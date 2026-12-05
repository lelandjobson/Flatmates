import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'friends.dart';
import 'friend_simulation.dart';
import 'selection.dart';

class RoomProperties extends StatelessWidget {
  const RoomProperties({
    super.key,
    required this.world,
    required this.selection,
    required this.onRoster,
  });
  final RoomBuilderController world;
  final RoomSelection selection;
  final VoidCallback onRoster;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: selection,
    builder: (context, _) {
      final target = selection.selected;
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
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButton<SelectionKind?>(
                    key: const Key('selection-filter'),
                    isExpanded: true,
                    value: selection.assigning != null
                        ? SelectionKind.room
                        : selection.filter,
                    items: [
                      const DropdownMenuItem(value: null, child: Text('All')),
                      for (final k in [
                        SelectionKind.friend,
                        SelectionKind.object,
                        if (selection.assigning != null) SelectionKind.room,
                      ])
                        DropdownMenuItem(
                          value: k,
                          child: Text(switch (k) {
                            SelectionKind.friend => 'Friends',
                            SelectionKind.object => 'Objects',
                            SelectionKind.volume => 'Volumes',
                            SelectionKind.room => 'Rooms',
                          }),
                        ),
                    ],
                    onChanged: selection.assigning != null
                        ? null
                        : selection.setFilter,
                  ),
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
            if (selection.assigning != null)
              TextButton.icon(
                key: const Key('cancel-assignment'),
                onPressed: selection.cancel,
                icon: const Icon(Icons.close),
                label: const Text('Cancel assignment'),
              )
            else if (f?.collected == true && selection.selected != null)
              TextButton.icon(
                key: const Key('assign-friend'),
                onPressed: selection.assign,
                icon: const Icon(Icons.home_outlined),
                label: const Text('Assign'),
              ),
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
  });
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
      final safe = Rect.fromLTRB(
        28,
        70,
        math.max(28, viewport.width - 28),
        math.max(70, viewport.height - 28),
      );
      final occupied = <Rect>[];
      var overflow = 0;
      for (final f in world.friends.values) {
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
                message: f.template.name,
                child: Material(
                  color: const Color(0xee38454b),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    key: ValueKey('friend-waypoint-${f.id}'),
                    onTap: () => onFriend(f),
                    borderRadius: BorderRadius.circular(14),
                    child: Center(
                      child: Text(
                        f.emoji,
                        style: const TextStyle(fontSize: 23),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        } else if (actor.thought.showFeelingCard ||
            selection.selected == (kind: SelectionKind.friend, id: f.id)) {
          final bounds = projectedBounds(
            (kind: SelectionKind.friend, id: f.id),
            world,
            scene,
            camera,
            viewport,
          );
          if (bounds == null) continue;
          children.add(
            Positioned(
              left: (bounds.center.dx - 21).clamp(
                4,
                math.max(4, viewport.width - 46),
              ),
              top: math.max(4, bounds.top - 48),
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
                        actor.thought.feeling?.icon ?? '☺',
                        style: const TextStyle(fontSize: 23),
                      ),
                    ),
                    CustomPaint(size: const Size(10, 7), painter: _Caret()),
                  ],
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
      if (selection.selected case final RoomTarget t when properties) {
        final bounds = projectedBounds(t, world, scene, camera, viewport);
        if (bounds != null) {
          children.add(
            Positioned.fromRect(
              rect: bounds,
              child: IgnorePointer(
                child: DecoratedBox(
                  key: const Key('selection-outline'),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 2),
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
