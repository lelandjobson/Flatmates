import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'statistics.dart';

const statisticsBackground = Color(0xff141020);

extension RoomStatisticDisplay on RoomStatistic {
  String get label => switch (this) {
    RoomStatistic.noise => 'Noise',
    RoomStatistic.comfort => 'Comfort',
    RoomStatistic.quality => 'Quality',
  };
  IconData get icon => switch (this) {
    RoomStatistic.noise => Icons.graphic_eq,
    RoomStatistic.comfort => Icons.weekend_outlined,
    RoomStatistic.quality => Icons.auto_awesome_outlined,
  };
  Color color(double value) {
    final good =
        (this == RoomStatistic.noise ? 100 - value : value).clamp(0.0, 100.0) /
        100;
    const low = Color(0xffce7e96),
        middle = Color(0xffd6bd83),
        high = Color(0xff83c6b9);
    return good < .5
        ? Color.lerp(low, middle, good * 2)!
        : Color.lerp(middle, high, (good - .5) * 2)!;
  }
}

/// Screen-only tint shared by both scene renderers; cached mesh materials and
/// saved craft colors are never modified by inspecting the statistics.
List<double> statisticsTint(double amount) {
  const luminance = [.2126, .7152, .0722];
  const gain = [.25, .19, .34], bias = [9.0, 6.0, 19.0];
  return [
    for (var row = 0; row < 3; row++) ...[
      for (var col = 0; col < 3; col++)
        (row == col ? 1 - amount : 0) + luminance[col] * gain[row] * amount,
      0,
      bias[row] * amount,
    ],
    0,
    0,
    0,
    1,
    0,
  ];
}

class RoomStatisticsTools extends StatelessWidget {
  const RoomStatisticsTools({
    super.key,
    required this.selected,
    required this.onSelected,
  });
  final RoomStatistic selected;
  final ValueChanged<RoomStatistic> onSelected;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final metric in RoomStatistic.values)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: IconButton(
                key: ValueKey('statistics-${metric.name}'),
                onPressed: () => onSelected(metric),
                isSelected: selected == metric,
                style: IconButton.styleFrom(
                  backgroundColor: selected == metric
                      ? const Color(0xffeee8d9)
                      : const Color(0xff30283e),
                  foregroundColor: selected == metric
                      ? statisticsBackground
                      : Colors.white70,
                  minimumSize: const Size(44, 44),
                  shape: const CircleBorder(),
                ),
                icon: Icon(metric.icon, semanticLabel: metric.label),
              ),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        selected.label.toUpperCase(),
        key: const Key('statistics-label'),
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 10,
          letterSpacing: 1.1,
        ),
      ),
      const SizedBox(height: 4),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '0',
            style: TextStyle(fontSize: 10, color: Colors.white70),
          ),
          const SizedBox(width: 8),
          Container(
            width: 116,
            height: 5,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              gradient: LinearGradient(
                colors: [
                  selected.color(0),
                  selected.color(50),
                  selected.color(100),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            '100',
            style: TextStyle(fontSize: 10, color: Colors.white70),
          ),
        ],
      ),
    ],
  );
}

class RoomHeatmapPainter extends CustomPainter {
  RoomHeatmapPainter({
    required this.world,
    required this.camera,
    required this.values,
    required this.metric,
  });
  final RoomBuilderController world;
  final Camera camera;
  final Map<String, RoomStatistics> values;
  final RoomStatistic metric;

  @override
  void paint(Canvas canvas, Size size) {
    final anchors = <String, (double, Offset)>{};
    final floors = {
      for (final floor in world.surfaces.where((s) => s.key == 'floor'))
        floor.owner: floor,
    };
    for (final tile in world.volumes) {
      final room = world.roomGraph.roomOfVolume[tile.id],
          data = values[world.roomGraph.roomOfVolume[tile.id]];
      final floor = floors[tile.id];
      if (room == null || data == null || floor == null) continue;
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final region in floor.regions) {
        for (final ring in region.rings) {
          final screen = ring
              .map(
                (p) => camera.projectToScreen(floor.frame.point(p, .015), size),
              )
              .toList();
          if (screen.every((p) => p != null)) {
            path.addPolygon(screen.cast<Offset>(), true);
          }
        }
        if (region.area > (anchors[room]?.$1 ?? 0)) {
          final center = region.bounds.center;
          final triangle = region.triangles.firstOrNull;
          final point = region.contains(center)
              ? center
              : triangle == null
              ? null
              : triangle.reduce((a, b) => a + b) / 3;
          final projected = point == null
              ? null
              : camera.projectToScreen(floor.frame.point(point, .02), size);
          if (projected != null) anchors[room] = (region.area, projected);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = metric.color(data.value(metric)).withValues(alpha: .52),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xffcfc5e5).withValues(alpha: .65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25,
      );
    }
    // Pale structural strokes preserve wall context against the purple scene.
    for (final wall in world.doorwayGraph.walls) {
      for (final region in wall.regions) {
        for (final ring in region.rings) {
          final screen = ring
              .map((p) => camera.projectToScreen(wall.frame.point(p), size))
              .toList();
          if (screen.any((p) => p == null)) continue;
          canvas.drawPath(
            Path()..addPolygon(screen.cast<Offset>(), true),
            Paint()
              ..color = const Color(0x38cfc5e5)
              ..style = PaintingStyle.stroke
              ..strokeWidth = .8,
          );
        }
      }
    }
    // Keep scores attached to their rooms while panning. Let the viewport
    // naturally clip them instead of hiding labels near UI or other scores.
    for (final entry in anchors.entries) {
      final value = values[entry.key]!.value(metric);
      final text = TextPainter(
        text: TextSpan(
          text: '${value.round()}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            fontFamily: 'Roboto',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = Rect.fromCenter(
        center: entry.value.$2,
        width: math.max(36, text.width + 14),
        height: text.height + 10,
      );
      final rounded = RRect.fromRectAndRadius(rect, const Radius.circular(10));
      canvas.drawRRect(
        rounded,
        Paint()..color = statisticsBackground.withValues(alpha: .93),
      );
      canvas.drawRRect(
        rounded,
        Paint()
          ..color = metric.color(value)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      text.paint(canvas, rect.center - Offset(text.width / 2, text.height / 2));
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(RoomHeatmapPainter oldDelegate) => true;
}
