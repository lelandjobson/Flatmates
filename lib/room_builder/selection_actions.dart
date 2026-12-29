import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'ui_theme.dart';

/// Fixed-size actions stay centered on the entity's projected world center.
class RoomSelectionActions extends StatelessWidget {
  const RoomSelectionActions({
    super.key,
    required this.bounds,
    required this.center,
    required this.availableBounds,
    required this.onMove,
    required this.moveActive,
    required this.style,
    this.onDelete,
    this.onRotate,
    this.onMoveStart,
    this.onMoveUpdate,
    this.onMoveEnd,
    this.onMoveCancel,
    this.menuKey,
    this.thought,
  });

  static const radialDistance = 56.0;
  static const buttonSize = 44.0;
  final Offset center;
  final Rect bounds, availableBounds;
  final VoidCallback? onMove, onDelete, onRotate;
  final bool moveActive;
  final RoomPanelStyle style;
  final VoidCallback? onMoveEnd, onMoveCancel;
  final ValueChanged<Offset>? onMoveStart, onMoveUpdate;
  final Key? menuKey;
  final Widget? thought;

  @override
  Widget build(BuildContext context) {
    const size = buttonSize, half = size / 2;
    final safe = availableBounds;
    if (safe.width < size || safe.height < size || !safe.overlaps(bounds)) {
      return const SizedBox.shrink();
    }
    // The anchor follows the entity; offsets never resize or slide within its
    // projected bounds. Move keeps its offset when it is the only action.
    final moveAt = center - const Offset(0, radialDistance);
    final rotateAt = center + const Offset(radialDistance, 0);
    final deleteAt = center + const Offset(0, radialDistance);
    final points = [
      moveAt,
      if (onRotate != null) rotateAt,
      if (onDelete != null) deleteAt,
    ];
    final menu = points
        .map((p) => Rect.fromCenter(center: p, width: size, height: size))
        .reduce((a, b) => a.expandToInclude(b));
    Widget action(
      String key,
      String label,
      IconData icon,
      VoidCallback? onTap,
      Color color,
    ) => SizedBox(
      width: buttonSize,
      height: buttonSize,
      child: IconButton(
        key: ValueKey(key),
        tooltip: label,
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: style.color.withValues(alpha: style.opacity),
          disabledBackgroundColor: style.color.withValues(alpha: style.opacity),
          foregroundColor: color,
          elevation: style.shadow * 8,
          shadowColor: Colors.black.withValues(alpha: .5),
          disabledForegroundColor: style.foreground.withValues(alpha: .38),
          shape: CircleBorder(
            side: BorderSide(
              color: Colors.white.withValues(alpha: .24 * style.bevel),
            ),
          ),
          padding: EdgeInsets.all(style.padding),
          minimumSize: const Size.square(buttonSize),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: Icon(icon, size: 24, semanticLabel: label),
      ),
    );
    Widget position(Offset center, Widget child) => Positioned(
      left: center.dx - half - menu.left,
      top: center.dy - half - menu.top,
      width: size,
      height: size,
      child: child,
    );
    final actions = Material(
      key: const Key('selection-actions'),
      type: MaterialType.transparency,
      child: Stack(
        key: menuKey,
        children: [
          position(
            moveAt,
            Listener(
              // Accepted drag recognizers can report an end on cancellation.
              // Roll back at the pointer layer before that end can commit.
              onPointerCancel: (_) => onMoveCancel?.call(),
              child: GestureDetector(
                onPanStart: onMoveStart == null
                    ? null
                    : (d) => onMoveStart!(d.globalPosition),
                onPanUpdate: onMoveUpdate == null
                    ? null
                    : (d) => onMoveUpdate!(d.globalPosition),
                onPanEnd: onMoveEnd == null ? null : (_) => onMoveEnd!(),
                onPanCancel: onMoveCancel,
                child: action(
                  'selection-move',
                  'Move',
                  Icons.open_with,
                  onMove,
                  style.foreground,
                ),
              ),
            ),
          ),
          if (onRotate != null)
            position(
              rotateAt,
              action(
                'selection-rotate',
                'Rotate',
                Icons.rotate_right,
                onRotate,
                style.foreground,
              ),
            ),
          if (onDelete != null)
            position(
              deleteAt,
              action(
                'selection-delete',
                'Delete',
                Icons.delete_outline,
                onDelete,
                style.foreground,
              ),
            ),
        ],
      ),
    );
    return IgnorePointer(
      ignoring: moveActive,
      child: Opacity(
        opacity: moveActive ? 0 : 1,
        child: Stack(
          children: [
            Positioned.fromRect(rect: menu, child: actions),
            if (thought != null)
              Positioned(
                left: (moveAt.dx + half + 8).clamp(
                  safe.left,
                  math.max(safe.left, safe.right - 58),
                ),
                top: (moveAt.dy - 10).clamp(
                  safe.top,
                  math.max(safe.top, safe.bottom - 52),
                ),
                child: thought!,
              ),
          ],
        ),
      ),
    );
  }
}
