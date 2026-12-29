import '../ui/game/side_workspace.dart' show workspaceGradient;
import 'shop_inventory_tray.dart';
import 'store_exchange.dart';
import 'paper_cover_flow.dart';
import 'paper_swatch.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'price_tag.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import 'shop_catalog.dart';

class PaperShop extends StatefulWidget {
  const PaperShop({
    super.key,
    required this.world,
    required this.onClose,
    this.transparentBackground = false,
    this.initialCategory = PaperShopCategory.paper,
  });
  final RoomBuilderController world;
  final VoidCallback onClose;
  final bool transparentBackground;
  final PaperShopCategory initialCategory;

  @override
  State<PaperShop> createState() => _PaperShopState();
}

class _PaperShopState extends State<PaperShop> {
  late PaperShopCategory category = widget.initialCategory;
  String? purchased, error;
  final _tray = GlobalKey<ShopInventoryTrayState>();
  void _delivered(String id) => _tray.currentState?.receive(id);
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
    if (issue == null) {
      HapticFeedback.mediumImpact();
      _delivered(product.id);
    }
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
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: widget.transparentBackground
              ? null
              : workspaceGradient(const Color(0xff30263e)),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(
            fontFamily: 'Roboto',
            color: Colors.white,
            fontSize: 14,
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Center(
                        child: _Pill(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.toll,
                                size: 20,
                                color: ShopPriceTag.gold,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${economy.coins}',
                                key: const Key('shop-wallet'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (categories.length > 1)
                DefaultTabController(
                  key: ValueKey(categories.length),
                  length: categories.length,
                  initialIndex: categories.indexOf(category),
                  child: TabBar(
                    key: const Key('shop-category-tabs'),
                    labelColor: Colors.white,
                    unselectedLabelColor: Colors.white54,
                    indicatorColor: Colors.white70,
                    indicatorWeight: 2,
                    indicatorSize: TabBarIndicatorSize.label,
                    dividerColor: Colors.transparent,
                    onTap: (index) => setState(() {
                      category = categories[index];
                      confirmation?.cancel();
                      purchased = null;
                      error = null;
                    }),
                    tabs: [
                      for (final value in categories)
                        Tab(
                          key: ValueKey('shop-category-${value.name}'),
                          height: 40,
                          child: Tooltip(
                            message: categoryLabel(value),
                            child: Icon(switch (value) {
                              PaperShopCategory.paper => Icons.layers_outlined,
                              PaperShopCategory.supplies =>
                                Icons.inventory_2_outlined,
                            }, size: 23),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                key: const Key('shop-product-area'),
                child: StoreDropTarget(
                  key: const Key('shop-sell-drop-target'),
                  world: widget.world,
                  child: category == PaperShopCategory.paper
                      ? PaperCoverFlow(
                          world: widget.world,
                          onPurchased: _delivered,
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
                                      mainAxisExtent: (grid.maxHeight - 24)
                                          .clamp(132.0, 176.0),
                                      crossAxisSpacing: 10,
                                      mainAxisSpacing: 10,
                                    ),
                                itemCount: products.length,
                                itemBuilder: (context, index) {
                                  final product = products[index];
                                  final issue = widget.world.paperShopIssue(
                                    product.id,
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
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: icon(product),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    child: ShopPriceTag(
                                                      coins: product.price,
                                                      affordable:
                                                          economy.coins >=
                                                          product.price,
                                                    ),
                                                  ),
                                                  if (issue != null &&
                                                      issue !=
                                                          'Not enough coins')
                                                    Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Text(
                                                        issue,
                                                        key: ValueKey(
                                                          'shop-item-issue-${product.id}',
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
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
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: ShopInventoryTray(key: _tray, world: widget.world),
              ),
              if (error != 'Not enough coins' && error != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    error!,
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: child,
    ),
  );
}
