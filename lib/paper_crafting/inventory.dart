import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import '../ui/game/floating_game_content.dart';
import 'package:flutter/material.dart';
import '../room_builder/controller.dart';
import '../room_builder/ui_theme.dart';
import '../room_builder/presentation.dart' show roomAccent, roomBackground;
import 'catalog.dart';
import 'craft_icon.dart';
import 'paper_swatch.dart';

class StockDrag {
  const StockDrag(this.source, {this.item, this.paper});
  final String source;
  final CraftItem? item;
  final String? paper;
}

Future<void> transferStock(
  BuildContext context,
  RoomBuilderController world,
  StockDrag drag,
  String? target,
) async {
  if (drag.source == target) return;
  final step = drag.paper != null && target != null ? 10 : 1;
  int available() {
    final s = world.paper?.spaces[drag.source];
    if (s == null) return 0;
    return drag.paper == null
        ? s.inventory.count(drag.item!)
        : s.paper[drag.paper] ?? 0;
  }

  int capacity() => target == null || drag.paper != null
      ? available()
      : world.paper?.spaces[target]?.inventory.roomFor(drag.item!) ?? 0;
  final max = (math.min(available(), capacity()) ~/ step) * step;
  if (max < 1) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          step == 10 ? 'At least 10 sheets required' : 'No space available',
        ),
      ),
    );
    return;
  }
  var amount = step;
  final count = max == step && target != null
      ? step
      : await showDialog<int>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
              title: Icon(
                target == null ? Icons.delete_outline : Icons.swap_horiz,
                color: roomAccent,
              ),
              content: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Less',
                    onPressed: amount > step
                        ? () => update(() => amount -= step)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Text(
                    '$amount',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    tooltip: 'More',
                    onPressed: amount < max
                        ? () => update(() => amount += step)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                  TextButton(
                    onPressed: () => update(() => amount = max),
                    child: const Text('All'),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Cancel',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close),
                ),
                IconButton(
                  tooltip: 'Confirm',
                  onPressed: () => Navigator.pop(ctx, amount),
                  icon: const Icon(Icons.check),
                ),
              ],
            ),
          ),
        );
  if (count == null) return;
  final issue = world.editPaper((e) {
    final source = e.spaces[drag.source],
        destination = target == null ? null : e.spaces[target];
    if (source == null || (target != null && destination == null)) {
      return 'Inventory no longer exists';
    }
    if (drag.paper != null) {
      final color = drag.paper!;
      if ((source.paper[color] ?? 0) < count) {
        return 'Paper is no longer available';
      }
      source.paper[color] = source.paper[color]! - count;
      destination?.paper.update(color, (n) => n + count, ifAbsent: () => count);
    } else if (destination == null) {
      if (!source.inventory.take(drag.item!, count)) {
        return 'Items are no longer available';
      }
    } else if (source.inventory.transferTo(
          destination.inventory,
          drag.item!,
          count,
        ) ==
        0) {
      return 'Transfer no longer fits';
    }
    return null;
  });
  if (issue != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(issue)));
  }
}

const _stockTileSize = 48.0;

class _MouseStockDraggable extends Draggable<StockDrag> {
  const _MouseStockDraggable({
    required super.data,
    required super.feedback,
    required super.child,
    super.onDragStarted,
    super.onDragCompleted,
    super.onDraggableCanceled,
  }) : super(
         hitTestBehavior: HitTestBehavior.opaque,
         maxSimultaneousDrags: 1,
         dragAnchorStrategy: pointerDragAnchorStrategy,
       );

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      super.createRecognizer(onStart)
        ..supportedDevices = {PointerDeviceKind.mouse};
}

class _TouchStockDraggable extends LongPressDraggable<StockDrag> {
  const _TouchStockDraggable({
    required super.data,
    required super.feedback,
    required super.child,
    super.onDragStarted,
    super.onDragCompleted,
    super.onDraggableCanceled,
  }) : super(
         dragAnchorStrategy: pointerDragAnchorStrategy,
         delay: const Duration(milliseconds: 220),
         hitTestBehavior: HitTestBehavior.opaque,
         maxSimultaneousDrags: 1,
       );

  @override
  DelayedMultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      super.createRecognizer(onStart)
        ..supportedDevices = (PointerDeviceKind.values.toSet()
          ..remove(PointerDeviceKind.mouse));
}

