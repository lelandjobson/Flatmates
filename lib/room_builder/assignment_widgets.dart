import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import 'assignment_theme.dart';
import 'assignment_map.dart';
export 'assignment_map.dart' show explicitAssignment;
import 'controller.dart';
import 'friends.dart';
import 'friend_work_widgets.dart' show ScheduledActivityDisplay;
import 'model.dart';

class FriendAssignmentTools extends StatelessWidget {
  const FriendAssignmentTools({
    super.key,
    required this.world,
    required this.friend,
    required this.selected,
    required this.onSelected,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final AssignmentSlot selected;
  final void Function(AssignmentSlot, int) onSelected;
  @override
  Widget build(BuildContext context) {
    final phase = selected.phase;
    final header = Row(
      children: [
        const SizedBox(width: 44),
        Expanded(
          child: Text(
            friend.displayName,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Colors.white),
          ),
        ),
        // Reserve the activity control's space for Residence as well, so
        // selecting another slot never moves the assignment buttons.
        SizedBox(
          width: 44,
          height: 44,
          child: phase == null
              ? null
              : IconButton(
                  key: ValueKey('assignment-activity-${phase.name}'),
                  tooltip: friend.schedule[phase]!.activity.name,
                  onPressed: () => world.setFriendActivity(
                    friend.id,
                    phase,
                    ScheduledActivity
                        .values[(friend.schedule[phase]!.activity.index + 1) %
                        ScheduledActivity.values.length],
                  ),
                  icon: Icon(friend.schedule[phase]!.activity.icon, size: 20),
                  padding: EdgeInsets.zero,
                ),
        ),
      ],
    );
    final buttons = LayoutBuilder(
      builder: (context, box) {
        final diameter = math.min(48.0, (box.maxWidth - 40) / 5);
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (index, slot)
                in FriendAssignmentTheme.sequence.indexed) ...[
              if (index > 0)
                const Icon(
                  Icons.arrow_right_alt,
                  size: 10,
                  color: Colors.white54,
                ),
              SizedBox(
                width: diameter,
                height: 44,
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('assignment-fade-${slot.name}-$index'),
                  tween: Tween(
                    end: explicitAssignment(world, friend, slot) == null
                        ? 0.0
                        : 1.0,
                  ),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  curve: Curves.easeInOut,
                  builder: (context, opacity, _) => IconButton(
                    key: ValueKey('assignment-${slot.name}-$index'),
                    tooltip: slot.label,
                    isSelected: selected == slot,
                    onPressed: () => onSelected(slot, index),
                    style: IconButton.styleFrom(
                      backgroundColor: friendAssignmentTheme
                          .color(slot)
                          .withValues(alpha: opacity * .85),
                      foregroundColor: Colors.white.withValues(
                        alpha: .5 + opacity * .5,
                      ),
                      padding: EdgeInsets.zero,
                      shape: CircleBorder(
                        side: BorderSide(
                          color: selected == slot
                              ? Colors.white
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    icon: Icon(slot.icon, size: 23),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (MediaQuery.sizeOf(context).height < 500 &&
            constraints.maxWidth >= 460) {
          return Row(
            children: [
              Expanded(child: header),
              const SizedBox(width: 8),
              SizedBox(width: 280, child: buttons),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [header, const SizedBox(height: 6), buttons],
        );
      },
    );
  }
}

class FriendAssignmentSummary extends StatelessWidget {
  const FriendAssignmentSummary({
    super.key,
    required this.world,
    required this.friend,
    required this.onPressed,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Schedule and residence',
    button: true,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('friend-schedule-summary'),
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, slot)
                  in FriendAssignmentTheme.sequence.indexed) ...[
                if (index > 0)
                  const Icon(
                    Icons.arrow_right_alt,
                    size: 12,
                    color: Colors.white54,
                  ),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: friendAssignmentTheme
                        .color(slot)
                        .withValues(
                          alpha: explicitAssignment(world, friend, slot) == null
                              ? 0
                              : .75,
                        ),
                  ),
                  child: Icon(
                    slot.phase == null
                        ? slot.icon
                        : friend.schedule[slot.phase!]!.activity.icon,
                    size: 17,
                    color: Colors.white.withValues(
                      alpha: explicitAssignment(world, friend, slot) == null
                          ? .5
                          : 1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class AssignmentPatch {
  AssignmentPatch(this.key, this.surface, this.slots);
  final String key;
  final RoomSurface surface;
  final List<AssignmentSlot> slots;
  Rect get bounds => surface.regions
      .map((r) => r.bounds)
      .reduce((a, b) => a.expandToInclude(b));
}

AssignmentPatch? assignmentPatch(
  RoomBuilderController world,
  ActivityLocation location,
  AssignmentSlot slot,
) {
  if (location.isGround) {
    final x = (location.local.dx / .5).floor() * .5,
        y = (location.local.dy / .5).floor() * .5;
    final key = '@assignment/$x/$y';
    return AssignmentPatch(
      key,
      RoomSurface(key, 'floor', groundFrame(key), [
        rectangle(.5, .5, origin: Offset(x, y)),
      ]),
      [slot],
    );
  }
  final entity = world.entities[location.entityId];
  if (entity == null) return null;
  final surface = world.surface(
    entity.id,
    entity.item.isRoom ? 'floor' : 'top',
  );
  return surface == null || surface.regions.isEmpty
      ? null
      : AssignmentPatch(entity.id, surface, [slot]);
}

List<AssignmentPatch> friendAssignmentPatches(
  RoomBuilderController world,
  RoomFriend friend,
) {
  final groups = <String, AssignmentPatch>{};
  for (final slot in AssignmentSlot.values) {
    final location = explicitAssignment(world, friend, slot);
    if (location == null) continue;
    final patch = assignmentPatch(world, location, slot);
    if (patch == null) continue;
    if (groups[patch.key] case final existing?) {
      existing.slots.add(slot);
    } else {
      groups[patch.key] = patch;
    }
  }
  return groups.values.toList()..sort(
    (a, b) => a.surface.frame.origin.y.compareTo(b.surface.frame.origin.y),
  );
}

/// Hard-edged halves, thirds, or quadrants; each slot has equal area, no blending.
List<Rect> assignmentSections(Rect bounds, int count) => count == 4
    ? [
        for (var y = 0; y < 2; y++)
          for (var x = 0; x < 2; x++)
            Rect.fromLTWH(
              bounds.left + bounds.width * x / 2,
              bounds.top + bounds.height * y / 2,
              bounds.width / 2,
              bounds.height / 2,
            ),
      ]
    : [
        for (var i = 0; i < count; i++)
          Rect.fromLTWH(
            bounds.left + bounds.width * i / count,
            bounds.top,
            bounds.width / count,
            bounds.height,
          ),
      ];

class FriendAssignmentPainter extends CustomPainter {
  FriendAssignmentPainter({
    required this.camera,
    required this.patches,
    required this.map,
    this.previousPatches = const [],
    this.previousMap,
    this.transition = 1,
    required this.selected,
    this.candidate,
    this.valid = true,
  });
  final Camera camera;
  final List<AssignmentPatch> patches;
  final FriendAssignmentMap map;
  final FriendAssignmentMap? previousMap;
  final List<AssignmentPatch> previousPatches;
  final double transition;
  final AssignmentSlot selected;
  final AssignmentPatch? candidate;
  final bool valid;
  @override
  void paint(Canvas canvas, Size size) {
    Path polygon(AssignmentPatch patch, Iterable<Offset> ring) {
      final points = ring
          .map(
            (p) => camera.projectToScreen(
              patch.surface.frame.point(p, .018),
              size,
            ),
          )
          .toList();
      return points.any((p) => p == null)
          ? Path()
          : (Path()..addPolygon(points.cast<Offset>(), true));
    }

    Path shape(AssignmentPatch patch) {
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final region in patch.surface.regions) {
        for (final ring in region.rings) {
          path.addPath(polygon(patch, ring), Offset.zero);
        }
      }
      return path;
    }

    void paintPatches(List<AssignmentPatch> items, double opacity) {
      if (opacity <= 0) return;
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Colors.white.withValues(alpha: opacity),
      );
      for (final patch in items) {
        final path = shape(patch);
        canvas.save();
        canvas.clipPath(path);
        final sections = assignmentSections(patch.bounds, patch.slots.length);
        for (final (index, rect) in sections.indexed) {
          final segment = polygon(patch, [
            rect.topLeft,
            rect.topRight,
            rect.bottomRight,
            rect.bottomLeft,
          ]);
          canvas.drawPath(
            segment,
            Paint()
              ..color = friendAssignmentTheme
                  .color(patch.slots[index])
                  .withValues(alpha: .32),
          );
          canvas.drawPath(
            segment,
            Paint()
              ..color = const Color(0x99ffffff)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1,
          );
        }
        canvas.restore();
        canvas.drawPath(
          path,
          Paint()
            ..color = patch.slots.contains(selected)
                ? Colors.white
                : const Color(0x99ffffff)
            ..style = PaintingStyle.stroke
            ..strokeWidth = patch.slots.contains(selected) ? 2 : 1,
        );
      }
      canvas.restore();
    }

    paintPatches(previousPatches, 1 - transition);
    paintPatches(patches, transition);
    _paintRoutes(canvas, size, outgoing: true);
    _paintRoutes(canvas, size);
    _paintMarkers(canvas, size, outgoing: true);
    _paintMarkers(canvas, size);
    if (candidate case final patch?) {
      canvas.drawPath(
        shape(patch),
        Paint()
          ..color = valid
              ? friendAssignmentTheme.color(selected)
              : const Color(0xffff554f)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  void _paintRoutes(Canvas canvas, Size size, {bool outgoing = false}) {
    final source = outgoing ? previousMap : map;
    final other = outgoing ? map : previousMap;
    for (final route in source?.routes ?? <AssignmentRoute>[]) {
      final kept =
          other?.routes.any(
            (r) =>
                r.from == route.from &&
                r.to == route.to &&
                r.volumes.join('/') == route.volumes.join('/'),
          ) ??
          false;
      if (outgoing && kept) continue;
      final opacity = kept
          ? 1.0
          : outgoing
          ? 1 - transition
          : transition;
      if (opacity <= 0) continue;
      final color = friendAssignmentTheme
          .color(route.to)
          .withValues(alpha: opacity);
      final line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final halo = Paint()
        ..color = const Color(0xff141020).withValues(alpha: .8 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final projected = route.points
          .map((p) => camera.projectToScreen(p, size))
          .toList();
      // Parallel screen-space lanes keep repeated and reverse legs distinct.
      // The points themselves remain anchored to the 3D graph and doorways.
      for (var i = 1; i < projected.length; i++) {
        final a = projected[i - 1], b = projected[i];
        if (a == null || b == null) continue;
        final length = (b - a).distance;
        if (length < 1) continue;
        final direction = (b - a) / length;
        final normal = Offset(-direction.dy, direction.dx);
        final sign =
            direction.dx < 0 || (direction.dx.abs() < .001 && direction.dy < 0)
            ? -1
            : 1;
        final offset = normal * (sign * (route.to.index - 1.5) * 4);
        final start = a + offset, end = b + offset;
        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..lineTo(end.dx, end.dy);
        if (length > 22) {
          final tip = start + direction * (length * .72);
          final back = tip - direction * 7;
          final left = back + normal * 4, right = back - normal * 4;
          path
            ..moveTo(left.dx, left.dy)
            ..lineTo(tip.dx, tip.dy)
            ..lineTo(right.dx, right.dy);
        }
        canvas.drawPath(path, halo);
        canvas.drawPath(path, line);
      }
    }
  }

  void _paintMarkers(Canvas canvas, Size size, {bool outgoing = false}) {
    final source = outgoing ? previousMap : map;
    final other = outgoing ? map : previousMap;
    for (final marker in source?.markers ?? <AssignmentMarker>[]) {
      final center = camera.projectToScreen(marker.position, size);
      if (center == null) continue;
      final count = marker.slots.length;
      // Center the whole group on the volume; shared slots never overlap.
      final columns = count > 2 ? 2 : count;
      final rows = (count / columns).ceil();
      for (var i = 0; i < count; i++) {
        final slot = marker.slots[i];
        final kept =
            other?.markers.any(
              (m) => m.key == marker.key && m.slots.contains(slot),
            ) ??
            false;
        if (outgoing && kept) continue;
        final opacity = kept
            ? 1.0
            : outgoing
            ? 1 - transition
            : transition;
        if (opacity <= 0) continue;
        final row = i ~/ columns;
        final inRow = math.min(columns, count - row * columns);
        final at =
            center +
            Offset(
              (i % columns - (inRow - 1) / 2) * 28,
              (row - (rows - 1) / 2) * 28,
            );
        if (!(Offset.zero & size).inflate(14).contains(at)) continue;
        canvas.drawCircle(
          at,
          12,
          Paint()
            ..color = const Color(0xff141020).withValues(alpha: .95 * opacity),
        );
        canvas.drawCircle(
          at,
          12,
          Paint()
            ..color =
                (slot == selected
                        ? Colors.white
                        : friendAssignmentTheme.color(slot))
                    .withValues(alpha: opacity)
            ..style = PaintingStyle.stroke
            ..strokeWidth = slot == selected ? 2 : 1,
        );
        final icon = slot.icon;
        final text = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: 17,
              color: friendAssignmentTheme
                  .color(slot)
                  .withValues(alpha: opacity),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
        text.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(FriendAssignmentPainter oldDelegate) => true;
}
