import 'paper_cover_flow.dart';
import 'paper_swatch.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import 'library.dart';
import 'shop_catalog.dart';

class PaperShop extends StatefulWidget {
  const PaperShop({
    super.key,
    required this.world,
    required this.onClose,
    this.initialCategory = PaperShopCategory.paper,
    this.initialCraft,
  });
  final RoomBuilderController world;
  final VoidCallback onClose;
  final PaperShopCategory initialCategory;
  final String? initialCraft;

  @override
  State<PaperShop> createState() => _PaperShopState();
}

class _PaperShopState extends State<PaperShop> {
  late PaperShopCategory category = widget.initialCategory;
  String? purchased, error;
  Timer? confirmation;

  @override
  void dispose() {
    confirmation?.cancel();
    super.dispose();
  }

  void buy(PaperShopItem product) {
    final issue = widget.world.buyShopItem(product.id);
    confirmation?.cancel();
    setState(() {
      error = issue;
      purchased = issue == null ? product.id : null;
      if (issue == null && category == PaperShopCategory.supplies) {
        category = PaperShopCategory.paper;
      }
    });
    if (issue == null) HapticFeedback.lightImpact();
    confirmation = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          purchased = null;
          error = null;
        });
      }
    });
  }

  String categoryLabel(PaperShopCategory value) => switch (value) {
    PaperShopCategory.paper => 'Paper',
    PaperShopCategory.library => 'Library',
    PaperShopCategory.supplies => 'Supplies',
  };

  Widget icon(PaperShopItem product) => switch (product.category) {
    PaperShopCategory.paper => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      child: Center(
        child: AspectRatio(
          aspectRatio: 1,
          child: PaperSwatch(
            key: ValueKey('shop-paper-swatch-${product.product}'),
            paper: product.product,
          ),
        ),
      ),
    ),
    PaperShopCategory.library => Padding(
      padding: const EdgeInsets.all(6),
      child: const Icon(Icons.menu_book),
    ),
    PaperShopCategory.supplies => const Icon(
      Icons.inventory_2_outlined,
      size: 42,
    ),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.world,
    builder: (context, _) {
      final economy = widget.world.paper;
      if (economy == null) return const SizedBox.shrink();
      final categories = [
        PaperShopCategory.paper,
        PaperShopCategory.library,
        if (paperShopItems['supplies']!.available(
          economy,
          housedFriends: widget.world.hasHousedFriends,
        ))
          PaperShopCategory.supplies,
      ];
      if (!categories.contains(category)) category = PaperShopCategory.paper;
      final products = paperShopItems.values
          .where((p) => p.category == category)
          .toList();
      return ColoredBox(
        color: const Color(0xff252b3e),
        child: DefaultTextStyle(
          style: const TextStyle(
            fontFamily: 'Roboto',
            color: Colors.white,
            fontSize: 14,
          ),
          child: Column(
            children: [
              LayoutBuilder(
                builder: (context, bounds) {
                  final compact = bounds.maxWidth < 420;
                  final balances = Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      _Pill(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.toll,
                              color: Color(0xffe6c65a),
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${economy.coins}',
                              key: const Key('shop-wallet'),
                            ),
                          ],
                        ),
                      ),
                      _Pill(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              category == PaperShopCategory.library
                                  ? Icons.bolt
                                  : Icons.inventory_2_outlined,
                              size: 18,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              category == PaperShopCategory.library
                                  ? '${economy.readingEnergy.ceil()}/100'
                                  : '${economy.personal.occupiedInventorySlots}/${economy.personal.inventory.capacity}',
                              key: ValueKey(
                                category == PaperShopCategory.library
                                    ? 'library-energy'
                                    : 'shop-inventory-space',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            IconButton(
                              key: const Key('shop-close'),
                              tooltip: 'Close store',
                              onPressed: widget.onClose,
                              icon: const Icon(
                                Icons.close,
                                color: Colors.white,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                categoryLabel(category),
                                key: const Key('shop-category-title'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (compact)
                              const SizedBox(width: 48)
                            else
                              Flexible(child: balances),
                          ],
                        ),
                        if (compact) balances,
                      ],
                    ),
                  );
                },
              ),
              LayoutBuilder(
                builder: (context, bounds) {
                  var tabWidth = 76.0;
                  for (final value in categories) {
                    final text = TextPainter(
                      text: TextSpan(
                        text: categoryLabel(value),
                        style: const TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                    )..layout();
                    if (text.width + 18 > tabWidth) tabWidth = text.width + 18;
                    text.dispose();
                  }
                  final scrollable =
                      bounds.maxWidth < categories.length * tabWidth;
                  return DefaultTabController(
                    key: ValueKey(categories.length),
                    length: categories.length,
                    initialIndex: categories.indexOf(category),
                    animationDuration: const Duration(milliseconds: 180),
                    child: TabBar(
                      key: const Key('shop-category-tabs'),
                      isScrollable: scrollable,
                      tabAlignment: scrollable
                          ? TabAlignment.center
                          : TabAlignment.fill,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                      labelColor: Colors.white,
                      unselectedLabelColor: Colors.white54,
                      labelStyle: const TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      indicatorColor: Colors.white,
                      indicatorWeight: 3,
                      indicatorSize: TabBarIndicatorSize.tab,
                      dividerColor: Colors.white12,
                      overlayColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                      onTap: (index) => setState(() {
                        category = categories[index];
                        error = null;
                      }),
                      tabs: [
                        for (final value in categories)
                          Tab(
                            key: ValueKey('shop-category-${value.name}'),
                            height: 48,
                            child: Text(categoryLabel(value), maxLines: 1),
                          ),
                      ],
                    ),
                  );
                },
              ),
              Expanded(
                child: category == PaperShopCategory.paper
                    ? PaperCoverFlow(world: widget.world)
                    : category == PaperShopCategory.library
                    ? CraftLibrary(
                        world: widget.world,
                        initialCraft: widget.initialCraft,
                      )
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: LayoutBuilder(
                            builder: (context, grid) => GridView.builder(
                              key: ValueKey('shop-products-${category.name}'),
                              padding: const EdgeInsets.all(12),
                              gridDelegate:
                                  SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 150,
                                    mainAxisExtent: (grid.maxHeight - 24).clamp(
                                      132.0,
                                      176.0,
                                    ),
                                    crossAxisSpacing: 10,
                                    mainAxisSpacing: 10,
                                  ),
                              itemCount: products.length,
                              itemBuilder: (context, index) {
                                final product = products[index];
                                final issue = widget.world.paperShopIssue(
                                  product.id,
                                );
                                final owned =
                                    product.category ==
                                        PaperShopCategory.library &&
                                    economy.ownedBooks.contains(
                                      product.product,
                                    );
                                final price =
                                    '${product.price} ${product.price == 1 ? 'coin' : 'coins'}';
                                return Semantics(
                                  label: 'Buy ${product.label}, $price',
                                  button: true,
                                  enabled: issue == null,
                                  child: Tooltip(
                                    message: issue ?? product.label,
                                    child: Material(
                                      type: MaterialType.transparency,
                                      child: InkWell(
                                        key: ValueKey(
                                          'shop-item-${product.id}',
                                        ),
                                        overlayColor:
                                            const WidgetStatePropertyAll(
                                              Colors.transparent,
                                            ),
                                        onTap: issue == null
                                            ? () => buy(product)
                                            : null,
                                        child: Opacity(
                                          opacity: issue == null ? 1 : .45,
                                          child: Padding(
                                            padding: const EdgeInsets.all(8),
                                            child: Column(
                                              children: [
                                                Text(
                                                  product.label,
                                                  key: ValueKey(
                                                    'shop-item-title-${product.id}',
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                Expanded(child: icon(product)),
                                                const SizedBox(height: 3),
                                                Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: Text(
                                                    owned ? 'Owned' : price,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: Colors.white70,
                                                    ),
                                                  ),
                                                ),
                                                if (issue != null && !owned)
                                                  Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    child: Text(
                                                      issue,
                                                      key: ValueKey(
                                                        'shop-item-issue-${product.id}',
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        color: Color(
                                                          0xffffaaa5,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
              ),
              if (error case final message?)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    message,
                    key: const Key('shop-error'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xffffaaa5)),
                  ),
                )
              else if (purchased != null)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Row(
                    key: Key('shop-purchased'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: Color(0xff9ead8c),
                        size: 18,
                      ),
                      SizedBox(width: 6),
                      Text('Purchased'),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white10,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: child,
    ),
  );
}
