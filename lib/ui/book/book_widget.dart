import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'book_pages.dart';
import 'page_turn.dart';

const double kGoldenRatio = 1.618033988749895;
const double kSpineWidth = 3.0;
const double kHitZone = 0.15;
const double kPortraitPageFrac = 0.80;
const double kClosedFrac = 0.48;
const Duration kTurnDuration = Duration(milliseconds: 200);
const int kContentSpreads = 5;
const int kLastSpread = kContentSpreads; // opening (0) + 5 content

Size bookClosedPageSize(Size screen, {bool expanded = false}) {
  final width = expanded
      ? screen.width * .8
      : math.min(screen.width, screen.height) * kClosedFrac;
  final height = math.min(width * kGoldenRatio, screen.height * .82);
  return Size(height / kGoldenRatio, height);
}

enum BookPhase { closedFront, open, closedBack }

enum _Anim {
  none,
  pan,
  pageTurnForward,
  pageTurnBack,
  coverOpen,
  coverCloseFront,
  coverCloseBack,
  coverOpenFromBack,
  flipToFront,
}

class BookWidget extends StatefulWidget {
  const BookWidget({
    super.key,
    this.pages,
    this.frontCover,
    this.backCover,
    this.canOpen = true,
    this.navigationEnabled = true,
    this.initialPage = 0,
    this.onNavigation,
    this.zoomable = false,
    this.maxZoom = 3,
    this.openOnMount = false,
    this.onClosed,
    this.onOutsideTap,
    this.insideFrontCover,
    this.insideBackCover,
  }) : assert(pages == null || pages.length > 0),
       assert(initialPage >= 0),
       assert(maxZoom >= 1);
  final List<Widget>? pages;
  final Widget? frontCover, backCover, insideFrontCover, insideBackCover;
  final bool zoomable, openOnMount;
  final double maxZoom;
  final VoidCallback? onClosed, onOutsideTap;
  final bool canOpen, navigationEnabled;
  final int initialPage;
  final VoidCallback? onNavigation;

  @override
  State<BookWidget> createState() => _BookWidgetState();
}

