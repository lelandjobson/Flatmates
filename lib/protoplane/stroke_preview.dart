import 'dart:ui';
import 'models.dart';

/// A transient line from the last snapped node to the pointer on the plane.
/// This never appends nodes or creates history/material transactions.
List<Offset> liveStrokePreview({
  required CraftGrid grid,
  required List<int> path,
  required Offset pointer,
  required Offset? Function(Offset) unproject,
  bool allowBacktracking = false,
}) {
  if (path.isEmpty ||
      (!allowBacktracking && path.length > 2 && path.first == path.last)) {
    return [];
  }
  final tip = unproject(pointer);
  return tip == null ? [] : [grid.nodes[path.last], tip];
}
