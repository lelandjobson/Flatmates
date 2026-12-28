import 'assignment_theme.dart';
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'friends.dart';

/// Schedule overlays are projections of saved locations; opening a plan never
/// moves the friend or changes the active time of day.
class FriendPlanZones extends StatelessWidget {
  const FriendPlanZones({
    super.key,
    required this.world,
    required this.friend,
    required this.camera,
    required this.selected,
    required this.onSelected,
  });
  final RoomBuilderController world;
  final RoomFriend friend;
  final Camera camera;
  final DayPhase selected;
  final ValueChanged<DayPhase> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final centers = {
        for (final phase in friend.daytimeSlots)
          if (world.activityLocationPoint(
                world.scheduledLocation(friend, phase),
              )
              case final point?)
            phase: camera.projectToScreen(point, box.biggest),
      };
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PlanPainter(world, friend, camera, selected),
              ),
            ),
          ),
          for (final phase in friend.daytimeSlots)
            if (centers[phase] case final at?)
              if ((Offset.zero & box.biggest).contains(at))
                Positioned(
                  left:
                      (at.dx -
                              20 +
                              (phase.index - (friend.daytimeCount - 1) / 2) *
                                  44)
                          .clamp(
                            0,
                            (box.maxWidth - 40).clamp(0, double.infinity),
                          ),
                  top: (at.dy - 50).clamp(
                    0,
                    (box.maxHeight - 40).clamp(0, double.infinity),
                  ),
                  child: Material(
                    color: friendAssignmentTheme
                        .color(
                          AssignmentSlot.forPhase(phase),
                          divisions: friend.daytimeCount,
                        )
                        .withValues(alpha: .2),
                    shape: CircleBorder(
                      side: BorderSide(
                        color: phase == selected
                            ? Colors.white
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: IconButton(
                      key: ValueKey('plan-zone-${phase.name}'),
                      tooltip: AssignmentSlot.forPhase(
                        phase,
                      ).labelFor(friend.daytimeCount),
                      color: Colors.white,
                      icon: Icon(switch (phase) {
                        DayPhase.morning => Icons.wb_twilight,
                        DayPhase.afternoon => Icons.light_mode_outlined,
                        DayPhase.evening => Icons.wb_twilight,
                      }, size: 20),
                      onPressed: () => onSelected(phase),
                    ),
                  ),
                ),
        ],
      );
    },
  );
}

class _PlanPainter extends CustomPainter {
  _PlanPainter(this.world, this.friend, this.camera, this.selected);
  final RoomBuilderController world;
  final RoomFriend friend;
  final Camera camera;
  final DayPhase selected;

  @override
  void paint(Canvas canvas, Size size) {
    // Draw the selected region last so overlapping plans retain its white edge.
    final phases = [
      ...friend.daytimeSlots.where((p) => p != selected),
      selected,
    ];
    for (final phase in phases) {
      final location = world.scheduledLocation(friend, phase);
      final point = world.activityLocationPoint(location);
      if (point == null) continue;
      final entity = world.entities[location?.entityId];
      final room = world.roomGraph.rooms[world.locationRoom(location)];
      final paths = <Path>[];
      void polygon(List<Vector3> vertices) {
        final projected = vertices
            .map((p) => camera.projectToScreen(p, size))
            .toList();
        if (projected.every((p) => p != null)) {
          paths.add(Path()..addPolygon(projected.cast<Offset>(), true));
        }
      }

      if (entity != null && !entity.item.isRoom) {
        polygon(
          entity.object.region.outer
              .map((p) => entity.frame.point(p, .02))
              .toList(),
        );
      } else if (room != null) {
        final path = Path()..fillType = PathFillType.evenOdd;
        for (final volume in room.volumes) {
          final floor = world.surface(volume, 'floor');
          if (floor == null) continue;
          for (final region in floor.regions) {
            for (final ring in region.rings) {
              final ps = ring
                  .map(
                    (p) => camera.projectToScreen(
                      floor.frame.point(p, .015),
                      size,
                    ),
                  )
                  .toList();
              if (ps.every((p) => p != null)) {
                path.addPolygon(ps.cast<Offset>(), true);
              }
            }
          }
        }
        paths.add(path);
      } else {
        polygon([
          for (final delta in const [
            Offset(-.25, -.25),
            Offset(.25, -.25),
            Offset(.25, .25),
            Offset(-.25, .25),
          ])
            point + Vector3(delta.dx, .015, -delta.dy),
        ]);
      }
      for (final path in paths) {
        canvas.drawPath(
          path,
          Paint()
            ..color = friendAssignmentTheme
                .color(
                  AssignmentSlot.forPhase(phase),
                  divisions: friend.daytimeCount,
                )
                .withValues(alpha: .2),
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = phase == selected
                ? Colors.white
                : friendAssignmentTheme
                      .color(
                        AssignmentSlot.forPhase(phase),
                        divisions: friend.daytimeCount,
                      )
                      .withValues(alpha: .6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = phase == selected ? 2 : 1,
        );
      }
    }
    final here = camera.projectToScreen(
      Vector3(friend.position.dx, .12, -friend.position.dy),
      size,
    );
    if (here != null) {
      canvas.drawCircle(
        here,
        18,
        Paint()
          ..color = friendAssignmentTheme.color(
            world.isNight
                ? AssignmentSlot.residency
                : AssignmentSlot.forPhase(world.activeDaytimeSlot(friend)),
            divisions: friend.daytimeCount,
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlanPainter oldDelegate) => true;
}
