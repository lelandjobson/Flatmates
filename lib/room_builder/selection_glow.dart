import 'package:flutter/material.dart' show Color;
import '../rendering/mesh.dart';
import 'ui_theme.dart';
import 'controller.dart';
import 'selection.dart';

/// Non-friend selection pulses reach the configured highlight color at 100 ms and restore at 200 ms.
/// Friends use their silhouette only, keeping their original surface colors.
class RoomSelectionGlow {
  static const flashSeconds = .2;
  RoomTarget? hovered;
  Color color = RoomUiTheme.defaultHighlightColor;
  final _elapsed = <RoomTarget, double>{};
  bool get fading => _elapsed.isNotEmpty;

  void flash(RoomTarget target) {
    if (target.kind != SelectionKind.friend) _elapsed[target] = 0;
  }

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
    color = world.uiTheme.highlightColor;
    final owners = <String, double>{};
    for (final target in {..._elapsed.keys, ?hovered}) {
      if (target.kind == SelectionKind.friend) continue;
      final elapsed = _elapsed[target];
      final pulse = elapsed == null
          ? 0.0
          : 1 - (2 * elapsed / flashSeconds - 1).abs();
      final level = target == hovered && pulse < .42 ? .42 : pulse;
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
      final partsKey = parts.take(2).join('/');
      final value = owners[partsKey] ?? owners[owner] ?? 0.0;
      if (mesh.selectionGlow == value && mesh.selectionColor == color) continue;
      mesh.selectionGlow = value;
      mesh.selectionColor = color;
      changed.add(mesh);
    }
    return changed;
  }
}