class _BookWidgetState extends State<BookWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;

  BookPhase _phase = BookPhase.closedFront;
  int _spread = 0;
  bool _focusLeft = false;
  Offset _tapPos = Offset.zero;

  _Anim _anim = _Anim.none;
  int _fromSpread = 0;
  bool _fromFocusLeft = false;
  BookPhase _toPhase = BookPhase.closedFront;
  int _toSpread = 0;
  bool _toFocusLeft = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: kTurnDuration);
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() {
          _phase = _toPhase;
          _spread = _toSpread;
          _focusLeft = _toFocusLeft;
          _anim = _Anim.none;
        });
        _controller.reset();
        if (_phase != BookPhase.open) widget.onClosed?.call();
      }
    });
    if (widget.openOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.canOpen) {
          _start(
            anim: _Anim.coverOpen,
            toPhase: BookPhase.open,
            toSpread: _openingSpread,
            toFocusLeft: _openingLeft,
          );
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant BookWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.canOpen && !widget.canOpen) {
      _controller.stop();
      _controller.reset();
      _phase = BookPhase.closedFront;
      _spread = 0;
      _focusLeft = false;
      _anim = _Anim.none;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _busy => _anim != _Anim.none;
  int get _lastSpread =>
      widget.pages == null ? kLastSpread : widget.pages!.length ~/ 2;
  Widget get _front => widget.frontCover ?? const CoverFront();
  Widget get _back => widget.backCover ?? const CoverBack();
  double _dragDistance = 0;
  double _zoom = 1, _zoomStart = 1, _scaleReference = 1;
  Offset _pan = Offset.zero, _zoomAnchor = Offset.zero;
  bool _pinching = false, _panned = false;
  Widget get _insideFront =>
      widget.insideFrontCover ??
      (widget.pages == null
          ? const InsideFrontCover()
          : const PaperPage(spineOnLeft: false, child: SizedBox.expand()));
  Widget get _insideBack => widget.insideBackCover ?? const InsideBackCover();

  Offset _boundedPan(Offset value, Size screen, double zoom) => Offset(
    value.dx.clamp(-screen.width * (zoom - 1), 0.0),
    value.dy.clamp(-screen.height * (zoom - 1), 0.0),
  );

  void _navigate(
    bool forward,
    Size screen,
    Orientation orientation, {
    bool turn = false,
  }) {
    if (_busy || !widget.navigationEnabled) return;
    if (_phase == BookPhase.closedFront) {
      _onTap(screen.center(Offset.zero), screen, orientation);
    } else if (_phase == BookPhase.closedBack) {
      _onTap(
        Offset(forward ? screen.width : 0, screen.height / 2),
        screen,
        orientation,
      );
    } else if (orientation == Orientation.portrait && !turn) {
      _portraitTap(!forward, forward);
    } else if (forward) {
      _landscapeNext();
    } else {
      _landscapePrev();
    }
  }

  bool _dismissOutside(Offset local, Size screen, Orientation orientation) {
    if (widget.onOutsideTap == null || _busy) return false;
    final point = (local - _pan) / _zoom;
    final page = _openPageSize(screen, orientation);
    final rect = _phase == BookPhase.open
        ? Rect.fromLTWH(
            _panX(
              screen: screen,
              pageW: page.width,
              orientation: orientation,
              focusLeft: _focusLeft,
            ),
            (screen.height - page.height) / 2,
            page.width * 2 + kSpineWidth,
            page.height,
          )
        : _closedBookRect(screen);
    if (rect.contains(point)) return false;
    widget.onOutsideTap!();
    return true;
  }

  void _doubleTap(Size screen, Orientation orientation) {
    if (_dismissOutside(_tapPos, screen, orientation)) return;
    final point = (_tapPos - _pan) / _zoom;
    if (_phase != BookPhase.open) {
      _onTap(point, screen, orientation);
      return;
    }
    final page = _openPageSize(screen, orientation);
    final x = _panX(
      screen: screen,
      pageW: page.width,
      orientation: orientation,
      focusLeft: _focusLeft,
    );
    final top = (screen.height - page.height) / 2;
    final left = Rect.fromLTWH(x, top, page.width, page.height);
    final right = left.shift(Offset(page.width + kSpineWidth, 0));
    if (left.contains(point)) _navigate(false, screen, orientation, turn: true);
    if (right.contains(point)) _navigate(true, screen, orientation, turn: true);
  }

  int get _openingPage =>
      widget.initialPage.clamp(0, (widget.pages?.length ?? 1) - 1);
  int get _openingSpread => (_openingPage + 1) ~/ 2;
  bool get _openingLeft => _openingPage.isOdd;

  void _start({
    required _Anim anim,
    required BookPhase toPhase,
    required int toSpread,
    required bool toFocusLeft,
  }) {
    if (_busy || !widget.navigationEnabled) return;
    widget.onNavigation?.call();
    setState(() {
      _fromSpread = _spread;
      _fromFocusLeft = _focusLeft;
      _toPhase = toPhase;
      _toSpread = toSpread;
      _toFocusLeft = toFocusLeft;
      _anim = anim;
    });
    _controller.duration = anim == _Anim.flipToFront
        ? const Duration(milliseconds: 420)
        : kTurnDuration;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  // ── Sizing ──────────────────────────────────────────────────────────

  Size _closedPageSize(Size screen) {
    return bookClosedPageSize(screen, expanded: widget.zoomable);
  }

  Size _openPageSize(Size screen, Orientation orientation) {
    if (orientation == Orientation.portrait) {
      var width = screen.width * kPortraitPageFrac;
      var height = width * kGoldenRatio;
      if (height > screen.height * 0.88) {
        height = screen.height * 0.88;
        width = height / kGoldenRatio;
      }
      return Size(width, height);
    }
    final maxH = screen.height * 0.88;
    final maxW = (screen.width * 0.92 - kSpineWidth) / 2;
    var width = maxW;
    var height = width * kGoldenRatio;
    if (height > maxH) {
      height = maxH;
      width = height / kGoldenRatio;
    }
    return Size(width, height);
  }

  double _panX({
    required Size screen,
    required double pageW,
    required Orientation orientation,
    required bool focusLeft,
  }) {
    if (orientation == Orientation.landscape) {
      return (screen.width - (pageW * 2 + kSpineWidth)) / 2;
    }
    final centered = (screen.width - pageW) / 2;
    if (focusLeft) return centered;
    // Right page centered; left page peeks in the left margin.
    return centered - pageW - kSpineWidth;
  }

  Rect _closedBookRect(Size screen) {
    final s = _closedPageSize(screen);
    return Rect.fromCenter(
      center: Offset(screen.width / 2, screen.height / 2),
      width: s.width,
      height: s.height,
    );
  }

  // ── Pages ───────────────────────────────────────────────────────────

  Widget _page(int spread, {required bool left}) {
    if (widget.pages case final pages?) {
      final index = spread * 2 + (left ? -1 : 0);
      final page = index >= 0 && index < pages.length
          ? pages[index]
          : index < 0
          ? _insideFront
          : _insideBack;
      final portrait =
          MediaQuery.orientationOf(context) == Orientation.portrait;
      return IgnorePointer(
        ignoring: _busy || (portrait && left != _focusLeft),
        child: page,
      );
    }
    if (spread <= 0) {
      return left ? const InsideFrontCover() : const ContentsPage();
    }
    final number = (spread - 1) * 2 + (left ? 1 : 2);
    return NumberedPage(number: number, isLeft: left);
  }

  Widget _spine(double height) {
    return Container(
      width: kSpineWidth,
      height: height,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF1A1620), Color(0xFF4A3F50), Color(0xFF1A1620)],
        ),
      ),
    );
  }

  Widget _closedShell({
    required Size size,
    required bool spineOnLeft,
    required Widget child,
  }) {
    const thickness = 7.0;
    return SizedBox(
      width: size.width + thickness,
      height: size.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 6,
            bottom: 6,
            left: spineOnLeft ? size.width - 1 : 0,
            width: thickness + 1,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Color(0xFFE8DCC8), Color(0xFFBFA88A)],
                ),
              ),
            ),
          ),
          Positioned(
            left: spineOnLeft ? 0 : thickness,
            top: 0,
            width: size.width,
            height: size.height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 28,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
  }

  Widget _shadowWrap(Widget child) {
    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _spreadStack({
    required Size page,
    required Widget left,
    required Widget right,
    Widget? turning,
    bool turnOnRight = true,
  }) {
    return SizedBox(
      width: page.width * 2 + kSpineWidth,
      height: page.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            children: [
              SizedBox(width: page.width, height: page.height, child: left),
              _spine(page.height),
              SizedBox(width: page.width, height: page.height, child: right),
            ],
          ),
          if (turning != null)
            Positioned(
              left: turnOnRight ? page.width + kSpineWidth : 0,
              top: 0,
              width: page.width,
              height: page.height,
              child: turning,
            ),
        ],
      ),
    );
  }

  // ── Hit testing ─────────────────────────────────────────────────────

  void _onTap(Offset local, Size screen, Orientation orientation) {
    if (_busy || !widget.navigationEnabled) return;
    final leftZone = local.dx < screen.width * kHitZone;
    final rightZone = local.dx > screen.width * (1 - kHitZone);

    switch (_phase) {
      case BookPhase.closedFront:
        if (widget.canOpen &&
            _closedBookRect(screen).inflate(8).contains(local)) {
          _start(
            anim: _Anim.coverOpen,
            toPhase: BookPhase.open,
            toSpread: _openingSpread,
            toFocusLeft: _openingLeft,
          );
        }
        return;
      case BookPhase.closedBack:
        final book = _closedBookRect(screen).inflate(8);
        final onBook = book.contains(local);
        final onLeftHalf = onBook && local.dx < book.center.dx;
        final onRightHalf = onBook && local.dx >= book.center.dx;
        if (leftZone || onLeftHalf) {
          _start(
            anim: _Anim.coverOpenFromBack,
            toPhase: BookPhase.open,
            toSpread: _lastSpread,
            toFocusLeft: widget.pages != null && widget.pages!.length.isEven,
          );
        } else if (rightZone || onRightHalf) {
          _start(
            anim: _Anim.flipToFront,
            toPhase: BookPhase.closedFront,
            toSpread: 0,
            toFocusLeft: false,
          );
        }
        return;
      case BookPhase.open:
        if (orientation == Orientation.landscape) {
          if (rightZone) _landscapeNext();
          if (leftZone) _landscapePrev();
        } else {
          _portraitTap(leftZone, rightZone);
        }
    }
  }

  void _portraitTap(bool leftZone, bool rightZone) {
    if (!leftZone && !rightZone) return;

    if (_spread == 0) {
      if (rightZone && _lastSpread == 0) {
        _start(
          anim: _Anim.coverCloseBack,
          toPhase: BookPhase.closedBack,
          toSpread: 0,
          toFocusLeft: false,
        );
        return;
      }
      if (leftZone) {
        _start(
          anim: _Anim.coverCloseFront,
          toPhase: BookPhase.closedFront,
          toSpread: 0,
          toFocusLeft: false,
        );
      } else if (rightZone) {
        _start(
          anim: _Anim.pageTurnForward,
          toPhase: BookPhase.open,
          toSpread: 1,
          toFocusLeft: true,
        );
      }
      return;
    }

    if (_focusLeft) {
      if (rightZone &&
          widget.pages != null &&
          _spread * 2 >= widget.pages!.length) {
        _start(
          anim: _Anim.coverCloseBack,
          toPhase: BookPhase.closedBack,
          toSpread: _lastSpread,
          toFocusLeft: false,
        );
        return;
      }
      if (rightZone) {
        _start(
          anim: _Anim.pan,
          toPhase: BookPhase.open,
          toSpread: _spread,
          toFocusLeft: false,
        );
      } else if (leftZone) {
        _start(
          anim: _Anim.pageTurnBack,
          toPhase: BookPhase.open,
          toSpread: _spread - 1,
          toFocusLeft: false,
        );
      }
      return;
    }

    if (leftZone) {
      _start(
        anim: _Anim.pan,
        toPhase: BookPhase.open,
        toSpread: _spread,
        toFocusLeft: true,
      );
    } else if (rightZone) {
      if (_spread == _lastSpread) {
        _start(
          anim: _Anim.coverCloseBack,
          toPhase: BookPhase.closedBack,
          toSpread: _lastSpread,
          toFocusLeft: false,
        );
      } else {
        _start(
          anim: _Anim.pageTurnForward,
          toPhase: BookPhase.open,
          toSpread: _spread + 1,
          toFocusLeft: true,
        );
      }
    }
  }

  void _landscapeNext() {
    if (_spread == _lastSpread) {
      _start(
        anim: _Anim.coverCloseBack,
        toPhase: BookPhase.closedBack,
        toSpread: _lastSpread,
        toFocusLeft: false,
      );
    } else {
      _start(
        anim: _Anim.pageTurnForward,
        toPhase: BookPhase.open,
        toSpread: _spread + 1,
        toFocusLeft: false,
      );
    }
  }

  void _landscapePrev() {
    if (_spread == 0) {
      _start(
        anim: _Anim.coverCloseFront,
        toPhase: BookPhase.closedFront,
        toSpread: 0,
        toFocusLeft: false,
      );
    } else {
      _start(
        anim: _Anim.pageTurnBack,
        toPhase: BookPhase.open,
        toSpread: _spread - 1,
        toFocusLeft: false,
      );
    }
  }

  // ── Build ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = Size(constraints.maxWidth, constraints.maxHeight);
        final orientation = MediaQuery.orientationOf(context);
        _pan = _boundedPan(_pan, screen, _zoom);
        final visual = AnimatedBuilder(
          animation: _curve,
          builder: (context, _) => _buildVisual(screen, orientation),
        );
        if (widget.zoomable) {
          return GestureDetector(
            key: const Key('book-reader-gestures'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _tapPos = d.localPosition,
            onTap: () {
              if (_dismissOutside(_tapPos, screen, orientation)) return;
              if (_zoom == 1) _onTap(_tapPos, screen, orientation);
            },
            onDoubleTapDown: (d) => _tapPos = d.localPosition,
            onDoubleTap: () => _doubleTap(screen, orientation),
            onScaleStart: (_) {
              _dragDistance = 0;
              _pinching = false;
              _panned = _zoom > 1.001;
            },
            onScaleUpdate: (d) {
              if (_busy || !widget.navigationEnabled) return;
              if (d.pointerCount > 1 || (d.scale - 1).abs() > .001) {
                if (!_pinching) {
                  _pinching = true;
                  _zoomStart = _zoom;
                  _scaleReference = d.scale;
                  _zoomAnchor = (d.localFocalPoint - _pan) / _zoom;
                }
                setState(() {
                  _zoom = (_zoomStart * d.scale / _scaleReference).clamp(
                    1.0,
                    widget.maxZoom,
                  );
                  _pan = _boundedPan(
                    d.localFocalPoint - _zoomAnchor * _zoom,
                    screen,
                    _zoom,
                  );
                });
              } else if (_zoom > 1.001) {
                _panned = true;
                setState(
                  () => _pan = _boundedPan(
                    _pan + d.focalPointDelta,
                    screen,
                    _zoom,
                  ),
                );
              } else {
                _dragDistance += d.focalPointDelta.dx;
              }
            },
            onScaleEnd: (d) {
              if (_pinching || _panned) return;
              final velocity = d.velocity.pixelsPerSecond.dx;
              if (_dragDistance.abs() < 30 && velocity.abs() < 300) return;
              _navigate(
                _dragDistance.abs() >= 30 ? _dragDistance < 0 : velocity < 0,
                screen,
                orientation,
              );
            },
            child: ClipRect(
              child: Transform(
                key: const Key('book-reader-zoom'),
                transform: Matrix4.identity()
                  ..translateByDouble(_pan.dx, _pan.dy, 0, 1)
                  ..scaleByDouble(_zoom, _zoom, 1, 1),
                child: visual,
              ),
            ),
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _tapPos = d.localPosition,
          onTap: () {
            if (!_dismissOutside(_tapPos, screen, orientation)) {
              _onTap(_tapPos, screen, orientation);
            }
          },
          onHorizontalDragStart: (_) => _dragDistance = 0,
          onHorizontalDragUpdate: (d) => _dragDistance += d.delta.dx,
          onHorizontalDragEnd: (d) {
            if (_dragDistance.abs() < 30 && d.primaryVelocity!.abs() < 300) {
              return;
            }
            _navigate(
              _dragDistance.abs() >= 30
                  ? _dragDistance < 0
                  : d.primaryVelocity! < 0,
              screen,
              orientation,
            );
          },
          child: visual,
        );
      },
    );
  }

  Widget _buildVisual(Size screen, Orientation orientation) {
    final t = _curve.value;
    switch (_anim) {
      case _Anim.none:
        return _idle(screen, orientation);
      case _Anim.pan:
        return _buildOpenSpread(
          screen: screen,
          orientation: orientation,
          spread: _spread,
          focusLeftFrom: _fromFocusLeft,
          focusLeftTo: _toFocusLeft,
          panT: t,
        );
      case _Anim.pageTurnForward:
      case _Anim.pageTurnBack:
        return _buildOpenSpread(
          screen: screen,
          orientation: orientation,
          spread: _fromSpread,
          toSpread: _toSpread,
          turnT: t,
          turnForward: _anim == _Anim.pageTurnForward,
          focusLeftFrom: _fromFocusLeft,
          focusLeftTo: _toFocusLeft,
          panT: t,
        );
      case _Anim.coverOpen:
        return _buildFrontHinge(screen, orientation, t);
      case _Anim.coverCloseFront:
        return _buildFrontHinge(screen, orientation, 1 - t);
      case _Anim.coverOpenFromBack:
        return _buildBackHinge(screen, orientation, t);
      case _Anim.coverCloseBack:
        return _buildBackHinge(screen, orientation, 1 - t);
      case _Anim.flipToFront:
        return _buildFlip(
          screen,
          Curves.easeInOutSine.transform(_controller.value),
        );
    }
  }

  Widget _idle(Size screen, Orientation orientation) {
    switch (_phase) {
      case BookPhase.closedFront:
        return Center(
          child: _closedShell(
            size: _closedPageSize(screen),
            spineOnLeft: true,
            child: _front,
          ),
        );
      case BookPhase.closedBack:
        return Center(
          child: _closedShell(
            size: _closedPageSize(screen),
            spineOnLeft: false,
            child: _back,
          ),
        );
      case BookPhase.open:
        return _buildOpenSpread(
          screen: screen,
          orientation: orientation,
          spread: _spread,
          focusLeftFrom: _focusLeft,
          focusLeftTo: _focusLeft,
          panT: 1,
        );
    }
  }

  Widget _buildOpenSpread({
    required Size screen,
    required Orientation orientation,
    required int spread,
    int? toSpread,
    double turnT = 0,
    bool turnForward = true,
    required bool focusLeftFrom,
    required bool focusLeftTo,
    required double panT,
  }) {
    final page = _openPageSize(screen, orientation);
    final fromX = _panX(
      screen: screen,
      pageW: page.width,
      orientation: orientation,
      focusLeft: focusLeftFrom,
    );
    final toX = _panX(
      screen: screen,
      pageW: page.width,
      orientation: orientation,
      focusLeft: focusLeftTo,
    );
    final px = fromX + (toX - fromX) * panT;
    final py = (screen.height - page.height) / 2;

    final turning = toSpread != null;
    late final Widget left;
    late final Widget right;
    Widget? leaf;
    var turnOnRight = true;

    if (turning && turnForward) {
      left = _page(spread, left: true);
      right = _page(toSpread, left: false);
      leaf = TurningLeaf(
        progress: turnT,
        hingeLeft: true,
        front: _page(spread, left: false),
        back: _page(toSpread, left: true),
      );
      turnOnRight = true;
    } else if (turning && !turnForward) {
      left = _page(toSpread, left: true);
      right = _page(spread, left: false);
      leaf = TurningLeaf(
        progress: turnT,
        hingeLeft: false,
        front: _page(spread, left: true),
        back: _page(toSpread, left: false),
      );
      turnOnRight = false;
    } else {
      left = _page(spread, left: true);
      right = _page(spread, left: false);
    }

    return Stack(
      children: [
        Positioned(
          left: px,
          top: py,
          child: _shadowWrap(
            _spreadStack(
              page: page,
              left: left,
              right: right,
              turning: leaf,
              turnOnRight: turnOnRight,
            ),
          ),
        ),
      ],
    );
  }

  /// Front cover hinges open around the spine; TOC stays in the cover's place.
  Widget _buildFrontHinge(Size screen, Orientation orientation, double t) {
    final closed = _closedPageSize(screen);
    final open = _openPageSize(screen, orientation);
    final pageW = closed.width + (open.width - closed.width) * t;
    final pageH = closed.height + (open.height - closed.height) * t;

    var dx = (screen.width - pageW) / 2;
    final dy = (screen.height - pageH) / 2;
    if (orientation == Orientation.landscape) {
      dx += (pageW + kSpineWidth) / 2 * t;
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: dx,
          top: dy,
          width: pageW,
          height: pageH,
          child: _shadowWrap(
            Stack(
              clipBehavior: Clip.none,
              children: [
                _page(
                  _anim == _Anim.coverOpen ? _openingSpread : 0,
                  left: _anim == _Anim.coverOpen && _openingLeft,
                ),
                TurningLeaf(
                  progress: t,
                  hingeLeft: true,
                  front: _front,
                  back: _insideFront,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Back cover hinges around the right edge, revealing the last right-hand page.
  Widget _buildBackHinge(Size screen, Orientation orientation, double t) {
    final closed = _closedPageSize(screen);
    final open = _openPageSize(screen, orientation);
    final pageW = closed.width + (open.width - closed.width) * t;
    final pageH = closed.height + (open.height - closed.height) * t;

    var dx = (screen.width - pageW) / 2;
    final dy = (screen.height - pageH) / 2;
    if (orientation == Orientation.landscape) {
      dx += (pageW + kSpineWidth) / 2 * t;
    }

    final lastLeft = _page(_lastSpread, left: true);
    final lastRight = _page(
      _lastSpread,
      left:
          orientation == Orientation.portrait &&
          widget.pages != null &&
          widget.pages!.length.isEven,
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: dx - pageW - kSpineWidth,
          top: dy,
          width: pageW,
          height: pageH,
          child: Opacity(opacity: t.clamp(0.0, 1.0), child: lastLeft),
        ),
        Positioned(
          left: dx,
          top: dy,
          width: pageW,
          height: pageH,
          child: _shadowWrap(
            Stack(
              clipBehavior: Clip.none,
              children: [
                lastRight,
                TurningLeaf(
                  progress: t,
                  hingeLeft: false,
                  front: _back,
                  back: _insideBack,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFlip(Size screen, double t) {
    final s = _closedPageSize(screen);
    final thickness = math.max(16.0, s.width * 0.08);
    return Center(
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Transform.translate(
            offset: Offset(0, s.height * 0.5 + 2),
            child: IgnorePointer(
              child: Container(
                width: s.width * 0.7,
                height: 20,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: 22,
                      spreadRadius: 2,
                    ),
                  ],
                ),
              ),
            ),
          ),
          BookVolumeFlip(
            progress: t,
            size: s,
            thickness: thickness,
            front: _front,
            back: _back,
          ),
        ],
      ),
    );
  }
}
