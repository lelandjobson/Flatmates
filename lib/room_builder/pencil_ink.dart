import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import '../rendering/scene/camera.dart';
import 'controller.dart';
import 'model.dart';

const pencilColor = Color(0xff686052);

/// A small world-space stroke, capped close up and faded before it becomes
/// subpixel noise. Camera-facing scale avoids thickening on edge-on walls.
({double worldWidth, double pixels, double opacity}) pencilAppearance(
  Camera camera,
  Size viewport,
  CraftPlane frame,
) {
  double scale;
  if (camera.projection == ProjectionType.orthographic) {
    scale = viewport.height / (2 * camera.orthographicScale);
  } else {
    final center = frame.point(frame.region.bounds.center);
    final a = camera.projectToScreen(center, viewport);
    final b = camera.projectToScreen(center + camera.right, viewport);
    scale = a == null || b == null ? 0 : (b - a).distance;
  }
  if (!scale.isFinite || scale <= 0) {
    return (worldWidth: 0, pixels: 0, opacity: 0);
  }
  final pixels = math.min(1.5, .006 * scale);
  final t = ((pixels - .15) / .7).clamp(0.0, 1.0);
  return (
    worldWidth: pixels / scale,
    pixels: pixels,
    opacity: .42 * t * t * (3 - 2 * t),
  );
}

/// Shared by Canvas and GPU: clipping changes only with marks or surfaces,
/// never with pan, zoom, fade, or an animation frame.
class RoomPencilInk {
  final _cache = <String, (RoomSurface, List<FaceMark>, List<List<Offset>>)>{};
  int builds = 0;

  Map<RoomSurface, List<List<Offset>>> segments(
    RoomBuilderController world,
    Set<String> visible,
  ) {
    final byFace = <String, List<FaceMark>>{};
    for (final mark in world.marks.where((m) => !m.cut)) {
      final key = '${mark.room}/${mark.face}';
      byFace.putIfAbsent(key, () => []).add(mark);
    }
    _cache.removeWhere((key, _) => !byFace.containsKey(key));
    final result = <RoomSurface, List<List<Offset>>>{};
    for (final entry in byFace.entries) {
      if (!visible.contains(entry.key)) continue;
      final marks = entry.value;
      final surface = world.surface(marks.first.room, marks.first.face);
      if (surface == null) continue;
      final old = _cache[entry.key];
      if (old != null &&
          identical(old.$1, surface) &&
          listEquals(old.$2, marks)) {
        result[surface] = old.$3;
        continue;
      }
      final clipped = [
        for (final mark in marks)
          for (var i = 1; i < mark.points.length; i++)
            for (final (a, b) in intactSegments(
              mark.points[i - 1],
              mark.points[i],
              surface.regions,
            ))
              [a, b],
      ];
      builds++;
      _cache[entry.key] = (surface, marks, clipped);
      result[surface] = clipped;
    }
    return result;
  }
}
