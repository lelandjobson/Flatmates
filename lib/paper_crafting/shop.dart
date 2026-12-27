import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import 'catalog.dart';
import 'craft_icon.dart';
import 'shop_catalog.dart';

class PaperShop extends StatefulWidget {
  const PaperShop({
    super.key,
    required this.world,
    required this.cart,
    required this.onClose,
  });
  final RoomBuilderController world;
  final PaperShopCart cart;
  final VoidCallback onClose;

  @override
  State<PaperShop> createState() => _PaperShopState();
}

class _PaperShopState extends State<PaperShop> {
  PaperShopCategory? category = PaperShopCategory.paper;
  String? selected, error;
  bool purchased = false;
  Timer? confirmation, tapWindow;
  String? lastTapped;
  @override
  void dispose() {
    confirmation?.cancel();
    tapWindow?.cancel();
    super.dispose();
  }

  PaperShopItem? get item => paperShopItems[selected];
  int get quantity => widget.cart.quantities[selected] ?? 0;

  void resetTap() {
    tapWindow?.cancel();
    lastTapped = null;
  }

  void remove(String id) => setState(() {
    resetTap();
    widget.cart.setQuantity(id, 0);
    if (selected == id) selected = null;
    error = null;
    purchased = false;
  });

  void select(PaperShopItem value) {
    if (lastTapped == value.id && tapWindow?.isActive == true) {
      remove(value.id);
      return;
    }
    setState(() {
      resetTap();
      selected = value.id;
      error = null;
      purchased = false;
      widget.cart.quantities.putIfAbsent(value.id, () => 1);
      lastTapped = value.id;
      tapWindow = Timer(const Duration(milliseconds: 220), resetTap);
    });
  }

  void amount(int value) => setState(() {
    resetTap();
    widget.cart.setQuantity(selected!, value);
    error = null;
    purchased = false;
  });

