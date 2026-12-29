import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import 'paper_pack.dart';
import 'paper_flow_layout.dart';
import 'catalog.dart';
import 'shop_catalog.dart';

class PaperCoverFlow extends StatefulWidget {
  const PaperCoverFlow({super.key, required this.world, this.onPurchased});
  final RoomBuilderController world;
  final ValueChanged<String>? onPurchased;
  @override
  State<PaperCoverFlow> createState() => _PaperCoverFlowState();
}

class _PaperCoverFlowState extends State<PaperCoverFlow> {
  late final PageController _collections;
  final _papers = <String, int>{};
  final _navigation = ValueNotifier<int>(0);
  late int _page;
  @override
  void initState() {
    super.initState();
    final paper = widget.world.lastShopPaper;
    final index = paperCollections.indexWhere((c) => c.papers.contains(paper));
    final collection = paperCollections[index < 0 ? 0 : index];
    _page = 3000 - 3000 % paperCollections.length + (index < 0 ? 0 : index);
    _papers[collection.id] = collection.papers
        .indexOf(paper)
        .clamp(0, collection.papers.length - 1);
    _collections = PageController(initialPage: _page);
  }

  void _rememberPaper() {
    final collection = paperCollections[_page % paperCollections.length];
    widget.world.rememberShopPaper(
      collection.papers[_papers[collection.id] ?? 0],
    );
  }

