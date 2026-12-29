import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../room_builder/controller.dart';
import '../ui/book/book_widget.dart';
import '../ui/book/book_pages.dart';
import '../ui/book/page_turn.dart';
import 'cover_art.dart';
import 'book_catalog.dart';
import 'book_cover_flow.dart';
import 'book_flow_layout.dart';
import 'book_reading.dart';

class CraftLibrary extends StatefulWidget {
  const CraftLibrary({
    super.key,
    required this.world,
    this.initialCraft,
    this.onReaderChanged,
    this.flowInsets = EdgeInsets.zero,
  });
  final EdgeInsets flowInsets;
  final RoomBuilderController world;
  final String? initialCraft;
  final ValueChanged<bool>? onReaderChanged;
  @override
  State<CraftLibrary> createState() => CraftLibraryState();
}

class CraftLibraryState extends State<CraftLibrary>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  final _stopReading = ValueNotifier(0);
  CraftBook? _book;
  String? _pulled;
  bool _reading = false, _closing = false;

  @override
  void initState() {
    super.initState();
    _entrance.addStatusListener((_) {
      if (mounted) setState(() {});
    });
    if (widget.initialCraft case final craft?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (bookForCraft(craft) case final book?) _select(book);
      });
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    _stopReading.dispose();
    super.dispose();
  }

  Future<void> closeBook() => _closeBook();

  void _select(CraftBook book) {
    widget.world.rememberLibraryBook(book.id);
    setState(() {
      _pulled = book.id;
      _book = book;
      _closing = false;
    });
    widget.onReaderChanged?.call(true);
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else {
      _entrance.forward(from: 0);
    }
  }

  Future<void> _closeBook() async {
    if (_closing || _book == null) return;
    _stopReading.value++;
    setState(() {
      _reading = false;
      _closing = true;
    });
    if (!MediaQuery.disableAnimationsOf(context)) await _entrance.reverse();
    if (!mounted) return;
    setState(() {
      _book = null;
      _pulled = null;
      _closing = false;
    });
    widget.onReaderChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.world,
      widget.world.uiTheme,
      widget.world.paperFlowAngle,
      widget.world.paperFlowRange,
    ]),
    builder: (context, _) {
      final book = _book;
      return Stack(
        children: [
          Positioned.fill(
            left: widget.flowInsets.left,
            top: widget.flowInsets.top,
            right: widget.flowInsets.right,
            bottom: widget.flowInsets.bottom,
            child: BookCoverFlow(
              books: craftBooks.values.toList(),
              opacityStep: widget.world.uiTheme.coverFlowOpacityStep,
              neighborAngle: widget.world.paperFlowAngle.value,
              range: widget.world.paperFlowRange.value,
              initialBook: widget.initialCraft == null
                  ? widget.world.lastLibraryBook
                  : bookForCraft(widget.initialCraft!)?.id,
              onSelected: (book) => widget.world.rememberLibraryBook(book.id),
              pulled: _pulled,
              active: book == null && _pulled == null,
              onOpen: _select,
              coverBuilder: (book, back) =>
                  _LibraryCover(book: book, back: back),
            ),
          ),
          if (book != null) Positioned.fill(child: _reader(book)),
        ],
      );
    },
  );
  Widget _reader(CraftBook book) => AnimatedBuilder(
    animation: _entrance,
    builder: (context, _) => LayoutBuilder(
      builder: (context, bounds) {
        final t = Curves.easeInOutCubic.transform(_entrance.value);
        final targetSize = bookClosedPageSize(bounds.biggest, expanded: true);
        final target = Rect.fromCenter(
          center: bounds.biggest.center(Offset.zero),
          width: targetSize.width,
          height: targetSize.height,
        );
        // Use the live cover-flow frame for both ends of the handoff. Its
        // workspace insets stay fixed while the reader fills the library.
        final flowFrame = widget.flowInsets.deflateRect(
          Offset.zero & bounds.biggest,
        );
        final flowSize = BookFlowLayout(flowFrame.size).size;
        final source = Rect.fromCenter(
          center: flowFrame.center,
          width: flowSize.width,
          height: flowSize.height,
        );
        final rect = Rect.lerp(source, target, t)!;
        final ready =
            _entrance.status == AnimationStatus.completed && !_closing;
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closeBook,
                child: ColoredBox(
                  key: const Key('library-reader-backdrop'),
                  color: Colors.black.withValues(alpha: .55 * t),
                ),
              ),
            ),
            Positioned.fill(
              child: ready
                  ? BookWidget(
                      key: ValueKey('library-reader-${book.id}'),
                      zoomable: true,
                      openOnMount: true,
                      onClosed: _closeBook,
                      onOutsideTap: _closeBook,
                      navigationEnabled: !_reading,
                      initialPage: math.max(
                        0,
                        book.pages.indexWhere(
                          (page) => page.contains(widget.initialCraft),
                        ),
                      ),
                      frontCover: _LibraryCover(book: book),
                      backCover: _LibraryCover(book: book, back: true),
                      insideFrontCover: ColoredBox(
                        key: const Key('library-inside-front'),
                        color: Color.lerp(book.color, Colors.white, .16)!,
                      ),
                      insideBackCover: ColoredBox(
                        key: const Key('library-inside-back'),
                        color: Color.lerp(book.color, Colors.white, .16)!,
                      ),
                      pages: [
                        for (var i = 0; i < book.pages.length; i++)
                          _CraftBookPage(
                            key: ValueKey('${book.id}/$i'),
                            world: widget.world,
                            book: book,
                            index: i,
                            stop: _stopReading,
                            onReading: (active) {
                              if (mounted && _reading != active) {
                                setState(() => _reading = active);
                              }
                            },
                          ),
                      ],
                    )
                  : const SizedBox.expand(),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: IgnorePointer(
                child: Opacity(
                  opacity: t,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bolt, size: 17, color: Colors.white70),
                      Text(
                        '${widget.world.paper!.readingEnergy.ceil()}/100',
                        key: const Key('library-energy'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!ready)
              Positioned.fromRect(
                rect: rect,
                child: AbsorbPointer(
                  child: BookVolume(
                    key: const Key('library-opening-book'),
                    angle: 0,
                    size: rect.size,
                    thickness: math.max(6, rect.width * .09),
                    perspective: 1 / (math.max(1, rect.width) * 5),
                    spineColor: book.color,
                    front: _LibraryCover(book: book),
                    back: _LibraryCover(book: book, back: true),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _LibraryCover extends StatelessWidget {
  const _LibraryCover({required this.book, this.back = false});
  final CraftBook book;
  final bool back;
  @override
  Widget build(BuildContext context) =>
      IllustratedBookCover(book: book, back: back);
}

class _CraftBookPage extends StatelessWidget {
  const _CraftBookPage({
    super.key,
    required this.world,
    required this.book,
    required this.index,
    required this.stop,
    required this.onReading,
  });
  final RoomBuilderController world;
  final CraftBook book;
  final int index;
  final ValueNotifier<int> stop;
  final ValueChanged<bool> onReading;
  @override
  Widget build(BuildContext context) {
    final crafts = book.pages[index];
    return PaperPage(
      spineOnLeft: index.isEven,
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                final columns = crafts.length == 4 ? 2 : 1;
                final rows = (crafts.length / columns).ceil();
                return Column(
                  children: [
                    for (var row = 0; row < rows; row++)
                      Expanded(
                        child: Row(
                          children: [
                            for (var col = 0; col < columns; col++)
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: ReadableCraft(
                                    key: ValueKey(
                                      'read-${crafts[row * columns + col]}',
                                    ),
                                    world: world,
                                    book: book.id,
                                    craft: crafts[row * columns + col],
                                    stop: stop,
                                    onReading: onReading,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Text(
            '${index + 1}',
            style: const TextStyle(fontSize: 10, color: kInkMuted),
          ),
        ],
      ),
    );
  }
}
