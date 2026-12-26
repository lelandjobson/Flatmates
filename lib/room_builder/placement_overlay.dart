import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../rendering/scene/camera.dart';
import '../rendering/mesh.dart';
import '../geometry/geometry.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'model.dart';
import 'ui_theme.dart';

/// Screen-space action buttons sit beside the depth-tested world footprint.
class RoomPlacementOverlay extends StatelessWidget {
  const RoomPlacementOverlay({
    super.key,
    required this.placement,
    required this.camera,
    required this.viewport,
    required this.onAction,
    required this.style,
  });
  final RoomPlacement placement;
  final Camera camera;
  final Size viewport;
  final ValueChanged<PlacementAction> onAction;
  final RoomPanelStyle style;

  @override
  Widget build(BuildContext context) {
    final entity = placement.entity;
    if (entity == null || entity.item.isRoom) return const SizedBox.shrink();
    final projected = entity.object.region.outer
        .map(
          (p) => camera.projectToScreen(entity.frame.point(p, .014), viewport),
        )
        .toList();
    if (projected.any((p) => p == null)) return const SizedBox.shrink();
    final points = projected.cast<Offset>();
    final bounds = points
        .map((p) => Rect.fromPoints(p, p))
        .reduce((a, b) => a.expandToInclude(b));
    const buttonSize = 48.0;
    final actions = entity.item.placementActions.toList();
    final actionWidth = actions.length * buttonSize;
    // Prefer the right of the footprint; flip left when it meets the viewport.
    final x = bounds.right + 10 + actionWidth <= viewport.width - 8
        ? bounds.right + 10
        : bounds.left - 10 - actionWidth;
    return Stack(
      children: [
        if (actions.isNotEmpty)
          Positioned(
            left: x.clamp(8.0, math.max(8.0, viewport.width - actionWidth - 8)),
            top: (bounds.center.dy - buttonSize / 2).clamp(
              8.0,
              math.max(8.0, viewport.height - buttonSize - 8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final action in actions)
                  SizedBox.square(
                    dimension: buttonSize,
                    child: Material(
                      elevation: style.shadow * 8,
                      shadowColor: Colors.black.withValues(alpha: .5),
                      color: style.color.withValues(alpha: style.opacity),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: Colors.white.withValues(
                            alpha: .24 * style.bevel,
                          ),
                        ),
                      ),
                      child: IconButton(
                        key: ValueKey('placement-${action.name}'),
                        tooltip: action.label,
                        color: style.foreground,
                        padding: EdgeInsets.all(style.padding),
                        icon: Icon(action.icon, size: 24),
                        onPressed: () => onAction(action),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A single line on the support plane, depth-tested underneath the hologram.
Mesh? placementFootprintMesh(
  RoomPlacement placement,
  Camera camera,
  Size viewport,
) {
  final e = placement.entity;
  if (e == null || e.item.isRoom) return null;
  final lift = e.item == RoomItem.partition
      ? -.0005
      : e.face == 'top' || e.support == null
      ? .0005
      : .0105;
  final vertices = <Vector3>[], faces = <List<int>>[];
  for (final (a, b) in edges(e.object.region.outer)) {
    final delta = b - a;
    if (delta.distance < geometryEpsilon) continue;
    final normal = Offset(-delta.dy, delta.dx) / delta.distance;
    final mid = (a + b) / 2;
    final p = camera.projectToScreen(e.frame.point(mid), viewport);
    final q = camera.projectToScreen(e.frame.point(mid + normal), viewport);
    if (p == null || q == null) continue;
    final halfWidth = (.75 / math.max(1, (q - p).distance)).clamp(.0001, .025);
    final n = normal * halfWidth, offset = vertices.length;
    vertices.addAll(
      [a - n, b - n, b + n, a + n].map((p) => e.frame.point(p, lift)),
    );
    faces.add([offset, offset + 1, offset + 2, offset + 3]);
  }
  if (faces.isEmpty) return null;
  return Mesh(
    id: '@placement-footprint',
    name: 'Placement footprint',
    geometry: Geometry(
      id: '@placement-footprint',
      name: 'Placement footprint',
      vertices: vertices,
      faces: faces,
      colorSeed: 0,
    ),
    material: MaterialModel(
      color: placement.valid
          ? const Color(0xff86dca0)
          : const Color(0xffed8277),
      doubleSided: true,
      strokeEdges: false,
    ),
    gpuUnlit: true,
    castsShadow: false,
  );
}
