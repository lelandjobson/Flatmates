import 'package:flutter/material.dart';
import 'paper_swatch_picker.dart';
export 'construction_material_wheel.dart';
import 'construction.dart';
import 'stroke_preview.dart';

class ConstructionToolbar extends StatelessWidget {
  const ConstructionToolbar({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.paper,
    required this.onPaper,
    this.entityName,
    this.paperOrder = ConstructionPaper.values,
    this.stock,
    this.price,
    this.onBuy,
    this.drawingMode = DrawingMode.gridStick,
    this.onDrawingMode,
  });
  final DrawingMode drawingMode;
  final ValueChanged<DrawingMode>? onDrawingMode;
  final ConstructionTool? selected;
  final ValueChanged<ConstructionTool> onSelect;
  final List<ConstructionPaper> paperOrder;
  final ConstructionPaper paper;
  final ValueChanged<ConstructionPaper> onPaper;
  final String? entityName;
  final int? stock, price;
  final VoidCallback? onBuy;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (entityName != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xdd202020),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                entityName!,
                key: const ValueKey('construction-entity-name'),
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ),
      AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        transitionBuilder: (child, animation) => SizeTransition(
          axis: Axis.horizontal,
          alignment: Alignment.center,
          sizeFactor: animation,
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: selected == ConstructionTool.paper
            ? Padding(
                key: const ValueKey('paper-palette'),
                padding: const EdgeInsets.only(bottom: 6),
                child: PaperSwatchPicker(
                  papers: paperOrder,
                  selected: paper,
                  onSelected: onPaper,
                  stock: stock,
                  price: price,
                  onBuy: onBuy,
                ),
              )
            : const SizedBox.shrink(key: ValueKey('no-paper-palette')),
      ),
      Material(
        color: const Color(0xdd202020),
        borderRadius: BorderRadius.circular(18),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (onDrawingMode != null)
              PopupMenuButton<DrawingMode>(
                key: const ValueKey('drawing-mode'),
                tooltip: drawingMode.label,
                initialValue: drawingMode,
                onSelected: onDrawingMode,
                icon: Icon(
                  drawingMode == DrawingMode.gridStick
                      ? Icons.grid_4x4
                      : Icons.polyline,
                  color: Colors.white,
                ),
                itemBuilder: (_) => [
                  for (final mode in DrawingMode.values)
                    PopupMenuItem(value: mode, child: Text(mode.label)),
                ],
              ),
            for (final tool in ConstructionTool.values)
              Padding(
                padding: const EdgeInsets.all(2),
                child: IconButton(
                  key: ValueKey('construction-${tool.name}'),
                  tooltip: switch (tool) {
                    ConstructionTool.pencil => 'Pencil',
                    ConstructionTool.volume => 'Volume',
                    ConstructionTool.paper => 'Paper',
                    ConstructionTool.scissors => 'Scissors',
                    ConstructionTool.fold => 'Fold',
                  },
                  isSelected: selected == tool,
                  style: IconButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: selected == tool
                        ? const Color(0xff586a51)
                        : Colors.transparent,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => onSelect(tool),
                  icon: Icon(switch (tool) {
                    ConstructionTool.pencil => Icons.edit,
                    ConstructionTool.volume => Icons.view_in_ar,
                    ConstructionTool.paper => Icons.layers,
                    ConstructionTool.scissors => Icons.content_cut,
                    ConstructionTool.fold => Icons.flip,
                  }),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// Five visible slots; short material lists have finite ends.