/// Paper and crafts share one compact grid. Mouse drags start immediately;
/// touch holds start a drag so a swipe can still scroll the inventory.
class CraftInventoryGrid extends StatelessWidget {
  const CraftInventoryGrid({
    super.key,
    required this.world,
    required this.area,
    this.onWithdraw,
    this.onPaperWithdraw,
    this.onStockDragStarted,
    this.onStockDragEnd,
    this.worldDragActive,
    this.selectedItem,
    this.showSelectedName = false,
    this.columns = 4,
    this.visibleRows,
    this.scrollController,
    this.scrollPhysics,
    this.showScrollIndicator = false,
    this.deliveryId,
    this.deliverySerial = 0,
  });
  final RoomBuilderController world;
  final String area;
  final ValueChanged<CraftItem>? onWithdraw;
  final ValueChanged<String>? onPaperWithdraw;
  final ValueChanged<StockDrag>? onStockDragStarted;
  final VoidCallback? onStockDragEnd;
  final ValueListenable<bool>? worldDragActive;
  final CraftItem? selectedItem;
  final bool showSelectedName;
  final int columns;
  final int? visibleRows;
  final ScrollController? scrollController;
  final ScrollPhysics? scrollPhysics;
  final bool showScrollIndicator;
  final String? deliveryId;
  final int deliverySerial;

  static int occupiedSlots(CraftSpace space) => space.occupiedInventorySlots;

