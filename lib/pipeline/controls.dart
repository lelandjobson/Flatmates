import 'package:flutter/material.dart';
import 'model.dart';

IconData pipelineModuleIcon(ModuleKind kind) => switch (kind) {
  ModuleKind.paper => Icons.note_add_outlined,
  ModuleKind.cut => Icons.content_cut,
  ModuleKind.fold => Icons.flip,
  ModuleKind.craft => Icons.dashboard_outlined,
  ModuleKind.move => Icons.open_with,
  ModuleKind.rotate => Icons.rotate_right,
  ModuleKind.unfold => Icons.unfold_more,
};

/// Compact visible quantities with explanatory labels for touch and screen readers.
class PipelineQuantity extends StatelessWidget {
  const PipelineQuantity(
    this.icon,
    this.value,
    this.label, {
    super.key,
    this.color,
  });
  final IconData icon;
  final String value, label;
  final Color? color;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 6),
            Text(value, style: TextStyle(fontSize: 16, color: color)),
          ],
        ),
      ),
    ),
  );
}