  @override
  void dispose() {
    _collections.dispose();
    _navigation.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    _navigation.value++;
    if (MediaQuery.disableAnimationsOf(context)) {
      _collections.jumpToPage(page);
    } else {
      _collections.animateToPage(
        page,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(
      context,
    ).copyWith(scrollbars: false, dragDevices: {...PointerDeviceKind.values}),
    child: Column(
      children: [
        Expanded(
          child: NotificationListener<ScrollStartNotification>(
            onNotification: (notification) {
              if (notification.dragDetails != null) _navigation.value++;
              return false;
            },
            child: PageView.builder(
              key: const Key('paper-collections'),
              controller: _collections,
              onPageChanged: (page) {
                setState(() => _page = page);
                _rememberPaper();
              },
              itemBuilder: (context, page) {
                final collection =
                    paperCollections[page % paperCollections.length];
                return _PaperStack(
                  key: ValueKey(page),
                  world: widget.world,
                  onPurchased: widget.onPurchased,
                  collection: collection,
                  active: page == _page,
                  navigation: _navigation,
                  initial: _papers[collection.id] ?? 0,
                  onSelected: (index) {
                    _papers[collection.id] = index;
                    if (page == _page) _rememberPaper();
                  },
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 24),
          child: SizedBox(
            height: 52,
            child: LayoutBuilder(
              builder: (context, bounds) => AnimatedBuilder(
                animation: _collections,
                builder: (context, _) {
                  final position =
                      _collections.hasClients &&
                          _collections.position.hasContentDimensions
                      ? _collections.page!
                      : _page.toDouble();
                  final width = bounds.maxWidth / 3;
                  return ClipRect(
                    child: Stack(
                      children: [
                        for (
                          var index = position.floor() - 2;
                          index <= position.ceil() + 2;
                          index++
                        )
                          Positioned(
                            key: ValueKey('collection-label-$index'),
                            left:
                                bounds.maxWidth / 2 +
                                (index - position) * width -
                                width / 2,
                            width: width,
                            top: 0,
                            bottom: 0,
                            child: GestureDetector(
                              key: index == _page - 1
                                  ? const Key('paper-collection-previous')
                                  : index == _page + 1
                                  ? const Key('paper-collection-next')
                                  : null,
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _goTo(index),
                              child: Center(
                                child: Opacity(
                                  opacity:
                                      .7 +
                                      .3 *
                                          (1 -
                                              (index - position).abs().clamp(
                                                0.0,
                                                1.0,
                                              )),
                                  child: Transform.scale(
                                    key: ValueKey(
                                      'collection-name-scale-$index',
                                    ),
                                    scale:
                                        .76 +
                                        .24 *
                                            (1 -
                                                (index - position).abs().clamp(
                                                  0.0,
                                                  1.0,
                                                )),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          paperCollections[index %
                                                  paperCollections.length]
                                              .label,
                                          key: index == _page
                                              ? const Key(
                                                  'paper-collection-name',
                                                )
                                              : null,
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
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
            ),
          ),
        ),
      ],
    ),
  );
}

class _PaperStack extends StatefulWidget {
  const _PaperStack({
    super.key,
    required this.world,
    this.onPurchased,
    required this.collection,
    required this.initial,
    required this.onSelected,
    required this.active,
    required this.navigation,
  });
  final RoomBuilderController world;
  final ValueChanged<String>? onPurchased;
  final PaperCollection collection;
  final int initial;
  final ValueChanged<int> onSelected;
  final bool active;
  final ValueNotifier<int> navigation;
  @override
  State<_PaperStack> createState() => _PaperStackState();
}

class _PaperStackState extends State<_PaperStack>
    with TickerProviderStateMixin {
  late final AnimationController _animation;
  late final AnimationController _purchase;
  late double _focus, _from, _to;
  String? _error;
  int? _buyingIndex;
  int _purchaseToken = 0;
  bool _dragging = false;
  int get _count => widget.collection.papers.length;
  int get _selected => _focus.round() % _count;
  String get _paper => widget.collection.papers[_selected];
  @override
  void initState() {
    super.initState();
    _focus = _from = _to = widget.initial.toDouble();
    widget.navigation.addListener(_cancelPurchase);
    _purchase = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    );
    _animation =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 320),
          )
          ..addListener(
            () => _setFocus(
              _from +
                  (_to - _from) *
                      Curves.easeOutCubic.transform(_animation.value),
            ),
          )
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              _focus = _from = _to = _selected.toDouble();
            }
          });
  }

  @override
  void didUpdateWidget(covariant _PaperStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) _cancelPurchase();
  }

  @override
  void dispose() {
    _purchaseToken++;
    widget.navigation.removeListener(_cancelPurchase);
    _animation.dispose();
    _purchase.dispose();
    super.dispose();
  }

  void _cancelPurchase() {
    if (_buyingIndex == null) return;
    _purchaseToken++;
    _buyingIndex = null;
    _purchase.stop();
    _purchase.value = 0;
  }

  void _setFocus(double value) {
    final previous = _selected;
    setState(() {
      _focus = value;
      if (previous != _selected) _error = null;
    });
    widget.onSelected(_selected);
  }

  void _settle(double target) {
    _cancelPurchase();
    if ((_focus - target).abs() < .000001) {
      _animation.stop();
      _setFocus(target);
      return;
    }
    _from = _focus;
    _to = target;
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      _setFocus(target);
    } else {
      _animation.forward(from: 0);
    }
  }

  Future<void> _buy() async {
    if (_buyingIndex != null ||
        !widget.active ||
        _animation.isAnimating ||
        (_focus - _focus.round()).abs() > .01) {
      return;
    }
    final id = 'paper/$_paper';
    final issue = widget.world.paperShopIssue(id);
    if (issue != null) {
      setState(() => _error = issue);
      return;
    }
    final token = ++_purchaseToken;
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _buyingIndex = _focus.round();
      _error = null;
    });
    try {
      if (!reduced) {
        await _purchase
            .animateTo(2 / 3, duration: const Duration(milliseconds: 360))
            .orCancel;
      }
      if (!mounted || token != _purchaseToken) return;
      // Commit only after departure, rechecking current funds and capacity.
      final result = widget.world.buyShopItem(id);
      if (result != null) {
        setState(() => _error = result);
        if (!reduced) {
          await _purchase
              .animateBack(0, duration: const Duration(milliseconds: 220))
              .orCancel;
        }
      } else {
        HapticFeedback.mediumImpact();
        widget.onPurchased?.call(id);
        if (!reduced) {
          await _purchase
              .animateTo(1, duration: const Duration(milliseconds: 180))
              .orCancel;
        }
      }
    } on TickerCanceled {
      /* Leaving the collection cancels an undelivered pack. */
    } finally {
      if (mounted && token == _purchaseToken) {
        setState(() => _buyingIndex = null);
        _purchase.value = 0;
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.world,
      widget.world.uiTheme,
      widget.world.paperFlowAngle,
      widget.world.paperFlowRange,
      _purchase,
    ]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final layout = PaperFlowLayout(
          box.biggest,
          neighborAngle: widget.world.paperFlowAngle.value,
          range: widget.world.paperFlowRange.value,
        );
        final side = layout.side, center = box.biggest.center(Offset.zero);
        final issue = widget.world.paperShopIssue('paper/$_paper');
        Widget sheet(
          int index,
          PaperFlowPose pose, {
          bool replacement = false,
        }) {
          final paper = widget.collection.papers[index % _count];
          final centered = index == _focus.round();
          final details = (1 - pose.distance.abs() / .8).clamp(0.0, 1.0);
          final canBuy =
              centered &&
              widget.active &&
              issue == null &&
              _buyingIndex == null;
          return Opacity(
            opacity:
                (1 -
                        pose.distance.abs() *
                            widget.world.uiTheme.coverFlowOpacityStep)
                    .clamp(0.0, 1.0),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _PaperEdges(pose, paperColors[paper]!),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Transform(
                    key: replacement ? null : ValueKey('paper-tilt-$index'),
                    alignment: Alignment.center,
                    transform: pose.transform,
                    child: Semantics(
                      label:
                          '${paperShopItems['paper/$paper']!.label}, 10 sheets, ${paperShopItems['paper/$paper']!.price} coins',
                      selected: centered,
                      button: true,
                      enabled: !centered || canBuy,
                      onTap: centered
                          ? (canBuy ? _buy : null)
                          : () => _settle(index.toDouble()),
                      child: GestureDetector(
                        key: !replacement && centered
                            ? const Key('paper-buy-pack')
                            : null,
                        excludeFromSemantics: true,
                        onTap: centered
                            ? (canBuy ? _buy : null)
                            : _buyingIndex == null
                            ? () => _settle(index.toDouble())
                            : null,
                        child: RepaintBoundary(
                          child: PaperPack(
                            paper: paper,
                            details: details,
                            affordable:
                                widget.world.paper!.coins >=
                                paperShopItems['paper/$paper']!.price,
                            swatchKey: replacement
                                ? null
                                : ValueKey('paper-swatch-$index'),
                            nameKey: !replacement && centered
                                ? const Key('paper-selected-name')
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
              GestureBinding.instance.pointerSignalResolver.register(
                event,
                (_) => _settle(
                  (_focus + event.scrollDelta.dy.sign).roundToDouble(),
                ),
              );
            }
          },
          child: GestureDetector(
            key: ValueKey('paper-stack-${widget.collection.id}'),
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) {
              _dragging = true;
              _animation.stop();
              _cancelPurchase();
            },
            onVerticalDragUpdate: (details) =>
                _setFocus(_focus - details.delta.dy / layout.separation),
            onVerticalDragEnd: (details) {
              _dragging = false;
              _settle(
                (_focus - (details.primaryVelocity! / 1400).clamp(-2, 2))
                    .roundToDouble(),
              );
            },
            onVerticalDragCancel: () {
              // A tap winning the gesture arena does not cancel a started purchase.
              if (!_dragging) return;
              _dragging = false;
              _settle(_focus.roundToDouble());
            },
            child: ClipRect(
              child: Stack(
                children: [
                  for (final layer in layout.layers(_focus))
                    Positioned(
                      key: ValueKey('paper-layer-${layer.index}'),
                      left: center.dx - side / 2,
                      top: center.dy + layer.pose.offset - side / 2,
                      width: side,
                      height: side,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (_buyingIndex == layer.index)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Transform.scale(
                                  key: const Key('paper-replacement'),
                                  scale:
                                      .9 +
                                      .1 *
                                          Curves.easeOutCubic.transform(
                                            ((_purchase.value - 2 / 3) * 3)
                                                .clamp(0.0, 1.0),
                                          ),
                                  child: sheet(
                                    layer.index,
                                    layer.pose,
                                    replacement: true,
                                  ),
                                ),
                              ),
                            ),
                          Positioned.fill(
                            child: Transform.translate(
                              key: _buyingIndex == layer.index
                                  ? const Key('paper-departure')
                                  : null,
                              offset: Offset(
                                _buyingIndex == layer.index
                                    ? -(box.maxWidth / 2 + side) *
                                          Curves.easeInCubic.transform(
                                            (_purchase.value * 1.5).clamp(
                                              0.0,
                                              1.0,
                                            ),
                                          )
                                    : 0,
                                0,
                              ),
                              child: sheet(layer.index, layer.pose),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if ((_error ?? issue) != 'Not enough coins')
                    if (_error ?? issue case final message?)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 6,
                        child: IgnorePointer(
                          child: Text(
                            message,
                            key: const Key('paper-purchase-issue'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xffffaaa5)),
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
  );
}

/// The tinted cut edges are real projected slab faces, not a screen-space border.
class _PaperEdges extends CustomPainter {
  const _PaperEdges(this.pose, this.color);
  final PaperFlowPose pose;
  final Color color;
  Path _face(List<Offset> points) => Path()..addPolygon(points, true);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.drawShadow(
      _face(pose.front),
      Colors.black54,
      2 + 5 * (1 - pose.distance.abs().clamp(0.0, 1.0)),
      false,
    );
    for (var i = 0; i < 4; i++) {
      final next = (i + 1) % 4;
      final path = _face([
        pose.front[i],
        pose.front[next],
        pose.back[next],
        pose.back[i],
      ]);
      canvas.drawPath(
        path,
        Paint()..color = Color.lerp(color, Colors.white, i.isEven ? .55 : .25)!,
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6
          ..color = Color.lerp(color, Colors.black, .25)!,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PaperEdges old) =>
      color != old.color ||
      pose.distance != old.pose.distance ||
      pose.angle != old.pose.angle ||
      pose.bounds != old.pose.bounds;
}
