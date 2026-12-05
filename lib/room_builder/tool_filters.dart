import 'package:flutter/material.dart';
import 'selection.dart';

/// Independent target categories; compact controls with accessible labels.
class RoomToolFilters extends StatelessWidget {
  const RoomToolFilters({
    super.key,
    required this.available,
    required this.enabled,
    required this.onToggle,
  });
  final List<SelectionKind> available;
  final Set<SelectionKind> enabled;
  final ValueChanged<SelectionKind>? onToggle;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      for (final kind in available)
        Semantics(
          toggled: enabled.contains(kind),
          child: IconButton(
            key: ValueKey('filter-${kind.name}'),
            tooltip: switch (kind) {
              SelectionKind.friend => 'Affect friends',
              SelectionKind.object => 'Affect furniture',
              SelectionKind.room || SelectionKind.volume => 'Affect rooms',
            },
            isSelected: enabled.contains(kind),
            color: enabled.contains(kind) ? selectionSilver : Colors.white30,
            onPressed: onToggle == null ? null : () => onToggle!(kind),
            icon: Icon(switch (kind) {
              SelectionKind.friend => Icons.face_outlined,
              SelectionKind.object => Icons.chair_outlined,
              SelectionKind.room ||
              SelectionKind.volume => Icons.meeting_room_outlined,
            }, size: 20),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: const EdgeInsets.all(10),
          ),
        ),
    ],
  );
}
