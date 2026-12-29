import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import '../ui/book/book_widget.dart';
import '../ui/book/book_pages.dart';
import 'book_catalog.dart';
import 'book_reading.dart';

class CraftLibrary extends StatefulWidget {
  const CraftLibrary({super.key, required this.world, this.initialCraft});
  final RoomBuilderController world;
  final String? initialCraft;
  @override
  State<CraftLibrary> createState() => _CraftLibraryState();
}

class _CraftLibraryState extends State<CraftLibrary>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  final _stopReading = ValueNotifier(0);
  CraftBook? _book;
  String? _pulled, _error;
  bool _reading = false, _closing = false;
  int _selection = 0;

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
    _selection++;
    _entrance.dispose();
    _stopReading.dispose();
    super.dispose();
  }

  Future<void> _select(CraftBook book) async {
    final selection = ++_selection;
    setState(() {
      _pulled = book.id;
      _error = null;
    });
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (!reduced) await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted || selection != _selection) return;
    setState(() {
      _book = book;
      _closing = false;
    });
    if (reduced) {
      _entrance.value = 1;
    } else {
      _entrance.forward(from: 0);
    }
  }

  Future<void> _shelve() async {
    if (_closing) return;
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
      _error = null;
      _closing = false;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.world,
    builder: (context, _) {
      final book = _book;
      return Stack(
        children: [
          Positioned.fill(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: {...PointerDeviceKind.values},
              ),
              child: _shelf(),
            ),
          ),
          if (book != null)
            Positioned.fill(
              child: SlideTransition(
                position: Tween(begin: const Offset(1, 0), end: Offset.zero)
                    .chain(CurveTween(curve: Curves.easeOutCubic))
                    .animate(_entrance),
                child: ColoredBox(
                  color: const Color(0xff252b3e),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            IconButton(
                              key: const Key('library-back'),
                              tooltip: 'Bookshelf',
                              onPressed: _shelve,
                              icon: const Icon(
                                Icons.arrow_back,
                                color: Colors.white,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                book.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (!widget.world.paper!.ownedBooks.contains(
                              book.id,
                            ))
                              FilledButton(
                                key: const Key('library-buy-book'),
                                onPressed:
                                    widget.world.paperShopIssue(
                                          'book/${book.id}',
                                        ) ==
                                        null
                                    ? () {
                                        final issue = widget.world.buyBook(
                                          book.id,
                                        );
                                        setState(() => _error = issue);
                                        if (issue == null) {
                                          HapticFeedback.lightImpact();
                                        }
                                      }
                                    : null,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.toll, size: 18),
                                    const SizedBox(width: 6),
                                    Text('${book.price}'),
                                  ],
                                ),
                              ),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                      if (_error ??
                              (!widget.world.paper!.ownedBooks.contains(book.id)
                                  ? widget.world.paperShopIssue(
                                      'book/${book.id}',
                                    )
                                  : null)
                          case final error?)
                        Text(
                          error,
                          style: const TextStyle(color: Color(0xffffaaa5)),
                        ),
                      Expanded(
                        child: IgnorePointer(
                          ignoring:
                              _closing ||
                              _entrance.status != AnimationStatus.completed,
                          child: BookWidget(
                            key: ValueKey('library-reader-${book.id}'),
                            canOpen: widget.world.paper!.ownedBooks.contains(
                              book.id,
                            ),
                            navigationEnabled: !_reading,
                            initialPage: math.max(
                              0,
                              book.pages.indexWhere(
                                (page) => page.contains(widget.initialCraft),
                              ),
                            ),
                            frontCover: _LibraryCover(book: book),
                            backCover: _LibraryCover(book: book, back: true),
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
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _shelf() => LayoutBuilder(
    builder: (context, box) {
      final height = math.min(260.0, box.maxHeight * .65);
      return Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Color(0xff8b7158), width: 12),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final book in craftBooks.values)
                  Semantics(
                    button: true,
                    label: book.title,
                    child: GestureDetector(
                      key: ValueKey('library-book-${book.id}'),
                      onTap: () => _select(book),
                      child: AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        transform: Matrix4.translationValues(
                          0,
                          _pulled == book.id ? -16 : 0,
                          0,
                        ),
                        width: 64,
                        height: height - (book.id == 'lighting' ? 16 : 0),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: book.color,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: Colors.white24),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black38,
                              offset: Offset(5, 0),
                              blurRadius: 5,
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            const SizedBox(height: 12),
                            Icon(
                              widget.world.paper!.ownedBooks.contains(book.id)
                                  ? Icons.menu_book
                                  : Icons.lock_outline,
                              size: 18,
                              color: Colors.white70,
                            ),
                            Expanded(
                              child: Center(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: Text(
                                    book.title,
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.all(10),
                              child: Divider(color: Colors.white54),
                            ),
                          ],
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
  );
}

class _LibraryCover extends StatelessWidget {
  const _LibraryCover({required this.book, this.back = false});
  final CraftBook book;
  final bool back;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: book.color,
      border: Border.all(color: Colors.white24, width: 2),
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          const Spacer(),
          Icon(Icons.auto_stories, color: Colors.white70, size: back ? 24 : 42),
          if (!back) ...[
            const SizedBox(height: 16),
            Text(
              book.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const Spacer(),
          const Divider(color: Colors.white38),
        ],
      ),
    ),
  );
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
