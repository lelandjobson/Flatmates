import 'package:flutter/animation.dart';
import '../geometry/geometry.dart' show MaterialModel;
import '../rendering/mesh.dart';
import 'model.dart';

/// Retains disappearing ghosts for 100 ms without keeping them placeable.
/// Animation only adjusts materials; the cached geometry is reused.
class RoomPreviewFade {
  RoomPreviewFade({required this.vsync, required this.onChanged});
  final TickerProvider vsync;
  final VoidCallback onChanged;
  final _entries = <(RoomItem, String, Region), _Ghost>{};
  bool _updating = false;

  List<Mesh> update(
    RoomEntity? target, {
    required List<Mesh> Function(RoomEntity) build,
    required Set<String> placedIds,
    required bool reducedMotion,
  }) {
    _updating = true;
    final key = target == null
        ? null
        : (target.item, target.id, target.object.region);
    for (final oldKey in _entries.keys.toList()) {
      final ghost = _entries[oldKey]!;
      if (placedIds.contains(oldKey.$2) ||
          (oldKey != key && (reducedMotion || ghost.animation.isDismissed))) {
        _entries.remove(oldKey)!.animation.dispose();
      }
    }
    if (key != null && !_entries.containsKey(key)) {
      final animation = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 100),
      );
      animation.addListener(() {
        if (!_updating) onChanged();
      });
      _entries[key] = _Ghost(animation, build(target!));
    }
    for (final entry in _entries.entries) {
      final ghost = entry.value, visible = entry.key == key;
      if (reducedMotion) {
        ghost.animation.value = visible ? 1 : 0;
      } else if (ghost.visible != visible) {
        if (visible) {
          ghost.animation.forward();
        } else {
          ghost.animation.reverse();
        }
      }
      ghost.visible = visible;
    }
    _updating = false;
    return [for (final ghost in _entries.values) ...ghost.meshes];
  }

  void clear() {
    for (final ghost in _entries.values) {
      ghost.animation.dispose();
    }
    _entries.clear();
  }

  void dispose() => clear();
}

class _Ghost {
  _Ghost(this.animation, this.source);
  final AnimationController animation;
  final List<Mesh> source;
  bool visible = false;
  List<Mesh> get meshes {
    final alpha = Curves.easeOut.transform(animation.value);
    if (alpha <= 0) return const [];
    for (final mesh in source) {
      mesh.material = MaterialModel(
        // Fade the color alpha too, so ghost outlines fade with fill.
        color: const Color(0xffb8d8b8).withValues(alpha: alpha),
        opacity: .35,
        doubleSided: true,
        strokeEdges: true,
      );
    }
    return source;
  }
}
