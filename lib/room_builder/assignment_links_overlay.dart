import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../rendering/scene/scene.dart';
import 'assignment_links.dart';
import 'assignment_theme.dart';
import 'assignment_visibility.dart';
import 'assignment_widgets.dart' show AssignmentPatch;
import 'model.dart';
import 'presentation.dart' show roomSurfaceDepth;

/// Native-resolution occupancy markers respect the visible walls in both renderers.
class AssignmentLinksOverlay extends StatefulWidget {
  const AssignmentLinksOverlay({
    super.key,
    required this.scene,
    required this.links,
    this.showIcons = true,
    this.badgeSize = 10,
    this.hiddenAreas = const {},
  });
  final Set<String> hiddenAreas;
  final bool showIcons;
  final Scene scene;
  final FriendAssignmentLinks links;
  final double badgeSize;

  @override
  State<AssignmentLinksOverlay> createState() => _AssignmentLinksOverlayState();
}

class _AssignmentLinksOverlayState extends State<AssignmentLinksOverlay> {
  final _cache = AssignmentVisibilityCache();
  AssignmentMarkerVisibility? _visibility;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    widget.scene.addListener(_sceneChanged);
  }

  @override
  void didUpdateWidget(AssignmentLinksOverlay old) {
    super.didUpdateWidget(old);
    if (old.scene != widget.scene) {
      old.scene.removeListener(_sceneChanged);
      widget.scene.addListener(_sceneChanged);
    }
  }

  @override
  void dispose() {
    widget.scene.removeListener(_sceneChanged);
    super.dispose();
  }

  void _sceneChanged() {
    final camera = widget.scene.camera;
    if (camera == null) {
      if (_visibility != null) setState(() => _visibility = null);
      return;
    }
    if (!widget.showIcons ||
        widget.links.destinations.isEmpty ||
        _size.isEmpty) {
      return;
    }
    final next = _cache.update(widget.scene, camera, _size);
    if (!identical(next, _visibility)) setState(() => _visibility = next);
  }

  Offset _badgeOffset(int index, int count) => Offset(
    (index - (count - 1) / 2) * (widget.badgeSize + 4),
    -widget.badgeSize / 2 - 6,
  );

  Iterable<Widget> _dots(
    AssignmentDestination destination,
    AssignmentMarkerVisibility visibility,
  ) sync* {
    final center = visibility.project(destination.position);
    if (center == null || destination.occupants.isEmpty) return;
    final diameter = widget.badgeSize;
    final count = destination.occupants.length;
    final row = Rect.fromCenter(
      center: center + Offset(0, -diameter / 2 - 6),
      width: count * diameter + (count - 1) * 4,
      height: diameter,
    ).inflate(4);
    if (!row.overlaps(Offset.zero & _size)) return;
    final visible = visibility.atPoint(destination.position, bounds: row);
    for (final (index, occupant) in destination.occupants.indexed) {
      final origin =
          center +
          _badgeOffset(index, count) -
          Offset(diameter / 2, diameter / 2);
      yield Positioned(
        left: origin.dx,
        top: origin.dy,
        width: diameter,
        height: diameter,
        child: ClipPath(
          clipper: _OccupancyClipper(visible, origin),
          child: Semantics(
            label:
                '${occupant.friend.displayName} · ${occupant.slots.map((s) => s.labelFor(occupant.friend.daytimeCount)).join(', ')}',
            child: DecoratedBox(
              key: ValueKey(
                'assignment-occupant-${destination.key}-${occupant.friend.id}',
              ),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: occupant.friend.template.color.withValues(alpha: 1),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x24000000),
                    offset: Offset(0, 1),
                    blurRadius: 2,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        final camera = widget.scene.camera;
        final visibility = _visibility =
            camera == null ||
                !widget.showIcons ||
                widget.links.destinations.isEmpty
            ? null
            : _cache.update(widget.scene, camera, _size);
        return Stack(
          fit: StackFit.expand,
          children: [
            // Moving friends update connection lines without repainting occupancy.
            if (widget.links.connectionKeys.isNotEmpty)
              RepaintBoundary(
                child: CustomPaint(
                  painter: AssignmentLinksPainter(
                    scene: widget.scene,
                    links: widget.links,
                  ),
                ),
              ),
            if (visibility != null)
              RepaintBoundary(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final destination in widget.links.destinations)
                      if (destination.floor != null) ...[
                        if (!widget.hiddenAreas.contains(destination.key))
                          Semantics(
                            label: destination.occupants
                                .map((o) => o.friend.displayName)
                                .join(', '),
                            child: CustomPaint(
                              key: ValueKey(
                                'assignment-area-${destination.key}',
                              ),
                              painter: OccupancyAreaPainter(
                                destination: destination,
                                visibility: visibility,
                              ),
                            ),
                          ),
                      ] else
                        ..._dots(destination, visibility),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _OccupancyClipper extends CustomClipper<Path> {
  const _OccupancyClipper(this.visible, this.origin);
  final Path visible;
  final Offset origin;
  @override
  Path getClip(Size size) => visible.shift(-origin);
  @override
  bool shouldReclip(_OccupancyClipper old) =>
      old.visible != visible || old.origin != origin;
}

/// World-sized circles on the assigned floor, clipped to intact support and walls.
class OccupancyAreaPainter extends CustomPainter {
  OccupancyAreaPainter({required this.destination, required this.visibility});
  final AssignmentDestination destination;
  final AssignmentMarkerVisibility visibility;

  @override
  void paint(Canvas canvas, Size size) {
    final floor = destination.floor!;
    final center = floor.frame.local(destination.position);
    final frame = CraftPlane(
      id: 'occupancy-area',
      origin:
          floor.frame.origin + floor.frame.normal * (roomSurfaceDepth + .003),
      u: floor.frame.u,
      v: floor.frame.v,
      region: floor.frame.region,
      grids: const [],
    );
    Offset? project(Offset p) => visibility.project(frame.point(p));
    final radius = AssignmentPatch.occupationRadius;
    final corners = [
      for (final dx in [-radius, radius])
        for (final dy in [-radius, radius]) project(center + Offset(dx, dy)),
    ];
    final bounds = corners.any((p) => p == null)
        ? (Offset.zero & size)
        : corners
              .cast<Offset>()
              .map((p) => Rect.fromLTWH(p.dx, p.dy, 0, 0))
              .reduce((a, b) => a.expandToInclude(b))
              .inflate(3);
    if (!bounds.overlaps(Offset.zero & size)) return;
    final support = Path()..fillType = PathFillType.evenOdd;
    for (final region in floor.regions) {
      for (final ring in region.rings) {
        final points = ring.map(project).toList();
        if (points.every((p) => p != null)) {
          support.addPolygon(points.cast<Offset>(), true);
        }
      }
    }
    canvas.save();
    canvas.clipPath(support);
    canvas.clipPath(visibility.onPlane(frame, bounds: bounds));
    final count = destination.occupants.length;
    final projectedCenter = project(center);
    if (projectedCenter != null) {
      for (final (index, occupant) in destination.occupants.indexed) {
        final steps = math.max(8, (64 / count).ceil());
        final points = [
          for (var step = 0; step <= steps; step++)
            project(
              center +
                  Offset(
                        math.cos((index + step / steps) * 2 * math.pi / count),
                        math.sin((index + step / steps) * 2 * math.pi / count),
                      ) *
                      radius,
            ),
        ];
        if (points.any((p) => p == null)) continue;
        final path = Path()
          ..addPolygon([projectedCenter, ...points.cast<Offset>()], true);
        canvas.drawPath(
          path,
          Paint()
            ..color = occupant.friend.template.color.withValues(
              alpha: FriendAssignmentTheme.occupationOpacity,
            ),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(OccupancyAreaPainter old) => true;
}

class AssignmentLinksPainter extends CustomPainter {
  AssignmentLinksPainter({required this.scene, required this.links})
    : super(repaint: scene);
  final Scene scene;
  final FriendAssignmentLinks links;

  @override
  void paint(Canvas canvas, Size size) {
    final camera = scene.camera;
    if (camera == null) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final destination in links.destinations) {
      if (!links.connectionKeys.contains(destination.key)) continue;
      final end = camera.projectToScreen(destination.position, size);
      if (end == null) continue;
      for (final occupant in destination.occupants) {
        final friend = occupant.friend;
        final body = scene.meshById('@friend/${friend.id}/body');
        final origin =
            body?.position ??
            Vector3(friend.position.dx, .15, -friend.position.dy);
        final start = camera.projectToScreen(origin, size);
        if (start == null ||
            !Rect.fromPoints(
              start,
              end,
            ).inflate(5).overlaps(Offset.zero & size)) {
          continue;
        }
        final delta = end - start;
        final length = delta.distance;
        if (!length.isFinite || length < 1) continue;
        final direction = delta / length;
        final normal = Offset(-direction.dy, direction.dx);
        // Shared assignments get slim parallel lines, each with its own color.
        for (final (index, slot) in occupant.slots.indexed) {
          final offset =
              normal * ((index - (occupant.slots.length - 1) / 2) * 4);
          final a = start + offset, b = end + offset;
          final ink = Paint()
            ..color = friendAssignmentTheme.color(
              slot,
              divisions: friend.daytimeCount,
            )
            ..strokeWidth = 1.2
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(a, b, ink);
          canvas.drawCircle(a, 2.5, ink);
          canvas.drawCircle(b, 2.5, ink);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant AssignmentLinksPainter oldDelegate) => true;
}
