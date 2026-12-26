import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'model.dart';
import 'presentation.dart';

class RoomCatalog extends StatefulWidget {
  const RoomCatalog({
    super.key,
    required this.selected,
    required this.stock,
    required this.onSelected,
    required this.onBlueprint,
    this.architectureOnly = false,
    this.singleRow = false,
  });

  /// Keep the category pager available for future catalogs.
  final bool singleRow;
  final bool architectureOnly;
  final RoomItem selected;
  final Map<RoomItem, int> stock;
  final ValueChanged<RoomItem> onSelected;
  final ValueChanged<RoomItem> onBlueprint;
  @override
  State<RoomCatalog> createState() => _RoomCatalogState();
}

class _RoomCatalogState extends State<RoomCatalog> {
  Iterable<RoomItem> get catalogItems => RoomItem.buildable.where(
    (i) =>
        i != RoomItem.window &&
        (widget.architectureOnly
            ? i.category < 2
            : i != RoomItem.floor &&
                  (i.category < 2 ||
                      [
                        RoomItem.desk,
                        RoomItem.chair,
                        RoomItem.bed,
                        RoomItem.pillow,
                      ].contains(i))),
  );
  static const rowHeight = 64.0, titleHeight = 24.0;
  static const labelGap = 8.0, itemLabelHeight = 20.0;
  late final categories =
      (catalogItems
          .where((i) => !widget.architectureOnly || i.category < 2)
          .map((i) => i.category)
          .toSet()
          .toList()
        ..sort());
  late final PageController vertical;
  late int rowPage;
  final columnsByCategory = <int, int>{};
  int columnAt(int row) =>
      columnsByCategory[categories[row % categories.length]] ?? 0;
  RoomItem? emitted;
  bool get wraps => categories.length > 1;
  List<RoomItem> itemsAt(int row) => catalogItems
      .where(
        (i) =>
            i.category == categories[row % categories.length] &&
            (!widget.architectureOnly || i.category < 2),
      )
      .toList();

  @override
  void initState() {
    super.initState();
    final category = categories.indexOf(widget.selected.category);
    rowPage = (wraps ? categories.length * 1000 : 0) + category;
    columnsByCategory[widget.selected.category] = itemsAt(
      category,
    ).indexOf(widget.selected);
    vertical = PageController(initialPage: rowPage, keepPage: false);
  }

  void emit(RoomItem item) {
    emitted = item;
    if (item != widget.selected) {
      widget.onSelected(item);
    }
  }

  void chooseRow(int page) {
    // Each vertical page contains exactly one category row.
    final actual = wraps ? page : page.clamp(0, categories.length - 1);
    setState(() => rowPage = actual);
    final items = itemsAt(actual);
    emit(items[columnAt(actual).clamp(0, items.length - 1)]);
  }

  void chooseItem(int page, RoomItem item) {
    setState(() {
      columnsByCategory[item.category] = itemsAt(page).indexOf(item);
      rowPage = page;
    });
    emit(item);
    alignRow(page);
  }

