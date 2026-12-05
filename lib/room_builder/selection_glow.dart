import '../rendering/mesh.dart';
import 'controller.dart';
import 'selection.dart';

/// A selection pulse reaches white at 100 ms and restores the material at 200 ms.
class RoomSelectionGlow {
  static const flashSeconds = .2;
  final _elapsed = <RoomTarget, double>{};
  bool get fading => _elapsed.isNotEmpty;

  void flash(RoomTarget target) => _elapsed[target] = 0;

  void advance(double seconds) {
    for (final target in _elapsed.keys.toList()) {
      final elapsed = _elapsed[target]! + seconds;
      if (elapsed >= flashSeconds - 1e-9) {
        _elapsed.remove(target);
      } else {
        _elapsed[target] = elapsed;
      }
    }
  }

  Set<Mesh> apply(RoomBuilderController world, Iterable<Mesh> meshes) {
    final owners = <String, double>{};
    for (final entry in _elapsed.entries) {
      final target = entry.key;
      final level = 1 - (2 * entry.value / flashSeconds - 1).abs();
      final ids = switch (target.kind) {
        SelectionKind.friend => ['@friend/${target.id}'],
        SelectionKind.room =>
          world.roomGraph.rooms[target.id]?.volumes ?? <String>{},
        _ => [target.id],
      };
      for (final id in ids) {
        if (level > (owners[id] ?? 0)) owners[id] = level;
      }
    }
    final changed = <Mesh>{};
    for (final mesh in meshes) {
      final parts = mesh.id.split('/');
      final owner = parts.first == '@friend' && parts.length > 1
          ? '${parts[0]}/${parts[1]}'
          : parts.first;
      final value = owners[owner] ?? 0.0;
      if (mesh.selectionGlow == value) continue;
      mesh.selectionGlow = value;
      changed.add(mesh);
    }
    return changed;
  }
}
