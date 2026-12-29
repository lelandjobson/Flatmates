import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../room_builder/controller.dart';
import 'inventory.dart';
import 'paper_swatch.dart';

class InventoryRowPhysics extends ScrollPhysics {
  const InventoryRowPhysics({super.parent});
  @override
  InventoryRowPhysics applyTo(ScrollPhysics? ancestor) =>
      InventoryRowPhysics(parent: buildParent(ancestor));
  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final page =
        position.pixels / 48 +
        (velocity.abs() > tolerance.velocity ? velocity.sign * .5 : 0);
    final target = (page.round() * 48.0).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}

class ShopInventoryTray extends StatefulWidget {
  const ShopInventoryTray({super.key, required this.world});
  final RoomBuilderController world;
  @override
  State<ShopInventoryTray> createState() => ShopInventoryTrayState();
}

class ShopInventoryTrayState extends State<ShopInventoryTray>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  int _columns = 1, _serial = 0, _token = 0;
  String? _arrival, _delivered;
  int _arrivalIndex = 0;
  List<String> get _entries {
    final economy = widget.world.paper!;
    return [
      for (final stack in [
        ...economy.personal.inventory.stacks,
        ...economy.personal.inventory.overflow,
      ])
        'craft/${stack.item.key}',
      for (final paper in economy.personal.paper.entries)
        if (paper.value > 0) 'paper/${paper.key}',
    ];
  }

  Future<void> receive(String product) async {
    final token = ++_token;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || token != _token || !_scroll.hasClients) return;
    final index = _entries.indexOf(product);
    if (index < 0) return;
    final offset = (math.max(0, index ~/ _columns - 1) * 48.0).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      _scroll.jumpTo(offset);
    } else {
      await _scroll.animateTo(
        offset,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
    if (!mounted || token != _token) return;
    setState(() {
      _arrival = product;
      _arrivalIndex = index;
    });
    if (!reduced) {
      try {
        await _flight.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted || token != _token) return;
    setState(() {
      _delivered = product;
      _serial++;
      _arrival = null;
    });
  }

  @override
  void dispose() {
    _token++;
    _flight.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.world,
    builder: (context, _) => LayoutBuilder(
      builder: (context, bounds) {
        _columns = math.max(1, ((bounds.maxWidth - 10) / 48).floor());
        return SizedBox(
          width: bounds.maxWidth,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              DecoratedBox(
                key: const Key('shop-inventory-tray'),
                decoration: BoxDecoration(
                  color: const Color(0xff171b29),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: CraftInventoryGrid(
                  world: widget.world,
                  area: 'personal',
                  columns: _columns,
                  visibleRows: 2,
                  scrollController: _scroll,
                  scrollPhysics: const InventoryRowPhysics(
                    parent: ClampingScrollPhysics(),
                  ),
                  showScrollIndicator: true,
                  deliveryId: _delivered,
                  deliverySerial: _serial,
                ),
              ),
              if (_arrival != null)
                AnimatedBuilder(
                  animation: _flight,
                  builder: (context, _) {
                    final t = Curves.easeInOutCubic.transform(_flight.value);
                    final end = Offset(
                      (bounds.maxWidth - _columns * 48) / 2 +
                          (_arrivalIndex % _columns) * 48 +
                          24,
                      5 +
                          (_arrivalIndex ~/ _columns) * 48 -
                          _scroll.offset +
                          24,
                    );
                    final position = Offset.lerp(
                      Offset(bounds.maxWidth / 2, -120),
                      end,
                      t,
                    )!;
                    return Positioned(
                      left: position.dx - 20,
                      top: position.dy - 20,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: (1 - math.max(0, t - .85) / .15).clamp(
                            0.0,
                            1.0,
                          ),
                          child: Transform.scale(
                            scale: 1.5 - .5 * t,
                            child: SizedBox(
                              key: const Key('shop-purchase-arrival'),
                              width: 40,
                              height: 40,
                              child: _arrival!.startsWith('paper/')
                                  ? PaperSwatch(paper: _arrival!.substring(6))
                                  : const Icon(
                                      Icons.menu_book,
                                      color: Color(0xffe6c65a),
                                      size: 36,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    ),
  );
}
