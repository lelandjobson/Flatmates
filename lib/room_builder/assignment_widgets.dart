import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import 'assignment_theme.dart';
import 'assignment_map.dart';
export 'assignment_map.dart' show explicitAssignment;
import 'controller.dart';
import 'friends.dart';
import 'friend_work_widgets.dart' show assignmentLocationIcon;
import 'model.dart';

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
              for (final (index, slot) in FriendAssignmentTheme.sequenceFor(
                friend.daytimeCount,
              ).indexed) ...[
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
                        .color(slot, divisions: friend.daytimeCount)
                        .withValues(
                          alpha: explicitAssignment(world, friend, slot) == null
                              ? 0
                              : .75,
                        ),
                  ),
                  child: Icon(
                    slot.phase == null
                        ? slot.icon
                        : assignmentLocationIcon(
                            world,
                            explicitAssignment(world, friend, slot),
                          ),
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
  AssignmentPatch(
    this.key,
    this.surface,
    this.slots, {
    this.divisions = 3,
    this.zoneCenter,
  });
  static const occupationRadius = .3;
  final Offset? zoneCenter;
  final int divisions;
  final String key;
  final RoomSurface surface;
  final List<AssignmentSlot> slots;
  Rect get bounds => zoneCenter != null
      ? Rect.fromCircle(center: zoneCenter!, radius: occupationRadius)
      : surface.regions
            .map((r) => r.bounds)
            .reduce((a, b) => a.expandToInclude(b));
}

AssignmentPatch? assignmentPatch(
  RoomBuilderController world,
  ActivityLocation location,
  AssignmentSlot slot, {
  int divisions = 3,
}) {
  final entity = world.entities[location.entityId];
  final isZone = location.isGround || entity?.item.isRoom == true;
  final key = isZone ? occupationZoneKey(location) : location.entityId;
  final surface = location.isGround
      ? RoomSurface(key, 'floor', groundFrame(key), [
          rectangle(.6, .6, origin: location.local - const Offset(.3, .3)),
        ])
      : entity == null
      ? null
      : world.surface(entity.id, isZone ? 'floor' : 'top');
  return surface == null || surface.regions.isEmpty
      ? null
      : AssignmentPatch(
          key,
          surface,
          [slot],
          divisions: divisions,
          zoneCenter: isZone ? location.local : null,
        );
}

List<AssignmentPatch> friendAssignmentPatches(
  RoomBuilderController world,
  RoomFriend friend, {
  Map<AssignmentSlot, ActivityLocation> overrides = const {},
}) {
  final groups = <String, AssignmentPatch>{};
  for (final slot in AssignmentSlot.values) {
    final location = overrides[slot] ?? explicitAssignment(world, friend, slot);
    if (location == null) continue;
    final patch = assignmentPatch(
      world,
      location,
      slot,
      divisions: friend.daytimeCount,
    );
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
    this.overview = false,
    this.showConnections = true,
  });
  final Camera camera;
  final List<AssignmentPatch> patches;
  final FriendAssignmentMap map;
  final FriendAssignmentMap? previousMap;
  final List<AssignmentPatch> previousPatches;
  final double transition;
  final AssignmentSlot? selected;

  /// Friend selection context, without editing markers or directional arrows.
  final bool overview;
  final bool showConnections;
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

    Path floorShape(AssignmentPatch patch) {
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final region in patch.surface.regions) {
        for (final ring in region.rings) {
          path.addPath(polygon(patch, ring), Offset.zero);
        }
      }
      return path;
    }

    Path shape(AssignmentPatch patch) => patch.zoneCenter == null
        ? floorShape(patch)
        : polygon(patch, [
            for (var i = 0; i < 64; i++)
              patch.zoneCenter! +
                  Offset(
                        math.cos(i * math.pi / 32),
                        math.sin(i * math.pi / 32),
                      ) *
                      AssignmentPatch.occupationRadius,
          ]);

    void paintPatches(List<AssignmentPatch> items, double opacity) {
      if (opacity <= 0) return;
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Colors.white.withValues(alpha: opacity),
      );
      for (final patch in items) {
        // Furniture uses its full mesh silhouette.
        if (patch.zoneCenter == null) continue;
        final path = shape(patch);
        canvas.save();
        canvas.clipPath(floorShape(patch));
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
                  .color(patch.slots[index], divisions: patch.divisions)
                  .withValues(alpha: .28),
          );
        }
        canvas.restore();
        // Thick colored arcs are clipped into discrete sections for shared spots.
        for (final (index, rect) in sections.indexed) {
          canvas.save();
          // Extend only outer edges so the full stroke fits; keep shared
          // section boundaries exact, including quarters.
          final clip = Rect.fromLTRB(
            rect.left - (rect.left == patch.bounds.left ? .1 : 0),
            rect.top - (rect.top == patch.bounds.top ? .1 : 0),
            rect.right + (rect.right == patch.bounds.right ? .1 : 0),
            rect.bottom + (rect.bottom == patch.bounds.bottom ? .1 : 0),
          );
          canvas.clipPath(
            polygon(patch, [
              clip.topLeft,
              clip.topRight,
              clip.bottomRight,
              clip.bottomLeft,
            ]),
          );
          final color = friendAssignmentTheme.color(
            patch.slots[index],
            divisions: patch.divisions,
          );
          canvas.drawPath(
            path,
            Paint()
              ..color = color.withValues(alpha: .22)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 12,
          );
          canvas.drawPath(
            path,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5,
          );
          canvas.restore();
        }
        canvas.restore();
      }
      canvas.restore();
    }

    paintPatches(previousPatches, 1 - transition);
    paintPatches(patches, transition);
    if (showConnections) {
      _paintRoutes(canvas, size, outgoing: true);
      _paintRoutes(canvas, size);
    }
    if (!overview && showConnections) {
      _paintMarkers(canvas, size, outgoing: true);
      _paintMarkers(canvas, size);
    }
    if (candidate case final patch?) {
      canvas.drawPath(
        shape(patch),
        Paint()
          ..color = valid
              ? friendAssignmentTheme.color(selected!, divisions: map.divisions)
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
          .color(route.to, divisions: source!.divisions)
          .withValues(alpha: opacity * (overview ? .65 : 1));
      final line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = overview ? 1.2 : 1.5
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
        if (!overview && length > 22) {
          final tip = start + direction * (length * .72);
          final back = tip - direction * 7;
          final left = back + normal * 4, right = back - normal * 4;
          path
            ..moveTo(left.dx, left.dy)
            ..lineTo(tip.dx, tip.dy)
            ..lineTo(right.dx, right.dy);
        }
        canvas.drawPath(path, line);
        final dot = Paint()..color = color;
        if (i == 1) canvas.drawCircle(start, 2.5, dot);
        if (i == projected.length - 1) canvas.drawCircle(end, 2.5, dot);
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
                        : friendAssignmentTheme.color(
                            slot,
                            divisions: source!.divisions,
                          ))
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
                  .color(slot, divisions: source!.divisions)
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
