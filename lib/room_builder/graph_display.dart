import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3, Vector4;
import '../rendering/scene/camera.dart';
import 'graphs.dart';
import 'doorways.dart';
import 'model.dart';
import 'presentation.dart' show roomFloorColor;

Color roomDisplayColor(RoomGraph graph, String volume) {
  final room = graph.rooms[graph.roomOfVolume[volume]];
  if (room == null) return roomFloorColor;
  const colors = [
    roomFloorColor,
    Color(0xffc0cbbf),
    Color(0xffc9c1cd),
    Color(0xffd0c4b6),
    Color(0xffbac9cc),
    Color(0xffcccbb6),
  ];
  if (room.colorIndex < colors.length) return colors[room.colorIndex];
  return HSLColor.fromAHSL(
    1,
    (room.colorIndex * 137.5) % 360,
    .16,
    .77,
  ).toColor();
}

/// Lightweight diagnostic overlay. Relationships are cached in the model;
/// camera movement only projects their endpoints. This never captures touches.
class RoomGraphPainter extends CustomPainter {
  RoomGraphPainter({
    required this.volumes,
    required this.rooms,
    required this.objects,
    required this.camera,
    this.doorways,
  });
  final VolumeGraph volumes;
  final RoomGraph rooms;
  final ObjectGraph objects;
  final Camera camera;
  final DoorwayGraph? doorways;

  @override
  void paint(Canvas canvas, Size size) {
    final points = <String, Offset>{};
    final clip = Vector4.zero(), matrix = camera.viewProjectionMatrix(size);
    final viewport = (Offset.zero & size).inflate(5);
    void project(String id, Vector3 position) {
      clip.setValues(position.x, position.y, position.z, 1);
      matrix.transform(clip);
      if (!clip.storage.every((v) => v.isFinite) ||
          clip.w < .001 ||
          clip.z < -clip.w ||
          clip.z > clip.w) {
        return;
      }
      points[id] = Offset(
        (clip.x / clip.w * .5 + .5) * size.width,
        (1 - (clip.y / clip.w * .5 + .5)) * size.height,
      );
    }

    for (final entry in volumes.positions.entries) {
      project(entry.key, entry.value);
    }
    for (final entry in objects.nodes.entries) {
      project(entry.key, entry.value.position);
    }
    void line(
      String a,
      String b,
      Color color, {
      bool dashed = false,
      double width = 1.2,
    }) {
      final p = points[a], q = points[b];
      if (p == null ||
          q == null ||
          !Rect.fromPoints(p, q).inflate(2).overlaps(viewport)) {
        return;
      }
      final paint = Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round;
      if (!dashed) {
        canvas.drawLine(p, q, paint);
        return;
      }
      final length = (q - p).distance;
      if (length < .1) return;
      final direction = (q - p) / length;
      for (var distance = 0.0; distance < length; distance += 7) {
        canvas.drawLine(
          p + direction * distance,
          p + direction * (distance + 3).clamp(0, length),
          paint,
        );
      }
    }

    for (final (a, b) in objects.supports) {
      line(a, b, const Color(0x487fc4c7), dashed: true, width: 1);
    }
    for (final edge in volumes.links) {
      final blocked = rooms.blockedVolumeEdges.contains(edge.key);
      final openings =
          doorways?.openings
              .where(
                (door) =>
                    door.volumes.contains(edge.a) &&
                    door.volumes.contains(edge.b),
              )
              .toList() ??
          [];
      final differentRooms =
          rooms.roomOfVolume[edge.a] != rooms.roomOfVolume[edge.b];
      if (blocked || differentRooms) {
        for (var i = 0; i < openings.length; i++) {
          final door = openings[i], id = '@door-${edge.a}-${edge.b}-$i';
          project(
            id,
            door.wall.frame.point(Offset((door.start + door.end) / 2, .08)),
          );
          line(edge.a, id, const Color(0xff87c9c2));
          line(id, edge.b, const Color(0xff87c9c2));
        }
      } else {
        line(edge.a, edge.b, const Color(0x99e9b975));
      }
    }
    for (final (a, b) in objects.proximity) {
      line(a, b, const Color(0xbb87c9c2), width: 1.5);
    }
    for (final entry in points.entries) {
      if (!viewport.contains(entry.value)) continue;
      final isVolume = volumes.volumes.containsKey(entry.key);
      final partition =
          objects.nodes[entry.key]?.entity.item == RoomItem.partition;
      final color = isVolume
          ? const Color(0xffe9b975)
          : partition
          ? const Color(0xffdf987e)
          : const Color(0xff87c9c2);
      canvas.drawCircle(entry.value, isVolume ? 4 : 3, Paint()..color = color);
      canvas.drawCircle(
        entry.value,
        isVolume ? 4 : 3,
        Paint()
          ..color = const Color(0xaa202323)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(RoomGraphPainter oldDelegate) => true;
}