  void alignRow(int page) {
    if (!vertical.hasClients || (vertical.page! - page).abs() < .001) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      vertical.jumpToPage(page);
    } else {
      vertical.animateToPage(
        page,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void didUpdateWidget(RoomCatalog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected && widget.selected != emitted) {
      columnsByCategory[widget.selected.category] = itemsAt(
        categories.indexOf(widget.selected.category),
      ).indexOf(widget.selected);
      final category = categories.indexOf(widget.selected.category);
      // Pick the nearest occurrence of an externally selected category.
      final current = vertical.hasClients ? vertical.page!.round() : rowPage;
      final options = wraps
          ? [
              for (final delta in [-1, 0, 1])
                (current ~/ categories.length + delta) * categories.length +
                    category,
            ]
          : [category];
      options.sort(
        (a, b) => (a - current).abs().compareTo((b - current).abs()),
      );
      rowPage = options.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) alignRow(rowPage);
      });
    }
    emitted = null;
  }

  @override
  void dispose() {
    vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final available = constraints.maxWidth;
      final fit = (available / 44).floor().clamp(1, 7);
      final columns = fit.isEven ? fit - 1 : fit;
      if (widget.singleRow) {
        return SizedBox(
          key: const Key('room-catalog'),
          height: itemLabelHeight + rowHeight,
          child: Column(
            children: [
              SizedBox(
                height: itemLabelHeight,
                child: Center(
                  child: Text(
                    widget.selected.label,
                    key: const Key('catalog-selected-item-title'),
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              SizedBox(
                key: const Key('catalog-rows'),
                height: rowHeight,
                child: Row(
                  children: [
                    Expanded(
                      child: _CatalogRow(
                        items: catalogItems.toList(),
                        selected: widget.selected,
                        active: true,
                        columns: columns,
                        stock: widget.stock,
                        onSelected: emit,
                        onBlueprint: widget.onBlueprint,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }
      return SizedBox(
        key: const Key('room-catalog'),
        height: rowHeight + titleHeight + labelGap + itemLabelHeight,
        child: Column(
          children: [
            SizedBox(
              height: titleHeight,
              child: Center(
                child: Text(
                  itemsAt(rowPage).first.categoryLabel.toUpperCase(),
                  key: const Key('catalog-category-title'),
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(height: labelGap),
            SizedBox(
              height: itemLabelHeight,
              child: Center(
                child: Text(
                  widget.selected.label,
                  key: const Key('catalog-selected-item-title'),
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            SizedBox(
              height: rowHeight,
              child: PageView.builder(
                key: const Key('catalog-rows'),
                controller: vertical,
                scrollDirection: Axis.vertical,
                itemCount: wraps ? null : categories.length,
                onPageChanged: chooseRow,
                itemBuilder: (context, page) {
                  final items = itemsAt(page);
                  return _CatalogRow(
                    key: ValueKey('category-page-$page'),
                    items: items,
                    selected: items[columnAt(page).clamp(0, items.length - 1)],
                    active: page == rowPage,
                    columns: columns,
                    stock: widget.stock,
                    onSelected: (item) => chooseItem(page, item),
                    onBlueprint: widget.onBlueprint,
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _CatalogRow extends StatefulWidget {
  const _CatalogRow({
    super.key,
    required this.items,
    required this.selected,
    required this.active,
    required this.columns,
    required this.stock,
    required this.onSelected,
    required this.onBlueprint,
  });
  final List<RoomItem> items;
  final RoomItem selected;
  final bool active;
  final int columns;
  final Map<RoomItem, int> stock;
  final ValueChanged<RoomItem> onSelected;
  final ValueChanged<RoomItem> onBlueprint;
  @override
  State<_CatalogRow> createState() => _CatalogRowState();
}

class _CatalogRowState extends State<_CatalogRow> {
  late PageController pages = makePages();
  RoomItem? localSelection;
  bool syncing = false;
  PageController makePages() => PageController(
    keepPage: false,
    viewportFraction: 1 / widget.columns,
    initialPage:
        (wraps ? widget.items.length * 1000 : 0) +
        widget.items.indexOf(widget.selected),
  );
  @override
  void didUpdateWidget(_CatalogRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.columns != widget.columns) {
      final old = pages;
      pages = makePages();
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    } else if (oldWidget.selected != widget.selected &&
        widget.selected != localSelection) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !pages.hasClients) return;
        final index = widget.items.indexOf(widget.selected);
        final current = pages.page!.round();
        final target = wraps
            ? current - current % widget.items.length + index
            : index;
        syncing = true;
        pages.jumpToPage(target);
        syncing = false;
      });
    }
    localSelection = null;
  }

  bool get wraps => widget.items.length > widget.columns;
  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void select(int index) {
    if (MediaQuery.disableAnimationsOf(context)) {
      pages.jumpToPage(index);
    } else {
      pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
    localSelection = widget.items[index % widget.items.length];
    widget.onSelected(localSelection!);
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    controller: pages,
    itemCount: wraps ? null : widget.items.length,
    onPageChanged: (i) {
      final item = widget.items[i % widget.items.length];
      if (!syncing && item != widget.selected) {
        localSelection = item;
        widget.onSelected(item);
      }
    },
    itemBuilder: (_, i) {
      final item = widget.items[i % widget.items.length];
      return _CatalogItem(
        item: item,
        count: widget.stock[item]!,
        active: widget.active && widget.selected == item,
        onTap: () => select(i),
        onBlueprint: () => widget.onBlueprint(item),
      );
    },
  );
}

class _CatalogItem extends StatefulWidget {
  const _CatalogItem({
    required this.item,
    required this.count,
    required this.active,
    required this.onTap,
    required this.onBlueprint,
  });
  final RoomItem item;
  final int count;
  final bool active;
  final VoidCallback onTap, onBlueprint;
  @override
  State<_CatalogItem> createState() => _CatalogItemState();
}

class _CatalogItemState extends State<_CatalogItem> {
  Color get categoryShade => switch (widget.item.category) {
    0 => const Color(0xff282c29), // volumes: muted sage gray
    1 => const Color(0xff262b30), // architecture: cool slate gray
    2 => const Color(0xff302b27), // furniture: warm paper gray
    _ => roomBackground,
  };
  bool held = false;
  Future<void> open() async {
    setState(() => held = true);
    HapticFeedback.mediumImpact();
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Future<void>.delayed(const Duration(milliseconds: 110));
    }
    if (!mounted) return;
    widget.onBlueprint();
    setState(() => held = false);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.item.label,
    value: '${widget.count}',
    selected: widget.active,
    button: true,
    onLongPress: open,
    child: Tooltip(
      message: widget.item.label,
      triggerMode: TooltipTriggerMode.manual,
      child: GestureDetector(
        key: ValueKey('catalog-${widget.item.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: open,
        child: AnimatedScale(
          scale: held ? 1.08 : 1,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 100),
          child: Container(
            margin: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: widget.active
                  ? Color.alphaBlend(
                      roomAccent.withValues(alpha: .16),
                      categoryShade,
                    )
                  : categoryShade,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: widget.active ? roomAccent : Colors.white12,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  widget.item.icon,
                  size: 23,
                  color: widget.active ? roomAccent : Colors.white60,
                ),
                Text(
                  '${widget.count}',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
