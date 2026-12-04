import 'dart:ui';
import '../protoplane/architecture.dart' show architecturalPoint;
import '../protoplane/room_geometry.dart';
import 'model.dart';

/// Small material variations, colored greedily on the nominal face-edge graph.
/// Uses intact panels so cutting a window never reshuffles the room's shades.
class RoomSurfaceShades {
  static const offsets = [0, -3, 3, -6];
  List<RoomEntity> _rooms = [];
  final Map<String, int> colors = {};
  void synchronize(List<RoomEntity> rooms) {
    if (rooms.length == _rooms.length &&
        List.generate(
          rooms.length,
          (i) => i,
        ).every((i) => identical(rooms[i], _rooms[i]))) {
      return;
    }
    _rooms = List.of(rooms);
    final neighbors = <String, Set<String>>{},
        boundaries = <String, List<String>>{};
    for (final room in rooms) {
      for (final panel in roomPanels(room.object, room.frame)) {
        if (panel.key == 'roof') continue;
        final key = '${room.id}/${panel.key}';
        neighbors[key] = {};
        final correction =
            panel.frame.normal *
            (panel.key.startsWith('wall-') ? roomThickness : 0);
        for (final (a, b) in edges(panel.frame.region.outer)) {
          final endpoints = [
            architecturalPoint(panel.frame.point(a) + correction),
            architecturalPoint(panel.frame.point(b) + correction),
          ]..sort();
          (boundaries[endpoints.join('/')] ??= []).add(key);
        }
      }
    }
    for (final owners in boundaries.values) {
      for (final a in owners) {
        for (final b in owners) {
          if (a != b) neighbors[a]!.add(b);
        }
      }
    }
    colors.clear();
    for (final entry in neighbors.entries) {
      final counts = List.filled(offsets.length, 0);
      for (final neighbor in entry.value) {
        final shade = colors[neighbor];
        if (shade != null) counts[shade]++;
      }
      var selected = 0;
      for (var i = 1; i < counts.length; i++) {
        if (counts[i] < counts[selected]) selected = i;
      }
      colors[entry.key] = selected;
    }
  }

  Color colorFor(String owner, String face, Color material) {
    final delta = offsets[colors['$owner/$face'] ?? 0];
    int channel(double value) => (value * 255).round().clamp(0, 255);
    return Color.fromARGB(
      channel(material.a),
      (channel(material.r) + delta).clamp(0, 255),
      (channel(material.g) + delta).clamp(0, 255),
      (channel(material.b) + delta).clamp(0, 255),
    );
  }
}
