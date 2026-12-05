import '../rendering/mesh.dart';
import 'controller.dart';
import 'selection.dart';

/// Instant white on entry; each departed target independently fades for 200 ms.
class RoomSelectionGlow {
  static const fadeSeconds = .2;
  RoomTarget? _target;
  final _levels = <RoomTarget, double>{};
  bool get fading => _levels.keys.any((target) => target != _target);
  void hover(RoomTarget? target) {
    _target = target;
    if (target != null) _levels[target] = 1;
  }

  void remove(RoomTarget target) {
    _levels.remove(target);
    if (_target == target) _target = null;
  }

  void advance(double seconds) {
    for (final target in _levels.keys.toList()) {
      if (target == _target) continue;
      final value = _levels[target]! - seconds / fadeSeconds;
      if (value <= 1e-9) {
        _levels.remove(target);
      } else {
        _levels[target] = value;
      }
    }
  }

  Set<Mesh> apply(RoomBuilderController world, Iterable<Mesh> meshes) {
    final owners = <String, double>{};
    for (final entry in _levels.entries) {
      final target = entry.key;
      final ids = switch (target.kind) {
        SelectionKind.friend => ['@friend/${target.id}'],
        SelectionKind.room =>
          world.roomGraph.rooms[target.id]?.volumes ?? <String>{},
        _ => [target.id],
      };
      for (final id in ids) {
        if (entry.value > (owners[id] ?? 0)) owners[id] = entry.value;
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