  Widget tile(Widget icon, int count, Color color, {bool selected = false}) =>
      Container(
        width: _stockTileSize - 2,
        height: _stockTileSize - 2,
        margin: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          color: Color.alphaBlend(color.withValues(alpha: .22), roomBackground),
          border: Border.all(
            color: selected ? roomAccent : Colors.white24,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Stack(
          children: [
            Center(child: icon),
            Positioned(
              right: 3,
              bottom: 1,
              child: Text(
                '$count',
                key: const ValueKey('stock-count'),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );

  Widget delivery(String id, Widget child) => Builder(
    builder: (context) => TweenAnimationBuilder<double>(
      key: ValueKey('$id/${deliveryId == id ? deliverySerial : 0}'),
      tween: Tween(begin: deliveryId == id ? 1.3 : 1, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 360),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: child,
    ),
  );

  Widget draggable(
    StockDrag drag,
    Widget child, {
    VoidCallback? onTap,
    String? label,
  }) {
    Widget feedback = Material(color: Colors.transparent, child: child);
    if (worldDragActive != null && drag.item != null) {
      feedback = ValueListenableBuilder<bool>(
        valueListenable: worldDragActive!,
        child: feedback,
        builder: (context, active, child) => TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: active ? 0 : 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          curve: Curves.easeInBack,
          child: child,
          builder: (context, scale, child) => Opacity(
            opacity: scale.clamp(0.0, 1.0),
            child: Transform.scale(scale: math.max(0, scale), child: child),
          ),
        ),
      );
    }
    feedback = Transform.translate(
      offset: const Offset(-_stockTileSize / 2, -_stockTileSize / 2),
      child: feedback,
    );
    return Tooltip(
      message: label ?? drag.paper ?? '',
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: _MouseStockDraggable(
          data: drag,
          feedback: feedback,
          onDragStarted: () => onStockDragStarted?.call(drag),
          onDragCompleted: onStockDragEnd,
          onDraggableCanceled: (_, _) => onStockDragEnd?.call(),
          child: _TouchStockDraggable(
            data: drag,
            feedback: feedback,
            onDragStarted: () => onStockDragStarted?.call(drag),
            onDragCompleted: onStockDragEnd,
            onDraggableCanceled: (_, _) => onStockDragEnd?.call(),
            child: InkWell(onTap: onTap, child: child),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final space = world.paper!.spaces[area];
    if (space == null) return const SizedBox.shrink();
    final tiles = <Widget>[
      for (final stack in [
        ...space.inventory.stacks,
        ...space.inventory.overflow,
      ])
        draggable(
          StockDrag(area, item: stack.item),
          delivery(
            'craft/${stack.item.key}',
            tile(
              SizedBox(
                width: 36,
                height: 36,
                child: CraftIcon(
                  kind: stack.item.kind,
                  colors: stack.item.colors,
                ),
              ),
              stack.count,
              paperColors[stack.item.colors.first]!,
              selected: selectedItem?.key == stack.item.key,
            ),
          ),
          label: stack.item.fullName,
          onTap: onWithdraw == null ? null : () => onWithdraw!(stack.item),
        ),
      for (final paper in space.paper.entries.where((p) => p.value > 0))
        KeyedSubtree(
          key: ValueKey('paper-${paper.key}'),
          child: draggable(
            StockDrag(area, paper: paper.key),
            delivery(
              'paper/${paper.key}',
              tile(
                SizedBox(
                  width: 30,
                  height: 30,
                  child: PaperSwatch(paper: paper.key),
                ),
                paper.value,
                paperColors[paper.key]!,
              ),
            ),
            onTap: onPaperWithdraw == null
                ? null
                : () => onPaperWithdraw!(paper.key),
          ),
        ),
    ];
    return DragTarget<StockDrag>(
      // Absorb returns to the source too, so they cannot fall through into
      // world/canvas placement beneath this inventory.
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (d) => transferStock(context, world, d.data, area),
      builder: (context, incoming, rejected) => LayoutBuilder(
        builder: (context, constraints) {
          final count = math.min(
            columns,
            math.max(1, ((constraints.maxWidth - 10) / _stockTileSize).floor()),
          );
          final rows = math.max(
            visibleRows ?? 1,
            (tiles.length / count).ceil(),
          );
          return Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              border: Border.all(
                color: incoming.any((d) => d?.source != area)
                    ? roomAccent
                    : Colors.transparent,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showSelectedName && selectedItem != null)
                  SizedBox(
                    height: 26,
                    child: Center(
                      child: FloatingGameContent(
                        child: Text(
                          selectedItem?.fullName ?? '',
                          key: const ValueKey('inventory-selected-name'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  key: const ValueKey('inventory-stock-body'),
                  height: (visibleRows ?? math.min(4, rows)) * _stockTileSize,
                  child: Scrollbar(
                    controller: scrollController,
                    thumbVisibility: showScrollIndicator,
                    thickness: 2,
                    radius: const Radius.circular(1),
                    child: SingleChildScrollView(
                      controller: scrollController,
                      physics: scrollPhysics,
                      key: const ValueKey('inventory-stock-scroll'),
                      child: Center(
                        child: SizedBox(
                          width: count * _stockTileSize,
                          child: Wrap(
                            children: [
                              ...tiles,
                              for (var i = tiles.length; i < rows * count; i++)
                                Container(
                                  width: _stockTileSize - 2,
                                  height: _stockTileSize - 2,
                                  margin: const EdgeInsets.all(1),
                                  decoration: BoxDecoration(
                                    color: roomBackground,
                                    border: Border.all(color: Colors.white10),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class WorldInventoryOverlay extends StatefulWidget {
  const WorldInventoryOverlay({
    super.key,
    required this.world,
    required this.anchors,
    required this.onPlace,
    this.onPreview,
    this.onPreviewEnd,
    this.onSelect,
    this.onStockDragStarted,
    this.onStockDragEnd,
    this.worldDragActive,
    this.availableBounds,
  });
  final RoomBuilderController world;
  final Map<String, Offset> anchors;
  final Rect? availableBounds;
  final void Function(StockDrag, Offset) onPlace;
  final void Function(StockDrag, Offset)? onPreview;
  final VoidCallback? onPreviewEnd;
  final ValueChanged<StockDrag>? onSelect;
  final ValueChanged<StockDrag>? onStockDragStarted;
  final VoidCallback? onStockDragEnd;
  final ValueListenable<bool>? worldDragActive;
  @override
  State<WorldInventoryOverlay> createState() => _WorldInventoryOverlayState();
}

class _WorldInventoryOverlayState extends State<WorldInventoryOverlay> {
  String? expanded;

  Widget inventory(String area) => CraftInventoryGrid(
    world: widget.world,
    area: area,
    onWithdraw: widget.onSelect == null
        ? null
        : (item) => widget.onSelect!(StockDrag(area, item: item)),
    selectedItem: widget.world.placementInventory == area
        ? widget.world.placementItem
        : null,
    showSelectedName: widget.onSelect != null,
    onStockDragStarted: widget.onStockDragStarted,
    onStockDragEnd: widget.onStockDragEnd,
    worldDragActive: widget.worldDragActive,
  );
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final bounds =
          widget.availableBounds ?? (Offset.zero & constraints.biggest);
      if (bounds.width < 48 || bounds.height < 48) {
        expanded = null;
        return const SizedBox.shrink();
      }
      final entries = widget.anchors.entries
          .where(
            (entry) =>
                widget.world.paper!.spaces.containsKey(entry.key) &&
                widget.world.entities.containsKey(entry.key) &&
                bounds.contains(entry.value),
          )
          .toList();
      if (!entries.any((entry) => entry.key == expanded)) expanded = null;
      final icons = <Widget>[];
      final occupied = <Rect>[
        Rect.fromLTWH(bounds.right - 48, bounds.top, 48, 48),
      ];
      final positions = <String, Rect>{};
      for (final entry in entries) {
        Rect at(Offset point) => Rect.fromLTWH(
          (point.dx - 24).clamp(bounds.left, bounds.right - 48),
          (point.dy - 24).clamp(bounds.top, bounds.bottom - 48),
          48,
          48,
        );
        var rect = at(entry.value);
        for (
          var attempt = 0;
          attempt < 24 && occupied.any((r) => r.overlaps(rect));
          attempt++
        ) {
          final col = attempt % 5 - 2, row = attempt ~/ 5 - 2;
          rect = at(entry.value + Offset(col * 50.0, row * 50.0));
        }
        if (occupied.any((r) => r.overlaps(rect))) continue;
        occupied.add(rect);
        positions[entry.key] = rect;
        icons.add(
          Positioned.fromRect(
            rect: rect,
            child: DragTarget<StockDrag>(
              onWillAcceptWithDetails: (_) => true,
              onAcceptWithDetails: (d) =>
                  transferStock(context, widget.world, d.data, entry.key),
              builder: (context, incoming, rejected) => IconButton.filledTonal(
                key: ValueKey('object-inventory-${entry.key}'),
                tooltip:
                    '${widget.world.entities[entry.key]!.item.label} inventory',
                isSelected: expanded == entry.key,
                color: incoming.isEmpty ? null : roomAccent,
                onPressed: () => setState(
                  () => expanded = expanded == entry.key ? null : entry.key,
                ),
                icon: const Icon(Icons.inventory_2_outlined, size: 24),
              ),
            ),
          ),
        );
      }
      Widget? panel;
      if (expanded case final area?) {
        final anchor = positions[area];
        if (anchor != null) {
          final style = widget.world.uiTheme[RoomPanelKind.card];
          final width = math.min(
            bounds.width,
            4 * _stockTileSize + 10 + style.padding * 2,
          );
          final columns = math.max(
            1,
            ((width - 10 - style.padding * 2) / _stockTileSize).floor(),
          );
          final rows = math.min(
            4,
            math.max(
              1,
              (CraftInventoryGrid.occupiedSlots(
                        widget.world.paper!.spaces[area]!,
                      ) /
                      columns)
                  .ceil(),
            ),
          );
          final nameHeight =
              widget.world.placementInventory == area &&
                  widget.world.placementItem != null
              ? 26
              : 0;
          final height = math.min(
            bounds.height,
            rows * _stockTileSize + 10 + 40 + nameHeight + style.padding * 2,
          );
          Rect candidate(double x, double y) => Rect.fromLTWH(
            x.clamp(bounds.left, bounds.right - width),
            y.clamp(bounds.top, bounds.bottom - height),
            width,
            height,
          );
          final options = [
            candidate(anchor.right + 6, anchor.top),
            candidate(anchor.left - width - 6, anchor.top),
            candidate(anchor.center.dx - width / 2, anchor.bottom + 6),
            candidate(anchor.center.dx - width / 2, anchor.top - height - 6),
          ];
          final rect = options.firstWhere(
            (r) => !occupied.any((o) => o.overlaps(r)),
            orElse: () => options.first,
          );
          panel = Positioned.fromRect(
            rect: rect,
            child: DragTarget<StockDrag>(
              onWillAcceptWithDetails: (_) => true,
              onAcceptWithDetails: (d) =>
                  transferStock(context, widget.world, d.data, area),
              builder: (context, incoming, rejected) => RoomUiPanel(
                key: ValueKey('object-inventory-panel-$area'),
                theme: widget.world.uiTheme,
                kind: RoomPanelKind.card,
                child: Column(
                  children: [
                    SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.world.entities[area]!.item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          IconButton(
                            key: ValueKey('close-object-inventory-$area'),
                            tooltip: 'Close inventory',
                            onPressed: () => setState(() => expanded = null),
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(child: inventory(area)),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
      }
      return DragTarget<StockDrag>(
        onWillAcceptWithDetails: (d) => d.data.item != null,
        onMove: (d) {
          final box = context.findRenderObject() as RenderBox;
          widget.onPreview?.call(d.data, box.globalToLocal(d.offset));
        },
        onLeave: (_) => widget.onPreviewEnd?.call(),
        onAcceptWithDetails: (d) {
          final box = context.findRenderObject() as RenderBox;
          widget.onPlace(d.data, box.globalToLocal(d.offset));
        },
        builder: (context, incoming, rejected) => Stack(
          children: [
            ...icons,
            ?panel,
            Positioned(
              left: bounds.right - 48,
              top: bounds.top,
              width: 48,
              height: 48,
              child: DragTarget<StockDrag>(
                onAcceptWithDetails: (d) =>
                    transferStock(context, widget.world, d.data, null),
                builder: (context, incoming, rejected) => Icon(
                  Icons.delete_outline,
                  size: 28,
                  color: incoming.isEmpty ? Colors.white54 : Colors.redAccent,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
