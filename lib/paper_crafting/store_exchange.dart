import 'package:flutter/material.dart';
import 'price_tag.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import 'inventory.dart';
import 'store_trade.dart';

Future<void> exchangeWithStore(
  BuildContext context,
  RoomBuilderController world,
  StockDrag stock,
) async {
  final trade = StoreTrade(stock.source, paper: stock.paper, item: stock.item);
  var lots = 1;
  String? error;
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, update) => ListenableBuilder(
        listenable: world,
        builder: (context, _) {
          final available = world.paper == null
              ? 0
              : trade.available(world.paper!);
          final valid =
              lots <= available && trade.price > 0 && !world.productionBusy;
          return AlertDialog(
            key: const Key('store-exchange'),
            title: Text(trade.label),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Less',
                      onPressed: lots > 1 ? () => update(() => lots--) : null,
                      icon: const Icon(Icons.remove),
                    ),
                    Text(
                      '${lots * trade.batch}',
                      key: const Key('store-exchange-quantity'),
                      style: const TextStyle(fontSize: 26),
                    ),
                    IconButton(
                      tooltip: 'More',
                      onPressed: lots < available
                          ? () => update(() => lots++)
                          : null,
                      icon: const Icon(Icons.add),
                    ),
                    TextButton(
                      onPressed: available > 0
                          ? () => update(() => lots = available)
                          : null,
                      child: const Text('All'),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.swap_horiz),
                    const SizedBox(width: 12),
                    ShopPriceTag(
                      key: const Key('store-exchange-coins'),
                      coins: lots * trade.price,
                    ),
                  ],
                ),
                if (error != null || available == 0)
                  Text(
                    error ??
                        (trade.paper != null
                            ? 'At least 10 sheets required'
                            : 'Item is no longer available'),
                    style: const TextStyle(color: Colors.redAccent),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Cancel',
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close),
              ),
              FilledButton(
                key: const Key('store-exchange-confirm'),
                onPressed: valid
                    ? () {
                        final issue = world.editPaper(
                          (economy) => trade.sell(economy, lots),
                        );
                        if (issue != null) {
                          update(() => error = issue);
                          return;
                        }
                        HapticFeedback.mediumImpact();
                        Navigator.pop(dialogContext);
                      }
                    : null,
                child: const Text('Sell'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class StoreDropTarget extends StatelessWidget {
  const StoreDropTarget({super.key, required this.world, required this.child});
  final RoomBuilderController world;
  final Widget child;
  @override
  Widget build(BuildContext context) => DragTarget<StockDrag>(
    onWillAcceptWithDetails: (details) =>
        details.data.item != null || details.data.paper != null,
    onAcceptWithDetails: (details) =>
        exchangeWithStore(context, world, details.data),
    builder: (context, incoming, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 100),
      foregroundDecoration: BoxDecoration(
        border: incoming.isEmpty
            ? null
            : Border.all(color: const Color(0xffe6c65a), width: 2),
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    ),
  );
}
