import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'craft_icon.dart';
import '../room_builder/presentation.dart' show roomAccent;
import 'catalog.dart';

String blueprintCategory(CraftDefinition d) => d.flat
    ? 'Rugs'
    : d.pattern
    ? 'Components'
    : 'Furniture';

/// Matching remains local, including small spelling mistakes in short names.
List<CraftDefinition> matchingBlueprints(Set<String> unlocked, String query) {
  final q = query.trim().toLowerCase();
  final all = craftDefinitions.values
      .where((d) => unlocked.contains(d.id))
      .toList();
  int distance(String a, String b) {
    var row = List.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final next = [i];
      for (var j = 1; j <= b.length; j++) {
        next.add(
          math.min(
            math.min(next[j - 1] + 1, row[j] + 1),
            row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
          ),
        );
      }
      row = next;
    }
    return row.last;
  }

  int rank(CraftDefinition d) {
    final name = d.label.toLowerCase();
    final short = d.shortName.toLowerCase();
    if (name == q || short == q) return 0;
    if (short.startsWith(q)) return 1;
    if (name.startsWith(q)) return 1;
    if (name.contains(q) || blueprintCategory(d).toLowerCase().contains(q)) {
      return 2;
    }
    return 3 +
        [name, ...name.split(' ')].map((w) => distance(q, w)).reduce(math.min);
  }

  if (q.isEmpty) return all;
  final result = all
      .where((d) => rank(d) <= 3 + (q.length >= 5 ? 2 : 1))
      .toList();
  result.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : a.label.compareTo(b.label);
  });
  return result;
}

class BlueprintDrag {
  const BlueprintDrag(this.definition);
  final String definition;
}

class BlueprintCatalog extends StatefulWidget {
  const BlueprintCatalog({
    super.key,
    required this.unlocked,
    required this.onSelected,
    this.selected,
    required this.height,
  });
  final Set<String> unlocked;
  final String? selected;
  final ValueChanged<String> onSelected;
  final double height;
  @override
  State<BlueprintCatalog> createState() => _BlueprintCatalogState();
}

class _BlueprintCatalogState extends State<BlueprintCatalog> {
  static const categories = ['Components', 'Furniture', 'Rugs'];
  static const icons = [
    Icons.extension_outlined,
    Icons.chair_outlined,
    Icons.grid_on_outlined,
  ];
  final search = TextEditingController();
  final categoriesController = PageController(
    initialPage: 300,
    viewportFraction: 1 / 3,
  );
  int category = 0, itemPage = 0;
  @override
  void dispose() {
    search.dispose();
    categoriesController.dispose();
    super.dispose();
  }

  Widget tile(CraftDefinition d) => Tooltip(
    message: d.fullName,
    child: Semantics(
      label: d.fullName,
      selected: widget.selected == d.id,
      child: Draggable<BlueprintDrag>(
        data: BlueprintDrag(d.id),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        maxSimultaneousDrags: 1,
        onDragStarted: () => FocusScope.of(context).unfocus(),
        feedback: Material(
          color: Colors.transparent,
          child: SizedBox(
            width: 56,
            height: 44,
            child: CraftIcon(kind: d.id, blueprint: true),
          ),
        ),
        childWhenDragging: Opacity(opacity: .3, child: itemButton(d)),
        child: itemButton(d),
      ),
    ),
  );

  Widget itemButton(CraftDefinition d) => InkWell(
    key: ValueKey('blueprint-${d.id}'),
    borderRadius: BorderRadius.circular(7),
    onTap: () {
      FocusScope.of(context).unfocus();
      widget.onSelected(d.id);
    },
    child: Container(
      width: 56,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color:
            (widget.selected == d.id
                    ? const Color(0xff45635e)
                    : const Color(0xff30363d))
                .withValues(alpha: .85),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: widget.selected == d.id ? roomAccent : Colors.white24,
        ),
      ),
      child: CraftIcon(kind: d.id, blueprint: true),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final searching = search.text.trim().isNotEmpty;
    final results = matchingBlueprints(widget.unlocked, search.text)
        .where((d) => searching || blueprintCategory(d) == categories[category])
        .toList();
    return SizedBox(
      height: widget.height,
      child: Column(
        children: [
          SizedBox(
            height: 34,
            child: TextField(
              key: const Key('blueprint-search'),
              controller: search,
              textAlign: TextAlign.center,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 12),
              onChanged: (_) => setState(() => itemPage = 0),
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search blueprints',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 28),
                prefixIcon: const Icon(Icons.search, size: 16),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => setState(() {
                          search.clear();
                          itemPage = 0;
                        }),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = math.max(
                  1,
                  ((constraints.maxWidth - 40) / 60).floor(),
                );
                final pageCount = math.max(1, (results.length / count).ceil());
                final page = itemPage.clamp(0, pageCount - 1);
                Widget caret(bool next) => SizedBox(
                  width: 20,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    tooltip: next ? 'Next blueprints' : 'Previous blueprints',
                    onPressed: (next ? page + 1 < pageCount : page > 0)
                        ? () =>
                              setState(() => itemPage = page + (next ? 1 : -1))
                        : null,
                    icon: Icon(next ? Icons.chevron_right : Icons.chevron_left),
                  ),
                );
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (pageCount > 1) caret(false),
                    Expanded(
                      child: results.isEmpty
                          ? const Center(
                              child: Text(
                                'No matches',
                                style: TextStyle(fontSize: 12),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (final d
                                    in results.skip(page * count).take(count))
                                  Flexible(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: tile(d),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    if (pageCount > 1) caret(true),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 32,
            width: 180,
            child: PageView.builder(
              key: const Key('blueprint-categories'),
              controller: categoriesController,
              onPageChanged: (i) => setState(() {
                category = i % 3;
                itemPage = 0;
                search.clear();
              }),
              itemBuilder: (_, i) {
                final index = i % 3;
                final active = index == category;
                return Tooltip(
                  message: categories[index],
                  child: Semantics(
                    selected: active,
                    label: categories[index],
                    child: InkWell(
                      key: ValueKey('blueprint-category-$i'),
                      onTap: () {
                        FocusScope.of(context).unfocus();
                        categoriesController.animateToPage(
                          i,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                        );
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: active ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          icons[index],
                          size: active ? 21 : 17,
                          shadows: const [],
                          color: active ? Colors.black87 : Colors.white54,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