  Future<void> enterQuantity() async {
    resetTap();
    final product = item!;
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _QuantityDialog(product: product, quantity: quantity),
    );
    if (mounted && result != null && selected == product.id) amount(result);
  }

  void checkout() {
    resetTap();
    final issue = widget.world.checkoutPaperShop(widget.cart.quantities);
    setState(() {
      error = issue;
      if (issue == null) {
        widget.cart.quantities.clear();
        selected = null;
        purchased = true;
        if (category == PaperShopCategory.supplies) {
          category = PaperShopCategory.paper;
        }
      }
    });
    if (issue == null) {
      HapticFeedback.lightImpact();
      confirmation?.cancel();
      confirmation = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => purchased = false);
      });
    }
  }

  Widget icon(PaperShopItem product) => switch (product.category) {
    PaperShopCategory.paper => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      child: Center(
        child: AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            key: ValueKey('shop-paper-swatch-${product.product}'),
            decoration: BoxDecoration(
              border: widget.cart.quantities.containsKey(product.id)
                  ? Border.all(color: Colors.white, width: 2.5)
                  : null,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(paperColors[product.product]!, Colors.white, .12)!,
                  paperColors[product.product]!,
                  Color.lerp(paperColors[product.product]!, Colors.black, .10)!,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    PaperShopCategory.blueprints => Padding(
      padding: const EdgeInsets.all(6),
      child: CraftIcon(kind: product.product, blueprint: true),
    ),
    PaperShopCategory.supplies => const Icon(
      Icons.inventory_2_outlined,
      size: 42,
    ),
  };

  Widget control(
    String label,
    IconData icon,
    VoidCallback? action,
    String key, {
    bool dark = false,
  }) => Semantics(
    label: label,
    button: true,
    child: IconButton(
      key: ValueKey(key),
      onPressed: action,
      icon: Icon(icon),
      color: dark ? const Color(0xff252b3e) : Colors.white,
      disabledColor: dark ? Colors.black26 : Colors.white30,
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.world,
    builder: (context, _) {
      final economy = widget.world.paper;
      if (economy == null) return const SizedBox.shrink();
      final cart = widget.cart;
      final issue = cart.quantities.isEmpty
          ? null
          : widget.world.paperShopIssue(cart.quantities);
      final categories = <PaperShopCategory?>[
        PaperShopCategory.paper,
        PaperShopCategory.blueprints,
        if (paperShopItems['supplies']!.available(
              economy,
              housedFriends: widget.world.hasHousedFriends,
            ) ||
            cart.quantities.containsKey('supplies'))
          PaperShopCategory.supplies,
        null,
      ];
      if (!categories.contains(category)) category = PaperShopCategory.paper;
      final products = paperShopItems.values
          .where(
            (p) => category == null
                ? cart.quantities.containsKey(p.id)
                : p.category == category,
          )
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
                  final title = Text(
                    switch (category) {
                      PaperShopCategory.paper => 'Paper',
                      PaperShopCategory.blueprints => 'Blueprints',
                      PaperShopCategory.supplies => 'Supplies',
                      null => 'Cart',
                    },
                    key: const Key('shop-category-title'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  );
                  final balances = Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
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
                      const SizedBox(width: 8),
                      Flexible(
                        child: _Pill(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Total ${cart.total}',
                              key: const Key('shop-total'),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: cart.total > economy.coins
                                    ? const Color(0xffff8b88)
                                    : Colors.white,
                              ),
                            ),
                          ),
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
                            control(
                              'Close store',
                              Icons.close,
                              widget.onClose,
                              'shop-close',
                            ),
                            Expanded(child: title),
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
                        text: switch (value) {
                          PaperShopCategory.paper => 'Paper',
                          PaperShopCategory.blueprints => 'Blueprints',
                          PaperShopCategory.supplies => 'Supplies',
                          null => 'Cart',
                        },
                        style: const TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                    )..layout();
                    final width =
                        text.width +
                        18 +
                        (value == null && cart.quantities.isNotEmpty ? 25 : 0);
                    if (width > tabWidth) tabWidth = width;
                    text.dispose();
                  }
                  final scrollable =
                      bounds.maxWidth < categories.length * tabWidth;
                  return DefaultTabController(
                    key: ValueKey(categories.length),
                    length: categories.length,
                    initialIndex: categories
                        .indexOf(category)
                        .clamp(0, categories.length - 1),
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
                        resetTap();
                        category = categories[index];
                        error = null;
                      }),
                      tabs: [
                        for (final value in categories)
                          Tab(
                            key: ValueKey(
                              'shop-category-${value?.name ?? 'cart'}',
                            ),
                            height: 48,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(switch (value) {
                                  PaperShopCategory.paper => 'Paper',
                                  PaperShopCategory.blueprints => 'Blueprints',
                                  PaperShopCategory.supplies => 'Supplies',
                                  null => 'Cart',
                                }, maxLines: 1),
                                if (value == null &&
                                    cart.quantities.isNotEmpty) ...[
                                  const SizedBox(width: 5),
                                  Badge.count(
                                    count: cart.quantities.length,
                                    backgroundColor: const Color(0xff9ead8c),
                                    textColor: const Color(0xff18211c),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: LayoutBuilder(
                      builder: (context, grid) => products.isEmpty
                          ? const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.shopping_bag_outlined,
                                    size: 56,
                                    color: Colors.white30,
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    '0 items',
                                    style: TextStyle(color: Colors.white54),
                                  ),
                                ],
                              ),
                            )
                          : GridView.builder(
                              key: ValueKey(
                                'shop-products-${category?.name ?? 'cart'}',
                              ),
                              padding: const EdgeInsets.all(12),
                              gridDelegate:
                                  SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 150,
                                    mainAxisExtent: (grid.maxHeight - 24).clamp(
                                      112.0,
                                      158.0,
                                    ),
                                    crossAxisSpacing: 10,
                                    mainAxisSpacing: 10,
                                  ),
                              itemCount: products.length,
                              itemBuilder: (context, index) {
                                final product = products[index];
                                final available = product.available(
                                  economy,
                                  housedFriends: widget.world.hasHousedFriends,
                                );
                                final count = cart.quantities[product.id] ?? 0;
                                return Semantics(
                                  label: product.label,
                                  selected: count > 0,
                                  button: true,
                                  child: Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(
                                      key: ValueKey('shop-item-${product.id}'),
                                      overlayColor:
                                          const WidgetStatePropertyAll(
                                            Colors.transparent,
                                          ),
                                      focusColor: Colors.transparent,
                                      hoverColor: Colors.transparent,
                                      highlightColor: Colors.transparent,
                                      splashColor: Colors.transparent,
                                      onTap: available || count > 0
                                          ? () => select(product)
                                          : null,
                                      child: Stack(
                                        children: [
                                          Positioned.fill(
                                            child: Opacity(
                                              opacity: available ? 1 : .4,
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  8,
                                                ),
                                                child: Column(
                                                  children: [
                                                    Text(
                                                      product.label,
                                                      key: ValueKey(
                                                        'shop-item-title-${product.id}',
                                                      ),
                                                      maxLines: 1,
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                    Expanded(
                                                      child: icon(product),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Text(
                                                        available
                                                            ? '${product.price} ${product.price == 1 ? 'coin' : 'coins'}'
                                                            : product.category ==
                                                                  PaperShopCategory
                                                                      .blueprints
                                                            ? 'Owned'
                                                            : 'Unavailable',
                                                        style: const TextStyle(
                                                          fontSize: 12,
                                                          color: Colors.white70,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (count > 0)
                                            Positioned(
                                              right: 0,
                                              top: 26,
                                              child: Semantics(
                                                label:
                                                    'Remove ${product.label}',
                                                button: true,
                                                child: IconButton(
                                                  key: ValueKey(
                                                    'shop-remove-${product.id}',
                                                  ),
                                                  onPressed: () =>
                                                      remove(product.id),
                                                  constraints:
                                                      const BoxConstraints.tightFor(
                                                        width: 40,
                                                        height: 40,
                                                      ),
                                                  padding: EdgeInsets.zero,
                                                  icon: const DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      color: Color(0xff252b3e),
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: Padding(
                                                      padding: EdgeInsets.all(
                                                        3,
                                                      ),
                                                      child: Icon(
                                                        Icons.close,
                                                        color: Colors.white,
                                                        size: 16,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          if (count > 0)
                                            Positioned(
                                              right: 7,
                                              bottom: 7,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: Colors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 5,
                                                        vertical: 2,
                                                      ),
                                                  child: Text(
                                                    '$count',
                                                    style: const TextStyle(
                                                      color: Colors.black,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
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
              if (error ?? issue case final message?)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    message,
                    key: const Key('shop-error'),
                    style: const TextStyle(color: Color(0xffffaaa5)),
                    textAlign: TextAlign.center,
                  ),
                ),
              if (purchased)
                const Padding(
                  padding: EdgeInsets.all(6),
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
              if (item case final product?)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        product.label,
                        key: const Key('shop-selected-item-title'),
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            control(
                              'Decrease quantity',
                              Icons.remove,
                              quantity > 0 ? () => amount(quantity - 1) : null,
                              'shop-minus',
                              dark: true,
                            ),
                            TextButton(
                              key: const Key('shop-quantity'),
                              onPressed: product.limit > 1
                                  ? enterQuantity
                                  : null,
                              child: Text(
                                '$quantity',
                                style: const TextStyle(
                                  fontSize: 22,
                                  color: Color(0xff252b3e),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            control(
                              'Increase quantity',
                              Icons.add,
                              quantity < product.limit &&
                                      product.available(
                                        economy,
                                        housedFriends:
                                            widget.world.hasHousedFriends,
                                      )
                                  ? () => amount(quantity + 1)
                                  : null,
                              'shop-plus',
                              dark: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      key: const Key('shop-checkout'),
                      onPressed: cart.quantities.isNotEmpty && issue == null
                          ? checkout
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff9ead8c),
                        foregroundColor: const Color(0xff18211c),
                      ),
                      child: const Text('Checkout'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({required this.product, required this.quantity});
  final PaperShopItem product;
  final int quantity;
  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  late final input = TextEditingController(text: '${widget.quantity}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.quantity}'.length,
    );
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = int.tryParse(input.text);
    final valid = value != null && value >= 0 && value <= widget.product.limit;
    return AlertDialog(
      backgroundColor: const Color(0xff2d3347),
      title: Text(
        widget.product.label,
        style: const TextStyle(color: Colors.white),
      ),
      content: TextField(
        key: const Key('shop-quantity-input'),
        controller: input,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(5),
        ],
        style: const TextStyle(color: Colors.white, fontSize: 24),
        decoration: InputDecoration(
          labelText: 'Quantity',
          errorText: valid ? null : 'Enter 0–${widget.product.limit}',
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (valid) Navigator.pop(context, value);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('shop-quantity-apply'),
          onPressed: valid ? () => Navigator.pop(context, value) : null,
          child: const Text('Apply'),
        ),
      ],
    );
  }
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
