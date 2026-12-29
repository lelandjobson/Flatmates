import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import 'paper_swatch.dart';
import 'paper_flow_layout.dart';
import 'catalog.dart';
import 'shop_catalog.dart';

/// Cyclic collections, each remembering its own paper selection.
class PaperCoverFlow extends StatefulWidget {
  const PaperCoverFlow({super.key, required this.world});
  final RoomBuilderController world;
  @override
  State<PaperCoverFlow> createState() => _PaperCoverFlowState();
}

class _PaperCoverFlowState extends State<PaperCoverFlow> {
  final _collections = PageController(initialPage: 3000);
  final _papers = <String, int>{};
  int _collection = 0;
  @override
  void dispose() {
    _collections.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final page = (_collections.page ?? 3000).round() + delta;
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
          child: Stack(
            children: [
              PageView.builder(
                key: const Key('paper-collections'),
                controller: _collections,
                onPageChanged: (page) => setState(
                  () => _collection = page % paperCollections.length,
                ),
                itemBuilder: (context, page) {
                  final collection =
                      paperCollections[page % paperCollections.length];
                  return _PaperStack(
                    key: ValueKey(page),
                    world: widget.world,
                    collection: collection,
                    initial: _papers[collection.id] ?? 0,
                    onSelected: (index) => _papers[collection.id] = index,
                  );
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  key: const Key('paper-collection-previous'),
                  tooltip: 'Previous collection',
                  color: Colors.white70,
                  onPressed: () => _step(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  key: const Key('paper-collection-next'),
                  tooltip: 'Next collection',
                  color: Colors.white70,
                  onPressed: () => _step(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          child: Text(
            paperCollections[_collection].label,
            key: const Key('paper-collection-name'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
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
    required this.collection,
    required this.initial,
    required this.onSelected,
  });
  final RoomBuilderController world;
  final PaperCollection collection;
  final int initial;
  final ValueChanged<int> onSelected;
  @override
  State<_PaperStack> createState() => _PaperStackState();
}

class _PaperStackState extends State<_PaperStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  late double _focus, _from, _to;
  String? _error;
  bool _purchased = false;
  int get _count => widget.collection.papers.length;
  int get _selected => _focus.round() % _count;
  String get _paper => widget.collection.papers[_selected];
  @override
  void initState() {
    super.initState();
    _focus = _from = _to = widget.initial.toDouble();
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
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _setFocus(double value) {
    final previous = _selected;
    setState(() {
      _focus = value;
      if (previous != _selected) {
        _error = null;
        _purchased = false;
      }
    });
    widget.onSelected(_selected);
  }

  void _settle(double target) {
    _from = _focus;
    _to = target;
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      _setFocus(target);
    } else {
      _animation.forward(from: 0);
    }
  }

  void _buy() {
    final issue = widget.world.buyShopItem('paper/$_paper');
    setState(() {
      _error = issue;
      _purchased = issue == null;
    });
    if (issue == null) HapticFeedback.lightImpact();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.world,
      widget.world.paperFlowAngle,
      widget.world.paperFlowRange,
    ]),
    builder: (context, _) {
      final product = paperShopItems['paper/$_paper']!;
      final issue = widget.world.paperShopIssue(product.id);
      return Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final layout = PaperFlowLayout(
                  box.biggest,
                  neighborAngle: widget.world.paperFlowAngle.value,
                  range: widget.world.paperFlowRange.value,
                );
                final side = layout.side;
                final center = box.biggest.center(Offset.zero);
                final layers = layout.layers(_focus);
                return Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent &&
                        event.scrollDelta.dy != 0) {
                      GestureBinding.instance.pointerSignalResolver.register(
                        event,
                        (_) {
                          _settle(
                            (_focus + event.scrollDelta.dy.sign)
                                .roundToDouble(),
                          );
                        },
                      );
                    }
                  },
                  child: GestureDetector(
                    key: ValueKey('paper-stack-${widget.collection.id}'),
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: (_) {
                      _animation.stop();
                    },
                    onVerticalDragUpdate: (details) => _setFocus(
                      _focus - details.delta.dy / layout.separation,
                    ),
                    onVerticalDragEnd: (details) => _settle(
                      (_focus - (details.primaryVelocity! / 1400).clamp(-2, 2))
                          .roundToDouble(),
                    ),
                    onVerticalDragCancel: () => _settle(_focus.roundToDouble()),
                    child: ClipRect(
                      child: Stack(
                        children: [
                          for (final layer in layers)
                            Positioned(
                              key: ValueKey('paper-layer-${layer.index}'),
                              left: center.dx - side / 2,
                              top: center.dy + layer.pose.offset - side / 2,
                              width: side,
                              height: side,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _PaperEdges(
                                          layer.pose,
                                          paperColors[widget
                                              .collection
                                              .papers[layer.index % _count]]!,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: Transform(
                                      key: ValueKey(
                                        'paper-tilt-${layer.index}',
                                      ),
                                      alignment: Alignment.center,
                                      transform: layer.pose.transform,
                                      child: Semantics(
                                        label:
                                            paperShopItems['paper/${widget.collection.papers[layer.index % _count]}']!
                                                .label,
                                        selected: layer.index == _focus.round(),
                                        button: true,
                                        child: GestureDetector(
                                          onTap: () =>
                                              _settle(layer.index.toDouble()),
                                          child: DecoratedBox(
                                            position:
                                                DecorationPosition.foreground,
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color:
                                                    layer.index ==
                                                        _focus.round()
                                                    ? Colors.white
                                                    : Colors.white38,
                                                width:
                                                    layer.index ==
                                                        _focus.round()
                                                    ? 1.5
                                                    : .75,
                                              ),
                                            ),
                                            child: RepaintBoundary(
                                              child: PaperSwatch(
                                                key: ValueKey(
                                                  'paper-swatch-${layer.index}',
                                                ),
                                                paper:
                                                    widget
                                                        .collection
                                                        .papers[layer.index %
                                                        _count],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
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
          if (_error ?? issue case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                message,
                key: const Key('paper-purchase-issue'),
                style: const TextStyle(color: Color(0xffffaaa5)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.label,
                        key: const Key('paper-selected-name'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${product.packSize} sheets',
                        style: const TextStyle(color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('paper-buy-pack'),
                  onPressed: issue == null ? _buy : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_purchased ? Icons.check : Icons.toll, size: 18),
                      const SizedBox(width: 6),
                      Text('${product.price}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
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
