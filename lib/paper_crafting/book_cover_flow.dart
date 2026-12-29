import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../ui/book/page_turn.dart';
import 'book_catalog.dart';
import 'book_flow_layout.dart';

/// Horizontal overlapping book stacks; tapping the centered cover opens it.
class BookCoverFlow extends StatefulWidget {
  const BookCoverFlow({
    super.key,
    required this.books,
    required this.onOpen,
    required this.coverBuilder,
    this.initialBook,
    this.pulled,
    this.active = true,
    this.opacityStep = .05,
    this.neighborAngle = 25,
    this.range = 3,
    this.onOpeningBounds,
    this.onSelected,
  });
  final List<CraftBook> books;
  final ValueChanged<CraftBook> onOpen;
  final ValueChanged<CraftBook>? onSelected;
  final Widget Function(CraftBook, bool back) coverBuilder;
  final String? initialBook, pulled;
  final bool active;
  final double opacityStep, neighborAngle, range;
  final ValueChanged<Rect>? onOpeningBounds;

  @override
  State<BookCoverFlow> createState() => _BookCoverFlowState();
}

class _BookCoverFlowState extends State<BookCoverFlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  late double _focus;
  double _from = 0, _to = 0;
  bool _dragging = false;
  final _selectedBounds = GlobalKey();
  int get _count => widget.books.length;
  int get _selected => _focus.round() % _count;

  @override
  void initState() {
    super.initState();
    _focus = math
        .max(
          0,
          widget.books.indexWhere((book) => book.id == widget.initialBook),
        )
        .toDouble();
    _animation =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 300),
          )
          ..addListener(
            () => setState(() {
              _focus =
                  _from +
                  (_to - _from) *
                      Curves.easeOutCubic.transform(_animation.value);
            }),
          )
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed && _count > 0) {
              _focus = _focus % _count;
            }
          });
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _settle(double target) {
    if (!widget.active || _count < 2) return;
    _from = _focus;
    _to = target;
    widget.onSelected?.call(widget.books[target.round() % _count]);
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      setState(() => _focus = target % _count);
    } else {
      _animation.forward(from: 0);
    }
  }

  double _distance(int index) =>
      (index - _focus + _count / 2) % _count - _count / 2;

  void _activate(int index) {
    if (!widget.active) return;
    if (index % _count == _selected &&
        !_animation.isAnimating &&
        (_focus - _focus.round()).abs() < .01) {
      final box =
          _selectedBounds.currentContext?.findRenderObject() as RenderBox?;
      if (box != null) {
        widget.onOpeningBounds?.call(box.localToGlobal(Offset.zero) & box.size);
      }
      widget.onOpen(widget.books[index % _count]);
    } else {
      _settle(index.toDouble());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    return ExcludeSemantics(
      excluding: !widget.active,
      child: IgnorePointer(
        ignoring: !widget.active,
        child: LayoutBuilder(
          builder: (context, box) {
            final layout = BookFlowLayout(
              box.biggest,
              neighborAngle: widget.neighborAngle,
              range: widget.range,
            );
            final center = box.biggest.center(Offset.zero);
            final order = _count == 1
                ? [_focus.round()]
                : layout.layers(_focus);
            return Listener(
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent) return;
                final delta =
                    event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
                    ? event.scrollDelta.dx
                    : event.scrollDelta.dy;
                if (delta == 0) return;
                GestureBinding.instance.pointerSignalResolver.register(event, (
                  _,
                ) {
                  _settle((_focus + delta.sign).roundToDouble());
                });
              },
              child: GestureDetector(
                key: const Key('library-cover-flow'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) {
                  _dragging = true;
                  _animation.stop();
                },
                onHorizontalDragUpdate: (details) => setState(() {
                  _focus -= details.delta.dx / math.max(1, layout.separation);
                }),
                onHorizontalDragEnd: (details) {
                  _dragging = false;
                  _settle(
                    (_focus - (details.primaryVelocity! / 1400).clamp(-1, 1))
                        .roundToDouble(),
                  );
                },
                onHorizontalDragCancel: () {
                  if (!_dragging) return;
                  _dragging = false;
                  _settle(_focus.roundToDouble());
                },
                child: ClipRect(
                  child: Stack(
                    children: [
                      for (final index in order) _book(index, layout, center),
                      if (_count > 1) ...[
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: IconButton(
                            key: const Key('library-previous-book'),
                            tooltip: 'Previous book',
                            color: Colors.white70,
                            onPressed: () =>
                                _settle(_focus.roundToDouble() - 1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: IconButton(
                            key: const Key('library-next-book'),
                            tooltip: 'Next book',
                            color: Colors.white70,
                            onPressed: () =>
                                _settle(_focus.roundToDouble() + 1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _book(int index, BookFlowLayout layout, Offset center) {
    final book = widget.books[index % _count];
    final distance = index - _focus, away = distance.abs();
    final pose = layout.pose(distance), size = layout.size;
    final offset = layout.offset(distance);
    final primary = (distance - _distance(index % _count)).abs() < .001;
    // The outer copy enters/leaves beneath the viewport edge without popping.
    final opacity = (4 - away).clamp(0.0, 1.0);
    final selected = index == _focus.round();
    Widget cover(bool back) => FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: 180,
        height: 180 * 1.618,
        child: Stack(
          fit: StackFit.expand,
          children: [widget.coverBuilder(book, back)],
        ),
      ),
    );
    return Positioned(
      key: ValueKey('library-layer-$index'),
      left: center.dx + offset - size.width / 2,
      top: center.dy - size.height / 2,
      width: size.width,
      height: size.height,
      child: IgnorePointer(
        ignoring: opacity < .2,
        child: ExcludeSemantics(
          excluding: opacity < .2 || !primary,
          child: Opacity(
            opacity: widget.pulled == book.id && selected
                ? 0
                : opacity * (1 - away * widget.opacityStep).clamp(0.0, 1.0),
            child: KeyedSubtree(
              key: selected ? _selectedBounds : null,
              child: BookVolume(
                key: primary
                    ? ValueKey('library-volume-${book.id}')
                    : ValueKey('library-copy-volume-$index'),
                angle: pose.angle,
                viewDepth: pose.depth,
                size: size,
                thickness: layout.thickness,
                perspective: layout.perspective,
                spineColor: book.color,
                front: Semantics(
                  key: selected
                      ? ValueKey('library-selected-${book.id}')
                      : null,
                  label: book.title,
                  button: true,
                  selected: selected,
                  onTap: () => _activate(index),
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: primary
                        ? ValueKey('library-book-${book.id}')
                        : ValueKey('library-copy-book-$index'),
                    onTap: () => _activate(index),
                    child: cover(false),
                  ),
                ),
                back: IgnorePointer(child: cover(true)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
